package sandbox

import (
	"context"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"
)

// scratch: a fake home with a key, a private file, pi's auth file, a project
// folder and an agent state folder (resolved: t.TempDir may sit under a link).
func scratch(t *testing.T) (home, proj, state string) {
	t.Helper()
	d, _ := filepath.EvalSymlinks(t.TempDir())
	home, proj, state = filepath.Join(d, "home"), filepath.Join(d, "home", "proj"), filepath.Join(d, "state")
	for _, x := range []string{proj, state, filepath.Join(home, ".ssh"), filepath.Join(home, ".pi", "agent")} {
		os.MkdirAll(x, 0o700)
	}
	os.WriteFile(filepath.Join(home, ".ssh", "id_test"), []byte("FAKE KEY\n"), 0o600)
	os.WriteFile(filepath.Join(home, "secret.txt"), []byte("FAKE SECRET\n"), 0o600)
	os.WriteFile(filepath.Join(home, ".pi", "agent", "auth.json"), []byte(`{"fake":1}`), 0o600)
	os.WriteFile(filepath.Join(home, "notes.txt"), []byte("notes\n"), 0o644)
	return
}

// pair: a then b appear next to each other in args, at or after from; its index.
func pair(args []string, from int, a, b, c string) int {
	for i := from; i+2 < len(args); i++ {
		if args[i] == a && args[i+1] == b && (c == "" || args[i+2] == c) {
			return i
		}
	}
	return -1
}

func TestArgs(t *testing.T) {
	home, proj, state := scratch(t)
	sock := filepath.Join(state, "g.sock")
	os.WriteFile(sock, nil, 0o600)
	hide := []string{"~/.ssh", "~/secret.txt", "~/.pi/agent/auth*", ".env", "~/missing", "/nowhere/x", "relative/x"}
	base := Profile{Home: home, Folder: proj, Write: []string{state}, Hide: hide, Keep: []string{"~/.pi/agent/auth*"}, Bind: []string{sock}}

	t.Run("profile", func(t *testing.T) {
		a, err := base.Args()
		if err != nil {
			t.Fatal(err)
		}
		ro := pair(a, 0, "--ro-bind", home, home)
		rw := pair(a, 0, "--bind", proj, proj)
		st := pair(a, 0, "--bind", state, state)
		ssh := pair(a, 0, "--tmpfs", filepath.Join(home, ".ssh"), "")
		sec := pair(a, 0, "--ro-bind", "/dev/null", filepath.Join(home, "secret.txt"))
		sk := pair(a, 0, "--bind", sock, sock)
		tmp := pair(a, 0, "--tmpfs", "/tmp", "")
		switch {
		case ro < 0 || rw < 0 || st < 0:
			t.Fatalf("home ro %d, folder rw %d, state rw %d: %q", ro, rw, st, a)
		case !(tmp < ro && ro < rw): // a home or folder under /tmp stays visible
			t.Errorf("/tmp %d, home %d, folder %d out of order", tmp, ro, rw)
		case ssh < rw || sec < rw || ssh < st: // hidden after (over) every writable bind
			t.Errorf("hiding before the binds: ssh %d secret %d folder %d", ssh, sec, rw)
		case sk < 0:
			t.Errorf("the socket isn't bound: %q", a)
		}
		for _, f := range []string{"--unshare-pid", "--unshare-ipc", "--unshare-uts", "--die-with-parent", "--new-session", "/proc", "/dev"} {
			if !slices.Contains(a, f) {
				t.Errorf("missing %s", f)
			}
		}
		for _, v := range []string{"WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR", "SSH_AUTH_SOCK", "DISPLAY"} {
			if pair(a, 0, "--unsetenv", v, "") < 0 {
				t.Errorf("%s not unset", v)
			}
		}
		j := strings.Join(a, " ")
		for _, bad := range []string{"auth.json", "/run/user", "--share-net", "--unshare-net", "missing", "nowhere", "relative", ".env", "--cap-add"} {
			if strings.Contains(j, bad) {
				t.Errorf("args hold %q: %s", bad, j)
			}
		}
		if pair(a, 0, "--chdir", proj, "") < 0 {
			t.Errorf("doesn't start in the folder")
		}
	})

	for _, tc := range []struct{ name, folder, want string }{
		{"home writable", home, "project folder"},
		{"root writable", "/", "project folder"},
		{"parent of home", filepath.Dir(home), "project folder"},
		{"relative", "proj", "absolute"},
		{"missing", filepath.Join(home, "nope"), "folder"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			p := base
			p.Folder = tc.folder
			_, err := p.Args()
			if err == nil || !strings.HasPrefix(err.Error(), Unavailable) || !strings.Contains(err.Error(), tc.want) {
				t.Errorf("folder %q: %v", tc.folder, err)
			}
		})
	}

	t.Run("a link to a hidden folder", func(t *testing.T) {
		os.Symlink(filepath.Join(home, ".ssh"), filepath.Join(proj, "keys"))
		p := base
		p.Hide = []string{proj + "/keys"}
		a, _ := p.Args()
		if pair(a, 0, "--tmpfs", filepath.Join(home, ".ssh"), "") < 0 {
			t.Errorf("the link's target isn't hidden: %q", a)
		}
	})

	t.Run("write never home or above", func(t *testing.T) {
		p := base
		p.Write = []string{home, filepath.Dir(home)}
		a, _ := p.Args()
		if pair(a, 0, "--bind", home, home) >= 0 || pair(a, 0, "--bind", filepath.Dir(home), filepath.Dir(home)) >= 0 {
			t.Errorf("home made writable: %q", a)
		}
	})
}

// TestLive puts the wall up for real on harmless commands in a scratch home.
func TestLive(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	home, proj, state := scratch(t)
	p := Profile{Home: home, Folder: proj, Write: []string{state},
		Hide: []string{"~/.ssh", "~/secret.txt", "~/.pi/agent/auth*"}, Keep: []string{"~/.pi/agent/auth*"}}
	run := func(script string) (string, error) {
		argv, _, err := Wrap(p, []string{"/bin/sh", "-c", script})
		if err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(argv[0], argv[1:]...)
		cmd.Env = append(os.Environ(), "HOME="+home, "WAYLAND_DISPLAY=wayland-x", "XDG_RUNTIME_DIR=/run/user/1")
		out, err := cmd.CombinedOutput()
		return strings.TrimSpace(string(out)), err
	}
	must := func(script, want string) {
		t.Helper()
		out, err := run(script)
		if err != nil || (want != "" && !strings.Contains(out, want)) {
			t.Errorf("%s: %v %q (want %q)", script, err, out, want)
		}
	}
	mustNot := func(script string) {
		t.Helper()
		if out, err := run(script); err == nil {
			t.Errorf("%s worked inside the wall: %q", script, out)
		}
	}
	mustNot("cat ~/.ssh/id_test")
	must("ls -A ~/.ssh | wc -l", "0")
	mustNot("cat ~/secret.txt") // /dev/null on a nodev mount: can't be opened at all
	if out, _ := run("cat ~/secret.txt"); strings.Contains(out, "FAKE") {
		t.Errorf("the hidden file's content shows: %q", out)
	}
	must("cat ~/.pi/agent/auth.json", "fake") // pi must read its login
	must("cat ~/notes.txt", "notes")
	mustNot("echo x > ~/written")
	mustNot("echo x > ~/.pi/agent/auth.json")
	must("echo inside > "+proj+"/made && cat "+proj+"/made", "inside")
	if b, _ := os.ReadFile(filepath.Join(proj, "made")); string(b) != "inside\n" {
		t.Errorf("the folder write didn't land on the host: %q", b)
	}
	must("echo s > "+state+"/s", "")
	mustNot("echo x > /etc/anoshell-test")
	mustNot("echo x > /usr/anoshell-test")
	if _, err := exec.LookPath("sudo"); err == nil {
		mustNot("sudo -n true")
	}
	must(`echo "w=${WAYLAND_DISPLAY:-none} r=${XDG_RUNTIME_DIR:-none}"`, "w=none r=none")
	mustNot("test -e /run/user")
	host, _ := os.Readlink("/proc/self/ns/pid")
	if out, _ := run("readlink /proc/self/ns/pid"); out == host || out == "" {
		t.Errorf("same pid namespace: %q", out)
	}
	must("touch /tmp/x && ls /tmp", "x") // a private, writable /tmp
}

func TestHostRun(t *testing.T) {
	d := t.TempDir()
	out := HostRun(context.Background(), "echo hi; pwd; exit 3", d, 0)
	if !strings.Contains(out, "outside the sandbox") || !strings.Contains(out, "Exit code 3.") || !strings.Contains(out, "hi\n"+d) {
		t.Errorf("%q", out)
	}
	ctx, cancel := context.WithCancel(context.Background())
	go func() { time.Sleep(200 * time.Millisecond); cancel() }()
	start := time.Now()
	out = HostRun(ctx, "sleep 30 & sleep 30", d, 0)
	if time.Since(start) > 5*time.Second || !strings.Contains(out, "stopped") {
		t.Errorf("stop: %v %q", time.Since(start), out)
	}
	out = HostRun(context.Background(), "head -c 200000 /dev/zero | tr '\\0' a", d, 0)
	if len(out) > maxOut+500 || !strings.Contains(out, "[earlier output cut]") {
		t.Errorf("output not bounded: %d", len(out))
	}
	if out = HostRun(context.Background(), "sleep 5", d, 100*time.Millisecond); !strings.Contains(out, "stopped after") {
		t.Errorf("timeout: %q", out)
	}
}

func TestMain(m *testing.M) {
	MaybeExec()
	if a := os.Getenv("SANDBOX_TEST_DIAL"); a != "" { // run inside the wall: try one connection
		netw, addr, _ := strings.Cut(a, " ")
		c, err := net.Dial(netw, addr)
		if err != nil {
			fmt.Println("dial:", err)
			os.Exit(1)
		}
		c.Close()
		fmt.Println("connected")
		os.Exit(0)
	}
	os.Exit(m.Run())
}

// TestLiveSockets: inside the wall no socket made outside it can be reached
// (abstract: Landlock scope; path: RESOLVE_UNIX or hidden), except the ones
// bound in; TCP to localhost still works (the network is on).
func TestLiveSockets(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	home, proj, _ := scratch(t)
	listen := func(netw, addr string) string {
		l, err := net.Listen(netw, addr)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { l.Close() })
		go func() {
			for {
				c, err := l.Accept()
				if err != nil {
					return
				}
				c.Close()
			}
		}()
		return l.Addr().String()
	}
	abstract := listen("unix", fmt.Sprintf("@anoshell-wall-test-%d", os.Getpid()))
	os.MkdirAll(filepath.Join(home, ".app"), 0o700)
	daemon := listen("unix", filepath.Join(home, ".app", "daemon.sock"))
	gdir, _ := filepath.EvalSymlinks(t.TempDir())
	gate := listen("unix", filepath.Join(gdir, "g.sock"))
	tcp := listen("tcp", "127.0.0.1:0")
	p := Profile{Home: home, Folder: proj, Bind: []string{gate}}
	self, _ := Helper()
	dial := func(target string) (string, error) {
		argv, _, err := Wrap(p, []string{self})
		if err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(argv[0], argv[1:]...)
		cmd.Env = append(os.Environ(), "HOME="+home, "SANDBOX_TEST_DIAL="+target)
		out, err := cmd.CombinedOutput()
		return strings.TrimSpace(string(out)), err
	}
	if out, err := dial("unix " + abstract); err == nil || !strings.Contains(out, "operation not permitted") {
		t.Errorf("abstract socket from inside: %v %q (want EPERM)", err, out)
	}
	if out, err := dial("unix " + daemon); err == nil || !strings.Contains(out, "permission denied") && !strings.Contains(out, "connection refused") {
		t.Errorf("a socket in home from inside: %q", out)
	}
	if out, err := dial("unix " + gate); err != nil {
		t.Errorf("the bound-in socket: %v %q", err, out)
	}
	if out, err := dial("tcp " + tcp); err != nil {
		t.Errorf("TCP to localhost (the network is on): %v %q", err, out)
	}
	p.ABI = 6 // the walk's way (older kernels): the socket is hidden, bwrap accepts /dev/null over it
	if out, err := dial("unix " + daemon); err == nil || !strings.HasPrefix(out, "dial:") {
		t.Errorf("a hidden socket in home: %v %q", err, out)
	}
	p.ABI = 0
	argv, _, _ := Wrap(p, []string{"/bin/sh", "-c", "echo ${ANOSHELL_SANDBOX_EXEC:-none}${ANOSHELL_SANDBOX_UNIX:-none}"})
	if out, _ := exec.Command(argv[0], argv[1:]...).Output(); strings.TrimSpace(string(out)) != "nonenone" {
		t.Errorf("the helper's variables leak to the command: %q", out)
	}
}

// TestHideWalks: daemon folders are hidden by default; .env files in the chat
// folder are hidden (not in node_modules); below Landlock ABI 9 every socket
// in home and the chat folder (made outside) is hidden; a walk too big refuses.
func TestHideWalks(t *testing.T) {
	home, proj, _ := scratch(t)
	sock := func(p string) string {
		os.MkdirAll(filepath.Dir(p), 0o700)
		l, err := net.Listen("unix", p)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { l.Close() })
		return p
	}
	app := sock(filepath.Join(home, ".app", "d.sock"))
	mine := sock(filepath.Join(proj, "dev.sock"))
	os.MkdirAll(filepath.Join(home, ".docker"), 0o700)
	os.WriteFile(filepath.Join(proj, ".env"), []byte("K=1"), 0o600)
	os.MkdirAll(filepath.Join(proj, "sub"), 0o700)
	os.WriteFile(filepath.Join(proj, "sub", ".env.local"), []byte("K=2"), 0o600)
	os.MkdirAll(filepath.Join(proj, "node_modules", "x"), 0o700)
	os.WriteFile(filepath.Join(proj, "node_modules", "x", ".env"), nil, 0o600)
	p := Profile{Home: home, Folder: proj, Hide: []string{".env", ".env.*"}, ABI: 6}
	a, err := p.Args()
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range [][3]string{
		{"--ro-bind", "/dev/null", app}, {"--tmpfs", filepath.Join(home, ".docker"), ""},
		{"--ro-bind", "/dev/null", filepath.Join(proj, ".env")}, {"--ro-bind", "/dev/null", filepath.Join(proj, "sub", ".env.local")},
		{"--ro-bind", "/dev/null", mine},
	} {
		if pair(a, 0, want[0], want[1], want[2]) < 0 {
			t.Errorf("not hidden: %v", want)
		}
	}
	j := strings.Join(a, " ")
	if strings.Contains(j, "node_modules") {
		t.Errorf("hid a dependency's file: %s", j)
	}
	p.ABI = ResolveUnixABI
	if a, _ := p.Args(); pair(a, 0, "--ro-bind", "/dev/null", app) >= 0 {
		t.Error("ABI 9 walks for sockets anyway")
	}
	p.ABI = 6
	old := walkMax
	walkMax = 3
	defer func() { walkMax = old }()
	if _, err := p.Args(); err == nil || !strings.HasPrefix(err.Error(), Unavailable) || !strings.Contains(err.Error(), "too many files") {
		t.Errorf("a walk past its bound: %v", err)
	}
}

func TestHint(t *testing.T) {
	if !strings.Contains(Hint("pi stopped: code: 'EROFS'"), "log in again outside") || Hint("x") != "x" || !strings.Contains(Hint("open auth.json: read-only file system"), "log in again outside the sandbox") {
		t.Fatal(Hint("open auth.json: read-only file system"))
	}
}

// The agent's values never reach bwrap's argv (world-readable in
// /proc/<pid>/cmdline): they go in its environment; loader variables alone
// are --setenv (never on the host-side bwrap); the helper's are dropped.
func TestEnvOffArgv(t *testing.T) {
	if _, err := exec.LookPath("bwrap"); err != nil {
		t.Skip("no bwrap")
	}
	home, proj, _ := scratch(t)
	p := Profile{Home: home, Folder: proj, ABI: MinABI + 10,
		Env: [][2]string{{"API_KEY", "s3cr3t-value"}, {"LD_PRELOAD", "/x.so"}, {"ANOSHELL_SANDBOX_UNIX", "/evil"}}}
	args, _ := p.Args()
	argv, env, err := Wrap(p, []string{"/bin/true"})
	if err != nil {
		t.Fatal(err)
	}
	for _, a := range [][]string{args, argv} {
		j := strings.Join(a, "\x00")
		if strings.Contains(j, "s3cr3t-value") || !strings.Contains(j, "--setenv\x00LD_PRELOAD\x00/x.so") || strings.Contains(j, "/evil") {
			t.Errorf("argv: %q", a)
		}
	}
	e := strings.Join(env, "\n")
	if !strings.Contains(e, "API_KEY=s3cr3t-value") || strings.Contains(e, "LD_PRELOAD") || strings.Contains(e, "/evil") {
		t.Errorf("env: %s", e)
	}
	if !Unsafe("LD_AUDIT") || !Unsafe("GCONV_PATH") || Unsafe("GCONV_PATHX") || Unsafe("API_KEY") {
		t.Error("Unsafe")
	}
}

func TestHostEnv(t *testing.T) {
	t.Setenv("LD_PRELOAD", "/x.so")
	t.Setenv("GCONV_PATH", "/x")
	t.Setenv("KEEP_ME", "1")
	j := strings.Join(HostEnv(), "\n")
	if strings.Contains(j, "LD_PRELOAD") || strings.Contains(j, "GCONV_PATH") || !strings.Contains(j, "KEEP_ME=1") {
		t.Errorf("%s", j)
	}
}

// Private folders get a fresh tmpfs and Over folders a host copy (nothing
// reaches the real folder).
func TestPrivateAndOver(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	home, proj, state := scratch(t)
	snaps, data := filepath.Join(home, ".tool", "snaps"), filepath.Join(home, ".tool", "data")
	for _, d := range []string{snaps, data} {
		os.MkdirAll(d, 0o700)
		os.WriteFile(filepath.Join(d, "old"), []byte("host"), 0o600)
	}
	os.WriteFile(filepath.Join(state, "db"), []byte("copy"), 0o600)
	p := Profile{Home: home, Folder: proj, Private: []string{snaps}, Over: [][2]string{{state, data}}}
	out := runIn(t, p, `
		test ! -e `+snaps+`/old && echo hidden
		echo x > `+snaps+`/new && echo private-ok
		test ! -e `+data+`/old && grep -q copy `+data+`/db && echo over-ok
		echo x > `+data+`/db-wal && echo over-rw`)
	for _, w := range []string{"hidden", "private-ok", "over-ok", "over-rw"} {
		if !strings.Contains(out, w) {
			t.Errorf("missing %s: %s", w, out)
		}
	}
	for _, f := range []string{filepath.Join(snaps, "new"), filepath.Join(data, "db-wal")} {
		if _, err := os.Stat(f); err == nil {
			t.Errorf("%s reached the real folder", f)
		}
	}
}

func runIn(t *testing.T, p Profile, script string) string {
	t.Helper()
	argv, _, err := Wrap(p, []string{"/bin/sh", "-c", script})
	if err != nil {
		t.Fatal(err)
	}
	out, _ := exec.Command(argv[0], argv[1:]...).CombinedOutput()
	return string(out)
}

// The chat folder's whole .git is read-only and can't be moved away; a
// worktree's git folder and its common folder too; a core.hooksPath in the
// folder too. Each line prints only when the write fails.
func TestGitGuard(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	git, err := exec.LookPath("git")
	if err != nil {
		t.Skip("no git")
	}
	home, proj, _ := scratch(t)
	t.Setenv("HOME", home)
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	sh := func(dir string, args ...string) {
		if out, err := exec.Command(git, append([]string{"-C", dir}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	sh(proj, "init", "-q")
	sh(proj, "config", "core.hooksPath", ".githooks")
	sh(proj, "config", "include.path", "../inc.cfg")
	sh(proj, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "x")
	wt := filepath.Join(home, "wt")
	sh(proj, "worktree", "add", "-q", wt)
	out := runIn(t, Profile{Home: home, Folder: proj}, `
		mv .git .git-old 2>/dev/null || echo mv-fails
		echo x > .git/HEAD 2>/dev/null || echo head-ro
		echo /tmp/evil > .git/commondir 2>/dev/null || echo commondir-main-ro
		echo x > .git/hooks/pre-commit 2>/dev/null || echo hooks-ro
		echo x > .githooks/pre-commit 2>/dev/null || echo hookspath-ro
		mv .githooks gh 2>/dev/null || echo hookspath-mv-fails
		echo x >> inc.cfg 2>/dev/null || echo include-ro
		echo x > ok && echo folder-rw`)
	for _, w := range []string{"mv-fails", "head-ro", "commondir-main-ro", "hooks-ro", "hookspath-ro", "hookspath-mv-fails", "include-ro", "folder-rw"} {
		if !strings.Contains(out, w) {
			t.Errorf("main repo: missing %s: %s", w, out)
		}
	}
	gitdir := filepath.Join(proj, ".git", "worktrees", "wt")
	out = runIn(t, Profile{Home: home, Folder: wt}, `
		echo "gitdir: /tmp/x" > .git 2>/dev/null || echo dotgit-ro
		echo x > `+gitdir+`/commondir 2>/dev/null || echo commondir-ro
		echo x >> `+proj+`/.git/config 2>/dev/null || echo common-config-ro`)
	for _, w := range []string{"dotgit-ro", "commondir-ro", "common-config-ro"} {
		if !strings.Contains(out, w) {
			t.Errorf("worktree: missing %s: %s", w, out)
		}
	}
}

// Ruling 17: guarded paths deeper in the folder are kept by their first
// component (a rename of a parent can't swap them), submodules are
// read-only, links refuse without making anything, a FIFO include times out.
func TestGitGuardDeep(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	git, err := exec.LookPath("git")
	if err != nil {
		t.Skip("no git")
	}
	home, proj, _ := scratch(t)
	t.Setenv("HOME", home)
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	sh := func(args ...string) {
		if out, err := exec.Command(git, append([]string{"-C", proj}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	sh("init", "-q")
	sh("config", "core.hooksPath", ".husky/_")
	sh("config", "include.path", "../cfg/local.inc") // relative to .git/config
	os.MkdirAll(filepath.Join(proj, "sub"), 0o755)
	os.WriteFile(filepath.Join(proj, "sub", ".git"), []byte("gitdir: ../.git/modules/sub\n"), 0o644)
	os.WriteFile(filepath.Join(proj, ".gitmodules"), []byte("[submodule \"sub\"]\n\tpath = sub\n\turl = ./x\n"), 0o644)
	p := Profile{Home: home, Folder: proj}
	out := runIn(t, p, `
		mv .husky .husky-old 2>/dev/null || echo husky-mv-fails
		echo x > .husky/pre-commit 2>/dev/null || echo husky-ro
		mv cfg cfg-old 2>/dev/null || echo cfg-mv-fails
		echo x >> cfg/local.inc 2>/dev/null || echo include-ro
		echo "gitdir: ../.evil" > sub/.git 2>/dev/null || echo sub-repoint-fails
		mv sub sub-old 2>/dev/null || echo sub-mv-fails
		echo x > ok && echo folder-rw`)
	for _, w := range []string{"husky-mv-fails", "husky-ro", "cfg-mv-fails", "include-ro", "sub-repoint-fails", "sub-mv-fails", "folder-rw"} {
		if !strings.Contains(out, w) {
			t.Errorf("missing %s: %s", w, out)
		}
	}
	if fi, err := os.Stat(filepath.Join(proj, "cfg")); err != nil || !fi.IsDir() {
		t.Error("cfg/ wasn't made in the folder")
	}
	if _, err := os.Stat(filepath.Join(proj, "cfg", "local.inc")); err == nil {
		t.Error("made a file deeper than the first component")
	}

	// A guarded path through a link in the folder: refused, nothing made outside.
	outside := filepath.Join(home, "outside", "deep")
	os.MkdirAll(outside, 0o700)
	os.Symlink(outside, filepath.Join(proj, "cfg3"))
	sh("config", "include.path", "../cfg3/sub/x.inc")
	if _, err := p.Args(); err == nil || !strings.Contains(err.Error(), "goes through a link") {
		t.Errorf("a linked include was accepted: %v", err)
	}
	if _, err := os.Lstat(filepath.Join(outside, "sub")); err == nil {
		t.Error("made something outside through the link")
	}
	sh("config", "--unset-all", "include.path")

	// A FIFO include: the probe times out and the wall refuses.
	fifo := filepath.Join(proj, "fifo.inc")
	if err := syscall.Mkfifo(fifo, 0o600); err != nil {
		t.Skip(err)
	}
	sh("config", "include.path", "../fifo.inc")
	start := time.Now()
	if _, err := p.Args(); err == nil || !strings.Contains(err.Error(), "too long") {
		t.Errorf("a FIFO include was accepted: %v", err)
	}
	if time.Since(start) > 6*time.Second {
		t.Errorf("the probe took %v", time.Since(start))
	}
}

// Round 5: gitlinks from the index (no .gitmodules), a chat folder inside a
// repo guarded from the repo's top, an includeIf key with a space, and a
// missing submodule made as a folder.
func TestGitGuardIndexAndParent(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	git, err := exec.LookPath("git")
	if err != nil {
		t.Skip("no git")
	}
	home, proj, _ := scratch(t)
	t.Setenv("HOME", home)
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	g := func(dir string, args ...string) {
		t.Helper()
		if out, err := exec.Command(git, append([]string{"-C", dir, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "protocol.file.allow=always"}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v %s", args, err, out)
		}
	}
	g(proj, "init", "-q")
	// an embedded repo committed as a gitlink, no .gitmodules
	emb := filepath.Join(proj, "libs", "foo")
	os.MkdirAll(emb, 0o755)
	g(emb, "init", "-q")
	g(emb, "commit", "-q", "--allow-empty", "-m", "x")
	g(proj, "add", "libs/foo")
	// an uninitialized submodule: a gitlink whose folder is missing
	other := filepath.Join(home, "other")
	os.MkdirAll(other, 0o755)
	g(other, "init", "-q")
	g(other, "commit", "-q", "--allow-empty", "-m", "x")
	g(proj, "submodule", "add", "-q", other, "lib")
	g(proj, "commit", "-q", "-m", "subs")
	g(proj, "submodule", "deinit", "-q", "-f", "lib")
	os.RemoveAll(filepath.Join(proj, "lib"))
	// an includeIf key with a space in it
	spaced := filepath.Join(home, "my dir")
	os.MkdirAll(spaced, 0o755)
	g(proj, "config", "includeIf.gitdir:"+spaced+"/.path", "../spaced.inc")
	os.Remove(filepath.Join(proj, "spaced.inc"))

	out := runIn(t, Profile{Home: home, Folder: proj}, `
		echo "gitdir: /tmp/x" > libs/foo/.git 2>/dev/null || echo gitlink-ro
		mv libs libs-old 2>/dev/null || echo libs-mv-fails
		echo x >> spaced.inc 2>/dev/null || echo spaced-include-ro
		mv lib lib2 2>/dev/null || echo lib-mv-fails`)
	for _, w := range []string{"gitlink-ro", "libs-mv-fails", "spaced-include-ro", "lib-mv-fails"} {
		if !strings.Contains(out, w) {
			t.Errorf("missing %s: %s", w, out)
		}
	}
	if fi, err := os.Lstat(filepath.Join(proj, "lib")); err != nil || !fi.IsDir() {
		t.Errorf("the uninitialized submodule wasn't made as a folder: %v", err)
	}
	if fi, err := os.Lstat(filepath.Join(proj, "spaced.inc")); err != nil || !fi.Mode().IsRegular() {
		t.Errorf("the include target wasn't made as a file: %v", err)
	}
	g(proj, "submodule", "update", "-q", "--init", "lib") // still works on the placeholder

	// The chat folder is a subfolder of the repo: the repo's hooksPath and
	// a submodule under the folder are guarded.
	sub := filepath.Join(proj, "sub")
	os.MkdirAll(filepath.Join(sub, "hooks"), 0o755)
	g(proj, "config", "core.hooksPath", "sub/hooks")
	g(proj, "submodule", "add", "-q", other, "sub/lib")
	out = runIn(t, Profile{Home: home, Folder: sub}, `
		echo x > hooks/pre-commit 2>/dev/null || echo parent-hooks-ro
		mv hooks hooks2 2>/dev/null || echo parent-hooks-mv-fails
		echo "gitdir: /tmp/x" > lib/.git 2>/dev/null || echo parent-sub-ro
		echo x > ok && echo folder-rw`)
	for _, w := range []string{"parent-hooks-ro", "parent-hooks-mv-fails", "parent-sub-ro", "folder-rw"} {
		if !strings.Contains(out, w) {
			t.Errorf("missing %s: %s", w, out)
		}
	}

	// A repo made in the chat folder (git init) doesn't hide the outer
	// repo's guard on later chats.
	g(sub, "init", "-q")
	out = runIn(t, Profile{Home: home, Folder: sub}, `
		echo x > hooks/pre-commit 2>/dev/null || echo outer-hooks-ro
		echo "gitdir: /tmp/x" > lib/.git 2>/dev/null || echo outer-sub-ro`)
	for _, w := range []string{"outer-hooks-ro", "outer-sub-ro"} {
		if !strings.Contains(out, w) {
			t.Errorf("after git init: missing %s: %s", w, out)
		}
	}
	os.RemoveAll(filepath.Join(sub, ".git"))

	// hooksPath = the chat folder itself: refused.
	g(proj, "config", "core.hooksPath", "sub")
	if _, err := (Profile{Home: home, Folder: sub}).Args(); err == nil || !strings.Contains(err.Error(), "hooks folder") {
		t.Errorf("hooksPath = folder accepted: %v", err)
	}
}

// A Layer folder is writable inside and nothing reaches the real one (the
// auth file kept visible keeps its bytes); a Write folder bound after it is
// written through; a Read folder (other chats' sessions) stays read-only.
func TestLayer(t *testing.T) {
	if err := Available(); err != nil {
		t.Skip(err)
	}
	if err := OverlayAvailable(); err != nil {
		t.Skip(err)
	}
	home, proj, state := scratch(t)
	agent := filepath.Join(home, ".pi", "agent")
	shared := filepath.Join(state, "sessions")
	own := filepath.Join(shared, "wall", "c1")
	os.MkdirAll(own, 0o700)
	os.WriteFile(filepath.Join(shared, "other.jsonl"), []byte("other\n"), 0o600)
	p := Profile{Home: home, Folder: proj, Layer: []string{agent}, Read: []string{shared}, Write: []string{own},
		Hide: []string{"~/.pi/agent/auth*"}, Keep: []string{"~/.pi/agent/auth*"}}
	out := runIn(t, p, `
		mkdir `+agent+`/auth.json.lock && echo lock-ok
		echo '{"refreshed":1}' > `+agent+`/auth.json && grep -q refreshed `+agent+`/auth.json && echo auth-rw-inside
		echo s > `+own+`/c1.jsonl && echo own-ok
		echo x > `+shared+`/other.jsonl || echo shared-ro
		echo x > `+shared+`/new.jsonl || echo shared-new-ro`)
	for _, w := range []string{"lock-ok", "auth-rw-inside", "own-ok", "shared-ro", "shared-new-ro"} {
		if !strings.Contains(out, w) {
			t.Errorf("missing %s: %s", w, out)
		}
	}
	if b, _ := os.ReadFile(filepath.Join(agent, "auth.json")); string(b) != `{"fake":1}` {
		t.Errorf("the real auth file changed: %q", b)
	}
	if _, err := os.Stat(filepath.Join(agent, "auth.json.lock")); err == nil {
		t.Error("the lock reached the real folder")
	}
	if b, _ := os.ReadFile(filepath.Join(own, "c1.jsonl")); string(b) != "s\n" {
		t.Errorf("the chat's own session wasn't written through: %q", b)
	}
	if b, _ := os.ReadFile(filepath.Join(shared, "other.jsonl")); string(b) != "other\n" {
		t.Errorf("another chat's session changed: %q", b)
	}
	p.Layer = []string{home}
	if _, err := p.Args(); err == nil {
		t.Error("a layer over home itself was accepted")
	}
}

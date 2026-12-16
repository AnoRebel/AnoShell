// Package sandbox is the AI sidebar's "security wall" (ai.protection =
// "wall"): work-mode agents run inside bubblewrap (bwrap), in addition to
// the approval cards (which stay on). The default is the safety net
// (approvals only).
//
// Inside the wall:
//   - the system (/usr, /etc, /opt) and home are read-only; the chat's folder
//     (its .git hooks and config excepted) and the agent's session files are
//     writable; the agent's other state gets private per-chat folders; /tmp
//     is private;
//   - the paths in ai.sensitivePaths (plus AnoShell's secrets), local
//     daemons' sockets and .env files in the folder are hidden: an empty
//     folder over a folder, /dev/null over a file;
//   - no desktop socket: XDG_RUNTIME_DIR isn't mounted and its variables are
//     unset; Landlock (landlock.go, run by the in-sandbox helper) refuses
//     abstract sockets (X11, kitty…) and, from ABI 9, path sockets made
//     outside; only the sockets an engine binds in (pi's approval socket)
//     stay reachable;
//   - its own PID, IPC and UTS namespaces, no signals out, a new session (no
//     TIOCSTI), dies with anod; no new privileges, no capabilities: sudo and
//     setuid programs gain nothing;
//   - the network is ON (TCP, localhost included): the agent has to reach its
//     model's API.
//
// What it doesn't stop: anything over the network (uploading what it can
// read, services on localhost), reading home outside the hidden paths, the
// agent reading its own login (pi's auth file must stay readable), and files
// it writes in the project folder that run later when you use that folder
// outside (project settings, .envrc, Makefile, package.json scripts…).
package sandbox

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

// Profile is what one sandboxed process may see.
type Profile struct {
	Home   string   // read-only
	Folder string   // the chat's folder: read-write
	Write  []string // also read-write when they exist (the agent's own state)
	Read   []string // also read-only when they exist outside the rest (AnoShell's pi extension)
	Hide   []string // ai.sensitivePaths entries: "~/x" or absolute paths (globs) are hidden
	Keep   []string // globs (~ = Home) never hidden: pi's auth file, which pi must read to log in
	Bind   []string // sockets bound in at the same path (pi's approval socket)
	Chdir  string   // where the command starts; "" = Folder
	ABI    int      // the Landlock ABI to plan for; 0 = this kernel's (tests set it)
	// Over: {host folder, folder inside} pairs: the inside folder (existing)
	// is replaced by the host one, writable (an engine's private copy of an
	// agent's state; nothing reaches the real folder).
	Over [][2]string
	// Layer: folders (existing, inside home) that get a throwaway writable
	// layer inside (bwrap --overlay-src d --tmp-overlay d): the agent can
	// write there (pi's lock files), nothing reaches the real folder and it
	// is gone when the sandbox ends. Needs OverlayAvailable.
	Layer []string
	// Private: folders (existing) that get a fresh empty tmpfs inside: what
	// the agent writes there never reaches the host.
	Private []string
	// Env: the agent's variables, for inside. Values never go on bwrap's
	// argv (world-readable in /proc/<pid>/cmdline): Wrap passes them in
	// bwrap's own environment, which bwrap hands to the command. Loader
	// variables (Unsafe: LD_PRELOAD…) must not load into the host-side bwrap,
	// so they alone go in as --setenv (callers refuse secrets with such
	// names). ANOSHELL_SANDBOX_* are the helper's and are dropped.
	Env [][2]string
}

// Unsafe: name is a variable that changes how a program on the host loads
// (hostUnsafe): it can't ride in bwrap's environment.
func Unsafe(name string) bool {
	for _, u := range hostUnsafe {
		if strings.HasPrefix(name+"=", u) {
			return true
		}
	}
	return false
}

// own: the helper's variables, never the agent's to set.
func own(name string) bool { return strings.HasPrefix(name, "ANOSHELL_SANDBOX_") }

// hostUnsafe: variables that change how a program on the host loads or
// resolves (the dynamic loader's list for setuid programs, roughly).
var hostUnsafe = []string{"LD_", "GCONV_PATH=", "GLIBC_TUNABLES=", "NLSPATH=", "HOSTALIASES=", "LOCALDOMAIN=",
	"RES_OPTIONS=", "MALLOC_TRACE=", "LOCPATH=", "TZDIR="}

// HostEnv is anod's environment without loader variables: what the
// host-side bwrap of a wall runs with (the agent's own variables go in
// Profile.Env).
func HostEnv() []string {
	var out []string
	for _, kv := range os.Environ() {
		ok := true
		for _, u := range hostUnsafe {
			if strings.HasPrefix(kv, u) {
				ok = false
			}
		}
		if ok {
			out = append(out, kv)
		}
	}
	return out
}

// unset: variables that point at sockets or folders outside the wall.
var unset = []string{"DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS",
	"DBUS_SYSTEM_BUS_ADDRESS", "XDG_RUNTIME_DIR", "SSH_AUTH_SOCK", "GPG_AGENT_INFO", "HYPRLAND_INSTANCE_SIGNATURE",
	"SWAYSOCK", "I3SOCK", "NIRI_SOCKET", "KITTY_LISTEN_ON", "TMUX", "TMPDIR", "XAUTHORITY"}

// Unavailable starts every error that means the wall can't be put up.
const Unavailable = "The sandbox isn't available: "

// Available: the wall can go up here: bwrap is installed and can start a
// sandbox (`bwrap --ro-bind / / true`; user namespaces allowed), Landlock is
// new enough to block desktop sockets, and the helper (anod) can be found.
// Engines call it once when a wall chat's agent starts.
func Available() error {
	bin, err := exec.LookPath("bwrap")
	if err != nil {
		return errors.New(Unavailable + "bubblewrap (bwrap) isn't installed. Install bubblewrap, or start this work chat with the safety net.")
	}
	out, err := exec.Command(bin, "--ro-bind", "/", "/", "true").CombinedOutput()
	if err != nil {
		why := strings.TrimSpace(string(out))
		if why == "" {
			why = err.Error()
		}
		return errors.New(Unavailable + "bwrap can't start here (" + why + "); unprivileged user namespaces may be turned off.")
	}
	if abi := ABI(); abi < MinABI {
		return fmt.Errorf(Unavailable+"the sandbox needs Landlock (Linux 6.12+) to block desktop sockets; this kernel has Landlock ABI %d.", abi)
	}
	if _, err := Helper(); err != nil {
		return errors.New(Unavailable + "AnoShell can't find its own program to start the sandbox with: " + err.Error())
	}
	return nil
}

// OverlayAvailable: bwrap can put a throwaway writable layer over a folder
// here (bwrap 0.10+, unprivileged overlayfs). A profile with Layer needs it;
// without it the chat refuses (never a writable or unsandboxed fallback).
func OverlayAvailable() error {
	d, err := os.MkdirTemp("", "anoshell-overlay-probe-")
	if err != nil {
		return errors.New(Unavailable + err.Error())
	}
	defer os.RemoveAll(d)
	out, err := exec.Command("bwrap", "--ro-bind", "/", "/", "--overlay-src", d, "--tmp-overlay", d, "touch", d+"/x").CombinedOutput()
	if err != nil {
		why := strings.TrimSpace(string(out))
		if why == "" {
			why = err.Error()
		}
		return errors.New(Unavailable + "bwrap can't put a throwaway layer over a folder here (" + why + "); it needs bubblewrap 0.10 or newer and overlayfs in user namespaces.")
	}
	if _, err := os.Stat(d + "/x"); err == nil {
		return errors.New(Unavailable + "bwrap's throwaway layer wrote through to the real folder.")
	}
	return nil
}

// Wrap is argv run inside the wall: bwrap, the profile, then the helper
// (Landlock, no new privileges) which execs argv, and the environment to
// start bwrap with (HostEnv plus the profile's safe Env: the agent's values
// stay off the argv). Call Available first (once per chat start); Wrap fails
// (never runs unwrapped) when the profile is unsafe.
func Wrap(p Profile, argv []string) ([]string, []string, error) {
	bin, err := exec.LookPath("bwrap")
	if err != nil {
		return nil, nil, errors.New(Unavailable + "bubblewrap (bwrap) isn't installed.")
	}
	helper, err := Helper()
	if err != nil {
		return nil, nil, errors.New(Unavailable + err.Error())
	}
	args, err := p.Args()
	if err != nil {
		return nil, nil, err
	}
	env := slices.DeleteFunc(HostEnv(), func(kv string) bool { return own(kv) })
	for _, kv := range p.Env {
		if !Unsafe(kv[0]) && !own(kv[0]) {
			env = append(env, kv[0]+"="+kv[1]) // bwrap's --setenv/--unsetenv still apply over these
		}
	}
	var dirs []string
	for _, s := range p.Bind {
		dirs = append(dirs, filepath.Dir(s))
	}
	args = append(args, "--ro-bind", helper, helper, "--setenv", execEnv, "1", "--setenv", unixEnv, strings.Join(dirs, "\n"))
	return append(append([]string{bin}, args...), append([]string{"--", helper}, argv...)...), env, nil
}

// Args is the bwrap options for p (without the program and "--").
func (p Profile) Args() ([]string, error) {
	home, err := realDir(p.Home)
	if err != nil {
		return nil, errors.New(Unavailable + "home: " + err.Error())
	}
	folder, err := realDir(p.Folder)
	if err != nil {
		return nil, errors.New(Unavailable + "the chat's folder: " + err.Error())
	}
	if within(home, folder) { // home (or / or /home) writable would make the wall pointless
		return nil, errors.New(Unavailable + "it needs a project folder to write in, not " + folder + " (that would leave your whole home writable). Move the chat to a project folder with /cd.")
	}
	a := []string{"--ro-bind", "/usr", "/usr"}
	for _, d := range []string{"/bin", "/sbin", "/lib", "/lib64", "/lib32"} {
		if t, err := os.Readlink(d); err == nil {
			a = append(a, "--symlink", t, d) // merged /usr: /bin → usr/bin
		} else if fi, err := os.Stat(d); err == nil && fi.IsDir() {
			a = append(a, "--ro-bind", d, d)
		}
	}
	a = append(a, "--ro-bind", "/etc", "/etc", "--ro-bind-try", "/opt", "/opt",
		"--ro-bind-try", "/run/systemd/resolve", "/run/systemd/resolve", // DNS when resolv.conf points there
		"--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp",
		"--ro-bind", home, home)
	roots := []string{home, folder, "/usr", "/etc", "/opt"}
	for _, r := range p.Read {
		if r, err := filepath.EvalSymlinks(r); err == nil && !inAny(roots, r) {
			a = append(a, "--ro-bind", r, r)
			roots = append(roots, r)
		}
	}
	for _, d := range p.Layer { // after home's read-only bind (else it covers them), before the writable binds (which go over them)
		r, err := filepath.EvalSymlinks(d)
		if err != nil || !inAny(roots, r) || within(home, r) {
			return nil, errors.New(Unavailable + "the throwaway layer for " + d + " can't go up (missing, outside home, or home itself)")
		}
		a = append(a, "--overlay-src", r, "--tmp-overlay", r)
	}
	a = append(a, "--bind", folder, folder)
	for _, w := range p.Write {
		if w, err := filepath.EvalSymlinks(w); err == nil && !within(home, w) { // never home or a parent of it
			a = append(a, "--bind", w, w)
			roots = append(roots, w)
		}
	}
	for _, o := range p.Over {
		if r, err := filepath.EvalSymlinks(o[1]); err == nil && inAny(roots, r) && !within(home, r) {
			a = append(a, "--bind", o[0], r)
		}
	}
	g, err := gitGuard(folder, home)
	if err != nil {
		return nil, err
	}
	a = append(a, g...)
	for _, d := range p.Private {
		if r, err := filepath.EvalSymlinks(d); err == nil && inAny(roots, r) {
			if fi, err := os.Stat(r); err == nil && fi.IsDir() {
				a = append(a, "--tmpfs", r)
			}
		}
	}
	hidden, err := p.hide(home, folder, roots)
	if err != nil {
		return nil, err
	}
	a = append(a, hidden...)
	for _, s := range p.Bind {
		a = append(a, "--bind", s, s)
	}
	chdir := folder
	if p.Chdir != "" {
		chdir = p.Chdir
	}
	a = append(a, "--chdir", chdir,
		"--unshare-pid", "--unshare-ipc", "--unshare-uts", "--die-with-parent", "--new-session",
		"--setenv", "XDG_CACHE_HOME", "/tmp/.cache") // build caches in the private /tmp (home's are read-only)
	for _, v := range unset {
		a = append(a, "--unsetenv", v)
	}
	for _, kv := range p.Env { // only loader variables (not secrets): the rest go in bwrap's environment
		if Unsafe(kv[0]) {
			a = append(a, "--setenv", kv[0], kv[1])
		}
	}
	return a, nil
}

// Daemons: sockets and folders of local daemons hidden in every wall (on
// top of ai.sensitivePaths): docker and podman, the nod desktop VM, zed,
// codex's and pi's relays.
var Daemons = []string{"~/.docker", "~/.nod-desktop", "~/.local/share/zed", "~/.codex/app-server-daemon",
	"~/.pi/agent/*/relay", "/var/run/docker.sock", "/run/docker.sock", "/run/podman"}

// hide: an empty folder over each hidden folder, /dev/null over each hidden
// file: every Hide and Daemons entry that names a path (globbed, links
// followed), files in the chat folder matching a bare-name entry (.env), and,
// when Landlock can't refuse path sockets itself (ABI < 9), every socket in
// home and the writable folders. Only what is visible (under roots) needs
// hiding. A walk too big to finish refuses (fail closed).
func (p Profile) hide(home, folder string, roots []string) ([]string, error) {
	expand := func(e string) string {
		e = strings.TrimSpace(e)
		if e == "~" || strings.HasPrefix(e, "~/") {
			return filepath.Join(home, e[1:])
		}
		return e
	}
	keep := func(m string) bool {
		for _, k := range p.Keep {
			if ok, _ := filepath.Match(expand(k), m); ok {
				return true
			}
		}
		return false
	}
	var a, dirs, names []string
	done := map[string]bool{}
	add := func(m string) {
		if keep(m) {
			return
		}
		real, err := filepath.EvalSymlinks(m)
		if err != nil || done[real] || !inAny(roots, real) || keep(real) {
			return
		}
		fi, err := os.Stat(real)
		if err != nil {
			return
		}
		done[real] = true
		if fi.IsDir() {
			a = append(a, "--tmpfs", real)
			dirs = append(dirs, real)
		} else {
			a = append(a, "--ro-bind", "/dev/null", real)
		}
	}
	for _, e := range append(append([]string{}, p.Hide...), Daemons...) {
		if e = expand(e); !filepath.IsAbs(e) {
			if e != "" && !strings.Contains(e, "/") {
				names = append(names, e)
			}
			continue
		}
		matches, _ := filepath.Glob(e)
		for _, m := range matches {
			add(m)
		}
	}
	if len(names) > 0 {
		found, err := walk([]string{folder}, dirs, true, func(path string, d fs.DirEntry) bool {
			for _, n := range names {
				if ok, _ := filepath.Match(n, d.Name()); ok && !d.IsDir() {
					return true
				}
			}
			return false
		})
		if err != nil {
			return nil, fmt.Errorf(Unavailable+"the chat's folder %v, so AnoShell can't hide its %s files", err, strings.Join(names, ", "))
		}
		for _, f := range found {
			add(f)
		}
	}
	abi := p.ABI
	if abi == 0 {
		abi = ABI()
	}
	if abi < ResolveUnixABI {
		socks := []string{home} // the chat folder and the writable folders outside home too
		for _, r := range roots {
			if !within(r, home) && !within(r, folder) && r != "/usr" && r != "/etc" && r != "/opt" {
				socks = append(socks, r)
			}
		}
		socks = append(socks, folder) // a socket a host program made there is outside the sandbox too
		found, err := walk(socks, dirs, false, func(_ string, d fs.DirEntry) bool { return d.Type()&fs.ModeSocket != 0 })
		if err != nil {
			return nil, fmt.Errorf(Unavailable+"your home %v to find the sockets of desktop programs in it; this kernel's Landlock (ABI %d) can't refuse them itself (ABI %d can)", err, abi, ResolveUnixABI)
		}
		for _, f := range found {
			add(f)
		}
	}
	return a, nil
}

func realDir(d string) (string, error) {
	if !filepath.IsAbs(d) {
		return "", fmt.Errorf("%q isn't an absolute path", d)
	}
	r, err := filepath.EvalSymlinks(d)
	if err != nil {
		return "", err
	}
	if fi, err := os.Stat(r); err != nil || !fi.IsDir() {
		return "", fmt.Errorf("%s isn't a folder", d)
	}
	return r, nil
}

// gitGuard keeps git from running, later and outside the sandbox, what the
// agent wrote (best effort): the folder's whole .git is read-only (a mount
// point can't be renamed or replaced either), so are the git folder a .git
// file points to and its common folder (worktrees, inside home); and, from
// the enclosing work tree (the folder or a repo above it), whatever of its
// core.hooksPath, included config files and submodules lies in the folder.
// A repo the agent makes (git init) isn't covered.
func gitGuard(folder, home string) ([]string, error) {
	var a []string
	dot := filepath.Join(folder, ".git")
	if fi, err := os.Lstat(dot); err == nil {
		if fi.Mode()&fs.ModeSymlink != 0 {
			return nil, errors.New(Unavailable + "the chat folder's .git is a link, which it can't keep read-only")
		}
		a = append(a, "--ro-bind", dot, dot)
		ro := func(p string) {
			if r, err := filepath.EvalSymlinks(p); err == nil && (within(r, home) || within(r, folder)) && !within(r, dot) {
				a = append(a, "--ro-bind", r, r)
			}
		}
		gitdir := dot
		if !fi.IsDir() {
			b, _ := os.ReadFile(dot)
			if g, ok := strings.CutPrefix(strings.TrimSpace(string(b)), "gitdir:"); ok {
				if gitdir = strings.TrimSpace(g); !filepath.IsAbs(gitdir) {
					gitdir = filepath.Join(folder, gitdir)
				}
				ro(gitdir)
			}
		}
		if b, err := os.ReadFile(filepath.Join(gitdir, "commondir")); err == nil {
			c := strings.TrimSpace(string(b))
			if !filepath.IsAbs(c) {
				c = filepath.Join(gitdir, c)
			}
			ro(c)
		}
	}
	git, err := exec.LookPath("git")
	if err != nil {
		return a, nil // no git to run anything later
	}
	type guard struct {
		path string
		dir  bool // made as an empty folder when missing (else an empty file)
		what string
	}
	var guarded []guard
	add := func(v, base string, dir bool, what string) {
		if v == "" {
			return
		}
		if r, ok := strings.CutPrefix(v, "~/"); ok {
			v = filepath.Join(home, r)
		} else if !filepath.IsAbs(v) {
			v = filepath.Join(base, v)
		}
		guarded = append(guarded, guard{filepath.Clean(v), dir, what})
	}
	// Every enclosing work tree, nearest first: a repo the agent made in the
	// folder (git init) must not hide the outer repo's hooks, includes and
	// submodules under the folder.
	from := folder
	for range 16 {
		out, err := gitProbe(git, "-C", from, "rev-parse", "--show-toplevel")
		if err != nil {
			if strings.Contains(err.Error(), "not a git repository") {
				break
			}
			return nil, err
		}
		root, err := filepath.EvalSymlinks(strings.TrimSpace(out))
		if err != nil {
			return nil, errors.New(Unavailable + "git's work tree: " + err.Error())
		}
		// core.hooksPath (relative: from the work tree's top).
		if out, err = gitProbe(git, "-C", root, "config", "--get", "core.hooksPath"); err != nil {
			return nil, err
		}
		add(strings.TrimSpace(out), root, true, "hooks")
		// Included config files (include.path, includeIf.*.path; relative: from
		// the file that includes them). --null: "origin\0key\nvalue\0".
		if out, err = gitProbe(git, "-C", root, "config", "--show-origin", "--null", "--get-regexp", `^include(if\..*)?\.path$`); err != nil {
			return nil, err
		}
		rec := strings.Split(out, "\x00")
		for k := 0; k+1 < len(rec); k += 2 {
			_, val, ok := strings.Cut(rec[k+1], "\n")
			if !ok {
				continue
			}
			o := strings.TrimPrefix(rec[k], "file:")
			if !filepath.IsAbs(o) {
				o = filepath.Join(root, o)
			}
			add(val, filepath.Dir(o), false, "include")
		}
		// Submodules: every gitlink in the index (in the read-only .git), and
		// .gitmodules. "mode sha stage\tpath\0".
		if out, err = gitProbe(git, "-C", root, "-c", "core.fsmonitor=", "-c", "core.untrackedCache=false", "ls-files", "--stage", "-z"); err != nil {
			return nil, err
		}
		for _, e := range strings.Split(out, "\x00") {
			if meta, path, ok := strings.Cut(e, "\t"); ok && strings.HasPrefix(meta, "160000 ") {
				add(path, root, true, "submodule")
			}
		}
		if fi, err := os.Lstat(filepath.Join(root, ".gitmodules")); err == nil && fi.Mode().IsRegular() {
			if out, err = gitProbe(git, "config", "--file", filepath.Join(root, ".gitmodules"), "--null", "--get-regexp", `^submodule\..*\.path$`); err != nil {
				return nil, err
			}
			for _, r := range strings.Split(out, "\x00") {
				if _, v, ok := strings.Cut(r, "\n"); ok {
					add(v, root, true, "submodule")
				}
			}
		}
		if root == "/" || filepath.Dir(root) == root {
			break
		}
		from = filepath.Dir(root)
	}
	seen := map[string]bool{dot: true}
	for _, g := range guarded {
		if g.path == folder {
			if g.what == "hooks" {
				return nil, errors.New(Unavailable + "git's hooks folder (core.hooksPath) is the chat folder itself: it can't be kept read-only. Move the hooks to a subfolder.")
			}
			continue // the folder is that submodule: its own .git is guarded above
		}
		top, err := guardTop(folder, g.path, g.dir)
		if err != nil {
			return nil, err
		}
		if top != "" && !seen[top] {
			seen[top] = true
			a = append(a, "--ro-bind", top, top)
		}
	}
	return a, nil
}

// guardTop is the first component of p under folder ("" when p is outside
// it). A link anywhere on the way refuses, as does a p outside folder that
// reaches into it through a link. A missing first component is made right in
// the folder (a folder when p goes deeper or dir is set, else an empty
// file); nothing is ever made through deeper paths or links.
func guardTop(folder, p string, dir bool) (string, error) {
	link := errors.New(Unavailable + "it isn't safe to sandbox: " + p + " goes through a link")
	rel, err := filepath.Rel(folder, p)
	if err != nil || rel == ".." || strings.HasPrefix(rel, "../") {
		if within(realish(p), folder) {
			return "", link
		}
		return "", nil
	}
	parts := strings.Split(rel, "/")
	top := filepath.Join(folder, parts[0])
	cur := folder
	for i, c := range parts {
		cur = filepath.Join(cur, c)
		fi, err := os.Lstat(cur)
		if errors.Is(err, fs.ErrNotExist) {
			if i > 0 {
				break
			}
			if len(parts) > 1 || dir {
				err = os.Mkdir(top, 0o755)
			} else {
				var f *os.File
				if f, err = os.OpenFile(top, os.O_CREATE|os.O_EXCL|os.O_WRONLY|syscall.O_NOFOLLOW, 0o644); err == nil {
					f.Close()
				}
			}
			if err != nil {
				return "", errors.New(Unavailable + "couldn't make " + top + ": " + err.Error())
			}
			break
		}
		if err != nil {
			return "", errors.New(Unavailable + err.Error())
		}
		if fi.Mode()&fs.ModeSymlink != 0 {
			return "", link
		}
		if !fi.IsDir() {
			break
		}
	}
	return top, nil
}

// realish is p with the links of its longest existing ancestor resolved.
func realish(p string) string {
	rest := ""
	for q := p; ; q = filepath.Dir(q) {
		if r, err := filepath.EvalSymlinks(q); err == nil {
			return filepath.Join(r, rest)
		}
		if q == "/" || q == "." {
			return p
		}
		rest = filepath.Join(filepath.Base(q), rest)
	}
}

// gitProbe runs git (argv only, no GIT_* variables) for at most 3 s: a
// FIFO or a hung mount fails closed. Exit 1 (nothing set) is "".
func gitProbe(git string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, git, args...)
	cmd.Env = slices.DeleteFunc(HostEnv(), func(kv string) bool { return strings.HasPrefix(kv, "GIT_") })
	cmd.WaitDelay = time.Second
	var stderr strings.Builder
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	var ee *exec.ExitError
	if err != nil && errors.As(err, &ee) && ee.ExitCode() == 1 && ctx.Err() == nil {
		return "", nil
	}
	if err != nil {
		why := strings.TrimSpace(stderr.String())
		if ctx.Err() != nil {
			why = "git took too long reading the folder's settings (a FIFO or a hung mount?)"
		}
		return "", errors.New(Unavailable + "git couldn't read the folder's settings: " + why)
	}
	return string(out), nil
}

// within: p is dir or inside it.
func within(p, dir string) bool {
	return p == dir || dir == "/" || strings.HasPrefix(p, dir+"/")
}

func inAny(dirs []string, p string) bool {
	for _, d := range dirs {
		if within(p, d) {
			return true
		}
	}
	return false
}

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
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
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
	// Private: folders (existing) that get a fresh empty tmpfs inside: what
	// the agent writes there never reaches the host.
	Private []string
	// Env: variables set inside only (--setenv), never on bwrap itself, which
	// runs on the host: an agent's LD_PRELOAD must not load into it.
	Env [][2]string
}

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

// Wrap is argv run inside the wall: bwrap, the profile, then the helper
// (Landlock, no new privileges) which execs argv. Call Available first (once
// per chat start); Wrap fails (never runs unwrapped) when the profile is
// unsafe.
func Wrap(p Profile, argv []string) ([]string, error) {
	bin, err := exec.LookPath("bwrap")
	if err != nil {
		return nil, errors.New(Unavailable + "bubblewrap (bwrap) isn't installed.")
	}
	helper, err := Helper()
	if err != nil {
		return nil, errors.New(Unavailable + err.Error())
	}
	args, err := p.Args()
	if err != nil {
		return nil, err
	}
	var dirs []string
	for _, s := range p.Bind {
		dirs = append(dirs, filepath.Dir(s))
	}
	args = append(args, "--ro-bind", helper, helper, "--setenv", execEnv, "1", "--setenv", unixEnv, strings.Join(dirs, "\n"))
	return append(append([]string{bin}, args...), append([]string{"--", helper}, argv...)...), nil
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
	for _, kv := range p.Env {
		a = append(a, "--setenv", kv[0], kv[1])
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

// within: p is dir or inside it.
// gitGuard keeps git from running, later and outside the sandbox, what the
// agent wrote: the folder's whole .git is read-only (a mount point can't be
// renamed or replaced either), so are the git folder a .git file points to
// and its common folder (worktrees, inside home), and a core.hooksPath inside
// the folder. A repo the agent makes (git init in a subfolder, a
// submodule's .git file) isn't covered.
func gitGuard(folder, home string) ([]string, error) {
	dot := filepath.Join(folder, ".git")
	fi, err := os.Lstat(dot)
	if err != nil {
		return nil, nil
	}
	if fi.Mode()&fs.ModeSymlink != 0 {
		return nil, errors.New(Unavailable + "the chat folder's .git is a link, which it can't keep read-only")
	}
	a := []string{"--ro-bind", dot, dot}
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
	// core.hooksPath as git reads it (repo, global and system config; git
	// config runs no hooks); relative paths are from the folder.
	if git, err := exec.LookPath("git"); err == nil {
		cmd := exec.Command(git, "-C", folder, "config", "--get", "core.hooksPath")
		cmd.Env = slices.DeleteFunc(HostEnv(), func(kv string) bool { return strings.HasPrefix(kv, "GIT_") })
		if out, err := cmd.Output(); err == nil {
			h := strings.TrimSpace(string(out))
			if rest, ok := strings.CutPrefix(h, "~/"); ok {
				h = filepath.Join(home, rest)
			} else if !filepath.IsAbs(h) {
				h = filepath.Join(folder, h)
			}
			if h = filepath.Clean(h); within(h, folder) && !within(h, dot) {
				os.MkdirAll(h, 0o755) // missing, the agent could make it
				ro(h)
			}
		}
		// config files git reads that live in the folder (include.path /
		// includeIf targets): read-only, or the agent could plant
		// core.fsmonitor there. A missing include target is made empty first.
		cmd = exec.Command(git, "-C", folder, "config", "--show-origin", "--get-regexp", `^include(if\..*)?\.path$`)
		cmd.Env = slices.DeleteFunc(HostEnv(), func(kv string) bool { return strings.HasPrefix(kv, "GIT_") })
		if out, err := cmd.Output(); err == nil {
			for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
				origin, rest, ok := strings.Cut(line, "\t")
				if !ok {
					continue
				}
				_, val, _ := strings.Cut(rest, " ")
				val = strings.TrimSpace(val)
				if r, ok := strings.CutPrefix(val, "~/"); ok {
					val = filepath.Join(home, r)
				} else if !filepath.IsAbs(val) {
					o := strings.TrimPrefix(origin, "file:")
					if !filepath.IsAbs(o) {
						o = filepath.Join(folder, o)
					}
					val = filepath.Join(filepath.Dir(o), val)
				}
				if val = filepath.Clean(val); within(val, folder) && !within(val, dot) {
					if _, err := os.Lstat(val); err != nil {
						os.MkdirAll(filepath.Dir(val), 0o755)
						os.WriteFile(val, nil, 0o644)
					}
					ro(val)
				}
			}
		}
	}
	return a, nil
}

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

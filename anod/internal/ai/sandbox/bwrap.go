// Package sandbox is the AI sidebar's "security wall" (ai.protection =
// "wall"): work-mode agents run inside bubblewrap (bwrap), in addition to
// the approval cards (which stay on). The default is the safety net
// (approvals only).
//
// Inside the wall:
//   - the system (/usr, /etc, /opt) and home are read-only; the chat's folder
//     and the agent's own state folders are writable; /tmp is private;
//   - the paths in ai.sensitivePaths (plus AnoShell's secrets) are hidden:
//     an empty folder over a folder, /dev/null over a file;
//   - no Wayland, D-Bus, AnoShell or SSH-agent socket (XDG_RUNTIME_DIR isn't
//     mounted and their variables are unset); only the sockets an engine
//     binds in (pi's approval socket);
//   - its own PID, IPC and UTS namespaces, a new session (no TIOCSTI into the
//     terminal), dies with anod; no new privileges and no capabilities, so
//     sudo and other setuid programs can't gain anything;
//   - the network is ON: the agent has to reach its model's API.
//
// What it doesn't stop: anything over the network (uploading what it can
// read), reading home outside the hidden paths, X11 through Xwayland's
// abstract socket (the network namespace is shared), and the agent reading
// its own login (pi's auth file must stay readable for pi to work).
package sandbox

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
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
	a = append(a, p.hide(home, roots)...)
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
	return a, nil
}

// hide: an empty folder over each hidden folder, /dev/null over each hidden
// file, for every Hide entry that names a path (a bare file name like .env
// matches anywhere and can't be listed; its reads still ask). Only what is
// visible (under one of roots) needs hiding.
func (p Profile) hide(home string, roots []string) []string {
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
	var a []string
	done := map[string]bool{}
	for _, e := range p.Hide {
		e = expand(e)
		if !filepath.IsAbs(e) {
			continue
		}
		matches, _ := filepath.Glob(e)
		for _, m := range matches {
			if keep(m) {
				continue
			}
			real, err := filepath.EvalSymlinks(m)
			if err != nil || done[real] || !inAny(roots, real) || keep(real) {
				continue
			}
			fi, err := os.Stat(real)
			if err != nil {
				continue
			}
			done[real] = true
			if fi.IsDir() {
				a = append(a, "--tmpfs", real)
			} else {
				a = append(a, "--ro-bind", "/dev/null", real)
			}
		}
	}
	return a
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

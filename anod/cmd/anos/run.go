package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"

	"ano/anod/internal/config"
	"ano/anod/internal/keybinds"
	"ano/anod/internal/overrides"
)

// runKinds maps `anos run <kind>` to its apps.* key.
var runKinds = map[string]string{"terminal": "terminal", "browser": "browser", "files": "fileManager"}

type appEntry struct {
	Command string   `json:"command"`
	Name    string   `json:"name"`
	Exec    []string `json:"exec"` // terminals: what goes before a command to run in it
}

// terminalArgs turns `-e cmd…` into what the chosen terminal takes (kitty and
// foot: the command alone; wezterm: start --; gnome-terminal: --). Terminals
// not in the catalogue keep -e.
func terminalArgs(term string, args []string, catalog map[string][]appEntry) []string {
	if len(args) == 0 || args[0] != "-e" {
		return args
	}
	for _, a := range catalog["terminal"] {
		if a.Command == filepath.Base(term) && a.Exec != nil {
			return append(append([]string{}, a.Exec...), args[1:]...)
		}
	}
	return args
}

// loadCatalog reads assets/default-apps.json (the preference order per key).
func loadCatalog(dir string) (map[string][]appEntry, error) {
	b, err := os.ReadFile(filepath.Join(dir, "assets", "default-apps.json"))
	if err != nil {
		return nil, err
	}
	var raw map[string]json.RawMessage
	if err := json.Unmarshal(b, &raw); err != nil {
		return nil, err
	}
	out := map[string][]appEntry{}
	for k, v := range raw {
		var list []appEntry
		if json.Unmarshal(v, &list) == nil {
			out[k] = list
		}
	}
	return out, nil
}

// resolveApp is the command line for an apps.* key: the configured one when its
// program is installed, else the first installed app in the catalogue's order.
func resolveApp(key, configured string, catalog map[string][]appEntry, look func(string) bool) ([]string, error) {
	if f := strings.Fields(configured); len(f) > 0 && look(f[0]) {
		return f, nil
	}
	for _, a := range catalog[key] {
		if look(a.Command) {
			return []string{a.Command}, nil
		}
	}
	if configured != "" {
		return nil, fmt.Errorf("%s %q is not installed, and none of the usual ones are", key, configured)
	}
	return nil, fmt.Errorf("no %s installed", key)
}

// launcherArgv is the launcher Super+D opens (apps.launcher): AnoShell's own
// search, or apps.launcherCommand (~ and $VARS expanded, split on spaces, run
// without a shell). An empty custom command falls back to AnoShell's.
func launcherArgv(m map[string]any) []string {
	cmd := strings.TrimSpace(config.String(m, "apps.launcherCommand", ""))
	if config.String(m, "apps.launcher", "anoshell") != "custom" || cmd == "" {
		return []string{"qs", "-c", "ano", "ipc", "call", "search", "toggle"}
	}
	home, _ := os.UserHomeDir()
	f := strings.Fields(cmd)
	for i, a := range f {
		if a == "~" || strings.HasPrefix(a, "~/") {
			a = home + a[1:]
		}
		f[i] = os.ExpandEnv(a)
	}
	return f
}

func runCmd(args []string) int {
	print := len(args) > 0 && args[0] == "--print"
	if print {
		args = args[1:]
	}
	if len(args) > 0 && args[0] == "launcher" {
		m, err := config.Effective()
		if err != nil {
			m = map[string]any{}
		}
		argv := launcherArgv(m)
		if print {
			fmt.Println(strings.Join(argv, " "))
			return 0
		}
		c := exec.Command(argv[0], argv[1:]...)
		c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
		if err := c.Start(); err != nil {
			fmt.Fprintln(os.Stderr, "anos: launcher:", err)
			return 1
		}
		return 0
	}
	if len(args) > 0 && args[0] == "config" {
		// The session's main compositor config in $EDITOR (else nano), in the terminal.
		comp := keybinds.SessionCompositor()
		path := sessionConfig(comp, configHome())
		if path == "" {
			fmt.Fprintln(os.Stderr, "anos: run config: can't tell this session's compositor")
			return 1
		}
		// The bundled config is a link into the checkout: an edit there would keep
		// it from updating, so your own files for that compositor open instead.
		paths := []string{path}
		if own := ownFiles(comp, path, configHome(), config.ShellDir()); own != nil {
			paths = own
		}
		// In the terminal: the editor, then the compositor's checker.
		self, err := os.Executable()
		if err != nil {
			self = "anos"
		}
		next := append([]string{"terminal", "-e", self, "run", "edit-config", comp}, paths...)
		if print {
			next = append([]string{"--print"}, next...)
		}
		return runCmd(next)
	}
	if len(args) > 1 && args[0] == "edit-config" {
		return editConfig(args[1], args[2:])
	}
	if len(args) == 0 {
		fmt.Fprintln(os.Stderr, "usage: anos run [--print] terminal|browser|files|launcher|config|PROGRAM [args…]")
		return 2
	}
	if runKinds[args[0]] == "" {
		// Any other program: run it when installed, else say so (binds for apps
		// that aren't AnoShell's dependencies use this, so a missing one notifies).
		if print {
			fmt.Println(strings.Join(args, " "))
			return 0
		}
		path, err := exec.LookPath(args[0])
		if err != nil {
			fmt.Fprintf(os.Stderr, "anos: %s isn't installed\n", args[0])
			if have("notify-send") {
				exec.Command("notify-send", "-a", "AnoShell", args[0]+" isn't installed",
					"Install it, or change this bind in Settings → Keybinds.").Run()
			}
			return 1
		}
		err = syscall.Exec(path, args, os.Environ())
		fmt.Fprintln(os.Stderr, "anos:", err)
		return 1
	}
	key := runKinds[args[0]]
	m, err := config.Effective()
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos:", err)
		m = map[string]any{}
	}
	catalog, err := loadCatalog(config.ShellDir())
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos: default-app catalogue:", err)
	}
	argv, err := resolveApp(key, config.String(m, "apps."+key, ""), catalog, have)
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos:", err)
		return 1
	}
	extra := args[1:]
	if key == "terminal" {
		extra = terminalArgs(argv[0], extra, catalog)
	}
	argv = append(argv, extra...)
	if print {
		fmt.Println(strings.Join(argv, " "))
		return 0
	}
	path, err := exec.LookPath(argv[0])
	if err == nil {
		err = syscall.Exec(path, argv, os.Environ()) // the app replaces ano: binds spawn it directly
	}
	fmt.Fprintln(os.Stderr, "anos:", err)
	return 1
}

// sessionConfig is comp's main config under the config home ("" when unknown).
func sessionConfig(comp, cfg string) string {
	rel := map[string]string{"hyprland": "hypr/hyprland.lua", "niri": "niri/config.kdl", "sway": "sway/config",
		"mango": "mango/config.conf", "labwc": "labwc/rc.xml", "umbriel": "umbriel/config.toml"}[comp]
	if rel == "" {
		return ""
	}
	return filepath.Join(cfg, rel)
}

// ownFiles: when the session's config is the bundled one (a link into the
// shell checkout), the user's own files for comp under
// anoshell/compositors/<comp>/; nil otherwise or when there are none.
func ownFiles(comp, path, cfgHome, shellDir string) []string {
	real, err := filepath.EvalSymlinks(path)
	if err != nil {
		return nil
	}
	if sd, err := filepath.EvalSymlinks(shellDir); err == nil {
		shellDir = sd
	}
	if !strings.HasPrefix(real, shellDir+string(filepath.Separator)) {
		return nil
	}
	files, _ := filepath.Glob(filepath.Join(overrides.Dir(cfgHome), comp, "*"))
	return files
}

// editConfig (inside the terminal `anos run config` opens): $EDITOR (else
// nano) on paths, then comp's checker; a failure is shown, notified and waits
// for Enter, since a broken file can keep the compositor from loading the
// config at the next login.
func editConfig(comp string, paths []string) int {
	editor := strings.Fields(os.Getenv("EDITOR"))
	if len(editor) == 0 {
		editor = []string{"nano"}
	}
	mtimes := func() []time.Time {
		var t []time.Time
		for _, p := range paths {
			fi, _ := os.Stat(p)
			if fi != nil {
				t = append(t, fi.ModTime())
			} else {
				t = append(t, time.Time{})
			}
		}
		return t
	}
	before := mtimes()
	start := time.Now()
	ed := exec.Command(editor[0], append(editor[1:], paths...)...)
	ed.Stdin, ed.Stdout, ed.Stderr = os.Stdin, os.Stdout, os.Stderr
	if err := ed.Run(); err != nil {
		fmt.Fprintln(os.Stderr, "anos:", err)
	}
	if slices.EqualFunc(before, mtimes(), time.Time.Equal) {
		if time.Since(start) > 2*time.Second {
			return 0 // closed without saving
		}
		// Back this fast with nothing saved: an editor that didn't wait.
		fmt.Println("Nothing changed, so nothing to check. (A GUI editor has to wait until you close the file: set EDITOR to e.g. 'code --wait'.) Press Enter to close.")
		fmt.Scanln()
		return 0
	}
	ran, ok, out := compCheck(comp, configHome(), 20*time.Second)
	if !ran || ok {
		return 0
	}
	fmt.Printf("\n%s's checker found a problem:\n%s\n\nFix it before you log in again. Press Enter to close.", comp, out)
	if have("notify-send") {
		exec.Command("notify-send", "-a", "AnoShell", "-u", "critical", comp+" config has an error", lastLines(out, 3)).Run()
	}
	fmt.Scanln()
	return 1
}

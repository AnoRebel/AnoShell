package keybinds

import (
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

//go:embed defaults.json
var defaultsJSON []byte

// Defaults is the shipped set (built by cmd/keybinds-import from ano/external).
type Defaults struct {
	Helpers string `json:"hyprlandHelpers"`
	Binds   []Bind `json:"binds"`
}

func LoadDefaults() (Defaults, error) {
	var d Defaults
	return d, json.Unmarshal(defaultsJSON, &d)
}

// Overrides is the user's keybinds.json: binds added or replacing a chord,
// and chords removed. New shipped defaults on other chords still apply.
type Overrides struct {
	Binds  []Bind   `json:"binds,omitempty"`
	Remove []string `json:"remove,omitempty"`
	// Locals from your hyprland.lua that your migrated Lua-function binds use
	// (e.g. mainMod, a helper function), written before them.
	HyprHelpers string `json:"hyprlandHelpers,omitempty"`
}

// AllHelpers is the Lua placed before the binds: the shipped helpers, then yours.
func AllHelpers(d Defaults, o Overrides) string {
	if o.HyprHelpers == "" {
		return d.Helpers
	}
	return d.Helpers + "\n\n-- From your hyprland.lua (kept by anos keybinds migrate):\n" + o.HyprHelpers
}

func configHome() string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, ".config")
}

// Paths are the files ano owns or touches.
type Paths struct {
	Overrides    string // ~/.config/anoshell/keybinds.json
	HyprBinds    string // ~/.config/hypr/ano-managed-binds.lua
	NiriBinds    string // ~/.config/niri/ano-managed-binds.kdl
	SwayBinds    string // ~/.config/sway/ano-managed-binds.conf
	MangoBinds   string // ~/.config/mango/ano-managed-binds.conf
	UmbrielBinds string // ~/.config/umbriel/ano-managed-binds.toml
	HyprMain     string // ~/.config/hypr/hyprland.lua
	NiriMain     string // ~/.config/niri/config.kdl
	SwayMain     string // ~/.config/sway/config
	MangoMain    string // ~/.config/mango/config.conf
	UmbrielMain  string // ~/.config/umbriel/config.toml

	Gestures        string // ~/.config/anoshell/gestures.json
	HyprGestures    string // ~/.config/hypr/ano-managed-gestures.lua
	SwayGestures    string // ~/.config/sway/ano-managed-gestures.conf
	UmbrielGestures string // ~/.config/umbriel/ano-managed-gestures.toml
}

func DefaultPaths() Paths {
	c := configHome()
	return Paths{
		Overrides:    filepath.Join(c, "anoshell", "keybinds.json"),
		HyprBinds:    filepath.Join(c, "hypr", "ano-managed-binds.lua"),
		NiriBinds:    filepath.Join(c, "niri", "ano-managed-binds.kdl"),
		SwayBinds:    filepath.Join(c, "sway", "ano-managed-binds.conf"),
		MangoBinds:   filepath.Join(c, "mango", "ano-managed-binds.conf"),
		UmbrielBinds: filepath.Join(c, "umbriel", "ano-managed-binds.toml"),
		HyprMain:     filepath.Join(c, "hypr", "hyprland.lua"),
		NiriMain:     filepath.Join(c, "niri", "config.kdl"),
		SwayMain:     filepath.Join(c, "sway", "config"),
		MangoMain:    filepath.Join(c, "mango", "config.conf"),
		UmbrielMain:  filepath.Join(c, "umbriel", "config.toml"),

		Gestures:        filepath.Join(c, "anoshell", "gestures.json"),
		HyprGestures:    filepath.Join(c, "hypr", "ano-managed-gestures.lua"),
		SwayGestures:    filepath.Join(c, "sway", "ano-managed-gestures.conf"),
		UmbrielGestures: filepath.Join(c, "umbriel", "ano-managed-gestures.toml"),
	}
}

func LoadOverrides(path string) (Overrides, error) {
	var o Overrides
	b, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return o, nil
	}
	if err != nil {
		return o, err
	}
	return o, json.Unmarshal(b, &o)
}

func SaveOverrides(path string, o Overrides) error {
	b, err := json.MarshalIndent(o, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return writeAtomic(path, append(b, '\n'), 0o644)
}

// Effective is the defaults with the user's overrides applied. A user bind
// replaces the defaults on its chord (in its submap) on the compositors it
// applies to; on the other one the default stays. Removed chords go.
func Effective(d Defaults, o Overrides) []Bind {
	drop := map[string]bool{}
	for _, c := range o.Remove {
		drop["\x00"+NormalizeChord(c)] = true
	}
	user := make([]Bind, len(o.Binds))
	covers := map[string]map[string]bool{} // key → compositors the user binds there
	for i, b := range o.Binds {
		b.Chord = NormalizeChord(b.Chord)
		user[i] = b
		if covers[b.Key()] == nil {
			covers[b.Key()] = map[string]bool{}
		}
		for _, c := range []string{"hyprland", "niri"} {
			if b.On(c) {
				covers[b.Key()][c] = true
			}
		}
	}
	var out []Bind
	for _, b := range d.Binds {
		if drop[b.Key()] {
			continue
		}
		if cv := covers[b.Key()]; cv != nil {
			var keep []string
			for _, c := range []string{"hyprland", "niri"} {
				if b.On(c) && !cv[c] {
					keep = append(keep, c)
				}
			}
			if len(keep) == 0 {
				continue
			}
			if len(keep) == 1 && b.Action != "hyprland" && b.Action != "niri" {
				b.Only = keep[0]
			}
		}
		out = append(out, b)
	}
	return append(out, user...)
}

// mangoFile is mango's binds and gestures (see mangoBundled). A gestures.json
// that can't be read leaves AnoShell's own gestures.
func mangoFile(p Paths, binds []Bind) string {
	gs, err := LoadGestures(p.Gestures)
	if err != nil {
		log.Printf("gestures: %v", err)
	}
	return MangoConf(binds) + MangoGestures(gs)
}

// Generate writes both managed bind files (only when their text changed)
// and reports which changed.
func Generate(p Paths, binds []Bind, helpers string) (hyprChanged, niriChanged bool, err error) {
	write := func(path, text string) (bool, error) {
		if old, err := os.ReadFile(path); err == nil && string(old) == text {
			return false, nil
		}
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			return false, err
		}
		return true, writeAtomic(path, []byte(text), 0o644)
	}
	if hyprChanged, err = write(p.HyprBinds, HyprlandLua(binds, helpers)); err != nil {
		return
	}
	kdl := NiriKDL(binds)
	// niri rejects the whole config over one bad bind (a raw action it
	// doesn't know): check the file on its own first and keep the old one.
	if old, rerr := os.ReadFile(p.NiriBinds); rerr != nil || string(old) != kdl {
		if err = ValidateNiri(kdl); err != nil {
			return
		}
	}
	if niriChanged, err = write(p.NiriBinds, kdl); err != nil {
		return
	}
	// sway, mango and Umbriel (which reloads by itself): written where that compositor has a config folder
	// (never creating one for a compositor you don't use).
	for _, f := range []struct{ path, text string }{{p.SwayBinds, SwayConf(binds)}, {p.MangoBinds, mangoFile(p, binds)}, {p.UmbrielBinds, UmbrielTOML(binds)}} {
		if f.path == "" {
			continue
		}
		if _, serr := os.Stat(filepath.Dir(f.path)); serr != nil {
			continue
		}
		if _, err = write(f.path, f.text); err != nil {
			return
		}
	}
	return
}

// ValidateNiri checks generated niri binds with `niri validate` (a binds
// file is a whole config on its own). Without niri there is nothing to ask.
func ValidateNiri(kdl string) error {
	if _, err := exec.LookPath("niri"); err != nil {
		return nil
	}
	f, err := os.CreateTemp("", "ano-binds-*.kdl")
	if err != nil {
		return nil
	}
	defer os.Remove(f.Name())
	_, werr := f.WriteString(kdl)
	f.Close()
	if werr != nil {
		return nil
	}
	out, err := exec.Command("niri", "validate", "-c", f.Name()).CombinedOutput()
	if err == nil {
		return nil
	}
	// niri's report: "Error: × <what>" lines and the numbered source lines
	// it quotes; keep the messages and the bind lines (not "binds {").
	var msg []string
	seen := map[string]bool{}
	for _, l := range strings.Split(stripANSI(string(out)), "\n") {
		t := strings.TrimSpace(l)
		if after, ok := strings.CutPrefix(t, "Error:"); ok {
			t = strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(after), "×"))
		} else if m := srcLineRE.FindStringSubmatch(l); m != nil && !strings.HasPrefix(strings.TrimSpace(m[1]), "binds") && strings.TrimSpace(m[1]) != "}" {
			t = strings.TrimSpace(m[1])
		} else {
			continue
		}
		if t != "" && !seen[t] && !strings.HasPrefix(t, "error loading config") && t != "error parsing" && t != "error parsing KDL" {
			seen[t] = true
			msg = append(msg, t)
		}
	}
	return fmt.Errorf("niri rejects the binds, nothing written: %s", strings.Join(msg, "; "))
}

func firstLine(s string) string { l, _, _ := strings.Cut(s, "\n"); return l }

// validateSway checks generated sway binds with `sway -C` (headless, a
// throwaway runtime dir). Without sway there is nothing to ask.
func validateSway(conf string) error {
	if _, err := exec.LookPath("sway"); err != nil {
		return nil
	}
	dir, err := os.MkdirTemp("", "ano-sway-check-*")
	if err != nil {
		return nil
	}
	defer os.RemoveAll(dir)
	f := filepath.Join(dir, "binds.conf")
	if os.WriteFile(f, []byte(conf), 0o600) != nil {
		return nil
	}
	c := exec.Command("sway", "-C", "-c", f)
	c.Env = append(os.Environ(), "WLR_BACKENDS=headless", "WLR_RENDERER=pixman", "WLR_LIBINPUT_NO_DEVICES=1", "XDG_RUNTIME_DIR="+dir)
	if out, err := c.CombinedOutput(); err != nil {
		return fmt.Errorf("sway -C rejects the binds, nothing written: %v: %s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

var (
	ansiRE    = regexp.MustCompile("\x1b\\[[0-9;]*m")
	srcLineRE = regexp.MustCompile(`^\s*\d+ │(.*)$`)
)

func stripANSI(s string) string { return ansiRE.ReplaceAllString(s, "") }

// Migrated reports whether the compositor configs include ano's binds.
func Migrated(p Paths) bool {
	_, err := os.Stat(manifestPath(p))
	return err == nil
}

// Included reports whether comp's config loads the generated binds: Hyprland
// and niri after migration or with the include line (the bundled configs have
// it); sway, mango and Umbriel when their config names the generated file (the
// bundled ones do). labwc never: its rc.xml can't include a file, so it keeps
// the bundled defaults and your edits don't reach it.
func Included(p Paths, comp string) bool {
	switch comp {
	case "hyprland":
		return Migrated(p) || fileHasLine(p.HyprMain, IncludeHyprland)
	case "niri":
		return Migrated(p) || fileHasLine(p.NiriMain, IncludeNiri)
	case "sway":
		return fileMentions(p.SwayMain, "ano-managed-binds.con")
	case "mango":
		return fileMentions(p.MangoMain, "ano-managed-binds.conf")
	case "umbriel":
		return fileMentions(p.UmbrielMain, "ano-managed-binds.toml")
	}
	return false
}

// fileMentions: a line of the file that isn't a comment names s.
func fileMentions(path, s string) bool {
	b, err := os.ReadFile(path)
	if err != nil {
		return false
	}
	for _, l := range strings.Split(string(b), "\n") {
		if t := strings.TrimSpace(l); !strings.HasPrefix(t, "#") && strings.Contains(t, s) {
			return true
		}
	}
	return false
}

func fileHasLine(path, line string) bool {
	b, err := os.ReadFile(path)
	return err == nil && hasLine(string(b), line)
}

// SessionCompositor names the compositor of this session, from the variables
// each one exports (the order the shell's backend uses), "" when unknown.
func SessionCompositor() string {
	desk := strings.ToLower(os.Getenv("XDG_CURRENT_DESKTOP"))
	switch {
	case os.Getenv("UMBRIEL_SOCKET") != "" && strings.Contains(desk, "umbriel"):
		return "umbriel"
	case os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") != "":
		return "hyprland"
	case os.Getenv("NIRI_SOCKET") != "":
		return "niri"
	case os.Getenv("UMBRIEL_SOCKET") != "":
		return "umbriel"
	case os.Getenv("MANGO_INSTANCE_SIGNATURE") != "":
		return "mango"
	case os.Getenv("LABWC_PID") != "":
		return "labwc"
	case os.Getenv("SWAYSOCK") != "":
		return "sway"
	}
	return ""
}

// Reload makes the running compositor pick up the generated binds: Hyprland
// re-reads its config; niri watches included files itself. Before migration
// (and without a bundled config) the files aren't included: nothing to reload.
func Reload() error {
	if os.Getenv("SWAYSOCK") != "" { // sway's binds are always ours (bundled config includes them)
		return exec.Command("swaymsg", "reload").Run()
	}
	if sock := os.Getenv("MANGO_INSTANCE_SIGNATURE"); sock != "" { // mango's socket, as the shell's backend uses it
		c, err := net.DialTimeout("unix", sock, 2*time.Second)
		if err != nil {
			return err
		}
		defer c.Close()
		_, err = c.Write([]byte("dispatch reload_config\n"))
		return err
	}
	if !Included(DefaultPaths(), "hyprland") {
		return nil
	}
	if os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") != "" {
		return exec.Command("hyprctl", "reload").Run()
	}
	return nil
}

func writeAtomic(path string, data []byte, perm os.FileMode) error {
	f, err := os.CreateTemp(filepath.Dir(path), "."+filepath.Base(path)+".tmp-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err := f.Write(data); err != nil {
		f.Close()
		return err
	}
	if err := f.Chmod(perm); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

// ChordUsers lists the effective binds that a new bind on chord would replace.
func ChordUsers(binds []Bind, chord, submap string) []Bind {
	key := submap + "\x00" + NormalizeChord(chord)
	var out []Bind
	for _, b := range binds {
		if b.Key() == key {
			out = append(out, b)
		}
	}
	return out
}

// IncludeHyprland is the one line migration adds to hyprland.lua.
const IncludeHyprland = `pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed-binds.lua") -- anos keybinds (anos keybinds migrate --revert undoes this)`

// IncludeHyprlandManaged and IncludeNiriManaged pull in anod's other managed
// file (displays, cursor: Settings → Displays), added by the same migration.
const IncludeHyprlandManaged = `pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed.lua") -- ano displays and cursor`
const IncludeNiriManaged = `include optional=true "ano-managed.kdl" // ano displays and cursor`

// IncludeNiri is the one line migration adds at the end of config.kdl.
const IncludeNiri = `include optional=true "ano-managed-binds.kdl" // anos keybinds (anos keybinds migrate --revert undoes this)`

func hasLine(src, line string) bool {
	for _, l := range strings.Split(src, "\n") {
		if strings.TrimSpace(l) == line {
			return true
		}
	}
	return false
}

// EnsureBinds writes the bind files that are missing or stale (where that
// compositor has a config folder) and reports whether it wrote any: the
// bundled configs include them, so a first login gets the shared binds and an
// update that renders an action differently reaches existing files. A file
// without our "Generated by anod" header is the user's and is left alone, as
// is one that can't be read; niri's and sway's text is checked first.
func EnsureBinds(p Paths, binds []Bind, helpers string) (bool, error) {
	wrote := false
	for _, f := range []struct{ path, text string }{{p.HyprBinds, HyprlandLua(binds, helpers)}, {p.NiriBinds, NiriKDL(binds)},
		{p.SwayBinds, SwayConf(binds)}, {p.MangoBinds, mangoFile(p, binds)}, {p.UmbrielBinds, UmbrielTOML(binds)}} {
		if f.path == "" {
			continue
		}
		if _, err := os.Stat(filepath.Dir(f.path)); err != nil {
			continue
		}
		old, err := os.ReadFile(f.path)
		switch {
		case errors.Is(err, os.ErrNotExist):
		case err != nil:
			log.Printf("keybinds: %s: %v (left alone)", f.path, err)
			continue
		case string(old) == f.text:
			continue
		case !strings.Contains(firstLine(string(old)), "Generated by anod"):
			log.Printf("keybinds: %s has no \"Generated by anod\" header: yours, left alone", f.path)
			continue
		}
		// niri and sway reject the whole config over one bad bind: never write one.
		if f.path == p.NiriBinds {
			if err := ValidateNiri(f.text); err != nil {
				log.Printf("keybinds: %s: %v", f.path, err)
				continue
			}
		}
		if f.path == p.SwayBinds {
			if err := validateSway(f.text); err != nil {
				log.Printf("keybinds: %s: %v", f.path, err)
				continue
			}
		}
		if err := writeAtomic(f.path, []byte(f.text), 0o644); err != nil {
			return wrote, err
		}
		wrote = true
	}
	return wrote, nil
}

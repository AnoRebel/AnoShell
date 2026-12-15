// Package desktoptheme reads desktop theme packages (docs/desktop-themes.md)
// the way the shell's services/DesktopThemes.qml does: desktopTheme.id picks a
// package, bundled in the shell's desktop-themes/ or yours in
// ~/.config/anoshell/desktop-themes/ (same id: yours); a package whose
// theme.json is invalid counts as no theme. anod uses it for the window
// styling in its managed compositor file, and for the settings a theme
// overrides there (its Corners part's window rounding).
package desktoptheme

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"ano/anod/internal/config"
	"ano/anod/internal/display"
)

// Dirs are where packages are looked for, yours first.
func Dirs() []string {
	return []string{filepath.Join(filepath.Dir(config.UserPath()), "desktop-themes"), filepath.Join(config.ShellDir(), "desktop-themes")}
}

type Package struct {
	ID, Dir, Name string
	Tone          string
	Overrides     map[string]map[string]any // part -> setting -> value
	Window        *Window
	// WindowErr: the `window` block didn't parse (the rest of the theme stands, as in the shell).
	WindowErr error
}

// Window is theme.json `window` (dhrruvsharma's `hypr` block).
type Window struct {
	Rounding  *int    `json:"rounding"`  // with the Corners part: appearance.radius.levels.windows
	Glow      string  `json:"glow"`      // a colour role for the focused window's shadow
	GlowAlpha string  `json:"glowAlpha"` // its alpha, 2 hex digits
	Shadow    string  `json:"shadow"`    // or a fixed colour, rrggbbaa
	Range     int     `json:"range"`
	Power     int     `json:"power"`
	Inactive  string  `json:"inactive"` // the other windows' shadow, rrggbbaa
	Dim       float64 `json:"dim"`
	Offset    []int   `json:"offset"` // the shadow's offset [x, y] px
	Sharp     bool    `json:"sharp"`  // a hard shadow (Hyprland)
	Border    *struct {
		Active        []string `json:"active"` // roles, a gradient
		Angle         *int     `json:"angle"`
		Inactive      string   `json:"inactive"` // a role
		InactiveAlpha string   `json:"inactiveAlpha"`
	} `json:"border"`
}

var seqRe = regexp.MustCompile(`^\d{1,9}$`)

// Find loads package id from the first of dirs that has it. As in the
// shell's PackageRegistry, a folder is <id> or <id>~<n> (an Atelier install
// or update); within a dir the highest <n> wins.
func Find(id string, dirs []string) (*Package, error) {
	if id == "" || strings.ContainsAny(id, `/\`) || id == "." || id == ".." {
		return nil, fmt.Errorf("bad desktop theme id %q", id)
	}
	for _, d := range dirs {
		ents, err := os.ReadDir(d)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return nil, err
		}
		best, bestSeq := "", -1
		for _, e := range ents {
			seq := 0
			if n := e.Name(); n != id {
				s, ok := strings.CutPrefix(n, id+"~")
				if !ok || !seqRe.MatchString(s) {
					continue
				}
				seq, _ = strconv.Atoi(s)
			}
			if seq <= bestSeq {
				continue
			}
			if _, err := os.Stat(filepath.Join(d, e.Name(), "theme.json")); err != nil {
				continue
			}
			best, bestSeq = e.Name(), seq
		}
		if best == "" {
			continue
		}
		dir := filepath.Join(d, best)
		b, err := os.ReadFile(filepath.Join(dir, "theme.json"))
		if err != nil {
			return nil, err
		}
		return parse(id, dir, b)
	}
	return nil, fmt.Errorf("%s: no desktop-themes package of that id", id)
}

func parse(id, dir string, b []byte) (*Package, error) {
	m, err := config.Parse(b)
	if err != nil {
		return nil, fmt.Errorf("%s: theme.json: %v", id, err)
	}
	if v, ok := m["id"]; ok && v != id {
		return nil, fmt.Errorf("%s: theme.json: id %v doesn't match its folder %q", id, v, id)
	}
	p := &Package{ID: id, Dir: dir}
	p.Name, _ = m["name"].(string)
	if p.Name == "" {
		return nil, fmt.Errorf("%s: theme.json: no name", id)
	}
	p.Tone, _ = m["tone"].(string)
	// The shell's checks: overrides is an object of parts, each an object of
	// settings, each value the setting's own type.
	if ov, ok := m["overrides"]; ok {
		parts, ok := ov.(map[string]any)
		if !ok {
			return nil, fmt.Errorf("%s: theme.json: overrides must be an object of parts", id)
		}
		schema, err := config.LoadSchema()
		if err != nil {
			return nil, err
		}
		p.Overrides = map[string]map[string]any{}
		for part, v := range parts {
			set, ok := v.(map[string]any)
			if !ok {
				return nil, fmt.Errorf("%s: theme.json: overrides.%s must be an object of settings", id, part)
			}
			for k, v := range set {
				if !schema.Leaf(k, v) {
					return nil, fmt.Errorf("%s: theme.json: overrides.%s: %s is not a setting of that type", id, part, k)
				}
			}
			p.Overrides[part] = set
		}
	}
	if raw, ok := m["window"]; ok {
		wb, _ := json.Marshal(raw)
		var w Window
		if err := json.Unmarshal(wb, &w); err != nil {
			p.WindowErr = fmt.Errorf("%s: theme.json: window: %v", id, err)
		} else {
			p.Window = &w
		}
	}
	return p, nil
}

// Active is the package desktopTheme.id picks: nil for none, or with an error
// when it's missing or invalid (it then counts as no theme).
func Active(m map[string]any, dirs []string) (*Package, error) {
	id := config.String(m, "desktopTheme.id", "")
	if id == "" {
		return nil, nil
	}
	return Find(id, dirs)
}

// PartOn: desktopTheme.parts.<part> (default on).
func PartOn(m map[string]any, part string) bool {
	return config.Bool(m, "desktopTheme.parts."+part, true)
}

// Apply puts the overrides of the parts that are on into the config m
// (what the shell resolves: theme value over the saved one). The window
// block's rounding belongs to the Corners part: it is window rounding
// (appearance.radius.levels.windows) unless overrides.corners sets that.
func (p *Package) Apply(m map[string]any) {
	for part, set := range p.Overrides {
		if !PartOn(m, part) {
			continue
		}
		for k, v := range set {
			config.Set(m, k, v)
		}
	}
	const key = "appearance.radius.levels.windows"
	if _, set := p.Overrides["corners"][key]; !set && p.Window != nil && p.Window.Rounding != nil && PartOn(m, "corners") {
		config.Set(m, key, json.Number(strconv.Itoa(*p.Window.Rounding)))
	}
}

// SetsWindowCorners says whether the theme's Corners part sets the window
// rounding now (overrides.corners or window.rounding).
func (p *Package) SetsWindowCorners(m map[string]any) bool {
	if p == nil || !PartOn(m, "corners") {
		return false
	}
	_, set := p.Overrides["corners"]["appearance.radius.levels.windows"]
	return set || (p.Window != nil && p.Window.Rounding != nil)
}

// Reaches says whether the theme changes anything the compositor shows
// (its Windows or Corners part is on): what the compositor had before
// must then be kept to put back.
func (p *Package) Reaches(m map[string]any) bool {
	return p != nil && (PartOn(m, "windows") || PartOn(m, "corners"))
}

var hex6 = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)
var hex2 = regexp.MustCompile(`^[0-9a-fA-F]{2}$`)
var hex8 = regexp.MustCompile(`^[0-9a-fA-F]{8}$`)

// WindowTheme resolves the window block (all but its rounding, see Apply) and its colour roles from the palette
// (colors.json; "accent" / "accent2" are the theme's toned accents, plain while
// its Colours part is off). nil when the theme has no window block or its
// Windows part is off. An unknown role or a malformed colour is left out.
func (p *Package) WindowTheme(m map[string]any, pal map[string]string) *display.WindowTheme {
	if p == nil || p.Window == nil || !PartOn(m, "windows") {
		return nil
	}
	tone := p.Tone
	if !PartOn(m, "colours") {
		tone = ""
	}
	acc, acc2 := Tone(tone, pal)
	role := func(r, alpha string) string {
		if alpha == "" {
			alpha = "ff"
		}
		c := pal[r]
		switch r {
		case "accent":
			c = acc
		case "accent2":
			c = acc2
		}
		if !hex6.MatchString(c) || !hex2.MatchString(alpha) {
			return ""
		}
		return strings.ToLower(c[1:] + alpha)
	}
	fixed := func(c string) string {
		if !hex8.MatchString(c) {
			return ""
		}
		return strings.ToLower(c)
	}
	w := p.Window
	t := &display.WindowTheme{ID: p.ID, Range: w.Range, Power: w.Power, Inactive: fixed(w.Inactive), Dim: w.Dim, Angle: 45}
	if w.Glow != "" {
		t.Shadow = role(w.Glow, w.GlowAlpha)
	} else {
		t.Shadow = fixed(w.Shadow)
	}
	if len(w.Offset) == 2 {
		t.Offset = w.Offset
	}
	t.Sharp = w.Sharp
	if t.Dim < 0 || t.Dim > 1 {
		t.Dim = 0
	}
	if b := w.Border; b != nil {
		for _, r := range b.Active {
			if c := role(r, "ff"); c != "" {
				t.Active = append(t.Active, c)
			}
		}
		if b.Angle != nil {
			t.Angle = *b.Angle
		}
		t.InactiveBorder = role(b.Inactive, b.InactiveAlpha)
		if t.InactiveBorder != "" || len(t.Active) > 0 {
			t.TitleBg, t.TitleFg = strings.TrimSuffix(role("background", "ff"), "ff"), strings.TrimSuffix(role("on_surface", "ff"), "ff")
		}
	}
	return t
}

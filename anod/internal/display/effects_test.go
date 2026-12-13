package display

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestEffects(t *testing.T) {
	if hyprEffects(&Effects{Warp: true, Xray: true}) != "" || niriEffects(&Effects{Warp: true, Xray: true}) != "" || hyprEffects(nil) != "" {
		t.Fatal("defaults must write nothing")
	}
	if got := hyprEffects(&Effects{Warp: false}); !strings.Contains(got, "no_warps = true") {
		t.Fatalf("no warps: %q", got)
	}
	if got := hyprWarpLive(&Effects{Warp: true}); !strings.Contains(got, "no_warps = false") {
		t.Fatalf("live back on: %q", got)
	}
	got := niriEffects(&Effects{Warp: true, Xray: false})
	if strings.Count(got, "xray false") != 3 || strings.Contains(got, "blur") {
		t.Fatalf("niri xray off: %q", got)
	}
}

func TestEffectsRounding(t *testing.T) {
	r := 6
	e := &Effects{Warp: true, Xray: true, Rounding: &r}
	if got := hyprEffects(e); got != "hl.config({ decoration = { rounding = 6 } }) -- appearance.radius windows\n" {
		t.Errorf("hypr: %q", got)
	}
	if got := niriEffects(e); !strings.Contains(got, "geometry-corner-radius 6") {
		t.Errorf("niri: %q", got)
	}
}

var (
	zero     = 0
	hudTheme = &WindowTheme{ID: "hud", Rounding: &zero, Shadow: "a8c8ff70", Range: 22, Power: 2, Inactive: "00000066"}
	neonNoir = &WindowTheme{ID: "neon-noir", Rounding: &zero, Shadow: "3d8bff80", Range: 26, Power: 2, Inactive: "000000aa", Dim: 0.12,
		Active: []string{"3d8bffff", "ff3df5ff"}, Angle: 135, InactiveBorder: "111318cc", TitleBg: "111318", TitleFg: "e2e2e9"}
)

func TestWindowThemeHyprland(t *testing.T) {
	six := 6
	got := hyprEffects(&Effects{Warp: true, Xray: true, Rounding: &six, Theme: hudTheme})
	want := "hl.config({ decoration = { rounding = 0 } }) -- appearance.radius windows\n" +
		`hl.config({ decoration = { shadow = { enabled = true, range = 22, render_power = 2, color = "rgba(a8c8ff70)", color_inactive = "rgba(00000066)" } } }) -- desktop theme hud: windows` + "\n"
	if got != want {
		t.Errorf("hud:\n got %q\nwant %q", got, want)
	}
	got = hyprEffects(&Effects{Warp: true, Xray: true, Theme: neonNoir})
	for _, s := range []string{
		"rounding = 0",
		"dim_inactive = true, dim_strength = 0.12",
		`active_border = { colors = { "rgba(3d8bffff)", "rgba(ff3df5ff)" }, angle = 135 }`,
		`inactive_border = { colors = { "rgba(111318cc)", "rgba(111318cc)" }, angle = 135 }`,
	} {
		if !strings.Contains(got, s) {
			t.Errorf("neon noir: missing %q in\n%s", s, got)
		}
	}
	// No theme: no theme lines; the user's rounding again.
	if got := hyprEffects(&Effects{Warp: true, Xray: true, Rounding: &six}); strings.Contains(got, "desktop theme") || !strings.Contains(got, "rounding = 6") {
		t.Errorf("theme off: %q", got)
	}
	// An empty theme (every role unknown) writes nothing of its own.
	if got := hyprEffects(&Effects{Warp: true, Xray: true, Theme: &WindowTheme{ID: "x"}}); got != "" {
		t.Errorf("empty theme: %q", got)
	}
}

func TestWindowThemeNiri(t *testing.T) {
	got := niriEffects(&Effects{Warp: true, Xray: true, Theme: neonNoir})
	for _, s := range []string{
		"geometry-corner-radius 0",
		"shadow {\n        on\n        softness 26\n        color \"#3d8bff80\"\n        inactive-color \"#000000aa\"\n    }",
		`active-gradient from="#3d8bffff" to="#ff3df5ff" angle=135`,
		`inactive-color "#111318cc"`,
		"focus-ring {", "border {",
	} {
		if !strings.Contains(got, s) {
			t.Errorf("niri: missing %q in\n%s", s, got)
		}
	}
	if strings.Contains(got, "dim") {
		t.Errorf("niri has no dimming: %s", got)
	}
	// One stop: a plain colour.
	got = niriEffects(&Effects{Warp: true, Xray: true, Theme: &WindowTheme{ID: "m", Active: []string{"00ff00ff"}}})
	if !strings.Contains(got, `active-color "#00ff00ff"`) || strings.Contains(got, "gradient") || strings.Contains(got, "shadow") {
		t.Errorf("niri one stop: %s", got)
	}
	if got := niriEffects(&Effects{Warp: true, Xray: true}); got != "" {
		t.Errorf("niri theme off: %q", got)
	}
}

func TestWindowThemeSway(t *testing.T) {
	got := swayTheme(neonNoir)
	want := "client.focused #3d8bffff #111318 #e2e2e9 #3d8bffff #3d8bffff\n" +
		"client.unfocused #111318cc #111318 #e2e2e9 #111318cc #111318cc\n"
	if got != want {
		t.Errorf("sway:\n got %q\nwant %q", got, want)
	}
	if swayTheme(nil) != "" || swayTheme(hudTheme) != "" { // HUD has no border colours: nothing sway can show
		t.Errorf("sway: no borders, no lines")
	}
}

func TestWindowThemeMango(t *testing.T) {
	got := MangoTheme(neonNoir)
	for _, s := range []string{"border_radius=0\n", "shadows=1\n", "shadow_only_floating=0\n", "shadows_blur=26\n", "shadows_color=0x3d8bff80\n",
		"focus_color=0x3d8bffff\n", "border_color=0x111318cc\n", "dim_enable=1\n", "dim_unfocused_color=0x0000001f\n", "dim_focused_color=0x00000000\n"} {
		if !strings.Contains(got, s) {
			t.Errorf("mango: missing %q in\n%s", s, got)
		}
	}
	if MangoTheme(nil) != "" {
		t.Errorf("mango: no theme, no lines")
	}
}

// Turning a theme on snapshots what Hyprland had; switching or turning it
// off puts that back first, so nothing of the old theme is left behind.
func TestWindowThemeHyprlandLive(t *testing.T) {
	dir := t.TempDir()
	opts := map[string]string{
		"decoration:rounding":              `{"int": 7}`,
		"decoration:shadow:enabled":        `{"int": 1}`,
		"decoration:shadow:range":          `{"int": 4}`,
		"decoration:shadow:render_power":   `{"int": 3}`,
		"decoration:shadow:color":          `{"gradient": "ee1a1a1a 0deg"}`,
		"decoration:shadow:color_inactive": `{"gradient": "ffffffff 0deg", "set": false}`,
		"decoration:dim_inactive":          `{"bool": false}`,
		"decoration:dim_strength":          `{"float": 0.500000}`,
		"general:col:active_border":        `{"gradient": "ffff00ff ff00ffff 45deg"}`,
		"general:col:inactive_border":      `{"gradient": "aa595959 0deg"}`,
	}
	var evals []string
	theme := neonNoir
	s := &Service{
		Backend: Hyprland{Run: func(args ...string) ([]byte, error) {
			if len(args) == 3 && args[0] == "-j" && args[1] == "getoption" {
				return []byte(opts[args[2]]), nil
			}
			return []byte(`[]`), nil
		}},
		HyprFile:  filepath.Join(dir, "ano-managed.lua"),
		ThemeBase: filepath.Join(dir, "base.lua"),
		Effects:   func() *Effects { return &Effects{Warp: true, Xray: true, Theme: theme} },
		Exec: func(name string, args ...string) error {
			evals = append(evals, args[len(args)-1])
			return nil
		},
	}
	if err := s.RefreshEffects(); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(s.ThemeBase)
	for _, w := range []string{"rounding = 7", "range = 4", `color = "rgba(1a1a1aee)"`, `color_inactive = "rgba(1a1a1aee)"`, "dim_inactive = false", "dim_strength = 0.5",
		`active_border = { colors = { "rgba(ff00ffff)", "rgba(00ffffff)" }, angle = 45 }`, `inactive_border = "rgba(595959aa)"`} {
		if !strings.Contains(string(b), w) {
			t.Errorf("base snapshot: missing %q in\n%s", w, b)
		}
	}
	if !strings.Contains(evals[0], "dim_strength = 0.12") {
		t.Errorf("live apply: %q", evals[0])
	}
	// A → B: the base first (dim off again), then B.
	theme = hudTheme
	opts["decoration:dim_inactive"] = `{"bool": true}` // live is themed now: must not be snapshotted
	s.RefreshEffects()
	if !strings.HasPrefix(evals[1], string(b)) || !strings.Contains(evals[1], "range = 22") || strings.Contains(evals[1], "dim_strength = 0.12") {
		t.Errorf("switch: %q", evals[1])
	}
	if b2, _ := os.ReadFile(s.ThemeBase); string(b2) != string(b) {
		t.Errorf("the snapshot must not change while a theme is on")
	}
	m, _ := os.ReadFile(s.HyprFile)
	if strings.Contains(string(m), "dim_inactive") || !strings.Contains(string(m), "desktop theme hud") {
		t.Errorf("managed file after switch:\n%s", m)
	}
	// Off: the base back, the snapshot gone, nothing of the theme in the file.
	theme = nil
	s.RefreshEffects()
	if !strings.HasPrefix(evals[2], string(b)) {
		t.Errorf("off: %q", evals[2])
	}
	if _, err := os.Stat(s.ThemeBase); !os.IsNotExist(err) {
		t.Errorf("snapshot left behind")
	}
	if m, _ := os.ReadFile(s.HyprFile); strings.Contains(string(m), "desktop theme") {
		t.Errorf("managed file after off:\n%s", m)
	}
}

// sway: the theme's border colours live; off puts back the config's (sway's
// defaults for what it doesn't set), once.
func TestWindowThemeSwayLive(t *testing.T) {
	dir := t.TempDir()
	var cmds []string
	theme := neonNoir
	s := &Service{
		Backend: Sway{Run: func(args ...string) ([]byte, error) {
			if len(args) == 2 && args[1] == "get_config" {
				return []byte(`{"config": "set $mod Mod4\nclient.focused   #111111 #222222 #ffffff #333333 #444444\n"}`), nil
			}
			return []byte(`[]`), nil
		}},
		SwayFile: filepath.Join(dir, "ano-managed.conf"),
		Effects:  func() *Effects { return &Effects{Warp: true, Xray: true, Theme: theme} },
		Exec: func(name string, args ...string) error {
			cmds = append(cmds, name+" "+strings.Join(args, " "))
			return nil
		},
	}
	s.RefreshEffects()
	theme = nil
	s.RefreshEffects()
	s.RefreshEffects()
	want := []string{
		"swaymsg client.focused #3d8bffff #111318 #e2e2e9 #3d8bffff #3d8bffff; client.unfocused #111318cc #111318 #e2e2e9 #111318cc #111318cc",
		"swaymsg client.focused #111111 #222222 #ffffff #333333 #444444; client.unfocused #333333 #222222 #888888 #292d2e #222222",
	}
	if strings.Join(cmds, "\n") != strings.Join(want, "\n") {
		t.Errorf("sway live:\n got %q\nwant %q", cmds, want)
	}
}

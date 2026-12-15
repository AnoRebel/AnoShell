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
	if got := hyprWarpLive(&Effects{Warp: true}, true); !strings.Contains(got, "no_warps = false") {
		t.Fatalf("live back on: %q", got)
	}
	if got := hyprWarpLive(&Effects{Warp: true}, false); strings.Contains(got, "no_warps") {
		t.Fatalf("the user's own no_warps must stay: %q", got)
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
	hudTheme = &WindowTheme{ID: "hud", Shadow: "a8c8ff70", Range: 22, Power: 2, Inactive: "00000066"}
	neonNoir = &WindowTheme{ID: "neon-noir", Shadow: "3d8bff80", Range: 26, Power: 2, Inactive: "000000aa", Dim: 0.12,
		Active: []string{"3d8bffff", "ff3df5ff"}, Angle: 135, InactiveBorder: "111318cc", TitleBg: "111318", TitleFg: "e2e2e9"}
)

func TestWindowThemeHyprland(t *testing.T) {
	six := 6
	got := hyprEffects(&Effects{Warp: true, Xray: true, Rounding: &zero, Theme: hudTheme, Themed: true})
	want := "hl.config({ decoration = { rounding = 0 } }) -- appearance.radius windows\n" +
		`hl.config({ decoration = { shadow = { enabled = true, range = 22, render_power = 2, color = "rgba(a8c8ff70)", color_inactive = "rgba(00000066)" } } }) -- desktop theme hud: windows` + "\n"
	if got != want {
		t.Errorf("hud:\n got %q\nwant %q", got, want)
	}
	got = hyprEffects(&Effects{Warp: true, Xray: true, Rounding: &zero, Theme: neonNoir, Themed: true})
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
	got := niriEffects(&Effects{Warp: true, Xray: true, Rounding: &zero, Theme: neonNoir, Themed: true})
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
	got := MangoTheme(&Effects{Rounding: &zero, Theme: neonNoir, Themed: true, ThemeCorners: true})
	for _, s := range []string{"border_radius=0\n", "shadows=1\n", "shadow_only_floating=0\n", "shadows_blur=26\n", "shadows_color=0x3d8bff80\n",
		"focus_color=0x3d8bffff\n", "border_color=0x111318cc\n", "dim_enable=1\n", "dim_unfocused_color=0x0000001f\n", "dim_focused_color=0x00000000\n"} {
		if !strings.Contains(got, s) {
			t.Errorf("mango: missing %q in\n%s", s, got)
		}
	}
	six := 6
	if MangoTheme(nil) != "" || MangoTheme(&Effects{Rounding: &six}) != "" {
		t.Errorf("mango: no theme, no lines")
	}
	// Corners part alone: the rounding only.
	if got := MangoTheme(&Effects{Rounding: &zero, Themed: true, ThemeCorners: true}); !strings.Contains(got, "border_radius=0\n") || strings.Contains(got, "shadows") {
		t.Errorf("mango corners only: %q", got)
	}
	// Corners part off: the user's rounding isn't the theme's to write.
	if got := MangoTheme(&Effects{Rounding: &six, Theme: neonNoir, Themed: true}); strings.Contains(got, "border_radius") {
		t.Errorf("mango corners off: %q", got)
	}
}

func hyprOpts() map[string]string {
	return map[string]string{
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
}

// hyprRig: a Hyprland service whose getoption answers from opts (nil: fails)
// and whose evals are recorded; effects() is what the settings say now.
func hyprRig(t *testing.T, dir string, opts map[string]string, evals *[]string, effects func() *Effects) *Service {
	return &Service{
		Backend: Hyprland{Run: func(args ...string) ([]byte, error) {
			if len(args) == 3 && args[0] == "-j" && args[1] == "getoption" {
				if opts == nil || opts[args[2]] == "ERR" {
					return nil, os.ErrPermission
				}
				return []byte(opts[args[2]]), nil
			}
			return []byte(`[]`), nil
		}},
		HyprFile:  filepath.Join(dir, "ano-managed.lua"),
		ThemeBase: filepath.Join(dir, "base.lua"),
		Effects:   effects,
		Exec: func(name string, args ...string) error {
			*evals = append(*evals, args[len(args)-1])
			return nil
		},
	}
}

// Turning a theme on snapshots what Hyprland had; switching or turning it
// off puts that back first, so nothing of the old theme is left behind.
func TestWindowThemeHyprlandLive(t *testing.T) {
	dir := t.TempDir()
	opts := hyprOpts()
	var evals []string
	theme := neonNoir
	s := hyprRig(t, dir, opts, &evals, func() *Effects {
		if theme == nil {
			return &Effects{Warp: true, Xray: true}
		}
		return &Effects{Warp: true, Xray: true, Rounding: &zero, Theme: theme, Themed: true}
	})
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

// The Corners part alone (Windows off) reaches Hyprland too: its rounding
// is undone when the theme goes.
func TestWindowThemeHyprlandCornersOnly(t *testing.T) {
	dir := t.TempDir()
	var evals []string
	on := true
	s := hyprRig(t, dir, hyprOpts(), &evals, func() *Effects {
		if on {
			return &Effects{Warp: true, Xray: true, Rounding: &zero, Themed: true}
		}
		return &Effects{Warp: true, Xray: true} // the bundled config has no window rounding
	})
	s.RefreshEffects()
	if !strings.Contains(evals[0], "rounding = 0") {
		t.Fatalf("corners on: %q", evals[0])
	}
	on = false
	s.RefreshEffects()
	if !strings.Contains(evals[1], "rounding = 7") || strings.Contains(evals[1], "rounding = 0") {
		t.Errorf("corners off: the config's rounding back: %q", evals[1])
	}
}

// At anod's start: nothing live without a theme or a leftover (the user's own
// cursor:no_warps stays); a leftover snapshot is put back; never no_warps = false.
func TestWindowThemeHyprlandStart(t *testing.T) {
	dir := t.TempDir()
	var evals []string
	s := hyprRig(t, dir, hyprOpts(), &evals, func() *Effects { return &Effects{Warp: true, Xray: true} })
	if err := s.StartEffects(); err != nil || len(evals) != 0 {
		t.Fatalf("start, no theme: %v %q", err, evals)
	}
	if _, err := os.Stat(s.HyprFile); err != nil {
		t.Errorf("start must still write the managed file: %v", err)
	}
	os.WriteFile(s.ThemeBase, []byte("hl.config({ decoration = { rounding = 7 } })\n"), 0o644) // a theme turned off while anod was down
	s.StartEffects()
	if len(evals) != 1 || !strings.Contains(evals[0], "rounding = 7") || strings.Contains(evals[0], "no_warps") {
		t.Errorf("start, leftover: %q", evals)
	}
	if _, err := os.Stat(s.ThemeBase); !os.IsNotExist(err) {
		t.Errorf("leftover snapshot not removed")
	}
	// A theme at start: snapshot, then the theme, without no_warps = false.
	evals = nil
	s.Effects = func() *Effects {
		return &Effects{Warp: true, Xray: true, Rounding: &zero, Theme: hudTheme, Themed: true}
	}
	s.StartEffects()
	if len(evals) != 1 || !strings.Contains(evals[0], "range = 22") || strings.Contains(evals[0], "no_warps") {
		t.Errorf("start, theme: %q", evals)
	}
}

// No snapshot (getoption failed): the theme isn't applied live, since it
// couldn't be undone; the managed file has it for the next reload.
func TestWindowThemeHyprlandNoSnapshot(t *testing.T) {
	dir := t.TempDir()
	var evals []string
	s := hyprRig(t, dir, nil, &evals, func() *Effects {
		return &Effects{Warp: true, Xray: true, Rounding: &zero, Theme: neonNoir, Themed: true}
	})
	s.RefreshEffects()
	if len(evals) != 0 {
		t.Errorf("no snapshot: live %q", evals)
	}
	if m, _ := os.ReadFile(s.HyprFile); !strings.Contains(string(m), "dim_strength = 0.12") {
		t.Errorf("the managed file keeps the theme:\n%s", m)
	}
	evals = nil
	s.StartEffects()
	if len(evals) != 0 {
		t.Errorf("no snapshot at start: %q", evals)
	}
}

// sway: the theme's border colours live; off puts back the config's (sway's
// defaults for what it doesn't set), once; also after an anod restart.
func TestWindowThemeSwayLive(t *testing.T) {
	dir := t.TempDir()
	var cmds []string
	theme := neonNoir
	newService := func() *Service {
		return &Service{
			Backend: Sway{Run: func(args ...string) ([]byte, error) {
				if len(args) == 2 && args[1] == "get_config" {
					return []byte(`{"config": "set $mod Mod4\nclient.focused   #111111 #222222 #ffffff #333333 #444444\n"}`), nil
				}
				return []byte(`[]`), nil
			}},
			SwayFile:  filepath.Join(dir, "ano-managed.conf"),
			ThemeBase: filepath.Join(dir, "base.sway"),
			Effects:   func() *Effects { return &Effects{Warp: true, Xray: true, Theme: theme, Themed: theme != nil} },
			Exec: func(name string, args ...string) error {
				cmds = append(cmds, name+" "+strings.Join(args, " "))
				return nil
			},
		}
	}
	s := newService()
	s.RefreshEffects()
	theme = nil
	s.RefreshEffects()
	s.RefreshEffects()
	on := "swaymsg client.focused #3d8bffff #111318 #e2e2e9 #3d8bffff #3d8bffff; client.unfocused #111318cc #111318 #e2e2e9 #111318cc #111318cc"
	base := "swaymsg client.focused #111111 #222222 #ffffff #333333 #444444; client.unfocused #333333 #222222 #888888 #292d2e #222222"
	if strings.Join(cmds, "\n") != on+"\n"+base {
		t.Errorf("sway live:\n got %q", cmds)
	}
	// Theme on, anod stops, the theme is turned off, anod starts: the base goes back.
	cmds = nil
	theme = neonNoir
	s.RefreshEffects()
	theme = nil
	newService().StartEffects()
	if strings.Join(cmds, "\n") != on+"\n"+base {
		t.Errorf("sway after a restart:\n got %q", cmds)
	}
}

// Umbriel: runtime overrides set while a theme is on; off unsets only what
// anod set (the user's own overrides stay), and nothing at all with no theme.
func TestWindowThemeUmbriel(t *testing.T) {
	dir := t.TempDir()
	var cmds []string
	e := &Effects{}
	s := &Service{Backend: Umbriel{Run: func(...string) ([]byte, error) { return []byte(`{}`), nil }}, Effects: func() *Effects { return e },
		ThemeBase: filepath.Join(dir, "base.umbriel"),
		Exec: func(name string, args ...string) error {
			cmds = append(cmds, name+" "+strings.Join(args, " "))
			return nil
		}}
	s.StartEffects()
	s.RefreshEffects()
	if len(cmds) != 0 {
		t.Fatalf("no theme: nothing to set or unset: %q", cmds)
	}
	e = &Effects{Rounding: &zero, Theme: neonNoir, Themed: true, ThemeCorners: true}
	s.RefreshEffects()
	for _, w := range []string{`umbriel config set colors.border.focused "#3d8bffff"`, `umbriel config set colors.border.unfocused "#111318cc"`,
		`umbriel config set colors.shadow "#3d8bff80"`, "umbriel config set appearance.shadow.enabled true",
		"umbriel config set appearance.shadow.softness 26", "umbriel config set appearance.corner_radius 0"} {
		if !strings.Contains(strings.Join(cmds, "\n"), w) {
			t.Errorf("umbriel on: missing %q in %q", w, cmds)
		}
	}
	// Corners part off: the radius goes back to the user's, the rest stays.
	cmds = nil
	six := 6
	e = &Effects{Rounding: &six, Theme: neonNoir, Themed: true}
	s.RefreshEffects()
	if j := strings.Join(cmds, "\n"); strings.Contains(j, "config set appearance.corner_radius") || !strings.Contains(j, "unset appearance.corner_radius") || strings.Count(j, "unset") != 1 {
		t.Errorf("umbriel corners off: %q", cmds)
	}
	// Off after an anod restart: unsets the five anod set, from the state file.
	cmds = nil
	e = &Effects{}
	s2 := &Service{Backend: s.Backend, Effects: s.Effects, ThemeBase: s.ThemeBase, Exec: s.Exec}
	s2.StartEffects()
	if len(cmds) != 5 || strings.Count(strings.Join(cmds, "\n"), "umbriel config unset ") != 5 {
		t.Errorf("umbriel off: %q", cmds)
	}
	cmds = nil
	s.RefreshEffects()
	if len(cmds) != 0 {
		t.Errorf("umbriel off again: %q", cmds)
	}
}

// sway: no snapshot of the config's colours (get_config failed): the theme
// isn't applied live, the managed file has it.
func TestWindowThemeSwayNoSnapshot(t *testing.T) {
	dir := t.TempDir()
	var cmds []string
	s := &Service{
		Backend: Sway{Run: func(args ...string) ([]byte, error) {
			if len(args) == 2 && args[1] == "get_config" {
				return nil, os.ErrPermission
			}
			return []byte(`[]`), nil
		}},
		SwayFile:  filepath.Join(dir, "ano-managed.conf"),
		ThemeBase: filepath.Join(dir, "base.sway"),
		Effects:   func() *Effects { return &Effects{Warp: true, Xray: true, Theme: neonNoir, Themed: true} },
		Exec:      func(name string, args ...string) error { cmds = append(cmds, name); return nil },
	}
	s.RefreshEffects()
	if len(cmds) != 0 {
		t.Errorf("applied live without a snapshot: %q", cmds)
	}
	if m, _ := os.ReadFile(s.SwayFile); !strings.Contains(string(m), "client.focused #3d8bffff") {
		t.Errorf("managed file:\n%s", m)
	}
}

// Hyprland: a refresh sends no_warps = false only when anod's own file had
// turned warping off; the user's cursor:no_warps is otherwise never touched.
func TestHyprlandWarpOnlyWhatAnodSet(t *testing.T) {
	dir := t.TempDir()
	var evals []string
	warp := true
	six := 6
	s := hyprRig(t, dir, hyprOpts(), &evals, func() *Effects { return &Effects{Warp: warp, Xray: true, Rounding: &six} })
	s.RefreshEffects()
	s.RefreshEffects()
	for _, ev := range evals {
		if strings.Contains(ev, "no_warps") {
			t.Fatalf("warp unchanged: %q", evals)
		}
	}
	evals = nil
	warp = false
	s.RefreshEffects()
	warp = true
	s.RefreshEffects()
	s.RefreshEffects()
	if len(evals) != 3 || !strings.Contains(evals[0], "no_warps = true") || !strings.Contains(evals[1], "no_warps = false") || strings.Contains(evals[2], "no_warps") {
		t.Errorf("warp off, on, unchanged: %q", evals)
	}
	// anod down while cursor.warp went back on: its start says so once.
	evals = nil
	warp = false
	s.RefreshEffects()
	warp = true
	evals = nil
	s.Effects = func() *Effects { return &Effects{Warp: true, Xray: true} }
	s.StartEffects()
	if len(evals) != 1 || !strings.Contains(evals[0], "no_warps = false") {
		t.Errorf("start after warp back on: %q", evals)
	}
}

// Broadsheet's hard offset shadow (window offset/sharp): Hyprland's offset and sharp, niri's
// offset, mango's shadow position; the snapshot takes them when Hyprland reports them as
// vec2/bool and goes on without them when it doesn't (an older Hyprland).
func TestWindowThemeOffsetShadow(t *testing.T) {
	bs := &WindowTheme{ID: "broadsheet", Shadow: "000000a0", Range: 2, Power: 1, Inactive: "00000070", Offset: []int{7, 7}, Sharp: true}
	if got := hyprTheme(bs); !strings.Contains(got, `range = 2, render_power = 1, color = "rgba(000000a0)", color_inactive = "rgba(00000070)", offset = { 7, 7 }, sharp = true }`) {
		t.Errorf("hyprland offset: %q", got)
	}
	if got := hyprTheme(hudTheme); strings.Contains(got, "offset") || strings.Contains(got, "sharp") {
		t.Errorf("hud has no offset: %q", got)
	}
	if got := niriTheme(bs); !strings.Contains(got, "        offset x=7 y=7\n") {
		t.Errorf("niri offset: %q", got)
	}
	if got := MangoTheme(&Effects{Theme: bs, Themed: true}); !strings.Contains(got, "shadows_position_x=7\nshadows_position_y=7\n") {
		t.Errorf("mango offset: %q", got)
	}
	if v, ok := hyprOptionLua([]byte(`{"option": "decoration:shadow:offset", "vec2": [0, 4], "set": true}`)); !ok || v != "{ 0, 4 }" {
		t.Errorf("vec2: %q %v", v, ok)
	}
	dir := t.TempDir()
	opts := hyprOpts()
	opts["decoration:shadow:offset"] = `{"vec2": [0, 4]}`
	opts["decoration:shadow:sharp"] = `{"int": 0}`
	var evals []string
	s := hyprRig(t, dir, opts, &evals, func() *Effects { return &Effects{Warp: true, Xray: true, Theme: bs, Themed: true} })
	if err := s.RefreshEffects(); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(s.ThemeBase)
	for _, w := range []string{"offset = { 0, 4 }", "sharp = 0", "range = 4"} {
		if !strings.Contains(string(b), w) {
			t.Errorf("snapshot: missing %q in\n%s", w, b)
		}
	}
	// Not readable (unparsable, or getoption failing): the rest of the snapshot is kept, and
	// turning the theme off puts Hyprland's defaults back for those two.
	for _, bad := range []string{"", "ERR"} {
		dir = t.TempDir()
		evals = nil
		o := hyprOpts()
		o["decoration:shadow:offset"], o["decoration:shadow:sharp"] = bad, bad
		var theme *WindowTheme = bs
		s = hyprRig(t, dir, o, &evals, func() *Effects {
			if theme == nil {
				return &Effects{Warp: true, Xray: true}
			}
			return &Effects{Warp: true, Xray: true, Theme: theme, Themed: true}
		})
		if err := s.RefreshEffects(); err != nil {
			t.Fatalf("%q: %v", bad, err)
		}
		if b, _ := os.ReadFile(s.ThemeBase); !strings.Contains(string(b), "range = 4") {
			t.Errorf("%q: snapshot lost the rest:\n%s", bad, b)
		}
		theme = nil
		s.RefreshEffects()
		if last := evals[len(evals)-1]; !strings.Contains(last, "offset = { 0, 0 }") || !strings.Contains(last, "sharp = false") {
			t.Errorf("%q: off doesn't put the defaults back: %q", bad, last)
		}
	}
}

// A snapshot kept from before offset/sharp were themed (on disk while an older theme stayed
// on): switching to Broadsheet and off again still puts Hyprland's defaults back.
func TestWindowThemeOldSnapshotOffset(t *testing.T) {
	dir := t.TempDir()
	var evals []string
	bs := &WindowTheme{ID: "broadsheet", Shadow: "000000a0", Range: 2, Power: 1, Offset: []int{7, 7}, Sharp: true}
	theme := bs
	s := hyprRig(t, dir, hyprOpts(), &evals, func() *Effects {
		if theme == nil {
			return &Effects{Warp: true, Xray: true}
		}
		return &Effects{Warp: true, Xray: true, Theme: theme, Themed: true}
	})
	old := "hl.config({ decoration = { shadow = { range = 4 } } })\n"
	if err := os.WriteFile(s.ThemeBase, []byte(old), 0o644); err != nil {
		t.Fatal(err)
	}
	s.RefreshEffects()
	if !strings.Contains(evals[0], "offset = { 7, 7 }") {
		t.Errorf("on: %q", evals[0])
	}
	theme = nil
	s.RefreshEffects()
	last := evals[len(evals)-1]
	if !strings.HasPrefix(last, old) || !strings.Contains(last, "offset = { 0, 0 }") || !strings.Contains(last, "sharp = false") {
		t.Errorf("off: %q", last)
	}
}

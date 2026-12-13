package main

import (
	"os"
	"path/filepath"
	"testing"

	"ano/anod/internal/config"
	"ano/anod/internal/display"
)

// The managed file's Effects with a desktop theme: its window block and its
// Corners part (appearance.radius.levels.windows), from the settings alone.
func TestEffectsFromTheme(t *testing.T) {
	root := t.TempDir()
	d := filepath.Join(root, "hud")
	os.MkdirAll(d, 0o755)
	os.WriteFile(filepath.Join(d, "theme.json"), []byte(`{"name": "HUD",
		"overrides": {"corners": {"appearance.radius.levels.windows": 0}},
		"window": {"range": 22, "power": 2, "glow": "primary", "glowAlpha": "70", "inactive": "00000066"}}`), 0o644)
	dirs := []string{root}
	pal := map[string]string{"primary": "#a8c8ff", "tertiary": "#dcbce0", "background": "#111318"}
	parse := func(s string) map[string]any {
		m, err := config.Parse([]byte(s))
		if err != nil {
			t.Fatal(err)
		}
		return m
	}

	e := effectsFrom(parse(`{"appearance":{"radius":{"levels":{"windows":12}}},"desktopTheme":{"id":"hud"}}`), dirs, pal, nil)
	if e.Rounding == nil || *e.Rounding != 0 || e.Theme == nil || e.Theme.Shadow != "a8c8ff70" {
		t.Fatalf("hud on: %+v %+v", e, e.Theme)
	}
	e = effectsFrom(parse(`{"appearance":{"radius":{"levels":{"windows":12}}},"desktopTheme":{"id":"hud","parts":{"corners":false,"windows":false}}}`), dirs, pal, nil)
	if *e.Rounding != 12 || e.Theme != nil {
		t.Fatalf("parts off: %+v", e)
	}
	e = effectsFrom(parse(`{"appearance":{"radius":{"levels":{"windows":12}}}}`), dirs, pal, nil)
	if *e.Rounding != 12 || e.Theme != nil {
		t.Fatalf("no theme: %+v", e)
	}
	var logged string
	e = effectsFrom(parse(`{"appearance":{"radius":{"levels":{"windows":12}}},"desktopTheme":{"id":"gone"}}`), dirs, pal, func(f string, a ...any) { logged = f })
	if *e.Rounding != 12 || e.Theme != nil || logged == "" {
		t.Fatalf("missing package: %+v, log %q", e, logged)
	}
}

// Themed: an active theme with its Windows or Corners part on.
func TestEffectsThemed(t *testing.T) {
	root := t.TempDir()
	d := filepath.Join(root, "sq")
	os.MkdirAll(d, 0o755)
	os.WriteFile(filepath.Join(d, "theme.json"), []byte(`{"name": "Sq", "window": {"rounding": 0, "range": 5, "power": 1, "shadow": "00000080"}}`), 0o644)
	for _, c := range []struct {
		cfg                     string
		themed, window, corners bool
		rounding                int
	}{
		{`{"desktopTheme":{"id":"sq"}}`, true, true, true, 0},
		{`{"desktopTheme":{"id":"sq","parts":{"windows":false}}}`, true, false, true, 0}, // window.rounding is the Corners part's
		{`{"desktopTheme":{"id":"sq","parts":{"corners":false}},"appearance":{"radius":{"levels":{"windows":9}}}}`, true, true, false, 9},
		{`{"desktopTheme":{"id":"sq","parts":{"corners":false,"windows":false}}}`, false, false, false, -1},
		{`{}`, false, false, false, -1},
	} {
		m, _ := config.Parse([]byte(c.cfg))
		e := effectsFrom(m, []string{root}, nil, nil)
		r := -1
		if e.Rounding != nil {
			r = *e.Rounding
		}
		if e.Themed != c.themed || (e.Theme != nil) != c.window || e.ThemeCorners != c.corners || r != c.rounding {
			t.Errorf("%s: themed %v window %v corners %v rounding %d", c.cfg, e.Themed, e.Theme != nil, e.ThemeCorners, r)
		}
	}
}

// New colours refresh the managed file only while a theme's window styling is on.
func TestRecolorWindows(t *testing.T) {
	n := 0
	refresh := func() error { n++; return nil }
	recolorWindows(func() *display.Effects { return &display.Effects{} }, refresh, t.Logf)
	recolorWindows(func() *display.Effects { return &display.Effects{Themed: true} }, refresh, t.Logf) // corners only: colours don't matter
	recolorWindows(func() *display.Effects { return nil }, refresh, t.Logf)
	if n != 0 {
		t.Fatalf("refreshed without window styling: %d", n)
	}
	recolorWindows(func() *display.Effects { return &display.Effects{Theme: &display.WindowTheme{ID: "x"}} }, refresh, t.Logf)
	if n != 1 {
		t.Fatalf("not refreshed with window styling")
	}
}

package main

import (
	"os"
	"path/filepath"
	"testing"

	"ano/anod/internal/config"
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

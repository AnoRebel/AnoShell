package overrides

import (
	"os"
	"path/filepath"
	"testing"
)

func write(t *testing.T, p, s string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(s), 0o644); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, p string) string {
	t.Helper()
	b, err := os.ReadFile(p)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestEnsure(t *testing.T) {
	cfg, shell := t.TempDir(), t.TempDir()
	tpl := Templates(shell)
	write(t, filepath.Join(tpl, "README.md"), "readme v1")
	write(t, filepath.Join(tpl, "hyprland", "env.lua"), "-- env template")
	write(t, filepath.Join(tpl, "hyprland", "rules.lua"), "-- rules template")
	write(t, filepath.Join(tpl, "hyprland", "keybinds.lua"), "-- keybinds template")
	write(t, filepath.Join(tpl, "niri", "custom.kdl"), "// niri template")
	write(t, filepath.Join(tpl, "sway", "custom.conf"), "# sway template")
	// Before: an edited rules.lua in the checkout, an untouched env.lua, a sway local.conf.
	legacy := filepath.Join(shell, "external", "hyprland", "custom")
	write(t, filepath.Join(legacy, "rules.lua"), "-- my rules")
	write(t, filepath.Join(legacy, "env.lua"), "-- env template")
	write(t, filepath.Join(cfg, "sway", "local.conf"), "# my sway")
	// An override the user already has.
	dir := Dir(cfg)
	write(t, filepath.Join(dir, "hyprland", "keybinds.lua"), "-- my binds")

	res, err := Ensure(cfg, shell)
	if err != nil {
		t.Fatal(err)
	}
	for p, want := range map[string]string{
		"hyprland/rules.lua":    "-- my rules",
		"hyprland/env.lua":      "-- env template",
		"hyprland/keybinds.lua": "-- my binds",
		"niri/custom.kdl":       "// niri template",
		"sway/custom.conf":      "# my sway",
		"README.md":             "readme v1",
	} {
		if got := read(t, filepath.Join(dir, p)); got != want {
			t.Errorf("%s = %q, want %q", p, got, want)
		}
	}
	if len(res.Migrated) != 2 {
		t.Errorf("migrated %v, want rules.lua and sway", res.Migrated)
	}
	if len(res.Created) != 2 {
		t.Errorf("created %v, want env.lua and niri", res.Created)
	}
	if read(t, filepath.Join(legacy, "rules.lua")) != "-- my rules" {
		t.Error("the legacy file changed")
	}

	// Again, with the user's files edited and a newer README: only the README changes.
	write(t, filepath.Join(dir, "niri", "custom.kdl"), "// mine now")
	write(t, filepath.Join(legacy, "rules.lua"), "-- my rules, edited again")
	write(t, filepath.Join(tpl, "README.md"), "readme v2")
	res, err = Ensure(cfg, shell)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.Created)+len(res.Migrated) != 0 {
		t.Errorf("second run did %+v", res)
	}
	if read(t, filepath.Join(dir, "niri", "custom.kdl")) != "// mine now" || read(t, filepath.Join(dir, "hyprland", "rules.lua")) != "-- my rules" {
		t.Error("an existing override was overwritten")
	}
	if read(t, filepath.Join(dir, "README.md")) != "readme v2" {
		t.Error("README not refreshed")
	}

	// A file the user removed comes back from its template (an update that adds a file reaches them too).
	os.Remove(filepath.Join(dir, "niri", "custom.kdl"))
	if res, _ = Ensure(cfg, shell); len(res.Created) != 1 || read(t, filepath.Join(dir, "niri", "custom.kdl")) != "// niri template" {
		t.Errorf("missing file not recreated: %+v", res)
	}
}

func TestEnsureNoTemplates(t *testing.T) {
	cfg := t.TempDir()
	if _, err := Ensure(cfg, t.TempDir()); err == nil {
		t.Error("no error without templates")
	}
	if _, err := os.Stat(Dir(cfg)); err == nil {
		t.Error("created the folder without templates")
	}
}

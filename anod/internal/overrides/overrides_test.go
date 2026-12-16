package overrides

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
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
	cfg, state, shell := t.TempDir(), t.TempDir(), t.TempDir()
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

	res, err := Ensure(cfg, state, shell)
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

	// Again, with files edited, deleted and reset, and a newer README: only the README changes.
	write(t, filepath.Join(dir, "niri", "custom.kdl"), "// mine now")
	write(t, filepath.Join(legacy, "rules.lua"), "-- my rules, edited again")
	os.Remove(filepath.Join(dir, "hyprland", "env.lua"))
	write(t, filepath.Join(dir, "sway", "custom.conf"), "# sway template")
	write(t, filepath.Join(tpl, "README.md"), "readme v2")
	// A later release adds a template: it arrives.
	write(t, filepath.Join(tpl, "mango", "custom.conf"), "# mango template")
	res, err = Ensure(cfg, state, shell)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.Migrated) != 0 || len(res.Created) != 1 || res.Created[0] != filepath.Join("mango", "custom.conf") {
		t.Errorf("second run did %+v, want only the new mango template", res)
	}
	if read(t, filepath.Join(dir, "niri", "custom.kdl")) != "// mine now" || read(t, filepath.Join(dir, "hyprland", "rules.lua")) != "-- my rules" {
		t.Error("an existing override was overwritten")
	}
	if _, err := os.Stat(filepath.Join(dir, "hyprland", "env.lua")); err == nil {
		t.Error("a deleted override came back")
	}
	if read(t, filepath.Join(dir, "sway", "custom.conf")) != "# sway template" {
		t.Error("the old local.conf was copied again")
	}
	if read(t, filepath.Join(dir, "README.md")) != "readme v2" {
		t.Error("README not refreshed")
	}
}

func TestEnsureFromStash(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("no git")
	}
	cfg, state, shell := t.TempDir(), t.TempDir(), t.TempDir()
	git := func(args ...string) {
		t.Helper()
		c := exec.Command("git", append([]string{"-C", shell, "-c", "user.name=t", "-c", "user.email=t@t"}, args...)...)
		if out, err := c.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	git("init", "-q")
	tpl := Templates(shell)
	write(t, filepath.Join(tpl, "hyprland", "rules.lua"), "-- rules template")
	write(t, filepath.Join(tpl, "hyprland", "env.lua"), "-- env template")
	write(t, filepath.Join(shell, LegacyRel("rules.lua")), "-- rules template")
	write(t, filepath.Join(shell, LegacyRel("env.lua")), "-- env template")
	git("add", "-A")
	git("commit", "-qm", "old release")
	// Edited, then stashed by an older `anos setup update --force`; the update then removed custom/.
	write(t, filepath.Join(shell, LegacyRel("rules.lua")), "-- my rules")
	git("stash", "push", "-q", "-m", "anos setup update --force")
	git("rm", "-rq", "external/hyprland/custom")
	git("commit", "-qm", "new release")
	// anod had seeded the template already.
	write(t, filepath.Join(Dir(cfg), "hyprland", "rules.lua"), "-- rules template")

	if e := StashEdits(shell); len(e) != 1 || e[0].Name != "rules.lua" || e[0].Ref != "stash@{0}" {
		t.Fatalf("StashEdits = %+v", e)
	}
	res, err := Ensure(cfg, state, shell)
	if err != nil {
		t.Fatal(err)
	}
	if got := read(t, filepath.Join(Dir(cfg), "hyprland", "rules.lua")); got != "-- my rules" {
		t.Errorf("rules.lua = %q, want the stashed edit", got)
	}
	if len(res.Migrated) != 1 || !strings.Contains(res.Migrated[0], "git stash") {
		t.Errorf("migrated %v", res.Migrated)
	}
	// Once: your later change stays.
	write(t, filepath.Join(Dir(cfg), "hyprland", "rules.lua"), "-- rules template")
	if res, _ := Ensure(cfg, state, shell); len(res.Migrated) != 0 {
		t.Errorf("migrated again: %v", res.Migrated)
	}
}

func TestEnsureNoTemplates(t *testing.T) {
	cfg := t.TempDir()
	if _, err := Ensure(cfg, t.TempDir(), t.TempDir()); err == nil {
		t.Error("no error without templates")
	}
	if _, err := os.Stat(Dir(cfg)); err == nil {
		t.Error("created the folder without templates")
	}
}

// A stash made for something else, on a release whose custom/ files were an
// older template: nothing in it was edited, so nothing is copied.
func TestStashUneditedOldTemplate(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("no git")
	}
	cfg, state, shell := t.TempDir(), t.TempDir(), t.TempDir()
	git := func(args ...string) {
		t.Helper()
		c := exec.Command("git", append([]string{"-C", shell, "-c", "user.name=t", "-c", "user.email=t@t"}, args...)...)
		if out, err := c.CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	git("init", "-q")
	write(t, filepath.Join(shell, LegacyRel("rules.lua")), "-- rules template, older")
	write(t, filepath.Join(shell, "other.txt"), "a")
	git("add", "-A")
	git("commit", "-qm", "old release")
	write(t, filepath.Join(shell, "other.txt"), "b")
	git("stash", "push", "-q", "-m", "something else")
	write(t, filepath.Join(Templates(shell), "hyprland", "rules.lua"), "-- rules template")

	if e := StashEdits(shell); len(e) != 0 {
		t.Fatalf("StashEdits = %+v, want none", e)
	}
	res, err := Ensure(cfg, state, shell)
	if err != nil || len(res.Migrated) != 0 {
		t.Fatalf("migrated %v (%v)", res.Migrated, err)
	}
	if got := read(t, filepath.Join(Dir(cfg), "hyprland", "rules.lua")); got != "-- rules template" {
		t.Errorf("rules.lua = %q, want the current template", got)
	}
}

func TestStampError(t *testing.T) {
	cfg, shell := t.TempDir(), t.TempDir()
	write(t, filepath.Join(Templates(shell), "niri", "custom.kdl"), "x")
	notDir := filepath.Join(t.TempDir(), "file")
	write(t, notDir, "")
	res, err := Ensure(cfg, notDir, shell)
	if err != nil || res.StampErr == nil {
		t.Fatalf("Ensure: %v, StampErr %v; want a StampErr", err, res.StampErr)
	}
	var logged []string
	Report(res, err, func(f string, a ...any) { logged = append(logged, f) })
	if len(logged) == 0 || !strings.Contains(logged[0], "can't record") {
		t.Errorf("logged %v", logged)
	}
}

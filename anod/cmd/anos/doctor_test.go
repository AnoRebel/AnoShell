package main

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"ano/anod/internal/config"
)

// The feature table must only gate on keys that exist and are bools (path=value: strings).
func TestFeatureKeysExistInSchema(t *testing.T) {
	s, err := config.LoadSchema()
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range features {
		if f.When == "" {
			continue
		}
		for _, k := range strings.Split(f.When, "|") {
			want := "bool"
			if key, _, ok := strings.Cut(k, "="); ok {
				k, want = key, "string"
			}
			if typ, ok := s.Leaves[k]; !ok || typ != want {
				t.Errorf("%s: %q is %q in the schema, want %s", f.Name, k, typ, want)
			}
		}
	}
}

func TestDoctorFailsWithoutRequiredDeps(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	failed := false
	for _, c := range runChecks() {
		if c.Name == "required: qs" && c.Level == "fail" {
			failed = true
		}
	}
	if !failed {
		t.Error("missing qs not reported as a failure")
	}
}

func TestAnyBoolValue(t *testing.T) {
	m := map[string]any{"lock": map[string]any{"locker": "shell"}, "pet": map[string]any{"sound": true}}
	if !anyBool(m, "lock.locker=shell") || anyBool(m, "lock.locker=external") {
		t.Fatal("path=value compares the string")
	}
	if !anyBool(m, "lock.locker=external|pet.sound") || anyBool(m, "lock.missing=shell") {
		t.Fatal("alternatives and missing keys")
	}
}

func TestDoctorReportsGameFile(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	find := func() check {
		for _, c := range runChecks() {
			if c.Name == "game" {
				return c
			}
		}
		t.Fatal("no game row")
		return check{}
	}
	if c := find(); c.Level != "warn" || !strings.Contains(c.Msg, "no progress yet") {
		t.Errorf("absent: %+v", c)
	}
	p := filepath.Join(os.Getenv("XDG_STATE_HOME"), "anoshell", "game.json")
	os.MkdirAll(filepath.Dir(p), 0o755)
	os.WriteFile(p, []byte(`{"xp":120}`), 0o644)
	if c := find(); c.Level != "ok" || !strings.Contains(c.Msg, "level 2, 120 XP") {
		t.Errorf("present: %+v", c)
	}
	os.WriteFile(p, []byte(`{nope`), 0o644)
	if c := find(); c.Level != "warn" {
		t.Errorf("corrupt: %+v", c)
	}
}

// busctl answers logind's CanHibernate for power menu packages.
func TestDoctorReportsBusctl(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	row := func() check {
		for _, c := range runChecks() {
			if c.Name == "power menu: busctl" {
				return c
			}
		}
		return check{}
	}
	t.Setenv("PATH", t.TempDir())
	if c := row(); c.Level != "warn" || !strings.Contains(c.Msg, "hibernate can't be offered in power menu packages") {
		t.Fatalf("missing busctl: %+v", c)
	}
	bin := t.TempDir()
	os.WriteFile(filepath.Join(bin, "busctl"), []byte("#!/bin/sh\n"), 0o755)
	t.Setenv("PATH", bin)
	if c := row(); c.Level != "ok" {
		t.Fatalf("busctl found: %+v", c)
	}
}

// Optional lock screen fonts (the ones packages can't bundle): info (not warn: only one lock
// screen uses each) when fontconfig doesn't list them; bundled ones get no row.
func TestDoctorReportsLockFonts(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	rows := func() []check { return runChecks() }
	row := func(name string) check {
		for _, c := range rows() {
			if c.Name == name {
				return c
			}
		}
		return check{}
	}
	bin := t.TempDir()
	t.Setenv("PATH", bin)
	if c := row("font: ESPACION"); c.Level != "info" {
		t.Fatalf("no fc-list: %+v", c)
	}
	// An fc-list that knows only ESPACION and Electroharmonix.
	os.WriteFile(filepath.Join(bin, "fc-list"), []byte("#!/bin/sh\ncase \"$1\" in *ESPACION*|*Electroharmonix*) echo x;; esac\n"), 0o755)
	if c := row("font: ESPACION"); c.Level != "ok" {
		t.Fatalf("installed: %+v", c)
	}
	if c := row("fonts: lock screen Black ICE (cyberpunk)"); c.Level != "info" || !strings.Contains(c.Msg, "KogniGear") || strings.Contains(c.Msg, "Electroharmonix") {
		t.Fatalf("set missing: %+v", c)
	}
	if c := row("fonts: desktop theme Neon Noir (neon-noir)"); c.Level != "info" || !strings.Contains(c.Msg, "KogniGear") || strings.Contains(c.Msg, "Electroharmonix") {
		t.Fatalf("theme set missing: %+v", c)
	}
	// The launcher faces' system CJK fonts: info naming the font when missing, ok when installed.
	for name, font := range map[string]string{"launcher face Neon (neon)": "Noto Sans CJK JP", "launcher face Ensō (enso)": "Noto Serif CJK JP", "launcher face Luopan (luopan)": "Noto Serif CJK SC"} {
		if c := row("fonts: " + name); c.Level != "info" || !strings.Contains(c.Msg, font) {
			t.Fatalf("face font missing: %+v", c)
		}
	}
	os.WriteFile(filepath.Join(bin, "fc-list"), []byte("#!/bin/sh\ncase \"$1\" in *Electroharmonix*|*CJK*) echo x;; esac\n"), 0o755)
	if c := row("fonts: launcher face Luopan (luopan)"); c.Level != "ok" {
		t.Fatalf("face font installed: %+v", c)
	}
	if c := row("font: ESPACION"); c.Level != "info" || !strings.Contains(c.Msg, "Astral") {
		t.Fatalf("missing: %+v", c)
	}
	// Fonts the packages bundle aren't checked.
	for _, c := range rows() {
		for _, f := range []string{"Noto Serif JP", "Adwaita", "Iosevka", "Cinzel", "Poiret One", "Stardos Stencil", "JetBrains"} {
			if strings.Contains(c.Name, f) || strings.Contains(c.Msg, f) {
				t.Fatalf("bundled font %s still checked: %+v", f, c)
			}
		}
	}
}

// Each configured ACP agent's program is checked; presets on PATH are listed.
func TestDoctorReportsAgents(t *testing.T) {
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	cfg := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", cfg)
	os.MkdirAll(filepath.Join(cfg, "anoshell"), 0o755)
	os.WriteFile(filepath.Join(cfg, "anoshell", "config.json"), []byte(`{"ai":{"harnesses":[{"id":"mine","name":"Mine","command":"my-agent --acp"}]}}`), 0o644)
	bin := t.TempDir()
	os.WriteFile(filepath.Join(bin, "codex-acp"), []byte("#!/bin/sh\n"), 0o755)
	t.Setenv("PATH", bin)
	rows := map[string]check{}
	for _, c := range runChecks() {
		rows[c.Name] = c
	}
	if c := rows["AI sidebar agent: Mine"]; c.Level != "warn" || !strings.Contains(c.Msg, "my-agent not found") {
		t.Fatalf("missing agent: %+v", c)
	}
	if c := rows["AI sidebar agents on PATH"]; c.Level != "info" || c.Msg != "Codex (codex-acp)" {
		t.Fatalf("presets: %+v", c)
	}
	os.WriteFile(filepath.Join(bin, "my-agent"), []byte("#!/bin/sh\n"), 0o755)
	for _, c := range runChecks() {
		if c.Name == "AI sidebar agent: Mine" && c.Level != "ok" {
			t.Fatalf("found agent: %+v", c)
		}
	}
}

func TestStaticELF(t *testing.T) {
	if staticELF("/usr/bin/true") { // dynamically linked on every distro AnoShell targets
		t.Error("/usr/bin/true seen as static")
	}
}

// With anod running: it answers, providers without a key are named (never a key), pi's version.
func TestAIDaemonChecks(t *testing.T) {
	rows := func(c []check) map[string]check {
		m := map[string]check{}
		for _, x := range c {
			m[x.Name] = x
		}
		return m
	}
	down := rows(aiDaemonChecks(func(string) (json.RawMessage, error) { return nil, errors.New("unknown method") }))
	if c := down["AI sidebar (anod)"]; c.Level != "warn" {
		t.Fatalf("not answering: %+v", c)
	}
	r := rows(aiDaemonChecks(func(m string) (json.RawMessage, error) {
		if m == "ai.status" {
			return json.RawMessage(`{"pi":{"found":true,"path":"/usr/bin/pi","version":"0.9.1"}}`), nil
		}
		return json.RawMessage(`[{"id":"openai","name":"OpenAI","configured":true,"hasKey":false},
			{"id":"groq","name":"Groq","configured":false,"hasKey":false},
			{"id":"ollama","name":"Ollama","configured":true,"hasKey":true}]`), nil
	}))
	if c := r["AI sidebar (anod)"]; c.Level != "ok" {
		t.Fatalf("answering: %+v", c)
	}
	if c := r["AI sidebar: provider keys"]; c.Level != "warn" || !strings.Contains(c.Msg, "no key set for OpenAI (") {
		t.Fatalf("keys: %+v", c)
	}
	if c := r["AI sidebar: pi"]; c.Level != "ok" || c.Msg != "/usr/bin/pi (0.9.1)" {
		t.Fatalf("pi: %+v", c)
	}
	r = rows(aiDaemonChecks(func(m string) (json.RawMessage, error) {
		if m == "ai.status" {
			return json.RawMessage(`{"pi":{"found":false}}`), nil
		}
		return json.RawMessage(`[{"name":"Ollama","configured":true,"hasKey":true}]`), nil
	}))
	if _, ok := r["AI sidebar: provider keys"]; ok {
		t.Fatal("keys row with every key set")
	}
	if _, ok := r["AI sidebar: pi"]; ok {
		t.Fatal("pi row without pi (the features table reports it)")
	}
}

func TestOverridesChecks(t *testing.T) {
	home, shell := t.TempDir(), t.TempDir()
	t.Setenv("HOME", home)
	cfg := filepath.Join(home, ".config")
	tpl := filepath.Join(shell, "external", "templates", "hyprland")
	legacy := filepath.Join(shell, "external", "hyprland", "custom")
	for _, d := range []string{tpl, legacy, filepath.Join(cfg, "anoshell", "compositors", "niri")} {
		os.MkdirAll(d, 0o755)
	}
	os.WriteFile(filepath.Join(tpl, "env.lua"), []byte("t"), 0o644)
	os.WriteFile(filepath.Join(legacy, "env.lua"), []byte("t"), 0o644)
	c := overridesChecks(cfg, shell)
	if len(c) != 1 || c[0].Level != "info" {
		t.Fatalf("empty, unedited: %+v", c)
	}
	os.WriteFile(filepath.Join(cfg, "anoshell", "compositors", "niri", "custom.kdl"), nil, 0o644)
	os.WriteFile(filepath.Join(legacy, "env.lua"), []byte("mine"), 0o644)
	c = overridesChecks(cfg, shell)
	if len(c) != 2 || c[0].Level != "ok" || !strings.Contains(c[0].Msg, "niri/custom.kdl") || c[1].Level != "warn" || !strings.Contains(c[1].Msg, "env.lua") {
		t.Fatalf("with a file and a legacy edit: %+v", c)
	}
}

func TestOverridesChecksMovedConfig(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	c := overridesChecks(t.TempDir(), t.TempDir())
	if len(c) != 2 || c[1].Name != "mango additions" {
		t.Fatalf("XDG_CONFIG_HOME away from ~/.config: %+v", c)
	}
}

// A stash that didn't touch custom/ (its files are the stash base's, an older
// template) is no legacy edit.
func TestOverridesChecksStashUnedited(t *testing.T) {
	if !have("git") {
		t.Skip("no git")
	}
	home, shell := t.TempDir(), t.TempDir()
	t.Setenv("HOME", home)
	git := func(args ...string) {
		t.Helper()
		if out, err := exec.Command("git", append([]string{"-C", shell, "-c", "user.name=t", "-c", "user.email=t@t"}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	git("init", "-q")
	os.MkdirAll(filepath.Join(shell, "external", "hyprland", "custom"), 0o755)
	os.WriteFile(filepath.Join(shell, "external", "hyprland", "custom", "rules.lua"), []byte("-- older template"), 0o644)
	os.WriteFile(filepath.Join(shell, "other.txt"), []byte("a"), 0o644)
	git("add", "-A")
	git("commit", "-qm", "old")
	os.WriteFile(filepath.Join(shell, "other.txt"), []byte("b"), 0o644)
	git("stash", "push", "-q", "-m", "x")
	os.MkdirAll(filepath.Join(shell, "external", "templates", "hyprland"), 0o755)
	os.WriteFile(filepath.Join(shell, "external", "templates", "hyprland", "rules.lua"), []byte("-- template"), 0o644)
	for _, c := range overridesChecks(filepath.Join(home, ".config"), shell) {
		if c.Level == "warn" {
			t.Errorf("unexpected warning: %+v", c)
		}
	}
}

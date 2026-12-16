package main

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestTerminalArgs(t *testing.T) {
	cat, err := loadCatalog("../../..")
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		term string
		in   []string
		want []string
	}{
		{"kitty", []string{"-e", "btop"}, []string{"btop"}},
		{"/usr/bin/foot", []string{"-e", "ssh", "host"}, []string{"ssh", "host"}},
		{"ghostty", []string{"-e", "btop"}, []string{"-e", "btop"}},
		{"wezterm", []string{"-e", "btop"}, []string{"start", "--", "btop"}},
		{"gnome-terminal", []string{"-e", "btop"}, []string{"--", "btop"}},
		{"unknown-term", []string{"-e", "btop"}, []string{"-e", "btop"}},
		{"kitty", []string{"~/Downloads"}, []string{"~/Downloads"}},
	} {
		if got := terminalArgs(c.term, c.in, cat); !reflect.DeepEqual(got, c.want) {
			t.Errorf("%s %v = %v, want %v", c.term, c.in, got, c.want)
		}
	}
}

func TestLauncherArgv(t *testing.T) {
	home, _ := os.UserHomeDir()
	t.Setenv("ANO_TEST_DIR", "/opt/x")
	cases := []struct {
		m    map[string]any
		want string
	}{
		{map[string]any{}, "qs -c ano ipc call search toggle"},
		{map[string]any{"apps": map[string]any{"launcher": "custom", "launcherCommand": "  "}}, "qs -c ano ipc call search toggle"},
		{map[string]any{"apps": map[string]any{"launcher": "anoshell", "launcherCommand": "rofi -show drun"}}, "qs -c ano ipc call search toggle"},
		{map[string]any{"apps": map[string]any{"launcher": "custom", "launcherCommand": "~/.config/rofi/scripts/launcher.sh --x"}}, home + "/.config/rofi/scripts/launcher.sh --x"},
		{map[string]any{"apps": map[string]any{"launcher": "custom", "launcherCommand": "$ANO_TEST_DIR/run; rm -rf ~"}}, "/opt/x/run; rm -rf " + home},
	}
	for _, c := range cases {
		if got := strings.Join(launcherArgv(c.m), " "); got != c.want {
			t.Errorf("%v: got %q want %q", c.m, got, c.want)
		}
	}
}

func TestOwnFiles(t *testing.T) {
	cfg, shell := t.TempDir(), t.TempDir()
	os.MkdirAll(filepath.Join(shell, "external", "niri"), 0o755)
	os.WriteFile(filepath.Join(shell, "external", "niri", "ano.kdl"), nil, 0o644)
	os.MkdirAll(filepath.Join(cfg, "niri"), 0o755)
	main := filepath.Join(cfg, "niri", "config.kdl")
	os.Symlink(filepath.Join(shell, "external", "niri", "ano.kdl"), main)
	if got := ownFiles("niri", main, cfg, shell); got != nil {
		t.Errorf("no own files yet: %v", got)
	}
	own := filepath.Join(cfg, "anoshell", "compositors", "niri", "custom.kdl")
	os.MkdirAll(filepath.Dir(own), 0o755)
	os.WriteFile(own, nil, 0o644)
	if got := ownFiles("niri", main, cfg, shell); len(got) != 1 || got[0] != own {
		t.Errorf("bundled config: %v, want %s", got, own)
	}
	os.Remove(main)
	os.WriteFile(main, nil, 0o644) // a config of the user's own
	if got := ownFiles("niri", main, cfg, shell); got != nil {
		t.Errorf("own config: %v, want nil (open it)", got)
	}
}

func TestRunMissingProgram(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	if runCmd([]string{"no-such-program-ano"}) != 1 {
		t.Error("a missing program didn't fail")
	}
}

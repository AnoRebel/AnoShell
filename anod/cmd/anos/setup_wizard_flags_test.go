package main

import (
	"slices"
	"testing"
)

// The wizard says yes or no to every question install.sh would otherwise ask.
func TestWizardFlagsAnswerEveryQuestion(t *testing.T) {
	w := newWizard("install", "stable", "")
	for i, o := range w.opts {
		w.opts[i].on = o.value == "service"
	}
	f := w.flags()
	for _, want := range []string{"--no-deps", "--no-recommended", "--service", "--no-compositor"} {
		if !slices.Contains(f, want) {
			t.Errorf("flags %v lack %s", f, want)
		}
	}
}

func TestCmdlineRuns(t *testing.T) {
	for _, c := range []struct {
		argv []string
		name string
		want bool
	}{
		{[]string{"/usr/bin/mako"}, "mako", true},
		{[]string{"nvim", "/home/u/.config/mako/config"}, "mako", false},
		{[]string{"makoctl", "dismiss"}, "mako", false},
		{[]string{"bash", "/home/u/bin/awww_randomize_multi.sh"}, "awww_randomize", true},
		{[]string{"/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"}, "polkit-gnome-authentication-agent", true},
	} {
		if got := cmdlineRuns(c.argv, c.name); got != c.want {
			t.Errorf("cmdlineRuns(%v, %q) = %v", c.argv, c.name, got)
		}
	}
}

func TestRunConfigPrints(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", d)
	t.Setenv("EDITOR", "")
	t.Setenv("SWAYSOCK", "/x")
	t.Setenv("XDG_CURRENT_DESKTOP", "sway")
	for _, k := range []string{"HYPRLAND_INSTANCE_SIGNATURE", "NIRI_SOCKET", "MANGO_INSTANCE_SIGNATURE", "LABWC_PID", "UMBRIEL_SOCKET"} {
		t.Setenv(k, "")
	}
	if got := sessionConfig("sway", d); got != d+"/sway/config" {
		t.Errorf("sessionConfig = %q", got)
	}
	if sessionConfig("", d) != "" {
		t.Error("unknown compositor gave a path")
	}
}

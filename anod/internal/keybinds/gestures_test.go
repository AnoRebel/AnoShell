package keybinds

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var testGestures = []Gesture{
	{Fingers: 3, Direction: "horizontal", Action: "gesture.workspaces"},
	{Fingers: 4, Direction: "up", Action: "gesture.overview"},
	{Fingers: 4, Direction: "in", Action: "exec", Args: []string{`notify-send "a; b"`}},
	{Fingers: 4, Direction: "down", Action: "none"},
	{Fingers: 3, Direction: "up", Action: "window.close"},
	{Fingers: 5, Direction: "any", Action: "gesture.move"},
}

func wantAll(t *testing.T, name, got string, want ...string) {
	t.Helper()
	for _, w := range want {
		if !strings.Contains(got, w) {
			t.Errorf("%s: missing %q in\n%s", name, w, got)
		}
	}
}

func TestGestureRendering(t *testing.T) {
	for _, g := range testGestures {
		if err := CheckGesture(g); err != nil {
			t.Errorf("%+v: %v", g, err)
		}
	}
	h := HyprlandGestures(testGestures, "")
	wantAll(t, "hyprland", h,
		`free(3, { "left", "right", "horizontal", "swipe" })`+"\n"+`hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })`,
		`hl.gesture({ fingers = 4, direction = "up", action = function() hl.dispatch(hl.dsp.exec_cmd("qs -c ano ipc call anoview toggle")) end })`,
		`hl.gesture({ fingers = 4, direction = "pinchin", action = function() hl.dispatch(hl.dsp.exec_cmd("notify-send \"a; b\"")) end })`,
		`hl.gesture({ fingers = 5, direction = "swipe", action = "move" })`)
	if strings.Contains(h, `direction = "down"`) {
		t.Error("hyprland: \"none\" should only unset")
	}
	s := SwayGestures(testGestures)
	wantAll(t, "sway", s, "bindgesture swipe:3:left workspace next_on_output\n", "bindgesture swipe:3:right workspace prev_on_output\n",
		`bindgesture pinch:4:inward exec "notify-send \"a; b\""`+"\n", "bindgesture swipe:4:down nop\n", "bindgesture swipe:3:up kill\n")
	if strings.Contains(s, ":5:") {
		t.Error("sway can't move a window with a gesture")
	}
	if err := validateSway(s); err != nil {
		t.Error(err)
	}
	m := MangoGestures(testGestures)
	wantAll(t, "mango", m, "gesturebind=none,left,3,viewnext_have_client\n", "gesturebind=none,inward,4,spawn_shell,notify-send", "gesturebind=none,left,4,viewnext_have_client\n")
	for _, gone := range []string{"focusdir", "leaveoverview", ",enteroverview"} { // replaced ones don't run too
		if strings.Contains(m, gone) {
			t.Errorf("mango: %q should be replaced in\n%s", gone, m)
		}
	}
	wantAll(t, "umbriel", UmbrielGestures(testGestures), "[input.touchpad.gestures.three_finger]\nleft = \"workspaces\"\nright = \"workspaces\"\n",
		"[input.touchpad.gestures.four_finger]\nup = \"overview\"\ndown = \"none\"\n")
}

func TestSetGesture(t *testing.T) {
	gs, _ := SetGesture(nil, testGestures[0], nil, false)
	left := Gesture{Fingers: 3, Direction: "left", Action: "window.close"}
	var ce *GestureConflict
	if _, err := SetGesture(gs, left, nil, false); !errors.As(err, &ce) {
		t.Fatalf("overlap: %v", err)
	}
	if got, err := SetGesture(gs, left, nil, true); err != nil || len(got) != 1 || got[0].Direction != "left" {
		t.Fatalf("replace: %v %v", got, err)
	}
	if got, err := SetGesture(gs, left, &testGestures[0], false); err != nil || len(got) != 1 {
		t.Fatalf("edit: %v %v", got, err)
	}
	for _, bad := range []Gesture{
		{Fingers: 2, Direction: "left", Action: "none"}, {Fingers: 3, Direction: "sideways", Action: "none"}, {Fingers: 3, Direction: "left", Action: "hyprland", Args: []string{"x"}},
		{Fingers: 3, Direction: "left", Action: "gesture.workspaces"}, {Fingers: 3, Direction: "left", Action: "exec", Args: []string{"a\nb"}},
		{Fingers: 3, Direction: "left", Action: "shell", Args: []string{"x", "$(reboot)"}}, {Fingers: 3, Direction: "left", Action: "workspace.relative", Args: []string{`1" })`}},
	} {
		if CheckGesture(bad) == nil {
			t.Errorf("accepted %+v", bad)
		}
	}
}

func TestConfigGestures(t *testing.T) {
	c := t.TempDir()
	own := filepath.Join(c, "anoshell", "compositors", "hyprland")
	os.MkdirAll(own, 0o755)
	p := Paths{Overrides: filepath.Join(c, "anoshell", "keybinds.json"), HyprMain: filepath.Join(c, "hyprland.lua"), UmbrielMain: filepath.Join(c, "none")}
	os.WriteFile(p.HyprMain, []byte("hl.gesture({ fingers = 3, direction = \"swipe\", action = \"move\" })\n-- hl.gesture({ fingers = 5, direction = \"up\", action = \"close\" })\nhl.gesture({\n\tfingers = 4,\n\tdirection = \"up\",\n\taction = function()\n\tend,\n})\n"), 0o644)
	os.WriteFile(filepath.Join(own, "general.lua"), []byte("hl.gesture({ fingers = 3, direction = \"swipe\", action = \"unset\" })\nhl.gesture({ fingers = 3, direction = \"horizontal\", action = \"workspace\" })\n"), 0o644)
	got := ConfigGestures(p, "hyprland")
	if len(got) != 2 || got[0].Direction != "up" || got[0].Text != "A Lua function" || got[1].Direction != "horizontal" || got[1].File != "general.lua" {
		t.Errorf("hyprland: %+v", got)
	}
	if got := ConfigGestures(p, "umbriel"); len(got) != 6 {
		t.Errorf("umbriel defaults: %+v", got)
	}
}

// Nothing is written until a gesture is set; removing the last one clears the file.
func TestEnsureGestures(t *testing.T) {
	c := t.TempDir()
	p := Paths{Gestures: filepath.Join(c, "gestures.json"), HyprGestures: filepath.Join(c, "g.lua")}
	if wrote, err := EnsureGestures(p, ""); wrote || err != nil {
		t.Fatal(wrote, err)
	}
	SaveGestures(p.Gestures, testGestures[:1])
	if wrote, err := EnsureGestures(p, ""); !wrote || err != nil {
		t.Fatal(wrote, err)
	}
	SaveGestures(p.Gestures, nil)
	EnsureGestures(p, "")
	if b, _ := os.ReadFile(p.HyprGestures); strings.Contains(string(b), "hl.gesture({ fingers = 3") {
		t.Errorf("not cleared:\n%s", b)
	}
}

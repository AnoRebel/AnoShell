package keybinds

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// The bundled sway/mango bind files are the defaults rendered: regenerate with
// ANO_UPDATE_BINDS=1 go test ./internal/keybinds -run TestBundledTilingBinds.
func TestBundledTilingBinds(t *testing.T) {
	d, err := LoadDefaults()
	if err != nil {
		t.Fatal(err)
	}
	binds := Effective(d, Overrides{})
	// labwc: the marked block inside the bundled rc.xml.
	rc := "../../../external/labwc/rc.xml"
	if src, err := os.ReadFile(rc); err == nil {
		const begin, end = "    <!-- AnoShell's shared binds: generated from the defaults (anod/internal/keybinds); edit there -->\n", "    <!-- end of shared binds -->\n"
		s := string(src)
		i, j := strings.Index(s, begin), strings.Index(s, end)
		if i < 0 || j < i {
			t.Fatalf("rc.xml: shared-binds markers missing")
		}
		want := s[:i+len(begin)] + LabwcXML(binds) + s[j:]
		if os.Getenv("ANO_UPDATE_BINDS") == "1" {
			os.WriteFile(rc, []byte(want), 0o644)
		} else if want != s {
			t.Errorf("rc.xml shared binds are out of date: run ANO_UPDATE_BINDS=1 go test ./internal/keybinds -run TestBundledTilingBinds")
		}
	}
	for _, c := range []struct{ path, text string }{
		{"../../../external/hyprland/ano-binds.lua", HyprlandLua(binds, d.Helpers)},
		{"../../../external/niri/ano-binds.kdl", NiriKDL(binds)},
		{"../../../external/sway/ano-binds.conf", SwayConf(binds)},
		{"../../../external/mango/ano-binds.conf", MangoConf(binds) + MangoGestures(nil)},
		{"../../../external/umbriel/ano-binds.toml", UmbrielTOML(binds)},
	} {
		if os.Getenv("ANO_UPDATE_BINDS") == "1" {
			if err := os.WriteFile(c.path, []byte(c.text), 0o644); err != nil {
				t.Fatal(err)
			}
			continue
		}
		old, err := os.ReadFile(c.path)
		if err != nil || string(old) != c.text {
			t.Errorf("%s is out of date: run ANO_UPDATE_BINDS=1 go test ./internal/keybinds -run TestBundledTilingBinds", filepath.Base(c.path))
		}
	}
}

func TestSwayMangoLines(t *testing.T) {
	binds := []Bind{
		{Chord: "Super+Q", Action: "window.close"},
		{Chord: "Super+Shift+Comma", Action: "shell", Args: []string{"settings", "toggle"}},
		{Chord: "Super+Return", Action: "exec", Args: []string{`foot -e sh -c "a; b"`}},
		{Chord: "Super+3", Action: "window.toWorkspace", Args: []string{"3"}},
		{Chord: "Super+Alt+3", Action: "window.toWorkspaceSilent", Args: []string{"3"}},
		{Chord: "Super+WheelScrollDown", Action: "workspace.relative", Args: []string{"e+1"}},
		{Chord: "Super+V", Action: "hyprland", Args: []string{"hl.dsp.window.pseudo()"}},
		{Chord: "Super+Q", Action: "window.float"}, // second bind on a chord: first wins
	}
	sway := SwayConf(binds)
	for _, want := range []string{
		"bindsym Mod4+q kill\n",
		`bindsym Mod4+Shift+comma exec "qs -c ano ipc call settings toggle"` + "\n",
		`bindsym Mod4+Return exec "foot -e sh -c \"a; b\""` + "\n",
		"bindsym Mod4+3 move container to workspace number 3; workspace number 3\n",
	} {
		if !strings.Contains(sway, want) {
			t.Errorf("sway: missing %q in\n%s", want, sway)
		}
	}
	if strings.Contains(sway, "Wheel") || strings.Contains(sway, "pseudo") || strings.Count(sway, "Mod4+q ") != 1 {
		t.Errorf("sway: pointer, native or duplicate bind rendered:\n%s", sway)
	}
	mango := MangoConf(binds)
	for _, want := range []string{"bind=SUPER,q,killclient,\n", "bind=SUPER+SHIFT,comma,spawn_shell,qs -c ano ipc call settings toggle\n", "bind=SUPER,3,tag,3,0\n", "bind=SUPER+ALT,3,tagsilent,3\n"} {
		if !strings.Contains(mango, want) {
			t.Errorf("mango: missing %q in\n%s", want, mango)
		}
	}
	// sway itself accepts the file, when sway is installed.
	if _, err := exec.LookPath("sway"); err == nil {
		f := filepath.Join(t.TempDir(), "config")
		os.WriteFile(f, []byte(sway), 0o644)
		// Headless, as check-compositor-configs.sh runs it: else sway tries to take the seat.
		c := exec.Command("sway", "-C", "-c", f)
		c.Env = append(os.Environ(), "WLR_BACKENDS=headless", "WLR_RENDERER=pixman", "WLR_LIBINPUT_NO_DEVICES=1", "XDG_RUNTIME_DIR="+t.TempDir())
		if out, err := c.CombinedOutput(); err != nil {
			t.Errorf("sway -C rejects the binds: %v\n%s", err, out)
		}
	}
	umb := UmbrielTOML(binds)
	for _, want := range []string{`"Mod+Q" = { action = "window-close", repeat = false }`, `"Mod+3" = { action = "window-move-to-workspace --index 3", repeat = false }`, `"Mod+Return" = { action = "spawn foot -e sh -c \"a; b\"", repeat = false }`} {
		if !strings.Contains(umb, want) {
			t.Errorf("umbriel: missing %s in\n%s", want, umb)
		}
	}
}

// Pause collapses into Play only when both do the same, in any order.
func TestMangoPauseCollapse(t *testing.T) {
	play := Bind{Chord: "XF86AudioPlay", Action: "exec", Args: []string{"playerctl play-pause"}}
	same := Bind{Chord: "XF86AudioPause", Action: "exec", Args: []string{"playerctl play-pause"}}
	other := Bind{Chord: "XF86AudioPause", Action: "exec", Args: []string{"playerctl pause"}}
	for _, bs := range [][]Bind{{play, same}, {same, play}} {
		out := MangoConf(bs)
		if strings.Count(out, "XF86Audio") != 1 || !strings.Contains(out, "XF86AudioPlay") {
			t.Errorf("same action: want only Play, got\n%s", out)
		}
	}
	out := MangoConf([]Bind{other, play})
	if !strings.Contains(out, "# skipped XF86AudioPause") || strings.Contains(out, "NONE,XF86AudioPause") {
		t.Errorf("different action: want Pause skipped with a comment, got\n%s", out)
	}
}

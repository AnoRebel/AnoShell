package keybinds

import (
	"os"
	"path/filepath"
	"testing"
)

// At start anod writes missing bind files and refreshes stale ones (an update
// changed how an action renders), but never creates a compositor's folder.
func TestEnsureBindsRefreshesStale(t *testing.T) {
	d := t.TempDir()
	os.MkdirAll(filepath.Join(d, "umbriel"), 0o755)
	os.MkdirAll(filepath.Join(d, "mango"), 0o755)
	p := Paths{UmbrielBinds: filepath.Join(d, "umbriel", "b.toml"), MangoBinds: filepath.Join(d, "mango", "b.conf"),
		SwayBinds: filepath.Join(d, "sway", "b.conf")}
	binds := []Bind{{Chord: "Super+3", Action: "workspace.focus", Args: []string{"3"}}}
	os.WriteFile(p.UmbrielBinds, []byte("# old\n\"Mod+3\" = { action = \"workspace-switch 3\" }\n"), 0o644)
	wrote, err := EnsureBinds(p, binds, "")
	if err != nil || !wrote {
		t.Fatalf("wrote=%v err=%v", wrote, err)
	}
	if b, _ := os.ReadFile(p.UmbrielBinds); string(b) != UmbrielTOML(binds) {
		t.Errorf("stale umbriel file kept:\n%s", b)
	}
	if _, err := os.Stat(p.MangoBinds); err != nil {
		t.Error("missing mango file not written")
	}
	if _, err := os.Stat(filepath.Dir(p.SwayBinds)); err == nil {
		t.Error("created a sway folder")
	}
	if wrote, _ := EnsureBinds(p, binds, ""); wrote {
		t.Error("rewrote files that were current")
	}
}

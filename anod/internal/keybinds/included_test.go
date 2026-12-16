package keybinds

import (
	"os"
	"path/filepath"
	"testing"
)

// sway, mango and Umbriel count as including the binds only when their config
// names the generated file; labwc never does.
func TestIncludedReadsConfig(t *testing.T) {
	d := t.TempDir()
	p := Paths{Overrides: filepath.Join(d, "anoshell", "keybinds.json"),
		SwayMain: filepath.Join(d, "sway"), MangoMain: filepath.Join(d, "mango"), UmbrielMain: filepath.Join(d, "umbriel")}
	for _, c := range []string{"sway", "mango", "umbriel", "labwc"} {
		if Included(p, c) {
			t.Errorf("%s: included without a config", c)
		}
	}
	os.WriteFile(p.SwayMain, []byte("# include ~/.config/sway/ano-managed-binds.con[f]\n"), 0o644)
	if Included(p, "sway") {
		t.Error("sway: a commented include counts")
	}
	os.WriteFile(p.SwayMain, []byte("include ~/.config/sway/ano-managed-binds.con[f]\n"), 0o644)
	os.WriteFile(p.MangoMain, []byte("source_optional=~/.config/mango/ano-managed-binds.conf\n"), 0o644)
	os.WriteFile(p.UmbrielMain, []byte("files = [\"ano-managed-binds.toml\"]\n"), 0o644)
	for _, c := range []string{"sway", "mango", "umbriel"} {
		if !Included(p, c) {
			t.Errorf("%s: include not seen", c)
		}
	}
}

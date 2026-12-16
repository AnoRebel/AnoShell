// Package overrides keeps the user's own compositor additions in
// $XDG_CONFIG_HOME/anoshell/compositors/<wm>/, outside the shell checkout:
// the bundled configs load those files last. Ensure creates a missing one
// from its commented template (external/templates/<wm>/ in the checkout),
// never overwriting one that exists, and first copies edits from the places
// they lived before (the checkout's external/hyprland/custom/*.lua, reached
// as ~/.config/hypr/Ano/custom; sway/mango local.conf, umbriel local.toml).
package overrides

import (
	"bytes"
	"io/fs"
	"os"
	"path/filepath"
)

// Dir is the overrides folder under configHome ($XDG_CONFIG_HOME).
func Dir(configHome string) string { return filepath.Join(configHome, "anoshell", "compositors") }

// Templates is the templates folder in the shell checkout.
func Templates(shellDir string) string { return filepath.Join(shellDir, "external", "templates") }

// LegacyHyprland are the folders the Hyprland files lived in, inside the checkout.
func LegacyHyprland(configHome, shellDir string) []string {
	return []string{
		filepath.Join(configHome, "hypr", "Ano", "custom"),
		filepath.Join(shellDir, "external", "hyprland", "custom"),
	}
}

// legacyLocal: the optional "local" files the bundled configs loaded before.
var legacyLocal = [][2]string{
	{"sway/local.conf", "sway/custom.conf"},
	{"mango/local.conf", "mango/custom.conf"},
	{"umbriel/local.toml", "umbriel/custom.toml"},
}

// Result lists what Ensure did, as paths relative to Dir.
type Result struct {
	Created  []string // from a template
	Migrated []string // "<new> (from <old>)"
}

// Ensure migrates, then seeds. The README at the folder's top is AnoShell's
// and is refreshed when it differs.
func Ensure(configHome, shellDir string) (Result, error) {
	var res Result
	dir, tdir := Dir(configHome), Templates(shellDir)
	if _, err := os.Stat(tdir); err != nil {
		return res, err
	}
	copyIfMissing := func(src, rel string) (bool, error) {
		dst := filepath.Join(dir, rel)
		if _, err := os.Lstat(dst); err == nil {
			return false, nil
		}
		b, err := os.ReadFile(src)
		if err != nil {
			return false, err
		}
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return false, err
		}
		return true, os.WriteFile(dst, b, 0o644)
	}

	// Edited Hyprland files: different from the template they started as.
	ents, _ := os.ReadDir(filepath.Join(tdir, "hyprland"))
	for _, legacy := range LegacyHyprland(configHome, shellDir) {
		for _, e := range ents {
			old := filepath.Join(legacy, e.Name())
			cur, err := os.ReadFile(old)
			if err != nil {
				continue
			}
			tpl, _ := os.ReadFile(filepath.Join(tdir, "hyprland", e.Name()))
			if bytes.Equal(cur, tpl) {
				continue
			}
			rel := filepath.Join("hyprland", e.Name())
			if ok, err := copyIfMissing(old, rel); err != nil {
				return res, err
			} else if ok {
				res.Migrated = append(res.Migrated, rel+" (from "+old+")")
			}
		}
	}
	for _, l := range legacyLocal {
		old := filepath.Join(configHome, l[0])
		if _, err := os.Stat(old); err != nil {
			continue
		}
		if ok, err := copyIfMissing(old, l[1]); err != nil {
			return res, err
		} else if ok {
			res.Migrated = append(res.Migrated, l[1]+" (from "+old+")")
		}
	}

	// Seed what's still missing.
	err := filepath.WalkDir(tdir, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		rel, _ := filepath.Rel(tdir, p)
		if rel == "README.md" {
			b, _ := os.ReadFile(p)
			dst := filepath.Join(dir, rel)
			if cur, err := os.ReadFile(dst); err == nil && bytes.Equal(cur, b) {
				return nil
			}
			if err := os.MkdirAll(dir, 0o755); err != nil {
				return err
			}
			return os.WriteFile(dst, b, 0o644)
		}
		ok, err := copyIfMissing(p, rel)
		if ok {
			res.Created = append(res.Created, rel)
		}
		return err
	})
	return res, err
}

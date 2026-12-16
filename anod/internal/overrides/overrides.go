// Package overrides keeps the user's own compositor additions in
// $XDG_CONFIG_HOME/anoshell/compositors/<wm>/, outside the shell checkout:
// the bundled configs load those files last. Ensure creates each file once
// from its commented template (external/templates/<wm>/ in the checkout) and
// first copies, once, edits from where they lived before: the checkout's
// external/hyprland/custom/*.lua (also as ~/.config/hypr/Ano/custom), those
// files in the checkout's git stash (where `anos setup update --force` put
// them), and the sway/mango local.conf and umbriel local.toml.
//
// What was done is recorded in $XDG_STATE_HOME/anoshell/overrides-seeded (the
// installer writes the same file), so a file the user deleted stays deleted
// and a later release's new template still arrives.
package overrides

import (
	"bufio"
	"bytes"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// Dir is the overrides folder under configHome ($XDG_CONFIG_HOME).
func Dir(configHome string) string { return filepath.Join(configHome, "anoshell", "compositors") }

// Templates is the templates folder in the shell checkout.
func Templates(shellDir string) string { return filepath.Join(shellDir, "external", "templates") }

// StateFile lists what was seeded or migrated, one key per line.
func StateFile(stateHome string) string {
	return filepath.Join(stateHome, "anoshell", "overrides-seeded")
}

// LegacyHyprland are the folders the Hyprland files lived in, inside the checkout.
func LegacyHyprland(configHome, shellDir string) []string {
	return []string{
		filepath.Join(configHome, "hypr", "Ano", "custom"),
		filepath.Join(shellDir, "external", "hyprland", "custom"),
	}
}

// LegacyRel is a legacy Hyprland file's path in the checkout.
func LegacyRel(name string) string { return "external/hyprland/custom/" + name }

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

// StashEdit is a legacy Hyprland file in the checkout's git stash that differs
// from its template.
type StashEdit struct {
	Ref, Commit, Name string
	Content           []byte
}

// StashEdits lists them (nil when the checkout isn't a git repository).
func StashEdits(shellDir string) []StashEdit {
	out, err := exec.Command("git", "-C", shellDir, "stash", "list", "--format=%gd %H").Output()
	if err != nil {
		return nil
	}
	ents, _ := os.ReadDir(filepath.Join(Templates(shellDir), "hyprland"))
	var edits []StashEdit
	sc := bufio.NewScanner(bytes.NewReader(out))
	for sc.Scan() {
		ref, commit, ok := strings.Cut(sc.Text(), " ")
		if !ok {
			continue
		}
		for _, e := range ents {
			b, err := exec.Command("git", "-C", shellDir, "show", commit+":"+LegacyRel(e.Name())).Output()
			if err != nil {
				continue
			}
			tpl, _ := os.ReadFile(filepath.Join(Templates(shellDir), "hyprland", e.Name()))
			if !bytes.Equal(b, tpl) {
				edits = append(edits, StashEdit{ref, commit, e.Name(), b})
			}
		}
	}
	return edits
}

// Done reads the state file's keys.
func Done(stateHome string) map[string]bool {
	done := map[string]bool{}
	b, _ := os.ReadFile(StateFile(stateHome))
	for _, l := range strings.Split(string(b), "\n") {
		if l = strings.TrimSpace(l); l != "" {
			done[l] = true
		}
	}
	return done
}

// Ensure migrates, then seeds; each key once. The README at the folder's top is
// AnoShell's and is refreshed whenever it differs.
func Ensure(configHome, stateHome, shellDir string) (Result, error) {
	var res Result
	dir, tdir := Dir(configHome), Templates(shellDir)
	if _, err := os.Stat(tdir); err != nil {
		return res, err
	}
	done := Done(stateHome)
	var added []string
	mark := func(key string) { done[key] = true; added = append(added, key) }
	defer func() {
		if len(added) == 0 {
			return
		}
		os.MkdirAll(filepath.Dir(StateFile(stateHome)), 0o755)
		if f, err := os.OpenFile(StateFile(stateHome), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
			f.WriteString(strings.Join(added, "\n") + "\n")
			f.Close()
		}
	}()
	// put writes rel when it's missing, or (replaceTemplate) still the
	// untouched template a seed made.
	put := func(rel string, b []byte, replaceTemplate bool) (bool, error) {
		dst := filepath.Join(dir, rel)
		if cur, err := os.ReadFile(dst); err == nil || !os.IsNotExist(err) {
			tpl, terr := os.ReadFile(filepath.Join(tdir, rel))
			if !replaceTemplate || err != nil || terr != nil || !bytes.Equal(cur, tpl) {
				return false, nil
			}
		}
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return false, err
		}
		return true, os.WriteFile(dst, b, 0o644)
	}

	// Edited Hyprland files in the checkout: different from their template.
	ents, _ := os.ReadDir(filepath.Join(tdir, "hyprland"))
	for _, e := range ents {
		key := "legacy-hyprland/" + e.Name()
		if done[key] {
			continue
		}
		tpl, _ := os.ReadFile(filepath.Join(tdir, "hyprland", e.Name()))
		for _, legacy := range LegacyHyprland(configHome, shellDir) {
			old := filepath.Join(legacy, e.Name())
			cur, err := os.ReadFile(old)
			if err != nil || bytes.Equal(cur, tpl) {
				continue
			}
			rel := filepath.Join("hyprland", e.Name())
			ok, err := put(rel, cur, true)
			if err != nil {
				return res, err
			}
			if ok {
				res.Migrated = append(res.Migrated, rel+" (from "+old+")")
			}
			mark(key)
			break
		}
	}
	// The same files stashed by `anos setup update --force` (older anos).
	for _, s := range StashEdits(shellDir) {
		key := "stash:" + s.Commit + ":" + s.Name
		if done[key] || done["legacy-hyprland/"+s.Name] {
			continue
		}
		rel := filepath.Join("hyprland", s.Name)
		ok, err := put(rel, s.Content, true)
		if err != nil {
			return res, err
		}
		if ok {
			res.Migrated = append(res.Migrated, rel+" (from git stash "+s.Ref+" in "+shellDir+")")
		}
		mark(key)
		mark("legacy-hyprland/" + s.Name)
	}
	for _, l := range legacyLocal {
		key := "legacy-local/" + l[0]
		old := filepath.Join(configHome, l[0])
		b, err := os.ReadFile(old)
		if done[key] || err != nil {
			continue
		}
		ok, err := put(l[1], b, true)
		if err != nil {
			return res, err
		}
		if ok {
			res.Migrated = append(res.Migrated, l[1]+" (from "+old+")")
		}
		mark(key)
	}

	// Seed each template once.
	err := filepath.WalkDir(tdir, func(p string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		rel, _ := filepath.Rel(tdir, p)
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		if rel == "README.md" {
			dst := filepath.Join(dir, rel)
			if cur, err := os.ReadFile(dst); err == nil && bytes.Equal(cur, b) {
				return nil
			}
			if err := os.MkdirAll(dir, 0o755); err != nil {
				return err
			}
			return os.WriteFile(dst, b, 0o644)
		}
		key := "seed/" + filepath.ToSlash(rel)
		if done[key] {
			return nil
		}
		ok, err := put(rel, b, false)
		if err != nil {
			return err
		}
		if ok {
			res.Created = append(res.Created, rel)
		}
		mark(key)
		return nil
	})
	return res, err
}

// Homes is $XDG_CONFIG_HOME and $XDG_STATE_HOME with their defaults.
func Homes() (configHome, stateHome string) {
	h, _ := os.UserHomeDir()
	configHome, stateHome = os.Getenv("XDG_CONFIG_HOME"), os.Getenv("XDG_STATE_HOME")
	if configHome == "" {
		configHome = filepath.Join(h, ".config")
	}
	if stateHome == "" {
		stateHome = filepath.Join(h, ".local", "state")
	}
	return
}

// Report logs what Ensure did (nothing when it did nothing).
func Report(res Result, err error, logf func(string, ...any)) {
	if err != nil {
		logf("compositor overrides: %v", err)
		return
	}
	for _, m := range res.Migrated {
		logf("compositor overrides: copied your edits to %s; the bundled configs load them from there now", m)
	}
	if len(res.Created) > 0 {
		logf("compositor overrides: created %v from templates", res.Created)
	}
}

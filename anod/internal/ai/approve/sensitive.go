package approve

import (
	"io/fs"
	"path/filepath"
	"strings"
)

// DefaultSensitive is ai.sensitivePaths when it isn't set: places inside home
// where a read always asks (and is never remembered). An entry with a / is a
// path (~ for home, * ? [] globs; a folder covers everything in it); one
// without is a file name pattern matched anywhere (.env).
var DefaultSensitive = []string{
	"~/.ssh", "~/.gnupg", "~/.pi/agent/auth*", "~/.netrc", "~/.aws", "~/.config/gh",
	"~/.docker/config.json", "~/.local/share/keyrings", "~/.password-store",
	"~/.mozilla", "~/.zen", "~/.config/chromium", "~/.config/google-chrome",
	"~/.config/BraveSoftware", "~/.config/vivaldi",
	".env", ".env.*",
}

// walkLimit caps the look for sensitive file names under a folder grep
// searches; past it, it asks.
const walkLimit = 20000

// sensitive is the entry a path touches ("" = none). forms are the path's
// resolved forms (cleaned and walked). scan: the tool searches below the path
// (ls, grep, find), so a sensitive place under it counts too; contents: it
// reads file contents (grep), so a sensitive file name under it counts too.
func (r Rules) sensitive(forms []string, scan, contents bool) string {
	return r.touches(r.SensitiveList(), forms, scan, contents)
}

// SensitiveList is ai.sensitivePaths as the engine gives it (the defaults
// when it gives none).
func (r Rules) SensitiveList() []string {
	if r.Sensitive != nil {
		return r.Sensitive()
	}
	return DefaultSensitive
}

// touches: the first entry of list that forms touch ("" = none).
func (r Rules) touches(list, forms []string, scan, contents bool) string {
	var names []string
	for _, e := range list {
		e = strings.TrimSpace(e)
		if e == "" {
			continue
		}
		if !strings.Contains(e, "/") {
			names = append(names, e)
			continue
		}
		for _, pat := range r.entryForms(e) {
			for _, x := range forms {
				if underGlob(pat, x) || (scan && aboveGlob(pat, x)) {
					return e
				}
			}
		}
	}
	for _, n := range names {
		for _, x := range forms {
			for _, part := range strings.Split(x, "/") {
				if ok, _ := filepath.Match(n, part); ok && part != "" {
					return n
				}
			}
		}
	}
	if contents && len(names) > 0 {
		for _, x := range forms {
			if hit := nameBelow(x, names); hit != "" {
				return hit
			}
		}
	}
	return ""
}

// entryForms: the entry with ~ expanded, and with its folder's symlinks
// followed (a ~/.ssh that links elsewhere still counts).
func (r Rules) entryForms(e string) []string {
	if strings.HasPrefix(e, "~/") {
		if r.Home == "" {
			return nil
		}
		e = r.Home + e[1:]
	}
	if !filepath.IsAbs(e) {
		return nil
	}
	e = filepath.Clean(e)
	out := []string{e}
	if d, err := filepath.EvalSymlinks(filepath.Dir(e)); err == nil {
		real := filepath.Join(d, filepath.Base(e))
		if !strings.ContainsAny(filepath.Base(e), "*?[") {
			if x, err := filepath.EvalSymlinks(real); err == nil {
				real = x
			}
		}
		if real != e {
			out = append(out, real)
		}
	}
	return out
}

// underGlob: x is pat (a glob) or inside something pat matches.
func underGlob(pat, x string) bool {
	for a := x; ; a = filepath.Dir(a) {
		if ok, _ := filepath.Match(pat, a); ok {
			return true
		}
		if a == "/" || a == "." {
			return false
		}
	}
}

// aboveGlob: x is a folder above pat (its part before any glob character).
func aboveGlob(pat, x string) bool {
	lit := pat
	if i := strings.IndexAny(pat, "*?["); i >= 0 {
		lit = pat[:i]
	}
	return x == "/" || strings.HasPrefix(lit, strings.TrimSuffix(x, "/")+"/")
}

// nameBelow: a file named like one of names somewhere under dir (not
// following symlinks, like rg). Too many files to look through → "a file it
// couldn't check".
func nameBelow(dir string, names []string) string {
	hit, n := "", 0
	filepath.WalkDir(dir, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if n++; n > walkLimit {
			hit = "more files than AnoShell can check"
			return filepath.SkipAll
		}
		for _, m := range names {
			if ok, _ := filepath.Match(m, d.Name()); ok && p != dir {
				hit = m
				return filepath.SkipAll
			}
		}
		return nil
	})
	return hit
}

package sandbox

import (
	"errors"
	"fmt"
	"io/fs"
	"path/filepath"
	"time"
)

// Bounds of a walk at wall start: past either, the wall refuses to go up.
var (
	walkMax  = 300000
	walkTime = 5 * time.Second
)

// walk lists what match picks under roots (links not followed), skipping the
// skip folders (and node_modules and .git trees when deps). Unreadable
// folders are passed by.
func walk(roots, skip []string, deps bool, match func(path string, d fs.DirEntry) bool) ([]string, error) {
	var out []string
	n, end := 0, time.Now().Add(walkTime)
	errBig := errors.New("big")
	for _, r := range roots {
		err := filepath.WalkDir(r, func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				if d != nil && d.IsDir() {
					return fs.SkipDir
				}
				return nil
			}
			if n++; n > walkMax || n%1024 == 0 && time.Now().After(end) {
				return errBig
			}
			if d.IsDir() && path != r && (inAny(skip, path) || deps && (d.Name() == "node_modules" || d.Name() == ".git")) {
				return fs.SkipDir
			}
			if match(path, d) {
				out = append(out, path)
			}
			return nil
		})
		if errors.Is(err, errBig) {
			return nil, fmt.Errorf("has too many files to check in %v (over %d)", walkTime, walkMax)
		}
	}
	return out, nil
}

package pi

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

// Status is what Settings shows about pi (ai.status): found and version,
// whether the AnoShell skill is linked, and the user's extensions (each a
// source `pi -e` takes) that work mode can be allowed to load.
type Status struct {
	Found      bool     `json:"found"`
	Path       string   `json:"path"`
	Version    string   `json:"version"`
	Skill      bool     `json:"skill"` // <agent dir>/skills/anoshell exists
	Extensions []string `json:"extensions"`
}

// Status looks pi up and runs `pi --version` (3 s at most). It never reads
// pi's logins.
func (e *Engine) Status(ctx context.Context) Status {
	s := Status{Extensions: extensionSources(piAgentDir())}
	if bin, err := e.bin(); err == nil {
		s.Found, s.Path = true, bin
		ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		if out, err := exec.CommandContext(ctx, bin, "--version").Output(); err == nil {
			if f := strings.Fields(string(out)); len(f) > 0 {
				s.Version = f[len(f)-1]
			}
		}
	}
	if agent := piAgentDir(); agent != "" {
		_, err := os.Stat(filepath.Join(agent, "skills", "anoshell"))
		s.Skill = err == nil
	}
	return s
}

// extensionSources: what pi itself would load — the agent folder's
// extensions/ (*.ts, *.js, folders; one level), then settings.json's
// packages and extensions.
func extensionSources(agent string) []string {
	out := []string{}
	if agent == "" {
		return out
	}
	dir := filepath.Join(agent, "extensions")
	ents, _ := os.ReadDir(dir)
	for _, d := range ents {
		n := d.Name()
		if strings.HasPrefix(n, ".") {
			continue
		}
		if d.IsDir() || strings.HasSuffix(n, ".ts") || strings.HasSuffix(n, ".js") {
			out = append(out, filepath.Join(dir, n))
		}
	}
	var set struct {
		Packages   []any    `json:"packages"`
		Extensions []string `json:"extensions"`
	}
	if b, err := os.ReadFile(filepath.Join(agent, "settings.json")); err == nil {
		json.Unmarshal(b, &set)
	}
	for _, p := range set.Packages {
		src, _ := p.(string)
		if m, ok := p.(map[string]any); ok {
			src, _ = m["source"].(string)
		}
		if src != "" {
			out = append(out, src)
		}
	}
	for _, x := range set.Extensions {
		if x != "" {
			out = append(out, x)
		}
	}
	return out
}

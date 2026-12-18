package updates

import (
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// Action is something an applied update needs before it fully takes effect.
type Action struct {
	Kind       string `json:"kind"`                 // reload | compositor | restart | logout
	Compositor string `json:"compositor,omitempty"` // for kind compositor
	Why        string `json:"why"`
}

// Least disruptive first: the UI shows them in this order.
var kindOrder = map[string]int{"reload": 0, "compositor": 1, "restart": 2, "logout": 3}

// Plan decides from the changed paths (repo-relative) what an update needs.
// envChanged lists the changed compositor configs whose environment lines
// differ (see EnvText): those, like the systemd units, only apply to a new
// login session.
func Plan(paths, envChanged []string) []Action {
	var out []Action
	seen := map[string]bool{}
	add := func(a Action) {
		k := a.Kind + "/" + a.Compositor
		if !seen[k] {
			seen[k] = true
			out = append(out, a)
		}
	}
	for _, p := range paths {
		switch {
		case strings.HasPrefix(p, "anod/"):
			add(Action{Kind: "restart", Why: "the daemon (anod) changed: restart AnoShell to run the new one"})
		case strings.HasPrefix(p, "systemd/"):
			add(Action{Kind: "logout", Why: "the session's systemd units changed: log out and back in to finish"})
		case strings.HasPrefix(p, "external/templates/"):
			// Examples for your own overrides; yours are never replaced.
		case strings.HasPrefix(p, "external/"):
			c, _, _ := strings.Cut(strings.TrimPrefix(p, "external/"), "/")
			if c != "" && !strings.HasPrefix(c, ".") && strings.Contains(strings.TrimPrefix(p, "external/"), "/") {
				add(Action{Kind: "compositor", Compositor: c, Why: "the bundled " + c + " config changed: it is reloaded"})
			}
		case strings.HasPrefix(p, "docs/"), strings.HasPrefix(p, "docs-site/"), strings.HasSuffix(p, ".md"):
			// Nothing running reads these.
		default:
			add(Action{Kind: "reload", Why: "the shell's files changed: it reloads by itself"})
		}
	}
	if len(envChanged) > 0 {
		add(Action{Kind: "logout", Why: "environment settings changed (" + strings.Join(envChanged, ", ") + "): log out and back in to finish"})
	}
	return sortActions(out)
}

func sortActions(out []Action) []Action {
	sort.SliceStable(out, func(i, j int) bool {
		if kindOrder[out[i].Kind] != kindOrder[out[j].Kind] {
			return kindOrder[out[i].Kind] < kindOrder[out[j].Kind]
		}
		return out[i].Compositor < out[j].Compositor
	})
	return out
}

var (
	hyprEnvRE   = regexp.MustCompile(`\bhl\.env\s*\(`)
	niriEnvRE   = regexp.MustCompile(`(?m)^\s*environment\s*\{`)
	confEnvRE   = regexp.MustCompile(`(?m)^\s*env\s*=.*$`)
	importEnvRE = regexp.MustCompile(`(?m)^.*\b(import-environment|update-activation-environment)\b.*$`)
)

// EnvText is the part of a compositor config that sets the session's
// environment, which a config reload doesn't hand to programs already
// started: Hyprland's hl.env(...) calls, niri's environment {} block,
// Umbriel's [environment] table, hyprlang/mango env= lines, labwc's
// environment file, and import-environment lines anywhere.
func EnvText(path, content string) string {
	var parts []string
	switch {
	case filepath.Base(path) == "environment":
		return content
	case strings.HasSuffix(path, ".lua"):
		parts = balanced(content, hyprEnvRE, '(', ')')
	case strings.HasSuffix(path, ".kdl"):
		parts = balanced(content, niriEnvRE, '{', '}')
	case strings.HasSuffix(path, ".toml"):
		parts = tomlTable(content, "environment")
	default:
		parts = confEnvRE.FindAllString(content, -1)
	}
	parts = append(parts, importEnvRE.FindAllString(content, -1)...)
	return strings.Join(parts, "\n")
}

// balanced returns each match of start through its closing bracket.
// ponytail: brackets inside strings or comments count too; fine for the
// bundled configs, a tokenizer if one ever trips it.
func balanced(s string, start *regexp.Regexp, open, close byte) []string {
	var out []string
	for _, loc := range start.FindAllStringIndex(s, -1) {
		depth, i := 0, loc[0]
		for ; i < len(s); i++ {
			if s[i] == open {
				depth++
			} else if s[i] == close {
				depth--
				if depth == 0 {
					i++
					break
				}
			}
		}
		out = append(out, s[loc[0]:i])
	}
	return out
}

func tomlTable(s, name string) []string {
	var out []string
	in := false
	for _, l := range strings.Split(s, "\n") {
		t := strings.TrimSpace(l)
		if strings.HasPrefix(t, "[") {
			in = t == "["+name+"]"
			continue
		}
		if in && t != "" && !strings.HasPrefix(t, "#") {
			out = append(out, t)
		}
	}
	return out
}

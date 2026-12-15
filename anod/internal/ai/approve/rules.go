// Package approve holds the AI sidebar's approval rules and the cards they
// raise, for every engine that runs tools (pi's work mode now, ACP later).
//
// The rules (the user's, binding): reading inside the home folder or the
// chat's folder goes ahead; reading anywhere else asks; every command, write
// and edit asks; any other tool asks; a command with sudo, doas, pkexec, su
// (or run0) always asks and is never remembered. "Allow for this chat"
// remembers one exact command string (bash only), in memory. Paths are
// resolved (~, @, file://, relative to the chat folder, symlinks) before
// deciding; when that fails, it asks.
//
// This is a safety net, not a wall: it sees what the agent asks to do, not
// what a command then does (a script written and then run, a disguised sudo,
// a read through an allowed command). The sandbox is the wall.
package approve

import (
	"errors"
	"net/url"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// Verdict is what the rules say about one tool call.
type Verdict string

const (
	Allow Verdict = "allow"
	Ask   Verdict = "ask"
)

// Decision is a Verdict with the reason in plain words (shown on the card).
type Decision struct {
	Verdict Verdict
	Reason  string
}

// Rules decides tool calls. Home is the user's home folder ("" = none).
type Rules struct {
	Home string
}

// readTools are pi's read-side tools: allowed when what they read is inside
// the home or chat folder.
var readTools = map[string]bool{"read": true, "ls": true, "grep": true, "find": true}

// Check is every approval decision in one place. tool is the agent's tool
// name (pi: bash, read, write, edit, ls, grep, find, or anything an extension
// adds), input its arguments, folder the chat's folder, remembered the
// commands allowed for this chat.
func (r Rules) Check(tool string, input map[string]any, folder string, remembered []string) Decision {
	switch {
	case tool == "bash":
		cmd, _ := input["command"].(string)
		if Privileged(cmd) {
			return Decision{Ask, "Commands with sudo, doas, pkexec, su or run0 always ask, and can't be allowed for the whole chat."}
		}
		if strings.TrimSpace(cmd) != "" && slices.Contains(remembered, cmd) {
			return Decision{Allow, "Allowed for this chat."}
		}
		return Decision{Ask, "Every command asks."}
	case tool == "write" || tool == "edit":
		return Decision{Ask, "Every change to a file asks."}
	case readTools[tool]:
		raw, has := input["path"]
		p, isStr := raw.(string)
		switch {
		case !has && tool != "read":
			p = "." // ls, grep, find default to the chat folder
		case !isStr || p == "":
			return Decision{Ask, "AnoShell couldn't tell what this reads."}
		}
		// grep's glob and find's pattern are relative to path; never let them climb out.
		if key := map[string]string{"grep": "glob", "find": "pattern"}[tool]; key != "" {
			if s, _ := input[key].(string); strings.Contains(s, "..") {
				return Decision{Ask, "The pattern climbs out of the folder (..)."}
			}
		}
		inside, err := r.inside(p, folder)
		if err != nil {
			return Decision{Ask, "AnoShell couldn't tell where this path leads."}
		}
		if inside {
			return Decision{Allow, "Reading inside your home folder or this chat's folder."}
		}
		return Decision{Ask, "This reads outside your home folder and this chat's folder."}
	default:
		return Decision{Ask, "Tools other than reading inside your folders ask."}
	}
}

// privileged: sudo, doas, pkexec and run0 anywhere in the command (sudoedit
// too); su as a word of its own.
var privileged = regexp.MustCompile(`sudo|doas|pkexec|run0|(^|[^A-Za-z0-9_-])su($|[^A-Za-z0-9_-])`)

// Privileged says whether a command must always ask and never be remembered.
func Privileged(cmd string) bool { return privileged.MatchString(cmd) }

var unicodeSpaces = regexp.MustCompile("[  -   　]")

// abs turns a tool's path into an absolute path the way pi does (unicode
// spaces, a leading @, ~ and ~/, file:// URLs, relative to cwd), not cleaned.
func abs(p, cwd, home string) (string, error) {
	p = unicodeSpaces.ReplaceAllString(p, " ")
	p = strings.TrimPrefix(p, "@")
	switch {
	case p == "~" && home != "":
		p = home
	case strings.HasPrefix(p, "~/") && home != "":
		p = home + p[1:]
	case strings.HasPrefix(p, "file://"):
		u, err := url.Parse(p)
		if err != nil || (u.Host != "" && u.Host != "localhost") {
			return "", errors.New("not a local file URL")
		}
		p = u.Path
	}
	if !filepath.IsAbs(p) {
		p = cwd + "/" + p
	}
	return p, nil
}

// Resolve is the real file a tool's path names: pi cleans the path lexically
// (Node's path.resolve) and the system then follows symlinks. It fails when
// the path doesn't exist or can't be followed.
func Resolve(p, cwd, home string) (string, error) {
	a, err := abs(p, cwd, home)
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(filepath.Clean(a))
}

// inside: does p (as the agent gave it) lead into the home or chat folder?
// Both the cleaned path (what pi opens) and the path walked as written
// (symlinks followed before ..) must land inside: if they disagree, it asks.
// A chat folder of / doesn't count.
func (r Rules) inside(p, folder string) (bool, error) {
	a, err := abs(p, folder, r.Home)
	if err != nil {
		return false, err
	}
	clean, err := filepath.EvalSymlinks(filepath.Clean(a))
	if err != nil {
		return false, err
	}
	walked, err := filepath.EvalSymlinks(a)
	if err != nil {
		return false, err
	}
	var roots []string
	for _, d := range []string{r.Home, folder} {
		if d == "" {
			continue
		}
		if real, err := filepath.EvalSymlinks(d); err == nil && real != "/" {
			roots = append(roots, real)
		}
	}
	in := func(x string) bool {
		return slices.ContainsFunc(roots, func(root string) bool { return x == root || strings.HasPrefix(x, root+"/") })
	}
	return in(clean) && in(walked), nil
}

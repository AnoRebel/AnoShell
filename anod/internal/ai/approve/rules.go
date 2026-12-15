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
// Sensitive lists the places a read always asks about even inside home
// (ai.sensitivePaths; nil = DefaultSensitive), read at each decision.
// WriteGuard adds places a write or edit card points out (AnoShell's own
// config and approval gate) on top of Sensitive.
type Rules struct {
	Home       string
	Sensitive  func() []string
	WriteGuard []string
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
		if Hidden(cmd) {
			return Decision{Ask, "This command builds part of itself as it runs ($(…), eval, decoding, piping into a shell…), so it always asks."}
		}
		if !Rememberable(cmd) {
			return Decision{Ask, "This command uses shell features (quotes, $, pipes, redirects…) or starts another interpreter, so it asks every time and can't be allowed for the whole chat."}
		}
		if slices.Contains(remembered, cmd) {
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
		forms, inside, err := r.where(p, folder)
		if err != nil {
			return Decision{Ask, "AnoShell couldn't tell where this path leads."}
		}
		if hit := r.sensitive(forms, tool != "read", tool == "grep"); hit != "" {
			return Decision{Ask, "This touches " + hit + ", which always asks."}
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

// quoting is what the shell drops before running a word (su”do, s\udo, "s"udo).
var quoting = strings.NewReplacer(`\`, "", `'`, "", `"`, "")

// Privileged says whether a command must always ask and never be remembered:
// a privilege word, looked for with the shell's quoting removed.
func Privileged(cmd string) bool {
	return privileged.MatchString(cmd) || privileged.MatchString(quoting.Replace(cmd))
}

// hidden: a command that makes part of itself while it runs: command
// substitution, eval, $'…' escapes, decoding (base64, xxd, printf escapes),
// or a pipe into a shell.
var hidden = regexp.MustCompile("\\$\\(|`|\\beval\\b|\\$'|base64|\\bxxd\\b|\\bprintf\\b[^|;&\n]*\\\\|\\|\\s*(\\S*/)?(ba|z|da|k|fi|c|tc)?sh\\b|\\|\\s*(env\\s+)?(\\S*/)?(python3?|perl|ruby|node)\\b|\\bsource\\s+/dev/stdin")

// Hidden says whether a command can't be read off its card, so it's never
// remembered for the chat.
func Hidden(cmd string) bool {
	return hidden.MatchString(cmd) || hidden.MatchString(quoting.Replace(cmd))
}

// plain: a command of plain words only: no $, quotes, backslashes, pipes,
// ;, &, redirects, (), {}, globs or newlines; nothing the shell would turn
// into something else.
var plain = regexp.MustCompile(`^[A-Za-z0-9_./=:,@%+ -]+$`)

// launchers run whatever their arguments say: never remembered, whatever follows.
var launchers = map[string]bool{
	"sh": true, "bash": true, "zsh": true, "fish": true, "dash": true, "ksh": true, "csh": true, "tcsh": true, "busybox": true,
	"env": true, "xargs": true, "parallel": true, "eval": true, "exec": true, "command": true, "builtin": true, "source": true, ".": true,
	"nohup": true, "setsid": true, "timeout": true, "nice": true, "ionice": true, "watch": true, "stdbuf": true, "flock": true,
	"strace": true, "ltrace": true, "script": true, "chroot": true, "unshare": true, "nsenter": true, "systemd-run": true,
	"python": true, "perl": true, "ruby": true, "node": true, "deno": true, "bun": true, "php": true, "lua": true, "tclsh": true,
	"awk": true, "gawk": true, "mawk": true, "nawk": true, "sed": true, "vim": true, "nvim": true, "emacs": true,
	"sudo": true, "doas": true, "pkexec": true, "su": true, "run0": true, "sudoedit": true,
}

var interp = regexp.MustCompile(`^(python|pypy|perl|ruby|node|php|lua)[0-9.]*$`)

// Rememberable: "allow for this chat" may be offered for this command. An
// allow-list: plain words only, its program (after any VAR=x) not a shell,
// interpreter or launcher, no find -exec/-ok/-delete, no git -c, nothing
// privileged or self-building.
func Rememberable(cmd string) bool {
	if strings.TrimSpace(cmd) == "" || !plain.MatchString(cmd) || Privileged(cmd) || Hidden(cmd) {
		return false
	}
	words := strings.Fields(cmd)
	i := 0
	for i < len(words) && strings.Contains(words[i], "=") && !strings.HasPrefix(words[i], "-") {
		i++ // VAR=value before the program
	}
	if i == len(words) {
		return false
	}
	prog := filepath.Base(words[i])
	if launchers[prog] || interp.MatchString(prog) {
		return false
	}
	for _, w := range words[i+1:] {
		switch {
		case prog == "find" && (strings.HasPrefix(w, "-exec") || strings.HasPrefix(w, "-ok") || w == "-delete" || strings.HasPrefix(w, "-fprint")):
			return false
		case prog == "git" && (w == "-c" || strings.HasPrefix(w, "--config") || strings.HasPrefix(w, "--exec-path")):
			return false
		}
	}
	return true
}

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

// where: the real places p (as the agent gave it) leads to, and whether they
// are inside the home or chat folder. Both the cleaned path (what pi opens)
// and the path walked as written (symlinks followed before ..) must land
// inside: if they disagree, it asks. A chat folder of / doesn't count.
func (r Rules) where(p, folder string) ([]string, bool, error) {
	a, err := abs(p, folder, r.Home)
	if err != nil {
		return nil, false, err
	}
	clean, err := filepath.EvalSymlinks(filepath.Clean(a))
	if err != nil {
		return nil, false, err
	}
	walked, err := filepath.EvalSymlinks(a)
	if err != nil {
		return nil, false, err
	}
	forms := []string{clean}
	if walked != clean {
		forms = append(forms, walked)
	}
	return forms, r.within(clean, folder) && r.within(walked, folder), nil
}

// within: x is inside the home or chat folder (both resolved).
func (r Rules) within(x, folder string) bool {
	var roots []string
	for _, d := range []string{r.Home, folder} {
		if d == "" {
			continue
		}
		if real, err := filepath.EvalSymlinks(d); err == nil && real != "/" {
			roots = append(roots, real)
		}
	}
	return slices.ContainsFunc(roots, func(root string) bool { return x == root || strings.HasPrefix(x, root+"/") })
}

// ResolveNew is where a path pi would write leads: the nearest part that
// exists with its symlinks followed, then the rest as given.
func ResolveNew(p, cwd, home string) (string, error) {
	a, err := abs(p, cwd, home)
	if err != nil {
		return "", err
	}
	a = filepath.Clean(a)
	rest := ""
	for d := a; ; d = filepath.Dir(d) {
		if real, err := filepath.EvalSymlinks(d); err == nil {
			return filepath.Join(real, rest), nil
		}
		if d == "/" {
			return a, nil
		}
		rest = filepath.Join(filepath.Base(d), rest)
	}
}

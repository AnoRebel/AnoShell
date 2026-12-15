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
			return Decision{Ask, "Only common build/test/read commands can be remembered for this chat."}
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
var plain = regexp.MustCompile(`^[A-Za-z0-9_./=:,@%+~ -]+$`) // ~ only inside a word (HEAD~1); a leading ~ is refused below

// safeEnv: the only VAR=x prefixes a remembered command may have (none of
// them changes which program runs or loads code into it).
var safeEnv = map[string]bool{
	"CI": true, "GOOS": true, "GOARCH": true, "CGO_ENABLED": true, "NODE_ENV": true, "RUST_LOG": true,
	"RUST_BACKTRACE": true, "DEBUG": true, "TZ": true, "LANG": true, "LC_ALL": true, "NO_COLOR": true, "FORCE_COLOR": true,
}

// opts says what the forbidden options of one program are: long names (as
// "--name", matched before any "="; single-dash long names like go's
// "-exec" too) and short letters (any single-dash cluster holding one).
type opts struct {
	long  []string
	short string
}

func (o opts) bad(w string) bool {
	if !strings.HasPrefix(w, "-") || w == "-" || w == "--" {
		return false
	}
	name, _, _ := strings.Cut(w, "=")
	for _, l := range o.long {
		if name == l || (strings.HasSuffix(l, "*") && strings.HasPrefix(name, strings.TrimSuffix(l, "*"))) {
			return true
		}
	}
	if !strings.HasPrefix(w, "--") && o.short != "" {
		return strings.ContainsAny(name[1:], o.short)
	}
	return false
}

// readOnly: tools that only read, any arguments but these options.
var readOnly = map[string]opts{
	"ls": {}, "cat": {}, "head": {}, "tail": {}, "wc": {}, "pwd": {}, "echo": {}, "which": {}, "stat": {}, "du": {}, "df": {},
	"diff": {}, "true": {}, "uname": {}, "jq": {}, "grep": {},
	"file":   {long: []string{"--compile"}, short: "C"},
	"tree":   {long: []string{"-o"}},
	"date":   {long: []string{"--set"}, short: "s"},
	"rg":     {long: []string{"--pre", "--pre-glob", "--search-zip", "--hostname-bin"}, short: "z"},
	"find":   {long: []string{"-exec", "-execdir", "-ok", "-okdir", "-delete", "-fprint*", "-fls"}},
	"pytest": {long: []string{"--rootdir", "--confcutdir", "--override-ini", "--config-file"}, short: "pco"},
}

var (
	gitSubs   = map[string]bool{"status": true, "log": true, "diff": true, "show": true, "branch": true, "blame": true, "shortlog": true, "rev-parse": true, "describe": true, "ls-files": true, "grep": true, "tag": true}
	gitOpts   = opts{long: []string{"-C", "-c", "--git-dir", "--work-tree", "--exec-path", "--config*", "--paginate", "--ext-diff", "--output", "--open-files-in-pager", "--delete", "--move", "--copy", "--force", "--set-upstream-to", "--edit-description"}, short: "CcpODdMm"}
	gitEq     = map[string]bool{"--format": true, "--pretty": true, "--since": true, "--until": true, "--author": true, "--grep": true}
	goSubs    = map[string]bool{"test": true, "build": true, "vet": true, "list": true, "version": true, "env": true, "fmt": true, "mod": true, "run": true}
	goOpts    = opts{long: []string{"-exec", "--exec", "-toolexec", "--toolexec", "-vettool", "--vettool", "-overlay", "--overlay", "-modfile", "--modfile", "-C", "-o", "-w", "-u"}}
	goMod     = map[string]bool{"tidy": true, "download": true, "verify": true, "graph": true}
	cargoSubs = map[string]bool{"build": true, "check": true, "test": true, "clippy": true, "fmt": true, "doc": true, "tree": true, "run": true, "bench": true}
	cargoOpts = opts{long: []string{"--manifest-path", "--config", "-Z", "-C"}, short: "ZC"}
	jsOpts    = opts{long: []string{"--prefix", "-C", "--dir", "--cwd", "--config", "--script-shell", "--node-options", "--preload", "--require", "--userconfig", "--globalconfig"}, short: "Cr"}
	makeOpts  = opts{long: []string{"--file", "--makefile", "--directory", "--eval", "--include-dir", "--environment-overrides"}, short: "CfeIE"}
)

// Rememberable: "allow for this chat" may be offered for this command. An
// allow-list: plain words only (no $, quotes, \, pipes, ;, &, redirects, (),
// {}, globs, newlines), harmless VAR=x prefixes only, a bare program name,
// nothing privileged, and (program, subcommand) one of the common read, build
// and test commands below with none of its forbidden options. Anything else
// can still be allowed once.
func Rememberable(cmd string) bool {
	if strings.TrimSpace(cmd) == "" || !plain.MatchString(cmd) || Privileged(cmd) || Hidden(cmd) {
		return false
	}
	words := strings.Fields(cmd)
	if slices.ContainsFunc(words, func(w string) bool { return strings.HasPrefix(w, "~") || strings.Contains(w, "=~") }) {
		return false // ~ that the shell would expand
	}
	i := 0
	for ; i < len(words) && strings.Contains(words[i], "=") && !strings.HasPrefix(words[i], "-"); i++ {
		if name, _, _ := strings.Cut(words[i], "="); !safeEnv[name] {
			return false // LD_PRELOAD, PATH, GIT_*, PAGER… change what runs
		}
	}
	if i == len(words) || strings.Contains(words[i], "/") {
		return false // a path (/tmp/x, ./x.sh) isn't the program the name says
	}
	prog, args := words[i], words[i+1:]
	none := func(o opts, from []string) bool { return !slices.ContainsFunc(from, o.bad) }
	sub := ""
	if len(args) > 0 {
		sub = args[0]
	}
	if (prog == "python" || prog == "python3") && len(args) >= 2 && args[0] == "-m" && args[1] == "pytest" {
		prog, args = "pytest", args[2:]
	}
	if o, ok := readOnly[prog]; ok {
		return none(o, args)
	}
	switch prog {
	case "git":
		if !gitSubs[sub] || !none(gitOpts, args) {
			return false
		}
		if sub == "tag" && !(len(args) == 1 || (len(args) >= 2 && (args[1] == "-l" || args[1] == "--list"))) {
			return false
		}
		return !slices.ContainsFunc(args, func(w string) bool {
			name, _, eq := strings.Cut(w, "=")
			return eq && strings.HasPrefix(w, "--") && !gitEq[name]
		})
	case "go":
		if !goSubs[sub] || !none(goOpts, args) || slices.ContainsFunc(args, func(w string) bool { return strings.Contains(w, "@") }) {
			return false
		}
		return sub != "mod" || (len(args) == 2 && goMod[args[1]])
	case "cargo":
		return cargoSubs[sub] && none(cargoOpts, args)
	case "npm", "pnpm", "yarn", "bun":
		ok := sub == "test" || sub == "lint" || ((sub == "run" || sub == "run-script") && len(args) >= 2 && !strings.HasPrefix(args[1], "-"))
		return ok && none(jsOpts, args) && !slices.ContainsFunc(args, func(w string) bool { return w == "exec" || w == "x" || w == "dlx" })
	case "make":
		return none(makeOpts, args) && !slices.ContainsFunc(args, func(w string) bool { return strings.Contains(w, "=") })
	}
	return false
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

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
		if !r.Rememberable(cmd, folder) {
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

// spec is what one remembered program (or subcommand) may carry: its
// allowed options and nothing else. flags are exact option words ("--name="
// allows "--name=<value>"); valued ones take the next word as their value;
// short are letters that may be clustered (-la); shapes are extra option
// patterns (-5, -j4); rest allows anything after "--"; noPos: no positional
// words; read: a read-only tool (its paths are checked against home and the
// sensitive list) rather than a runner (relative paths only).
type spec struct {
	flags  []string
	valued []string
	short  string
	shapes *regexp.Regexp
	rest   bool
	noPos  bool
	read   bool
	grepR  bool // grep: -r/-R with no path reads the folder
}

func set(s ...string) []string { return s }

var (
	digits   = regexp.MustCompile(`^-[0-9]+$`)
	readSpec = map[string]spec{
		"ls":    {short: "lah1RtS", read: true},
		"cat":   {short: "nbA", read: true},
		"head":  {valued: set("-n", "-c"), shapes: digits, read: true},
		"tail":  {valued: set("-n", "-c"), shapes: digits, read: true},
		"wc":    {short: "lwcm", read: true},
		"stat":  {read: true},
		"file":  {short: "bi", read: true},
		"du":    {short: "shac", valued: set("-d"), read: true},
		"df":    {short: "hT", read: true},
		"diff":  {short: "urqN", read: true},
		"echo":  {short: "n", read: true},
		"pwd":   {read: true, noPos: true},
		"true":  {read: true},
		"uname": {short: "armsn", read: true, noPos: true},
		"which": {read: true},
		"date":  {read: true},
		"tree":  {short: "adf", valued: set("-L", "-I"), read: true},
		"rg":    {short: "inlcwvF", valued: set("-e", "-g", "--glob", "-t", "--type", "-A", "-B", "-C"), flags: set("--glob=", "--type="), shapes: regexp.MustCompile(`^-[ABC][0-9]+$`), read: true},
		"grep":  {short: "inlcwvFrR", valued: set("-e", "-A", "-B", "-C"), shapes: regexp.MustCompile(`^-[ABC][0-9]+$`), read: true, grepR: true},
		"find":  {flags: set("-print"), valued: set("-name", "-iname", "-type", "-path", "-maxdepth", "-mindepth", "-newer", "-size"), read: true},
	}
	gitSpec = map[string]spec{
		"status":    {flags: set("--short", "--branch", "--porcelain"), short: "sb", noPos: true},
		"log":       {flags: set("--oneline", "--stat", "--graph", "--decorate", "--all", "--format=", "--pretty=", "--since=", "--until=", "--author=", "--grep="), valued: set("-n"), shapes: regexp.MustCompile(`^-(n?[0-9]+)$`), rest: true},
		"diff":      {flags: set("--stat", "--name-only", "--name-status", "--cached", "--staged", "--word-diff"), shapes: regexp.MustCompile(`^-U[0-9]*$`), rest: true},
		"show":      {flags: set("--stat", "--name-only", "--name-status", "--word-diff"), shapes: regexp.MustCompile(`^-U[0-9]*$`), rest: true},
		"branch":    {flags: set("--list", "--show-current", "-vv"), short: "arv", noPos: true},
		"blame":     {short: "ws", rest: true},
		"shortlog":  {flags: set("--summary", "--numbered"), short: "sne"},
		"rev-parse": {flags: set("--short", "--abbrev-ref", "--show-toplevel", "--verify", "--is-inside-work-tree")},
		"describe":  {flags: set("--tags", "--always", "--dirty")},
		"ls-files":  {flags: set("--others", "--modified", "--cached", "--exclude-standard"), short: "moc", rest: true},
		"grep":      {short: "inlwvFc", valued: set("-e"), rest: true},
	}
	goTest  = spec{flags: set("-v", "-race", "-short", "-cover", "-benchmem", "-json", "-failfast", "-run=", "-count=", "-timeout=", "-bench=", "-p=", "-cpu=", "-tags="), valued: set("-run", "-count", "-timeout", "-bench", "-p", "-cpu", "-tags")}
	goBuild = spec{flags: set("-v", "-race", "-trimpath", "-tags="), valued: set("-tags")}
	cargo   = spec{flags: set("--release", "--all-targets", "--workspace", "--all-features", "--no-default-features", "--lib", "--bins", "--tests", "--locked", "--offline", "--package=", "--features="),
		valued: set("-p", "--package", "--features", "-j"), short: "qv", shapes: regexp.MustCompile(`^-j[0-9]+$`)}
	makeSpec = spec{flags: set("--keep-going", "--silent", "--jobs="), short: "kns", shapes: regexp.MustCompile(`^-j[0-9]*$`)}
	jsSpec   = spec{flags: set("--silent"), short: "s"}
	pytest   = spec{flags: set("--lf", "--ff", "--tb="), short: "qvxs", valued: set("-k", "-m", "-n"), shapes: regexp.MustCompile(`^-n([0-9]+|auto)$`)}
	envValue = regexp.MustCompile(`^[A-Za-z0-9_.@-]+$`)
)

// Rememberable: "allow for this chat" may be offered for this command (run
// in folder). An allow-list throughout: plain words only (no $, quotes, \,
// pipes, ;, &, redirects, (), {}, globs, newlines); harmless VAR=x prefixes
// only; a bare program name; nothing privileged; (program, subcommand) one of
// the common read, build and test commands below, each with only its own
// options; runner arguments relative and inside (no leading / or ~, no ..);
// read-only tools' paths inside home or the folder and not sensitive.
// Anything else can still be allowed once.
func (r Rules) Rememberable(cmd, folder string) bool {
	if strings.TrimSpace(cmd) == "" || !plain.MatchString(cmd) || Privileged(cmd) || Hidden(cmd) {
		return false
	}
	words := strings.Fields(cmd)
	if slices.ContainsFunc(words, func(w string) bool { return strings.HasPrefix(w, "~") || strings.Contains(w, "=~") }) {
		return false // ~ that the shell would expand
	}
	i := 0
	for ; i < len(words) && strings.Contains(words[i], "=") && !strings.HasPrefix(words[i], "-"); i++ {
		name, val, _ := strings.Cut(words[i], "=")
		if !safeEnv[name] || !envValue.MatchString(val) || strings.Contains(val, "..") {
			return false // LD_PRELOAD, PATH, GIT_*, PAGER… change what runs
		}
	}
	if i == len(words) || strings.Contains(words[i], "/") {
		return false // a path (/tmp/x, ./x.sh) isn't the program the name says
	}
	prog, args := words[i], words[i+1:]
	if (prog == "python" || prog == "python3") && len(args) >= 2 && args[0] == "-m" && args[1] == "pytest" {
		prog, args = "pytest", args[2:]
	}
	if s, ok := readSpec[prog]; ok {
		return r.fits(s, args, folder, prog == "grep" || prog == "rg")
	}
	sub, rest := "", []string(nil)
	if len(args) > 0 {
		sub, rest = args[0], args[1:]
	}
	switch prog {
	case "git":
		if sub == "tag" {
			return len(rest) == 0 || (len(rest) <= 2 && (rest[0] == "-l" || rest[0] == "--list") && r.fits(spec{}, rest[1:], folder, false))
		}
		s, ok := gitSpec[sub]
		return ok && r.fits(s, rest, folder, false)
	case "go":
		switch sub {
		case "test":
			return r.fits(goTest, rest, folder, false)
		case "build", "vet", "list":
			return r.fits(goBuild, rest, folder, false)
		case "mod":
			return len(rest) == 1 && slices.Contains([]string{"tidy", "verify", "download", "graph"}, rest[0])
		}
	case "cargo":
		switch sub {
		case "test", "bench", "run": // after --: the test binary's (or the project's program's) own arguments
			s := cargo
			s.rest = true
			return r.fits(s, rest, folder, false)
		case "build", "check", "clippy", "fmt", "doc", "tree":
			return r.fits(cargo, rest, folder, false)
		}
	case "npm", "pnpm", "yarn", "bun":
		switch {
		case prog == "bun" && (sub == "run" || sub == "run-script"):
			return false // bun run falls back to any program on PATH
		case sub == "test" || sub == "lint":
			return r.fits(jsSpec, rest, folder, false)
		case (sub == "run" || sub == "run-script") && len(rest) > 0 && !strings.HasPrefix(rest[0], "-"):
			return r.fits(jsSpec, rest, folder, false)
		}
	case "make":
		return !slices.ContainsFunc(args, func(w string) bool { return strings.Contains(w, "=") && !strings.HasPrefix(w, "--jobs=") }) &&
			r.fits(makeSpec, args, folder, false)
	case "pytest":
		return r.fits(pytest, args, folder, false)
	}
	return false
}

// fits: every word of args is one of s's options (with its value) or a
// positional word, and every value and positional is a safe path for s.
func (r Rules) fits(s spec, args []string, folder string, contents bool) bool {
	var pos []string
	for j := 0; j < len(args); j++ {
		w := args[j]
		if w == "--" && s.rest {
			for _, a := range args[j+1:] {
				pos = append(pos, a)
				if _, v, ok := strings.Cut(a, "="); ok {
					pos = append(pos, v) // --logfile=/x after "--" is still a path
				}
			}
			break
		}
		if !strings.HasPrefix(w, "-") || w == "-" {
			if s.noPos {
				return false
			}
			pos = append(pos, w)
			continue
		}
		switch {
		case slices.Contains(s.valued, w):
			if j+1 >= len(args) {
				return false
			}
			j++
			pos = append(pos, args[j])
		case slices.Contains(s.flags, w):
		case slices.ContainsFunc(s.flags, func(f string) bool { return strings.HasSuffix(f, "=") && strings.HasPrefix(w, f) }):
			_, v, _ := strings.Cut(w, "=")
			pos = append(pos, v)
		case s.shapes != nil && s.shapes.MatchString(w):
		case s.short != "" && !strings.HasPrefix(w, "--") && strings.Trim(w[1:], s.short) == "":
		default:
			return false // any other option (abbreviations, --x spellings included)
		}
	}
	if s.grepR && slices.ContainsFunc(args, func(w string) bool {
		return !strings.HasPrefix(w, "--") && strings.HasPrefix(w, "-") && strings.ContainsAny(w, "rR")
	}) {
		// recursive grep must name its folder: the pattern (or -e) is not one
		plain, withE := 0, false
		for j := 0; j < len(args); j++ {
			switch w := args[j]; {
			case slices.Contains(s.valued, w):
				withE = withE || w == "-e"
				j++
			case !strings.HasPrefix(w, "-"):
				plain++
			}
		}
		if (withE && plain < 1) || (!withE && plain < 2) {
			return false
		}
		pos = append(pos, ".")
	}
	for _, p := range pos {
		if p == "" || slices.Contains(strings.Split(p, "/"), "..") {
			return false
		}
		if !s.read {
			if strings.HasPrefix(p, "/") {
				return false // runners take the project's own (relative) paths only
			}
			continue
		}
		real, err := ResolveNew(p, folder, r.Home)
		given, err2 := abs(p, folder, r.Home)
		if err != nil || err2 != nil || !r.within(real, folder) || r.sensitive([]string{real, filepath.Clean(given)}, true, contents) != "" {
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

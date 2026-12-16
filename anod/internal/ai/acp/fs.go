package acp

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"unicode/utf8"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/approve"
	"ano/anod/internal/ai/sandbox"
	"golang.org/x/sys/unix"
)

// What the agent may ask AnoShell to do (client methods of ACP v1). Every
// one goes through approve.Approvals in work mode, under the running turn's
// context (Stop, Close or a crash withdraws the card: denied). Chat mode
// serves none of them and refuses every permission request.

// maxFile bounds what a read (or a write card's "before") loads.
const maxFile = 16 << 20

func refused(msg string) error { return &rpcError{Code: -32000, Message: msg} }

var errChatMode = refused("AnoShell's chat mode gives the agent no files, terminal or permissions; start a work chat for that.")

func (e *Engine) onRequest(ch *chat, c *conn, method string, params json.RawMessage) (any, error) {
	e.mu.Lock()
	t, work, folder, ours := ch.t, ch.work, ch.folder, ch.c == c
	e.mu.Unlock()
	if method == "session/request_permission" {
		return e.permission(ch, t, work, ours, params), nil
	}
	switch method {
	case "fs/read_text_file", "fs/write_text_file", "terminal/create", "terminal/output",
		"terminal/wait_for_exit", "terminal/kill", "terminal/release":
	default:
		return nil, &rpcError{Code: -32601, Message: "method not found: " + method}
	}
	if !work {
		return nil, errChatMode
	}
	if !ours || t == nil || t.ctx.Err() != nil {
		return nil, refused("No turn is running in AnoShell.")
	}
	switch method {
	case "fs/read_text_file":
		return e.readFile(ch, t, folder, params)
	case "fs/write_text_file":
		return e.writeFile(ch, t, folder, params)
	case "terminal/create":
		return e.createTerm(ch, t, folder, params)
	}
	return e.termCall(ch, method, params)
}

// ── Permission requests ──

type permOption struct {
	OptionID string `json:"optionId"`
	Kind     string `json:"kind"`
}

type permParams struct {
	Title       string       `json:"title"`
	Description string       `json:"description"`
	ToolCall    *update      `json:"toolCall"`
	Options     []permOption `json:"options"`
	Subject     *struct {
		Type     string  `json:"type"`
		ToolCall *update `json:"toolCall"`
		Command  string  `json:"command"`
	} `json:"subject"` // ACP v2's shape, read too
}

func outcome(id string) map[string]any {
	if id == "" {
		return map[string]any{"outcome": map[string]any{"outcome": "cancelled"}}
	}
	return map[string]any{"outcome": map[string]any{"outcome": "selected", "optionId": id}}
}

// permission answers session/request_permission. Chat mode: the reject
// option, always. Work mode: a card; allowed → the agent's allow_once (never
// allow_always: "for this chat" is AnoShell's byte-exact memory, so the agent
// asks again and AnoShell answers from it); denied → reject_once; the turn
// ending first → cancelled.
func (e *Engine) permission(ch *chat, t *turn, work, ours bool, raw json.RawMessage) any {
	var p permParams
	json.Unmarshal(raw, &p)
	pick := func(kinds ...string) string {
		for _, k := range kinds {
			for _, o := range p.Options {
				if o.Kind == k && o.OptionID != "" {
					return o.OptionID
				}
			}
		}
		return ""
	}
	reject := pick("reject_once", "reject_always")
	if !work || !ours || t == nil || t.ctx.Err() != nil {
		return outcome(reject)
	}
	allow := pick("allow_once")
	if allow == "" {
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindError, Data: ch.name + " asked for a permission it only offered as \"always\"; AnoShell answers one request at a time, so it said no."})
		return outcome(reject)
	}
	tool, input := permInput(p)
	ok, _ := e.gate().Request(t.ctx, ch.id, tool, input, ch.folder)
	switch {
	case t.ctx.Err() != nil:
		return outcome("")
	case ok:
		return outcome(allow)
	}
	return outcome(reject)
}

// reserved: pi's tool names, which the rules and cards treat specially; an
// agent's free-text title must not be taken for one.
var reserved = map[string]bool{"bash": true, "read": true, "write": true, "edit": true, "ls": true, "grep": true, "find": true}

// permInput is what a permission card shows: a command (execute with a
// command) as bash, a single file diff as edit, anything else as a generic
// card with what the agent sent (title, kind, description, raw input,
// content, locations).
func permInput(p permParams) (string, map[string]any) {
	tc := p.ToolCall
	if tc == nil && p.Subject != nil {
		if p.Subject.Type == "command" && strings.TrimSpace(p.Subject.Command) != "" {
			return "bash", map[string]any{"command": p.Subject.Command}
		}
		tc = p.Subject.ToolCall
	}
	if tc == nil {
		tc = &update{}
	}
	in, _ := tc.RawInput.(map[string]any)
	if tc.Kind == "execute" {
		switch c := in["command"].(type) {
		case string:
			if strings.TrimSpace(c) != "" {
				return "bash", map[string]any{"command": c}
			}
		case []any:
			var words []string
			for _, w := range c {
				s, ok := w.(string)
				if !ok {
					words = nil
					break
				}
				words = append(words, quote(s))
			}
			if len(words) > 0 {
				return "bash", map[string]any{"command": strings.Join(words, " ")}
			}
		}
	}
	if tc.Kind == "edit" {
		var items []struct {
			Type    string  `json:"type"`
			Path    string  `json:"path"`
			OldText *string `json:"oldText"`
			NewText string  `json:"newText"`
		}
		if json.Unmarshal(tc.Content, &items) == nil && len(items) == 1 && items[0].Type == "diff" && items[0].Path != "" {
			old := ""
			if items[0].OldText != nil {
				old = *items[0].OldText
			}
			return "edit", map[string]any{"path": items[0].Path, "oldText": old, "newText": items[0].NewText}
		}
	}
	name := strings.TrimSpace(tc.Title)
	if name == "" {
		name = strings.TrimSpace(p.Title)
	}
	if name == "" {
		name = tc.Kind
	}
	if name == "" {
		name = "a tool"
	}
	if reserved[name] {
		name += " (agent tool)"
	}
	input := map[string]any{}
	add := func(k string, v any) {
		switch x := v.(type) {
		case nil:
			return
		case string:
			if strings.TrimSpace(x) == "" {
				return
			}
		case json.RawMessage:
			if len(x) == 0 || string(x) == "null" {
				return
			}
		case map[string]any:
			if len(x) == 0 {
				return
			}
		}
		input[k] = v
	}
	add("title", p.Title)
	add("description", p.Description)
	add("tool", tc.Title)
	add("kind", tc.Kind)
	add("rawInput", tc.RawInput)
	add("content", tc.Content)
	if len(tc.Locations) > 0 {
		input["locations"] = tc.Locations
	}
	return name, input
}

// ── Files ──

func (e *Engine) readFile(ch *chat, t *turn, folder string, raw json.RawMessage) (any, error) {
	var p struct {
		Path  string `json:"path"`
		Line  *int   `json:"line"`
		Limit *int   `json:"limit"`
	}
	if json.Unmarshal(raw, &p) != nil || !filepath.IsAbs(p.Path) {
		return nil, &rpcError{Code: -32602, Message: "path must be an absolute path"}
	}
	if (p.Line != nil && *p.Line < 1) || (p.Limit != nil && *p.Limit < 0) {
		return nil, &rpcError{Code: -32602, Message: "line starts at 1 and limit can't be negative"}
	}
	if ok, reason := e.gate().Request(t.ctx, ch.id, "read", map[string]any{"path": p.Path}, folder); !ok {
		return nil, refused(reason)
	}
	b, err := readBounded(p.Path)
	if err != nil {
		return nil, refused(err.Error())
	}
	s := string(b)
	if p.Line != nil || p.Limit != nil {
		s = lineRange(s, p.Line, p.Limit)
	}
	return map[string]any{"content": s}, nil
}

// lineRange: limit lines from line (1-based; nil = from the start / to the
// end), clamped without arithmetic that could overflow.
func lineRange(s string, line, limit *int) string {
	lines := strings.SplitAfter(s, "\n")
	from := 0
	if line != nil && *line > 1 {
		if *line-1 >= len(lines) {
			return ""
		}
		from = *line - 1
	}
	to := len(lines)
	if limit != nil && *limit < len(lines)-from {
		to = from + max(*limit, 0)
	}
	return strings.Join(lines[from:to], "")
}

func readBounded(path string) ([]byte, error) {
	fi, err := os.Stat(path)
	if err != nil {
		return nil, err
	}
	if !fi.Mode().IsRegular() {
		return nil, errors.New(path + " isn't a regular file")
	}
	if fi.Size() > maxFile {
		return nil, fmt.Errorf("%s is larger than %d MB", path, maxFile>>20)
	}
	return os.ReadFile(path)
}

// writeFile: a new file shows as a write card (its whole content); an
// existing one as an edit card with the lines that change.
func (e *Engine) writeFile(ch *chat, t *turn, folder string, raw json.RawMessage) (any, error) {
	var p struct {
		Path    string  `json:"path"`
		Content *string `json:"content"`
	}
	if json.Unmarshal(raw, &p) != nil || !filepath.IsAbs(p.Path) || p.Content == nil {
		return nil, &rpcError{Code: -32602, Message: "path must be an absolute path, and content is required"}
	}
	var roots []string // behind the wall: where AnoShell may write for the agent
	e.mu.Lock()
	wall := ch.wall
	e.mu.Unlock()
	if wall {
		roots = e.writeRoots(ch)
		if _, err := beneath(roots, p.Path, folder, e.Home); err != nil {
			e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindError, Data: ch.name + " asked AnoShell to write " + p.Path + "; in a sandboxed chat it may only write inside the chat's folder, so AnoShell said no."})
			return nil, refused("In this sandboxed chat AnoShell writes only inside the chat's folder (" + folder + ").")
		}
	}
	tool, input := "write", map[string]any{"path": p.Path, "content": *p.Content}
	mode := fs.FileMode(0o644)
	if fi, err := os.Stat(p.Path); err == nil && fi.Mode().IsRegular() {
		mode = fi.Mode().Perm()
		input["replaces"] = int(fi.Size())
		// The old content goes on the card (a diff) only where a read would be
		// allowed without asking: never a sensitive or outside file's content.
		g := e.gate()
		if g.Rules.Check("read", map[string]any{"path": p.Path}, folder, nil).Verdict == approve.Allow {
			if old, err := readBounded(p.Path); err == nil && utf8.Valid(old) {
				o, n := changed(string(old), *p.Content)
				tool, input = "edit", map[string]any{"path": p.Path, "oldText": o, "newText": n}
			}
		}
	}
	if wall {
		input["note"] = approve.Note("AnoShell writes this for the agent, outside its sandbox (a sandboxed chat may only write in its folder).")
	}
	if ok, reason := e.gate().Request(t.ctx, ch.id, tool, input, folder); !ok {
		return nil, refused(reason)
	}
	if wall { // again at write time, and the kernel keeps the open beneath the folder (a link swapped in meanwhile can't lead out)
		root, err := beneath(roots, p.Path, folder, e.Home)
		if err != nil {
			return nil, refused("In this sandboxed chat AnoShell writes only inside the chat's folder.")
		}
		if err := writeBeneath(root, p.Path, []byte(*p.Content), mode); err != nil {
			return nil, refused(err.Error())
		}
		return map[string]any{}, nil
	}
	if err := os.MkdirAll(filepath.Dir(p.Path), 0o755); err != nil {
		return nil, refused(err.Error())
	}
	if err := os.WriteFile(p.Path, []byte(*p.Content), mode); err != nil {
		return nil, refused(err.Error())
	}
	return map[string]any{}, nil
}

// writeRoots: where AnoShell writes for a sandboxed agent: the chat folder
// (links resolved). The agent writes its own state itself.
func (e *Engine) writeRoots(ch *chat) []string {
	if r, err := filepath.EvalSymlinks(ch.folder); err == nil {
		return []string{r}
	}
	return nil
}

// beneath: the root that path (links followed) lies in.
func beneath(roots []string, path, folder, home string) (string, error) {
	real, err := approve.ResolveNew(path, folder, home)
	if err != nil {
		return "", err
	}
	for _, r := range roots {
		if real == r || strings.HasPrefix(real, r+"/") {
			return r, nil
		}
	}
	return "", errors.New("outside")
}

// writeBeneath writes path's resolved form under root with openat2
// RESOLVE_BENEATH: no link or .. inside root can lead the write out of it.
// Missing folders are made the same way.
func writeBeneath(root, path string, data []byte, mode fs.FileMode) error {
	real, err := approve.ResolveNew(path, root, root)
	if err != nil {
		return err
	}
	rel, err := filepath.Rel(root, real)
	if err != nil || rel == "." || strings.HasPrefix(rel, "..") {
		return errors.New("not a file in the chat's folder")
	}
	rfd, err := unix.Open(root, unix.O_PATH|unix.O_DIRECTORY|unix.O_CLOEXEC, 0)
	if err != nil {
		return err
	}
	defer unix.Close(rfd)
	how := func(flags uint64, m uint32) *unix.OpenHow {
		return &unix.OpenHow{Flags: flags | unix.O_CLOEXEC, Mode: uint64(m), Resolve: unix.RESOLVE_BENEATH | unix.RESOLVE_NO_MAGICLINKS}
	}
	dir := filepath.Dir(rel)
	if dir != "." {
		parts := strings.Split(dir, "/")
		for i := range parts {
			sub := strings.Join(parts[:i+1], "/")
			if fd, err := unix.Openat2(rfd, sub, how(unix.O_PATH|unix.O_DIRECTORY, 0)); err == nil {
				unix.Close(fd)
				continue
			}
			pfd := rfd
			if i > 0 {
				if pfd, err = unix.Openat2(rfd, strings.Join(parts[:i], "/"), how(unix.O_PATH|unix.O_DIRECTORY, 0)); err != nil {
					return err
				}
			}
			err := unix.Mkdirat(pfd, parts[i], 0o755)
			if pfd != rfd {
				unix.Close(pfd)
			}
			if err != nil && !errors.Is(err, unix.EEXIST) {
				return err
			}
		}
	}
	fd, err := unix.Openat2(rfd, rel, how(unix.O_WRONLY|unix.O_CREAT|unix.O_TRUNC, uint32(mode.Perm())))
	if err != nil {
		return err
	}
	f := os.NewFile(uintptr(fd), real)
	defer f.Close()
	_, err = f.Write(data)
	return err
}

// changed cuts the lines old and new share at the start and the end, leaving
// the lines that change (what an edit card shows).
func changed(old, new string) (string, string) {
	a, b := strings.SplitAfter(old, "\n"), strings.SplitAfter(new, "\n")
	i := 0
	for i < len(a) && i < len(b) && a[i] == b[i] {
		i++
	}
	j := 0
	for j < len(a)-i && j < len(b)-i && a[len(a)-1-j] == b[len(b)-1-j] {
		j++
	}
	trim := func(l []string) string { return strings.TrimSuffix(strings.Join(l, ""), "\n") }
	return trim(a[i : len(a)-j]), trim(b[i : len(b)-j])
}

// ── Terminals ──

// term is one command the agent asked AnoShell to run: its own process
// group, output kept up to its byte limit (oldest dropped).
type term struct {
	cmd       *exec.Cmd
	mu        sync.Mutex
	out       []byte
	limit     int
	truncated bool
	done      chan struct{}
	code      *int
	signal    *string
}

func (t *term) Write(p []byte) (int, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.out = append(t.out, p...)
	if len(t.out) > t.limit {
		cut := len(t.out) - t.limit
		for cut < len(t.out) && !utf8.RuneStart(t.out[cut]) { // a character boundary
			cut++
		}
		t.out = append([]byte(nil), t.out[cut:]...)
		t.truncated = true
	}
	return len(p), nil
}

func (t *term) kill() {
	select {
	case <-t.done:
	default:
		syscall.Kill(-t.cmd.Process.Pid, syscall.SIGKILL)
	}
}

var plainWord = regexp.MustCompile(`^[A-Za-z0-9_./=:,@%+-]+$`)

// quote is s as one shell word.
func quote(s string) string {
	if plainWord.MatchString(s) {
		return s
	}
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

// shellChars: a command with no args that has these is a shell line: it runs
// with sh -c, exactly as the card showed it.
const shellChars = " \t\n;&|<>$`'\"()*?[]{}~\\#"

// termLine is the command as the card shows it (and as the rules judge it):
// VAR=value prefixes, the command and its args as shell words, and a cd first
// when it runs outside the chat's folder.
func termLine(command string, args []string, env [][2]string, cwd, folder string) string {
	var parts []string
	for _, kv := range env {
		parts = append(parts, kv[0]+"="+quote(kv[1]))
	}
	if len(args) == 0 {
		parts = append(parts, command)
	} else {
		parts = append(parts, quote(command))
		for _, a := range args {
			parts = append(parts, quote(a))
		}
	}
	line := strings.Join(parts, " ")
	if cwd != "" && filepath.Clean(cwd) != filepath.Clean(folder) {
		line = "cd " + quote(cwd) + " && " + line
	}
	return line
}

func (e *Engine) createTerm(ch *chat, t *turn, folder string, raw json.RawMessage) (any, error) {
	var p struct {
		Command string   `json:"command"`
		Args    []string `json:"args"`
		Env     []struct {
			Name  string `json:"name"`
			Value string `json:"value"`
		} `json:"env"`
		Cwd             string `json:"cwd"`
		OutputByteLimit *int   `json:"outputByteLimit"`
	}
	if json.Unmarshal(raw, &p) != nil || strings.TrimSpace(p.Command) == "" {
		return nil, &rpcError{Code: -32602, Message: "command is required"}
	}
	if p.Cwd != "" && !filepath.IsAbs(p.Cwd) {
		return nil, &rpcError{Code: -32602, Message: "cwd must be an absolute path"}
	}
	var env [][2]string
	for _, v := range p.Env {
		if !envRe.MatchString(v.Name) {
			return nil, &rpcError{Code: -32602, Message: "bad environment variable name"}
		}
		env = append(env, [2]string{v.Name, v.Value})
	}
	line := termLine(p.Command, p.Args, env, p.Cwd, folder)
	e.mu.Lock()
	wall := ch.wall
	e.mu.Unlock()
	// Outside is offered only without the agent's variables: they'd run on the host unsandboxed.
	o, reason, _ := e.gate().Ask(t.ctx, ch.id, "bash", map[string]any{"command": line}, folder, wall && len(env) == 0)
	if o == approve.Denied {
		return nil, refused(reason)
	}
	argv := []string{p.Command}
	if len(p.Args) == 0 && strings.ContainsAny(p.Command, shellChars) {
		argv = []string{"/bin/sh", "-c", p.Command} // the line the user approved, as a shell runs it
	} else {
		argv = append(argv, p.Args...)
	}
	dir := folder
	if p.Cwd != "" {
		dir = p.Cwd
	}
	cmdEnv := os.Environ()
	switch {
	case wall && o == approve.Allowed: // inside the wall too; the agent's variables only inside
		prof, _, _ := e.profile(ch, nil)
		prof.Chdir, prof.Env = dir, env
		var err error
		if argv, cmdEnv, err = sandbox.Wrap(prof, argv); err != nil {
			return nil, refused(err.Error())
		}
	case o == approve.Allowed: // the safety net: as the card showed it
		for _, kv := range env {
			cmdEnv = append(cmdEnv, kv[0]+"="+kv[1])
		}
	} // Outside: anod's own environment, nothing of the agent's (none was offered with any)
	cmd := exec.Command(argv[0], argv[1:]...)
	cmd.Dir = dir
	cmd.Env = cmdEnv
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGKILL}
	limit := 1 << 20
	if p.OutputByteLimit != nil && *p.OutputByteLimit >= 0 {
		limit = min(*p.OutputByteLimit, maxFile)
	}
	tm := &term{cmd: cmd, limit: limit, done: make(chan struct{})}
	cmd.Stdout, cmd.Stderr = tm, tm
	if err := cmd.Start(); err != nil {
		return nil, refused("couldn't run it: " + err.Error())
	}
	go func() {
		cmd.Wait()
		tm.mu.Lock()
		if cmd.ProcessState == nil {
			code := -1
			tm.code = &code
		} else if st, ok := cmd.ProcessState.Sys().(syscall.WaitStatus); ok && st.Signaled() {
			s := st.Signal().String()
			tm.signal = &s
		} else {
			code := cmd.ProcessState.ExitCode()
			tm.code = &code
		}
		tm.mu.Unlock()
		close(tm.done)
	}()
	e.mu.Lock()
	if ch.terms == nil {
		ch.terms = map[string]*term{}
	}
	ch.nterm++
	id := fmt.Sprintf("term-%d", ch.nterm)
	ch.terms[id] = tm
	// The turn may have ended (and killTerms run) while it started: its
	// cancel comes before killTerms takes e.mu, so either killTerms saw this
	// terminal or the context says so here.
	stale := t.ctx.Err() != nil
	if stale {
		delete(ch.terms, id)
	}
	e.mu.Unlock()
	if stale {
		tm.kill()
		return nil, refused("The turn ended before the command started.")
	}
	return map[string]any{"terminalId": id}, nil
}

func (tm *term) status() map[string]any {
	select {
	case <-tm.done:
	default:
		return nil
	}
	tm.mu.Lock()
	defer tm.mu.Unlock()
	return map[string]any{"exitCode": tm.code, "signal": tm.signal}
}

func (e *Engine) termCall(ch *chat, method string, raw json.RawMessage) (any, error) {
	var p struct {
		TerminalID string `json:"terminalId"`
	}
	json.Unmarshal(raw, &p)
	e.mu.Lock()
	tm := ch.terms[p.TerminalID]
	if method == "terminal/release" {
		delete(ch.terms, p.TerminalID)
	}
	e.mu.Unlock()
	if tm == nil {
		return nil, &rpcError{Code: -32602, Message: "no such terminal"}
	}
	switch method {
	case "terminal/output":
		r := map[string]any{}
		if st := tm.status(); st != nil {
			r["exitStatus"] = st
		}
		tm.mu.Lock()
		r["output"], r["truncated"] = string(tm.out), tm.truncated
		tm.mu.Unlock()
		return r, nil
	case "terminal/wait_for_exit":
		<-tm.done // a stopped turn kills its terminals
		return tm.status(), nil
	case "terminal/kill", "terminal/release":
		tm.kill()
	}
	return map[string]any{}, nil
}

// killTerms ends (and forgets) every command the chat's agent started
// through AnoShell (turn end, Stop, Close, the agent gone).
func (e *Engine) killTerms(ch *chat) {
	e.mu.Lock()
	var list []*term
	for _, tm := range ch.terms {
		list = append(list, tm)
	}
	ch.terms = nil
	e.mu.Unlock()
	for _, tm := range list {
		tm.kill()
	}
}

// Package acp is the AI sidebar's "your own harness" engine: any agent that
// speaks the Agent Client Protocol (ACP v1, JSON-RPC over stdio), started
// from its command (ai.harnesses, or a preset found on PATH). A chat's model
// is the agent's id. AnoShell is the ACP client.
//
// Chat mode advertises no file system and no terminal, refuses every
// permission request (reject_once) and every fs/terminal request. Work mode
// advertises fs.readTextFile, fs.writeTextFile and terminal and serves them
// itself, each through approve.Approvals (the same rules as pi); the agent's
// own session/request_permission becomes a card too (fs.go). An agent decides
// for itself what it asks about: tools it runs internally without asking
// aren't gated.
//
// History: anod stores the messages (the Manager's message file). A chat's
// ACP session id is kept in Dir/acp-sessions.json; a later process reloads it
// with session/load when the agent offers loadSession (its replay is not
// shown again). Otherwise, and for forks, moves and agent changes, a new
// session starts and its first prompt carries the conversation so far as
// text.
//
// Idle: no process until a chat's first send; it stays between turns only
// while an AI panel is shown (Shown); it is stopped when the chat closes,
// anod exits, a turn ends with no panel shown, or the last panel is hidden
// (Release). No timers.
package acp

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/approve"
	"ano/anod/internal/ai/sandbox"
)

// Agent is one ACP agent AnoShell can start.
type Agent struct {
	ID, Name string
	Argv     []string // the program and its arguments (never run through a shell)
	Env      []string // variable names whose values come from secrets/ai-env-<name, lower case>
	// Behind the security wall ("~/x"; "~/x/" is a folder, made when its
	// parent exists; "{project}" is the chat folder as Claude Code names it):
	// State is written through to the host (plain session/history files only,
	// nothing the tool runs later); Private gets a fresh empty folder per
	// chat, so nothing written there reaches the host (snapshots, todos,
	// logs, memory, git folders the tool runs git on). Everything else in
	// home, settings, hooks and logins included, is read-only.
	// ai.harnesses: stateDirs (State only).
	State, Private []string
	// Copy: files in one folder that mix sessions with things the agent
	// acts on (OpenCode's opencode.db: stored permissions, MCP commands,
	// credentials, well-known sources): behind the wall that folder is a
	// private copy holding just these files; nothing is written back.
	Copy []string
}

// Presets are offered when their program is on PATH.
var Presets = []Agent{
	// Claude Code runs a shell-snapshots file before every command and loads
	// projects/*/memory into later sessions: both private. Only this chat
	// folder's own session files are written through.
	{ID: "claude-code", Name: "Claude Code", Argv: []string{"claude-code-acp"},
		State: []string{"~/.claude/projects/{project}/", "~/.claude/history.jsonl"},
		Private: []string{"~/.claude/projects/{project}/memory/", "~/.claude/shell-snapshots/", "~/.claude/todos/",
			"~/.claude/statsig/", "~/.claude/logs/", "~/.claude/session-env/", "~/.claude/file-history/",
			"~/.claude/debug/", "~/.claude/paste-cache/"}},
	{ID: "gemini", Name: "Gemini CLI", Argv: []string{"gemini", "--experimental-acp"}, Private: []string{"~/.gemini/tmp/"}},
	// Codex may restore a session's approval and sandbox policy on resume:
	// its sessions are private too.
	{ID: "codex", Name: "Codex", Argv: []string{"codex-acp"}, State: []string{"~/.codex/history.jsonl"},
		Private: []string{"~/.codex/sessions/", "~/.codex/log/"}},
	{ID: "opencode", Name: "OpenCode", Argv: []string{"opencode", "acp"}, Private: []string{"~/.local/state/opencode/"},
		Copy: []string{"~/.local/share/opencode/opencode.db", "~/.local/share/opencode/opencode.db-wal",
			"~/.local/share/opencode/opencode.db-shm", "~/.local/share/opencode/auth.json"}},
}

var idRe = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$`)
var envRe = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]{0,63}$`)

// ParseAgents reads ai.harnesses: [{id, name, command, args[], envSecrets[],
// stateDirs[]}] (stateDirs: "~/x" paths writable behind the security wall).
// command is a list (argv) or a string split like a shell would split words
// (quotes and backslashes, no expansion); args are appended. Entries without
// a usable id or command are skipped, and so are later duplicates of an id.
func ParseAgents(v any) []Agent {
	list, _ := v.([]any)
	var out []Agent
	seen := map[string]bool{}
	for _, x := range list {
		m, _ := x.(map[string]any)
		id, _ := m["id"].(string)
		if !idRe.MatchString(id) || seen[id] {
			continue
		}
		var argv []string
		switch c := m["command"].(type) {
		case string:
			w, err := SplitWords(c)
			if err != nil {
				continue
			}
			argv = w
		case []any:
			for _, s := range c {
				if s, ok := s.(string); ok {
					argv = append(argv, s)
				}
			}
		}
		if a, ok := m["args"].([]any); ok {
			for _, s := range a {
				if s, ok := s.(string); ok {
					argv = append(argv, s)
				}
			}
		}
		if len(argv) == 0 || argv[0] == "" {
			continue
		}
		a := Agent{ID: id, Name: id, Argv: argv}
		if n, _ := m["name"].(string); strings.TrimSpace(n) != "" {
			a.Name = strings.TrimSpace(n)
		}
		if sd, ok := m["stateDirs"].([]any); ok {
			for _, s := range sd {
				if s, ok := s.(string); ok && strings.HasPrefix(s, "~/") && !strings.Contains(s, "..") {
					a.State = append(a.State, s)
				}
			}
		}
		if es, ok := m["envSecrets"].([]any); ok {
			for _, s := range es {
				if s, ok := s.(string); ok && envRe.MatchString(s) {
					a.Env = append(a.Env, s)
				}
			}
		}
		seen[id] = true
		out = append(out, a)
	}
	return out
}

// SplitWords splits a command line into words the way a shell does for
// quoting only: whitespace separates, '…' is literal, "…" honours \" \\ \$ \`,
// a backslash outside quotes escapes the next character. Nothing is expanded.
func SplitWords(s string) ([]string, error) {
	var out []string
	var w strings.Builder
	in, quote := false, rune(0)
	rs := []rune(s)
	for i := 0; i < len(rs); i++ {
		r := rs[i]
		switch {
		case quote == '\'':
			if r == '\'' {
				quote = 0
			} else {
				w.WriteRune(r)
			}
		case quote == '"':
			switch {
			case r == '"':
				quote = 0
			case r == '\\' && i+1 < len(rs) && strings.ContainsRune(`"\$`+"`", rs[i+1]):
				i++
				w.WriteRune(rs[i])
			default:
				w.WriteRune(r)
			}
		case r == '\'' || r == '"':
			quote, in = r, true
		case r == '\\':
			if i+1 >= len(rs) {
				return nil, errors.New("a trailing backslash")
			}
			i++
			w.WriteRune(rs[i])
			in = true
		case r == ' ' || r == '\t' || r == '\n':
			if in {
				out = append(out, w.String())
				w.Reset()
				in = false
			}
		default:
			w.WriteRune(r)
			in = true
		}
	}
	if quote != 0 {
		return nil, errors.New("an unclosed quote")
	}
	if in {
		out = append(out, w.String())
	}
	return out, nil
}

// Available lists the configured agents, then each preset whose program is
// on PATH and whose id isn't configured.
func Available(configured []Agent) []Agent {
	out := append([]Agent{}, configured...)
	have := map[string]bool{}
	for _, a := range configured {
		have[a.ID] = true
	}
	for _, p := range Presets {
		if _, err := exec.LookPath(p.Argv[0]); err == nil && !have[p.ID] {
			out = append(out, p)
		}
	}
	return out
}

type Engine struct {
	Emit func(ai.Event)
	Home string // a chat without a folder runs here
	Dir  string // where acp-sessions.json is kept
	// Configured: ai.harnesses (ParseAgents), read at each start.
	Configured func() []Agent
	// Secret reads secrets/ai-<name> (ai.Key) for an agent's env values.
	Secret func(name string) (string, error)
	// Shown: is an AI panel on screen (Manager.Shown)? nil = always.
	Shown func() bool
	// Sensitive and WriteGuard: see approve.Rules.
	Sensitive  func() []string
	WriteGuard []string
	// InitTimeout bounds initialize and session/new|load (default 60 s);
	// StopTimeout how long Stop waits for the agent to answer the cancel
	// before it is killed (default 10 s).
	InitTimeout, StopTimeout time.Duration

	mu        sync.Mutex
	ctx       context.Context
	chats     map[string]*chat
	sessions  map[string]session // chat id → its ACP session (Dir/acp-sessions.json)
	approvals *approve.Approvals
}

// session is where a chat's ACP session lives: which agent, which folder.
type session struct {
	Agent string `json:"agent"`
	Cwd   string `json:"cwd"`
	ID    string `json:"id"`
}

type chat struct {
	id, agent, folder string
	work              bool
	wall              bool         // work mode behind the security wall: the agent and its terminals run inside bwrap
	hist              []ai.Message // user and assistant text so far (for seeding a new session)
	c                 *conn
	name              string // the agent's name (messages, errors)
	sid               string // the ACP session id on c
	loading           bool   // session/load is replaying: its updates aren't shown again
	t                 *turn
	terms             map[string]*term
	nterm             int
	private           string // chat mode: its empty private folder (chatDir), removed at Close
}

// chatDir makes a chat-mode chat's folder: empty and private (0700), never
// home. AnoShell refuses the agent's requests; the agent's own built-in tools
// may still run, in this empty folder. Under Dir its path stays the same for
// the chat (its agent session can load again); it is emptied at Start and
// removed at Close.
func (e *Engine) chatDir(id string) (string, error) {
	if e.Dir == "" || id == "" || id == "." || id == ".." || strings.ContainsAny(id, "/\\\x00") {
		return os.MkdirTemp("", "anoshell-acp-chat-")
	}
	base := filepath.Join(e.Dir, "acp-chat")
	if err := os.MkdirAll(base, 0o700); err != nil {
		return "", err
	}
	if err := os.Chmod(base, 0o700); err != nil {
		return "", err
	}
	d := filepath.Join(base, id)
	if err := os.RemoveAll(d); err != nil {
		return "", err
	}
	return d, os.Mkdir(d, 0o700)
}

// turn is one session/prompt until the agent answers it.
type turn struct {
	ctx      context.Context // ends with the turn: a pending card is withdrawn
	cancel   func()
	done     chan struct{}
	tag      string // tells this turn's tool steps from other turns'
	mu       sync.Mutex
	msgID    string
	text     strings.Builder
	thinking strings.Builder
	tools    map[string]map[string]any
	start    time.Time
	first    time.Time
	replied  bool
	ended    bool
}

func newID() string {
	b := make([]byte, 8)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func (e *Engine) shown() bool { return e.Shown == nil || e.Shown() }

func (e *Engine) agents() []Agent {
	var conf []Agent
	if e.Configured != nil {
		conf = e.Configured()
	}
	return Available(conf)
}

func (e *Engine) agent(id string) (Agent, error) {
	for _, a := range e.agents() {
		if a.ID == id {
			return a, nil
		}
	}
	if id == "" {
		return Agent{}, errors.New("this chat has no agent: set one up in Settings → Services → AI: your agents (ai.harnesses), or install one AnoShell knows (claude-code-acp, gemini, codex-acp, opencode), then pick it in the model menu")
	}
	return Agent{}, fmt.Errorf("there's no agent %q any more: set it up in Settings → Services → AI: your agents (ai.harnesses) or pick another in the model menu", id)
}

// Models lists the agents' ids (provider is ignored).
func (e *Engine) Models(context.Context, string, bool) ([]string, error) {
	out := []string{}
	for _, a := range e.agents() {
		out = append(out, a.ID)
	}
	return out, nil
}

// PickModel keeps an agent that exists; anything else picks the first one.
func (e *Engine) PickModel(_ context.Context, want string) (string, string) {
	list := e.agents()
	for _, a := range list {
		if a.ID == want {
			return want, ""
		}
	}
	if len(list) == 0 {
		return "", "No agent is set up: add one in Settings → Services → AI: your agents (ai.harnesses), or install one AnoShell knows (claude-code-acp, gemini, codex-acp, opencode)."
	}
	if want != "" && !strings.Contains(want, "/") { // a "provider/model" default is http's, not a missing agent
		return list[0].ID, fmt.Sprintf("There's no agent %q; using %s.", want, list[0].Name)
	}
	return list[0].ID, ""
}

// profile is the security wall for ch: home read-only, its folder writable,
// the sensitive paths hidden, and for its agent (nil for a terminal) the
// agent's State written through, its Private folders fresh and empty and its
// Copy folder a private copy (done: remove it when the agent has exited).
func (e *Engine) profile(ch *chat, a *Agent) (p sandbox.Profile, done func(), err error) {
	p = sandbox.Profile{Home: e.Home, Folder: ch.folder, Hide: approve.Rules{Sensitive: e.Sensitive}.SensitiveList()}
	done = func() {}
	if a == nil {
		return p, done, nil
	}
	state, private := a.State, a.Private
	proj, projOK := claudeProject(ch.folder)
	if !projOK { // a folder name AnoShell can't map: all of projects/ private (resume won't persist)
		state = slices.DeleteFunc(slices.Clone(state), func(s string) bool { return strings.Contains(s, "{project}") })
		private = append(slices.DeleteFunc(slices.Clone(private), func(s string) bool { return strings.Contains(s, "{project}") }),
			"~/.claude/projects/")
	}
	path := func(s string) string {
		w := filepath.Join(e.Home, strings.ReplaceAll(s[2:], "{project}", proj))
		if strings.HasSuffix(s, "/") && dirExists(filepath.Dir(w)) { // the agent is set up: its folder may not be yet
			os.MkdirAll(w, 0o700)
		}
		return w
	}
	for _, s := range state {
		if strings.HasPrefix(s, "~/") {
			p.Write = append(p.Write, path(s))
		}
	}
	for _, s := range private {
		if strings.HasPrefix(s, "~/") {
			p.Private = append(p.Private, path(s))
		}
	}
	if len(a.Copy) > 0 && strings.HasPrefix(a.Copy[0], "~/") {
		dir := filepath.Join(e.Home, filepath.Dir(a.Copy[0][2:]))
		if !dirExists(dir) {
			return p, done, nil
		}
		sweepCopies()
		tmp, err := os.MkdirTemp("", fmt.Sprintf("anoshell-wall-%d-", os.Getpid()))
		if err != nil {
			return p, done, err
		}
		var files []string
		for _, f := range a.Copy {
			if strings.HasPrefix(f, "~/") && filepath.Dir(filepath.Join(e.Home, f[2:])) == dir {
				files = append(files, filepath.Join(e.Home, f[2:]))
			}
		}
		if err := copyFiles(tmp, files); err != nil {
			os.RemoveAll(tmp)
			return p, done, fmt.Errorf("%s's data couldn't be copied for the sandbox: %v", a.Name, err)
		}
		p.Over = append(p.Over, [2]string{tmp, dir})
		done = func() { os.RemoveAll(tmp) }
	}
	return p, done, nil
}

// sweepCopies removes our private copies (logins among them) left by an anod
// that died without cleaning up: anoshell-wall-<pid>-* of a pid that's gone.
func sweepCopies() {
	dirs, _ := filepath.Glob(filepath.Join(os.TempDir(), "anoshell-wall-*"))
	for _, d := range dirs {
		fi, err := os.Lstat(d)
		if err != nil || !fi.IsDir() {
			continue
		}
		if st, ok := fi.Sys().(*syscall.Stat_t); !ok || st.Uid != uint32(os.Getuid()) {
			continue
		}
		pid, _ := strconv.Atoi(strings.SplitN(strings.TrimPrefix(filepath.Base(d), "anoshell-wall-"), "-", 2)[0])
		if pid == os.Getpid() || (pid > 0 && syscall.Kill(pid, 0) != syscall.ESRCH) {
			continue // ours now, or a live anod's
		}
		os.RemoveAll(d)
	}
}

// copyFiles copies the files that exist into dst, again while any of them
// changes during the copy (a SQLite file with its -wal/-shm must be taken
// together).
// ponytail: size+mtime stamps, not a SQLite backup; a writer that changes a
// file within the same nanosecond and size goes unseen.
func copyFiles(dst string, files []string) error {
	stamp := func() string {
		var b strings.Builder
		for _, f := range files {
			if fi, err := os.Stat(f); err == nil {
				fmt.Fprintf(&b, "%d.%d;", fi.Size(), fi.ModTime().UnixNano())
			} else {
				b.WriteString("-;")
			}
		}
		return b.String()
	}
	for try := 0; try < 5; try++ {
		before := stamp()
		for _, f := range files {
			to := filepath.Join(dst, filepath.Base(f))
			b, err := os.ReadFile(f)
			if errors.Is(err, fs.ErrNotExist) {
				os.Remove(to)
				continue
			} else if err != nil {
				return err
			}
			if err := os.WriteFile(to, b, 0o600); err != nil {
				return err
			}
		}
		if stamp() == before {
			return nil
		}
		time.Sleep(100 * time.Millisecond)
	}
	return errors.New("its files kept changing (is it running elsewhere? close it and try again)")
}

// claudeProject is folder as Claude Code names its projects/ entry: every
// character that isn't a letter or digit becomes "-" (seen on disk for "/"
// and "."; other characters aren't trusted: ok is false).
func claudeProject(folder string) (string, bool) {
	ok := true
	name := strings.Map(func(r rune) rune {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9':
			return r
		case r != '/' && r != '.' && r != '-':
			ok = false
		}
		return '-'
	}, folder)
	return name, ok
}

func (e *Engine) gate() *approve.Approvals {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.approvals == nil {
		e.approvals = &approve.Approvals{Rules: approve.Rules{Home: e.Home, Sensitive: e.Sensitive, WriteGuard: e.WriteGuard}, Emit: e.Emit}
	}
	return e.approvals
}

func (e *Engine) Start(ctx context.Context, c *ai.Chat) error {
	e.gate()
	work := c.Mode == "work"
	folder := c.Folder
	if folder == "" {
		folder = e.Home
	}
	e.mu.Lock()
	var oldc *conn
	if old := e.chats[c.ID]; old != nil && old.c != nil { // restarted with a new agent or folder: stopped before its folder is emptied
		oldc, old.c = old.c, nil
	}
	e.mu.Unlock()
	if oldc != nil {
		oldc.kill()
	}
	if !work { // never home: the agent's own built-in tools may still run in it
		var err error
		if folder, err = e.chatDir(c.ID); err != nil {
			return fmt.Errorf("AnoShell couldn't make the chat's empty folder: %v", err)
		}
	}
	if s, ok := e.session(c.ID); ok && (s.Agent != c.Model || filepath.Clean(s.Cwd) != filepath.Clean(folder)) {
		e.dropSession(c.ID) // a new agent or folder (SetModel, Move): the next send starts a new session
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.chats == nil {
		e.chats = map[string]*chat{}
	}
	e.ctx = ctx
	if old := e.chats[c.ID]; old != nil && old.private != "" && old.private != folder {
		os.RemoveAll(old.private)
	}
	e.approvals.Forget(c.ID)
	ch := &chat{id: c.ID, agent: c.Model, folder: folder, work: work, wall: c.Wall()}
	if !work {
		ch.private = folder
	}
	for _, m := range c.Messages {
		if (m.Role == "user" || m.Role == "assistant") && strings.TrimSpace(m.Content) != "" {
			ch.hist = append(ch.hist, ai.Message{Role: m.Role, Content: m.Content})
		}
	}
	e.chats[c.ID] = ch
	return nil
}

func (e *Engine) Send(_ context.Context, chatID, text string) error {
	e.mu.Lock()
	ch := e.chats[chatID]
	if ch == nil {
		e.mu.Unlock()
		return errors.New("chat not started")
	}
	if ch.t != nil {
		e.mu.Unlock()
		return errors.New("a turn is still running")
	}
	base := e.ctx
	if base == nil {
		base = context.Background()
	}
	t := &turn{done: make(chan struct{}), start: time.Now(), tag: newID()[:6], tools: map[string]map[string]any{}}
	t.ctx, t.cancel = context.WithCancel(base)
	ch.t = t
	e.mu.Unlock()
	e.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: ai.StateWorking})
	go e.run(ch, t, text)
	return nil
}

// run is one turn: the agent started (and its session opened) if needed,
// then session/prompt until the agent answers it.
func (e *Engine) run(ch *chat, t *turn, text string) {
	e.mu.Lock()
	c := ch.c
	e.mu.Unlock()
	seed := false
	if c == nil {
		var err error
		if c, seed, err = e.connect(ch, t); err != nil {
			if t.ctx.Err() != nil {
				e.endTurn(ch, t, "", ai.StateStopped)
			} else {
				e.endTurn(ch, t, err.Error(), ai.StateIdle)
			}
			return
		}
	}
	if t.ctx.Err() != nil { // stopped while the agent was starting
		e.endTurn(ch, t, "", ai.StateStopped)
		return
	}
	e.mu.Lock()
	sid, prompt := ch.sid, text
	if seed {
		prompt = transcript(ch.hist) + text
	}
	ch.hist = append(ch.hist, ai.Message{Role: "user", Content: text})
	e.mu.Unlock()
	base := e.ctx
	if base == nil {
		base = context.Background()
	}
	// Stop goes through session/cancel, not this context: the agent answers the
	// prompt with stopReason "cancelled".
	res, err := c.call(base, "session/prompt", map[string]any{"sessionId": sid,
		"prompt": []map[string]any{{"type": "text", "text": prompt}}})
	switch {
	case errors.Is(err, errStopped):
		if c.wasKilled() {
			e.endTurn(ch, t, "", ai.StateStopped)
		} else { // crashed mid-turn
			e.endTurn(ch, t, c.exitText(ch.name), ai.StateInterrupted)
		}
	case err != nil:
		e.endTurn(ch, t, fmt.Sprintf("%s refused the message: %s", ch.name, ai.Scrub(err.Error())), ai.StateIdle)
	default:
		var r struct {
			StopReason string `json:"stopReason"`
		}
		json.Unmarshal(res, &r)
		switch r.StopReason {
		case "cancelled":
			e.endTurn(ch, t, "", ai.StateStopped)
		case "max_tokens":
			e.endTurn(ch, t, ch.name+" stopped: it reached its token limit.", ai.StateIdle)
		case "max_turn_requests":
			e.endTurn(ch, t, ch.name+" stopped: it reached its limit of model requests for one turn.", ai.StateIdle)
		case "refusal":
			e.endTurn(ch, t, ch.name+" refused to go on.", ai.StateIdle)
		default:
			e.endTurn(ch, t, "", ai.StateIdle)
		}
	}
}

// transcript is the conversation so far, as text ahead of a new session's
// first prompt.
// maxSeed bounds the transcript: the latest messages that fit are kept.
const maxSeed = 64 << 10

func transcript(hist []ai.Message) string {
	if len(hist) == 0 {
		return ""
	}
	var parts []string
	size := 0
	for i := len(hist) - 1; i >= 0; i-- {
		who := "User"
		if hist[i].Role == "assistant" {
			who = "Assistant"
		}
		p := who + ": " + hist[i].Content + "\n\n"
		if size+len(p) > maxSeed {
			if len(parts) == 0 { // the last message alone is too long: its end
				r := []rune(p)
				p = who + ": …" + string(r[max(0, len(r)-maxSeed/4):])
				parts = append(parts, p)
			}
			parts = append(parts, "(earlier messages omitted)\n\n")
			break
		}
		size += len(p)
		parts = append(parts, p)
	}
	var b strings.Builder
	b.WriteString("[AnoShell: this conversation started in an earlier session that you can't see. Here it is so far:]\n\n")
	for i := len(parts) - 1; i >= 0; i-- {
		b.WriteString(parts[i])
	}
	b.WriteString("[End of the earlier conversation. The new message follows.]\n\n")
	return b.String()
}

// connect starts the chat's agent, initializes it (capabilities by mode) and
// opens its session: session/load when the agent offers it and the chat has
// one for this agent and folder, else session/new (seed: the prompt carries
// the history).
func (e *Engine) connect(ch *chat, t *turn) (*conn, bool, error) {
	a, err := e.agent(ch.agent)
	if err != nil {
		return nil, false, err
	}
	var env []string
	for _, n := range a.Env {
		v := ""
		if e.Secret != nil {
			v, err = e.Secret("env-" + strings.ToLower(n))
		}
		if err != nil || v == "" {
			return nil, false, fmt.Errorf("%s needs %s, which isn't saved: add it in Settings → Services → AI: your agents", a.Name, n)
		}
		env = append(env, n+"="+v)
	}
	bin, err := exec.LookPath(a.Argv[0])
	if err != nil {
		return nil, false, fmt.Errorf("AnoShell can't find %q for %s: install it or fix its command in Settings → Services → AI: your agents", a.Argv[0], a.Name)
	}
	argv := append([]string{bin}, a.Argv[1:]...)
	cleanup := func() {}
	if ch.work && ch.wall { // never a silent fall back to the safety net
		if err := sandbox.Available(); err != nil {
			return nil, false, err
		}
		prof, done, err := e.profile(ch, &a)
		if err != nil {
			return nil, false, err
		}
		cleanup = done
		for _, kv := range env { // its secrets go inside only, in bwrap's environment (never its argv)
			k, v, _ := strings.Cut(kv, "=")
			if sandbox.Unsafe(k) {
				done()
				return nil, false, fmt.Errorf("%s's variable %s changes how programs load, so it can't be passed into the sandbox: rename it in Settings → Services → AI: your agents, or use the safety net", a.Name, k)
			}
			prof.Env = append(prof.Env, [2]string{k, v})
		}
		if argv, env, err = sandbox.Wrap(prof, argv); err != nil {
			done()
			return nil, false, err
		}
	} else {
		env = append(os.Environ(), env...)
	}
	ctx := e.ctx
	if ctx == nil {
		ctx = context.Background()
	}
	var c *conn
	c, err = start(ctx, argv, ch.folder, env, handlers{
		notify:  func(c *conn, m string, p json.RawMessage) { e.onNotify(ch, c, m, p) },
		request: func(c *conn, m string, p json.RawMessage) (any, error) { return e.onRequest(ch, c, m, p) },
		exit:    func(c *conn) { e.onExit(ch, c); cleanup() },
	})
	if err != nil {
		cleanup()
		return nil, false, fmt.Errorf("%s didn't start: %s", a.Name, ai.Scrub(err.Error()))
	}
	e.mu.Lock()
	ch.c, ch.name, ch.sid = c, a.Name, ""
	e.mu.Unlock()
	fail := func(what string, err error) (*conn, bool, error) {
		c.kill()
		e.mu.Lock()
		if ch.c == c {
			ch.c = nil
		}
		e.mu.Unlock()
		if errors.Is(err, errStopped) {
			return nil, false, errors.New(c.exitText(a.Name) + " (it may not speak ACP, or needs a login in a terminal first)")
		}
		return nil, false, fmt.Errorf("%s: %s %s", a.Name, what, ai.Scrub(err.Error()))
	}
	to := e.InitTimeout
	if to == 0 {
		to = 60 * time.Second
	}
	ictx, cancel := context.WithTimeout(t.ctx, to)
	defer cancel()
	res, err := c.call(ictx, "initialize", map[string]any{
		"protocolVersion": 1,
		"clientCapabilities": map[string]any{
			"fs":       map[string]any{"readTextFile": ch.work, "writeTextFile": ch.work},
			"terminal": ch.work,
		},
		"clientInfo": map[string]any{"name": "AnoShell", "version": "1"},
	})
	if err != nil {
		return fail("didn't start as an ACP agent:", err)
	}
	var init struct {
		AgentCapabilities struct {
			LoadSession bool `json:"loadSession"`
		} `json:"agentCapabilities"`
	}
	json.Unmarshal(res, &init)
	if s, ok := e.session(ch.id); ok && init.AgentCapabilities.LoadSession && s.Agent == a.ID && filepath.Clean(s.Cwd) == filepath.Clean(ch.folder) {
		e.mu.Lock()
		ch.loading = true
		e.mu.Unlock()
		_, err := c.call(ictx, "session/load", map[string]any{"sessionId": s.ID, "cwd": ch.folder, "mcpServers": []any{}})
		e.mu.Lock()
		ch.loading = false
		if err == nil {
			ch.sid = s.ID
		}
		e.mu.Unlock()
		if err == nil {
			return c, false, nil
		}
		if errors.Is(err, errStopped) || t.ctx.Err() != nil {
			return fail("couldn't reopen its session:", err)
		}
	}
	res, err = c.call(ictx, "session/new", map[string]any{"cwd": ch.folder, "mcpServers": []any{}})
	if err != nil {
		return fail("couldn't start a session:", err)
	}
	var ns struct {
		SessionID string `json:"sessionId"`
	}
	if json.Unmarshal(res, &ns) != nil || ns.SessionID == "" {
		return fail("couldn't start a session:", errors.New("no session id"))
	}
	e.mu.Lock()
	ch.sid = ns.SessionID
	seed := len(ch.hist) > 0
	e.mu.Unlock()
	e.saveSession(ch.id, session{Agent: a.ID, Cwd: ch.folder, ID: ns.SessionID})
	return c, seed, nil
}

// update is the part of a session/update the engine reads.
type update struct {
	SessionUpdate string          `json:"sessionUpdate"`
	Content       json.RawMessage `json:"content"`
	ToolCallID    string          `json:"toolCallId"`
	Title         string          `json:"title"`
	Kind          string          `json:"kind"`
	Status        string          `json:"status"`
	RawInput      any             `json:"rawInput"` // an object for most agents
	Locations     []struct {
		Path string `json:"path"`
	} `json:"locations"`
	Entries []map[string]any `json:"entries"`
}

// onNotify handles session/update (reader goroutine, in order).
func (e *Engine) onNotify(ch *chat, c *conn, method string, params json.RawMessage) {
	if method != "session/update" {
		return
	}
	var n struct {
		SessionID string `json:"sessionId"`
		Update    update `json:"update"`
	}
	if json.Unmarshal(params, &n) != nil {
		return
	}
	e.mu.Lock()
	t, ok := ch.t, ch.c == c && !ch.loading && n.SessionID != "" && n.SessionID == ch.sid
	e.mu.Unlock()
	if !ok || t == nil {
		return
	}
	u := n.Update
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.ended {
		return
	}
	switch u.SessionUpdate {
	case "agent_message_chunk", "agent_thought_chunk":
		var b struct {
			Type string `json:"type"`
			Text string `json:"text"`
		}
		if json.Unmarshal(u.Content, &b) != nil || b.Type != "text" || b.Text == "" {
			return
		}
		if t.msgID == "" {
			t.msgID = newID()
		}
		if t.first.IsZero() {
			t.first = time.Now()
		}
		kind := ai.KindDelta
		if u.SessionUpdate == "agent_thought_chunk" {
			kind = ai.KindThinking
			t.thinking.WriteString(b.Text)
		} else {
			t.text.WriteString(b.Text)
		}
		e.Emit(ai.Event{Chat: ch.id, Kind: kind, MsgID: t.msgID, Data: b.Text})
	case "tool_call", "tool_call_update":
		if u.ToolCallID == "" {
			return
		}
		e.flushLocked(ch, t, "")
		d := t.tools[u.ToolCallID]
		if d == nil {
			d = map[string]any{"name": "tool", "status": "running"}
			t.tools[u.ToolCallID] = d
		}
		toolData(d, u)
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindTool, MsgID: "tool-" + t.tag + "-" + u.ToolCallID, Data: clone(d)})
	case "plan":
		e.flushLocked(ch, t, "")
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindPlan, MsgID: "plan-" + t.tag, Data: map[string]any{"entries": u.Entries}})
	}
}

func clone(m map[string]any) map[string]any {
	out := make(map[string]any, len(m))
	for k, v := range m {
		out[k] = v
	}
	return out
}

// toolData merges a tool_call(_update) into its step: title, kind, status
// (running|done|failed), the command or path it names, its text output
// (last 2000 characters).
func toolData(d map[string]any, u update) {
	if u.Title != "" {
		d["title"] = u.Title
	}
	if u.Kind != "" {
		d["kind"], d["name"] = u.Kind, u.Kind
	}
	switch u.Status {
	case "pending", "in_progress":
		d["status"] = "running"
	case "completed":
		d["status"] = "done"
	case "failed":
		d["status"] = "failed"
	}
	in, _ := u.RawInput.(map[string]any)
	if s, ok := in["command"].(string); ok && s != "" {
		d["command"] = s
	}
	if s, ok := in["path"].(string); ok && s != "" {
		d["path"] = s
	} else if len(u.Locations) > 0 && u.Locations[0].Path != "" {
		d["path"] = u.Locations[0].Path
	}
	var items []struct {
		Type    string `json:"type"`
		Path    string `json:"path"`
		Content struct {
			Type string `json:"type"`
			Text string `json:"text"`
		} `json:"content"`
	}
	if json.Unmarshal(u.Content, &items) == nil {
		var out []string
		for _, it := range items {
			switch {
			case it.Type == "content" && it.Content.Type == "text":
				out = append(out, it.Content.Text)
			case it.Type == "diff" && it.Path != "":
				d["path"] = it.Path
			}
		}
		if s := ai.Scrub(ai.RedactKeys(strings.Join(out, "\n"))); s != "" {
			if r := []rune(s); len(r) > 2000 {
				s = "…" + string(r[len(r)-2000:])
			}
			d["output"] = s
		}
	}
}

// flushLocked ends the reply being streamed (t.mu held): its final message,
// then errText on it when given.
func (e *Engine) flushLocked(ch *chat, t *turn, state string) {
	if t.msgID == "" {
		return
	}
	msg := ai.Message{ID: t.msgID, Role: "assistant", Content: t.text.String(), Thinking: t.thinking.String(), Model: ch.name, State: state}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindMessage, MsgID: t.msgID, Data: msg})
	if msg.Content != "" {
		e.mu.Lock()
		ch.hist = append(ch.hist, ai.Message{Role: "assistant", Content: msg.Content})
		e.mu.Unlock()
	}
	t.replied = true
	t.msgID = ""
	t.text.Reset()
	t.thinking.Reset()
}

// endTurn ends t once: the reply, an error, stats, the state; no process kept
// when no panel is shown (Idle rule).
func (e *Engine) endTurn(ch *chat, t *turn, errText, state string) {
	t.mu.Lock()
	if t.ended {
		t.mu.Unlock()
		return
	}
	t.cancel() // a card still up is withdrawn (denied)
	msgState := ""
	if state == ai.StateStopped {
		msgState = ai.StateStopped
	}
	id := t.msgID
	e.flushLocked(ch, t, msgState)
	t.ended = true
	t.mu.Unlock()
	e.killTerms(ch) // terminals end with the turn (the agent should have released them)
	e.mu.Lock()
	var drop *conn
	if ch.t == t {
		ch.t = nil
		if ch.c != nil && !e.shown() {
			drop, ch.c = ch.c, nil
		}
	}
	e.mu.Unlock()
	if drop != nil {
		go drop.kill()
	}
	if errText != "" {
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindError, MsgID: id, Data: errText})
	}
	if t.replied && state != ai.StateInterrupted {
		s := ai.Stats{Model: ch.name}
		if !t.first.IsZero() {
			ms := t.first.Sub(t.start).Milliseconds()
			s.TTFTMs = &ms
		}
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindStats, Data: s})
	}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindState, Data: state})
	close(t.done)
}

// onExit: the agent is gone; its terminals go with it. A running turn ends in
// run (its prompt call fails).
func (e *Engine) onExit(ch *chat, c *conn) {
	e.mu.Lock()
	if ch.c == c {
		ch.c = nil
	}
	e.mu.Unlock()
	e.killTerms(ch)
}

// Stop cancels the running turn (session/cancel) and waits until the agent
// has answered the prompt; one that doesn't within 10 s is stopped.
func (e *Engine) Stop(chatID string) error {
	e.mu.Lock()
	ch := e.chats[chatID]
	if ch == nil || ch.t == nil {
		e.mu.Unlock()
		return nil
	}
	t, c, sid := ch.t, ch.c, ch.sid
	e.mu.Unlock()
	e.gate().Withdraw(chatID) // cards go now, before the turn's end is reported
	wait := e.StopTimeout
	if wait == 0 {
		wait = 10 * time.Second
	}
	timeout := time.After(wait) // runs even if the agent never reads its stdin
	if c != nil && sid != "" {
		go c.notify("session/cancel", map[string]any{"sessionId": sid}) // a full pipe must not block Stop
	}
	t.cancel() // pending permission requests answer "cancelled"; cards withdrawn
	e.killTerms(ch)
	select {
	case <-t.done:
	case <-timeout:
		if c != nil {
			c.kill()
		}
		e.endTurn(ch, t, "", ai.StateStopped)
	}
	return nil
}

func (e *Engine) Close(chatID string) error {
	e.Stop(chatID)
	e.mu.Lock()
	ch := e.chats[chatID]
	delete(e.chats, chatID)
	var c *conn
	if ch != nil {
		c, ch.c = ch.c, nil
	}
	e.mu.Unlock()
	if c != nil {
		c.kill()
	}
	if ch != nil {
		e.killTerms(ch)
		if ch.private != "" {
			os.RemoveAll(ch.private)
		}
	}
	e.gate().Forget(chatID) // "allow for this chat" lasts while the chat is open
	return nil              // its session stays: reopened, the chat loads it again (Prune drops deleted chats')
}

// Prune drops the saved sessions of chats anod's index no longer has.
func (e *Engine) Prune(known map[string]bool) {
	if e.Dir == "" {
		return
	}
	e.mu.Lock()
	e.loadSessionsLocked()
	var gone []string
	for id := range e.sessions {
		if !known[id] {
			gone = append(gone, id)
		}
	}
	ents, _ := os.ReadDir(filepath.Join(e.Dir, "acp-chat"))
	var dirs []string
	for _, d := range ents { // a deleted chat's private chat-mode folder (left by a crash) goes too
		if !known[d.Name()] && e.chats[d.Name()] == nil {
			dirs = append(dirs, filepath.Join(e.Dir, "acp-chat", d.Name()))
		}
	}
	e.mu.Unlock()
	for _, id := range gone {
		e.saveSession(id, session{})
	}
	for _, d := range dirs {
		os.RemoveAll(d)
	}
}

// Release stops every chat's agent that has no turn running (the last AI
// panel was hidden).
func (e *Engine) Release() {
	e.mu.Lock()
	var drop []*conn
	for _, ch := range e.chats {
		if ch.c != nil && ch.t == nil {
			drop = append(drop, ch.c)
			ch.c = nil
		}
	}
	e.mu.Unlock()
	for _, c := range drop {
		c.kill()
	}
}

// Fork asks the Manager to copy its history (Messages nil): the new chat's
// first send starts a new session that gets the conversation so far as text.
// (ACP's session/fork, where offered, can't cut at a message.)
func (e *Engine) Fork(string, string) (*ai.Chat, error) { return &ai.Chat{}, nil }

func (e *Engine) Approve(chatID, approvalID, answer, note string) error {
	return e.gate().Answer(chatID, approvalID, answer, note)
}

// ── Sessions file ──

func (e *Engine) sessionsPath() string { return filepath.Join(e.Dir, "acp-sessions.json") }

func (e *Engine) loadSessionsLocked() {
	if e.sessions != nil {
		return
	}
	e.sessions = map[string]session{}
	if b, err := os.ReadFile(e.sessionsPath()); err == nil {
		json.Unmarshal(b, &e.sessions)
	}
}

func (e *Engine) session(chatID string) (session, bool) {
	if e.Dir == "" {
		return session{}, false
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	e.loadSessionsLocked()
	s, ok := e.sessions[chatID]
	return s, ok
}

// dropSession forgets a closed chat's session (closing, a new agent or a
// move: the next send starts a new session with the transcript).
func (e *Engine) dropSession(chatID string) {
	if _, ok := e.session(chatID); ok {
		e.saveSession(chatID, session{})
	}
}

// saveSession sets (or, with a zero session, removes) a chat's session.
func (e *Engine) saveSession(chatID string, s session) {
	if e.Dir == "" {
		return
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	e.loadSessionsLocked()
	if s.ID == "" {
		delete(e.sessions, chatID)
	} else {
		e.sessions[chatID] = s
	}
	b, _ := json.Marshal(e.sessions)
	if os.MkdirAll(e.Dir, 0o700) != nil {
		return
	}
	tmp := e.sessionsPath() + ".tmp"
	if os.WriteFile(tmp, b, 0o600) == nil {
		os.Rename(tmp, e.sessionsPath())
	}
}

func dirExists(d string) bool {
	fi, err := os.Stat(d)
	return err == nil && fi.IsDir()
}

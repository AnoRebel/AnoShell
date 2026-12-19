// Package pi is the AI sidebar's pi engine: chat mode runs
// `pi --mode rpc --no-tools` (pi's own logins and models, no tools) with the
// chat's session kept in AnoShell's pi session folder, one process per open
// chat. Work mode (pi's tools, each call gated by AnoShell's approval cards)
// is in work.go.
//
// Chat mode is plain unless ChatExtensions says otherwise: --no-extensions
// --no-skills --no-context-files (the user's pi extensions, skills and context
// files stay out, and so do models only an extension provides).
//
// Idle: no process until a chat's first send. A chat's pi stays between turns
// only while an AI panel is shown (Shown); it is stopped when the chat closes,
// its model or folder changes, anod exits, a turn ends with no panel shown, or
// the last panel is hidden (Release). No timers.
package pi

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/approve"
)

// modelsTTL: how long `pi --list-models` is reused (refresh skips it).
const modelsTTL = 24 * time.Hour

type Engine struct {
	Emit func(ai.Event)
	Bin  string // pi executable; "" = Program (or "pi") on PATH, then in ~/.local/bin
	// Program: ai.piProgram, read at each start: "pi" (default), another pi build such as
	// "pi-bolt", or a full path. nil = "pi".
	Program    func() string
	SessionDir string // AnoShell's pi sessions ($XDG_STATE_HOME/anoshell/ai/pi-sessions)
	Home       string // a chat without a folder runs here
	// Sensitive (ai.sensitivePaths plus AnoShell's own secrets) and
	// WriteGuard: see approve.Rules.
	Sensitive  func() []string
	WriteGuard []string
	sockMu     sync.Mutex
	sockTmp    string // the private temp folder for sockets when SockDir is unset
	Now        func() time.Time
	// Shown: is an AI panel on screen (Manager.Shown)? nil = always.
	Shown func() bool
	// ChatExtensions: ai.piChatExtensions, read at each start of pi. nil = false.
	ChatExtensions func() bool
	// Work mode (work.go): Ext is AnoShell's approval extension
	// (<ShellDir>/ai/pi/anoshell-approvals.ts); Extensions the user's enabled pi
	// extensions (ai.piExtensions, read at each start); SockDir where the
	// per-chat gate sockets go; LoadTimeout how long the gate may take to load.
	Ext         string
	Extensions  func() []string
	SockDir     string
	LoadTimeout time.Duration

	mu        sync.Mutex
	ctx       context.Context
	chats     map[string]*chat
	models    []string
	modelsAt  time.Time
	modelsX   bool              // the extensions setting the list was made with
	modelsBin string            // the pi program the list was made with
	carry     map[string]string // forked chat → its kept user message, sent with its first prompt
	approvals *approve.Approvals
}

type chat struct {
	id, model, folder string
	work              bool
	wall              bool // work mode behind the security wall (sandbox): pi runs inside bwrap
	p                 *proc
	g                 *sockGate // work mode: p's gate socket
	limit             *int      // the model's context window (pi's get_state)
	t                 *turn
}

// turn is one prompt until pi settles. Only the process's reader goroutine
// touches its fields after Send; done closes when it has ended.
type turn struct {
	ctx          context.Context // ends with the turn: a pending card is withdrawn
	cancel       func()
	tag          string                    // tells this turn's tool steps from other turns'
	toolArgs     map[string]map[string]any // tool call id → its args (pi's end event has none)
	done         chan struct{}
	msgID        string
	start, first time.Time
	last         *piMessage // the last assistant message pi finished
	ended        bool
}

func newID() string {
	b := make([]byte, 8)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func (e *Engine) now() time.Time {
	if e.Now != nil {
		return e.Now()
	}
	return time.Now()
}

func (e *Engine) shown() bool { return e.Shown == nil || e.Shown() }

func (e *Engine) extensions() bool { return e.ChatExtensions != nil && e.ChatExtensions() }

// plainArgs keeps chat mode free of the user's pi extensions, skills and
// context files unless ai.piChatExtensions is on.
func plainArgs(ext bool) []string {
	if ext {
		return nil
	}
	return []string{"--no-extensions", "--no-skills", "--no-context-files"}
}

func errNoPi(name string) error {
	return fmt.Errorf(`%s isn't installed: AnoShell looks for %q on PATH and in ~/.local/bin (Settings → Services → AI: pi program). Install it, log in with "pi auth", then send again`, name, name)
}

// program is the pi build to run: ai.piProgram, or "pi".
func (e *Engine) program() string {
	if e.Program != nil {
		if p := strings.TrimSpace(e.Program()); p != "" {
			return p
		}
	}
	return "pi"
}

// bin finds the pi executable.
func (e *Engine) bin() (string, error) {
	if e.Bin != "" {
		if _, err := os.Stat(e.Bin); err != nil {
			return "", errNoPi(e.Bin)
		}
		return e.Bin, nil
	}
	name := e.program()
	isExec := func(p string) bool { fi, err := os.Stat(p); return err == nil && !fi.IsDir() && fi.Mode()&0o111 != 0 }
	if strings.Contains(name, "/") {
		if p := expandHome(name); isExec(p) {
			return p, nil
		}
		return "", errNoPi(name)
	}
	if p, err := exec.LookPath(name); err == nil {
		return p, nil
	}
	if home, err := os.UserHomeDir(); err == nil {
		if p := filepath.Join(home, ".local", "bin", name); isExec(p) {
			return p, nil
		}
	}
	return "", errNoPi(name)
}

func expandHome(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		if home, err := os.UserHomeDir(); err == nil {
			return filepath.Join(home, strings.TrimPrefix(p, "~"))
		}
	}
	return p
}

func (e *Engine) Start(ctx context.Context, c *ai.Chat) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.chats == nil {
		e.chats = map[string]*chat{}
	}
	e.ctx = ctx
	folder := c.Folder
	if folder == "" {
		folder = e.Home
	}
	if old := e.chats[c.ID]; old != nil && old.p != nil { // restarted with a new model or folder
		go old.p.kill()
	}
	if e.approvals != nil {
		e.approvals.Forget(c.ID)
	}
	e.chats[c.ID] = &chat{id: c.ID, model: c.Model, folder: folder, work: c.Mode == "work", wall: c.Wall()}
	return nil
}

func (e *Engine) emitErr(ch *chat, msgID, text string) {
	if ch.work && ch.wall {
		text = authHint(text)
	}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindError, MsgID: msgID, Data: text})
}

// authHint: inside the wall pi's login is a throwaway copy (the overlay on
// ~/.pi/agent): a login problem there is fixed outside.
func authHint(text string) string {
	l := strings.ToLower(text)
	for _, w := range []string{"401", "unauthorized", "oauth", "refresh", "log in", "login", "/login", "api key", "no models available", "credential", "auth.json"} {
		if strings.Contains(l, w) {
			return text + "\n(pi's login can't be refreshed inside the sandbox: log in to pi outside (pi auth), then try again.)"
		}
	}
	return text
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
	if c, ok := e.carry[chatID]; ok { // a fork from a user message: that message goes first
		text = c + "\n\n" + text
		delete(e.carry, chatID)
	}
	fresh := ch.p == nil
	if fresh {
		if err := e.spawnLocked(ch); err != nil {
			e.mu.Unlock()
			e.emitErr(ch, "", err.Error())
			e.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: ai.StateIdle})
			return nil
		}
	}
	base := e.ctx
	if base == nil {
		base = context.Background()
	}
	t := &turn{done: make(chan struct{}), start: e.now(), tag: newID()[:6]}
	t.ctx, t.cancel = context.WithCancel(base)
	ch.t = t
	p, g := ch.p, ch.g
	e.mu.Unlock()
	e.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: ai.StateWorking})
	if fresh && ch.work { // fail closed: no prompt until the gate has loaded
		if err := e.confirm(p, g); err != nil {
			e.mu.Lock()
			if ch.p == p {
				ch.p, ch.g = nil, nil
			}
			e.mu.Unlock()
			p.kill()
			e.endTurn(ch, t, "AnoShell's approval gate didn't load in pi ("+scrub(err.Error())+"), so work mode can't run. Nothing was sent.", false)
			return nil
		}
	}
	err := p.call(map[string]any{"type": "prompt", "message": text}, func(r response) {
		if !r.Success {
			if r.Command == "" { // pi stopped before answering: onExit says why
				return
			}
			e.endTurn(ch, t, "pi refused the message: "+scrub(r.Error), false)
			return
		}
		var d struct {
			Disposition string `json:"disposition"`
		}
		json.Unmarshal(r.Data, &d)
		if d.Disposition == "handled" { // an extension command took it: no run follows
			e.endTurn(ch, t, "", false)
		}
	})
	if err != nil {
		e.endTurn(ch, t, "pi isn't answering: "+scrub(err.Error()), false)
	}
	return nil
}

// spawnLocked starts the chat's pi: chat mode, its session in SessionDir.
func (e *Engine) spawnLocked(ch *chat) error {
	bin, err := e.bin()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(e.sessionDir(ch), 0o700); err != nil {
		return err
	}
	args := append([]string{"--mode", "rpc", "--no-tools"}, plainArgs(e.extensions())...)
	var env []string
	var g *sockGate
	if ch.work {
		if args, err = e.workArgs(); err != nil {
			return err
		}
		if g, err = e.listenGate(ch); err != nil {
			return fmt.Errorf("AnoShell couldn't open the approval socket, so work mode can't run: %v", err)
		}
		env = append(os.Environ(), "ANOSHELL_AI_SOCK="+g.path)
	}
	args = append(append(args, "--session-dir", e.sessionDir(ch)), e.sessionArgs(ch)...)
	if ch.model != "" {
		args = append(args, "--model", ch.model)
	}
	ctx := e.ctx
	if ctx == nil {
		ctx = context.Background()
	}
	if ch.work && ch.wall { // never a silent fall back to the safety net
		argv, wenv, err := e.wall(ch, g, append([]string{bin}, args...))
		if err != nil {
			g.close()
			return err
		}
		bin, args, env = argv[0], argv[1:], wenv // the socket's variable goes inside (Profile.Env)
	}
	p, err := spawn(ctx, bin, args, ch.folder, env,
		func(p *proc, typ string, line []byte) { e.onEvent(ch, p, typ, line) },
		func(p *proc) {
			if g != nil {
				g.close()
			}
			e.onExit(ch, p)
		})
	if err != nil {
		if g != nil {
			g.close()
		}
		return fmt.Errorf("pi didn't start: %s", scrub(err.Error()))
	}
	if g != nil {
		g.started(p.cmd.Process.Pid)
	}
	ch.p, ch.g, ch.limit = p, g, nil
	p.call(map[string]any{"type": "get_state"}, func(r response) {
		var d struct {
			Model struct {
				ContextWindow int `json:"contextWindow"`
			} `json:"model"`
		}
		if r.Success && json.Unmarshal(r.Data, &d) == nil && d.Model.ContextWindow > 0 {
			e.mu.Lock()
			if ch.p == p {
				n := d.Model.ContextWindow
				ch.limit = &n
			}
			e.mu.Unlock()
		}
	})
	return nil
}

// sessionArgs picks the chat's session: its own file in its folder, a fork of
// its newest file into a new folder (the chat was moved), or a new session
// with the chat's id.
// A wall chat keeps its session in its own subfolder (sessionDir), the only
// one its sandbox may write: it can't touch other chats' files.
func (e *Engine) sessionArgs(ch *chat) []string {
	files := e.sessionsOf(ch.id)
	if len(files) == 0 {
		return []string{"--session-id", ch.id}
	}
	dir := e.sessionDir(ch)
	if newest := files[0]; samePath(newest.Cwd, ch.folder) && samePath(filepath.Dir(newest.Path), dir) {
		return []string{"--session", newest.Path}
	}
	for _, f := range files[1:] { // an older copy in the target folder would make pi refuse the id;
		if samePath(f.Cwd, ch.folder) && samePath(filepath.Dir(f.Path), dir) { // the newest copy was forked from it and holds all of it
			os.Remove(f.Path)
		}
	}
	return []string{"--fork", files[0].Path, "--session-id", ch.id}
}

// sessionDir: where the chat's pi writes its session: SessionDir, or behind
// the wall SessionDir/wall/<chat id> (scan trusts a file there only for that id).
func (e *Engine) sessionDir(ch *chat) string {
	if ch.work && ch.wall {
		return filepath.Join(e.SessionDir, "wall", ch.id)
	}
	return e.SessionDir
}

func validID(id string) bool {
	return id != "" && id != "." && id != ".." && !strings.ContainsAny(id, "/\\\x00")
}

func samePath(a, b string) bool { return filepath.Clean(a) == filepath.Clean(b) }

// piMessage is the part of pi's AgentMessage the engine reads.
type piMessage struct {
	Role          string          `json:"role"`
	Content       json.RawMessage `json:"content"`
	Provider      string          `json:"provider"`
	Model         string          `json:"model"`
	StopReason    string          `json:"stopReason"`
	ErrorMessage  string          `json:"errorMessage"`
	ThinkingLevel string          `json:"thinkingLevel"`
	Timestamp     int64           `json:"timestamp"`
	Usage         *struct {
		Input       int `json:"input"`
		Output      int `json:"output"`
		CacheRead   int `json:"cacheRead"`
		CacheWrite  int `json:"cacheWrite"`
		TotalTokens int `json:"totalTokens"`
		Cost        struct {
			Total float64 `json:"total"`
		} `json:"cost"`
	} `json:"usage"`
}

// texts returns the message's text and thinking (string content or blocks).
func (m *piMessage) texts() (text, thinking string) {
	var s string
	if json.Unmarshal(m.Content, &s) == nil {
		return s, ""
	}
	var blocks []struct {
		Type     string `json:"type"`
		Text     string `json:"text"`
		Thinking string `json:"thinking"`
	}
	json.Unmarshal(m.Content, &blocks)
	var tx, th []string
	for _, b := range blocks {
		switch b.Type {
		case "text":
			tx = append(tx, b.Text)
		case "thinking":
			if b.Thinking != "" {
				th = append(th, b.Thinking)
			}
		}
	}
	return strings.Join(tx, ""), strings.Join(th, "\n\n")
}

func (m *piMessage) model() string {
	if m.Provider == "" {
		return m.Model
	}
	return m.Provider + "/" + m.Model
}

// toMessage is how a finished assistant message is shown and stored.
func (m *piMessage) toMessage(id string) ai.Message {
	text, thinking := m.texts()
	msg := ai.Message{ID: id, Role: "assistant", Content: text, Thinking: thinking, Model: m.model(), Time: m.Timestamp / 1000}
	switch m.StopReason {
	case "aborted":
		msg.State = ai.StateStopped
	case "error":
		msg.State, msg.Error = "error", scrub(m.ErrorMessage)
		if msg.Error == "" {
			msg.Error = "pi reported an error"
		}
	}
	return msg
}

// onEvent handles one pi record (reader goroutine, in order).
func (e *Engine) onEvent(ch *chat, p *proc, typ string, line []byte) {
	if typ == "extension_ui_request" {
		var r struct {
			ID     string `json:"id"`
			Method string `json:"method"`
		}
		json.Unmarshal(line, &r)
		switch r.Method {
		case "select", "confirm", "input", "editor": // chat mode shows no extension dialogs
			p.send(map[string]any{"type": "extension_ui_response", "id": r.ID, "cancelled": true})
		}
		return
	}
	e.mu.Lock()
	t := ch.t
	if ch.p != p || t == nil {
		t = nil
	}
	e.mu.Unlock()
	if t == nil {
		return
	}
	switch typ {
	case "tool_execution_start", "tool_execution_end":
		e.toolEvent(ch, t, typ, line)
	case "message_start":
		var r struct{ Message piMessage }
		if json.Unmarshal(line, &r) == nil && r.Message.Role == "assistant" {
			t.msgID = newID()
		}
	case "message_update":
		var r struct {
			AssistantMessageEvent struct {
				Type  string `json:"type"`
				Delta string `json:"delta"`
			} `json:"assistantMessageEvent"`
		}
		json.Unmarshal(line, &r)
		kind := ""
		switch r.AssistantMessageEvent.Type {
		case "text_delta":
			kind = ai.KindDelta
		case "thinking_delta":
			kind = ai.KindThinking
		}
		if kind == "" || r.AssistantMessageEvent.Delta == "" {
			return
		}
		if t.msgID == "" {
			t.msgID = newID()
		}
		if t.first.IsZero() {
			t.first = e.now()
		}
		e.Emit(ai.Event{Chat: ch.id, Kind: kind, MsgID: t.msgID, Data: r.AssistantMessageEvent.Delta})
	case "message_end":
		var r struct{ Message piMessage }
		if json.Unmarshal(line, &r) != nil || r.Message.Role != "assistant" {
			return
		}
		if t.msgID == "" {
			t.msgID = newID()
		}
		msg := r.Message.toMessage(t.msgID)
		m := r.Message
		t.last = &m
		if msg.Content == "" && msg.Thinking == "" && msg.State == "" { // tool calls only: the steps show them
			t.msgID = ""
			return
		}
		errText := msg.Error
		msg.Error = ""
		if msg.State == "error" {
			msg.State = "streaming" // the error event below sets it (and keeps the text)
		}
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindMessage, MsgID: t.msgID, Data: msg})
		if errText != "" {
			e.emitErr(ch, t.msgID, errText)
		}
		t.msgID = ""
	case "agent_settled":
		var r struct {
			Aborted bool `json:"aborted"`
		}
		json.Unmarshal(line, &r)
		e.endTurn(ch, t, "", r.Aborted)
	}
}

// onExit: pi is gone. A turn still running ends with why (or as stopped when
// AnoShell stopped it).
func (e *Engine) onExit(ch *chat, p *proc) {
	e.mu.Lock()
	var t *turn
	if ch.p == p {
		ch.p = nil
		t = ch.t
	}
	e.mu.Unlock()
	if t == nil {
		return
	}
	if p.wasKilled() {
		e.endTurn(ch, t, "", true)
		return
	}
	e.endTurn(ch, t, p.exitText(), false)
}

// endTurn ends t once: stats (if pi finished an assistant message), the
// engine's bookkeeping (so a send on the idle event is taken), then the state.
func (e *Engine) endTurn(ch *chat, t *turn, errText string, stopped bool) {
	e.mu.Lock()
	if t.ended {
		e.mu.Unlock()
		return
	}
	t.ended = true
	if t.cancel != nil {
		t.cancel() // a card still up is withdrawn (denied)
	}
	limit := ch.limit
	var drop *proc
	if ch.t == t {
		ch.t = nil
		if ch.p != nil && !e.shown() { // no panel on screen: no process kept (Idle rule)
			drop, ch.p, ch.g = ch.p, nil, nil
		}
	}
	e.mu.Unlock()
	if drop != nil {
		go drop.kill()
	}
	if errText != "" {
		e.emitErr(ch, t.msgID, errText)
	}
	if t.last != nil && t.last.StopReason != "error" {
		e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindStats, Data: t.stats(limit, e.now())})
	}
	state := ai.StateIdle
	if stopped {
		state = ai.StateStopped
	}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindState, Data: state})
	close(t.done)
}

// Release stops every chat's pi that has no turn running (the last AI panel
// was hidden).
func (e *Engine) Release() {
	e.mu.Lock()
	var drop []*proc
	for _, ch := range e.chats {
		if ch.p != nil && ch.t == nil {
			drop = append(drop, ch.p)
			ch.p, ch.g = nil, nil
		}
	}
	e.mu.Unlock()
	for _, p := range drop {
		p.kill()
	}
}

// stats maps pi's usage on the turn's last assistant message to ai.Stats.
func (t *turn) stats(limit *int, end time.Time) ai.Stats {
	m := t.last
	s := ai.Stats{Model: m.model(), ContextLimit: limit}
	if m.ThinkingLevel != "" {
		lv := m.ThinkingLevel
		s.Thinking = &lv
	}
	if !t.first.IsZero() {
		ms := t.first.Sub(t.start).Milliseconds()
		s.TTFTMs = &ms
	}
	if u := m.Usage; u != nil && u.TotalTokens > 0 {
		in, out, cached, cost := u.Input+u.CacheRead+u.CacheWrite, u.Output, u.CacheRead, u.Cost.Total
		ctx := in + out
		s.InTokens, s.OutTokens, s.CachedTokens, s.Cost, s.Context = &in, &out, &cached, &cost, &ctx
		if d := end.Sub(t.first).Seconds(); !t.first.IsZero() && d > 0 && out > 0 {
			tps := float64(out) / d
			s.TPS = &tps
		}
	}
	return s
}

// Stop aborts the running turn (pi's abort) and waits until it has ended; pi
// not settling within 10 s is stopped.
func (e *Engine) Stop(chatID string) error {
	e.mu.Lock()
	ch := e.chats[chatID]
	if ch == nil || ch.t == nil {
		e.mu.Unlock()
		return nil
	}
	t, p := ch.t, ch.p
	e.mu.Unlock()
	e.gate().Withdraw(chatID) // cards go now, before the turn's end is reported
	if p != nil {
		p.call(map[string]any{"type": "abort"}, nil)
	}
	select {
	case <-t.done:
	case <-time.After(10 * time.Second):
		if p != nil {
			p.kill()
		}
		e.endTurn(ch, t, "", true)
	}
	return nil
}

func (e *Engine) Close(chatID string) error {
	e.Stop(chatID)
	e.mu.Lock()
	ch := e.chats[chatID]
	delete(e.chats, chatID)
	delete(e.carry, chatID)
	var p *proc
	var g *sockGate
	if ch != nil {
		p, g, ch.p, ch.g = ch.p, ch.g, nil, nil
	}
	e.mu.Unlock()
	if p != nil {
		p.kill()
	}
	if g != nil {
		g.close()
	}
	e.gate().Forget(chatID) // "allow for this chat" lasts while the chat is open
	return nil
}

// Fork isn't used: the Manager calls Branch (pi keeps the history).
func (e *Engine) Fork(string, string) (*ai.Chat, error) {
	return nil, errors.New("pi forks through Branch")
}

// Branch forks the chat's pi session where upto (the chat's messages up to
// the one forked from) ends. The user messages in upto are matched in order,
// by text, with pi's own (get_fork_messages), so messages pi never received
// (pi missing, a refused prompt, an extension command) are skipped. pi forks
// before a user message: the cut is pi's next user message after the last
// matched one (clone when there is none). Forking from a user message keeps
// that message but not its reply (as http does): pi forks before it, and the
// message goes ahead of the fork's first prompt. A short-lived pi does it; the
// new chat's id is the new session's.
func (e *Engine) Branch(chatID string, upto []ai.Message) (*ai.Chat, error) {
	e.mu.Lock()
	var old *proc
	if ch := e.chats[chatID]; ch != nil && ch.p != nil && ch.t == nil {
		old, ch.p = ch.p, nil // its pi must not write the file pi forks from
	}
	ctx := e.ctx
	e.mu.Unlock()
	if old != nil {
		old.kill()
	}
	files := e.sessionsOf(chatID)
	if len(files) == 0 {
		return nil, errors.New("this chat has nothing to fork yet")
	}
	src := files[0]
	bin, err := e.bin()
	if err != nil {
		return nil, err
	}
	if ctx == nil {
		ctx = context.Background()
	}
	args := append([]string{"--mode", "rpc", "--no-tools"}, plainArgs(e.extensions())...)
	p, err := spawn(ctx, bin, append(args, "--session-dir", e.SessionDir, "--session", src.Path), src.Cwd, nil,
		func(p *proc, typ string, line []byte) { e.onEvent(&chat{}, p, typ, line) }, func(*proc) {})
	if err != nil {
		return nil, fmt.Errorf("pi didn't start: %s", scrub(err.Error()))
	}
	defer p.kill()
	fail := func(err error) (*ai.Chat, error) {
		if strings.Contains(err.Error(), "pi stopped") {
			return nil, errors.New(p.exitText())
		}
		return nil, err
	}
	r, err := p.callWait(map[string]any{"type": "get_fork_messages"}, 30*time.Second)
	if err != nil {
		return fail(err)
	}
	var fm struct {
		Messages []struct {
			EntryID string `json:"entryId"`
			Text    string `json:"text"`
		} `json:"messages"`
	}
	json.Unmarshal(r.Data, &fm)
	cut, carry := forkCut(upto, func(i int) string { return fm.Messages[i].Text }, len(fm.Messages))
	cmd := map[string]any{"type": "clone"}
	if cut < len(fm.Messages) {
		cmd = map[string]any{"type": "fork", "entryId": fm.Messages[cut].EntryID}
	}
	if r, err = p.callWait(cmd, 30*time.Second); err != nil {
		return fail(err)
	}
	var c struct {
		Cancelled bool `json:"cancelled"`
	}
	if json.Unmarshal(r.Data, &c); c.Cancelled {
		return nil, errors.New("a pi extension cancelled the fork")
	}
	if r, err = p.callWait(map[string]any{"type": "get_state"}, 30*time.Second); err != nil {
		return fail(err)
	}
	var st struct {
		SessionID   string `json:"sessionId"`
		SessionFile string `json:"sessionFile"`
	}
	json.Unmarshal(r.Data, &st)
	if st.SessionID == "" || st.SessionFile == "" {
		return nil, errors.New("pi didn't say where the fork went")
	}
	info, msgs, err := readSession(st.SessionFile)
	if err != nil {
		return nil, err
	}
	if carry != nil {
		msgs = append(msgs, ai.Message{ID: newID(), Role: "user", Content: carry.Content, Time: carry.Time})
		e.mu.Lock()
		if e.carry == nil {
			e.carry = map[string]string{}
		}
		e.carry[st.SessionID] = carry.Content
		e.mu.Unlock()
	}
	return &ai.Chat{ChatMeta: ai.ChatMeta{ID: st.SessionID, Engine: "pi", Folder: info.Cwd, Model: info.Model}, // mode: the source's
		Messages: msgs}, nil
}

// forkCut finds where to fork: the index of pi's user message to fork before
// (n = none: clone), and the user message forked from when upto ends with one
// (kept ahead of the fork's first prompt). text(i) is pi's i-th user message.
// A pi message that is a forked chat's carried message joined with the next
// prompt ("carried\n\nprompt") matches that prompt.
func forkCut(upto []ai.Message, text func(int) string, n int) (cut int, carry *ai.Message) {
	matches := func(i int, s string) bool { t := text(i); return t == s || strings.HasSuffix(t, "\n\n"+s) }
	last := len(upto) - 1
	for i, m := range upto {
		if m.Role != "user" {
			continue
		}
		for k := cut; k < n; k++ {
			if matches(k, m.Content) {
				if i == last {
					m := m
					return k, &m // fork before it; the message itself is carried
				}
				cut = k + 1
				break
			}
		}
	}
	if last >= 0 && upto[last].Role == "user" { // pi never got it: keep it all the same
		m := upto[last]
		return cut, &m
	}
	return cut, nil
}

// History reads the chat's pi session (its active branch) for ai.open.
func (e *Engine) History(chatID string) ([]ai.Message, error) {
	files := e.sessionsOf(chatID)
	if len(files) == 0 {
		return []ai.Message{}, nil
	}
	_, msgs, err := readSession(files[0].Path)
	return msgs, err
}

// Sessions lists AnoShell's pi sessions (newest copy of each id), for
// Conversations: ai.chats adds the ones anod's index doesn't have.
func (e *Engine) Sessions() ([]ai.ChatMeta, error) {
	all, err := e.scan()
	var out []ai.ChatMeta
	seen := map[string]bool{}
	for _, s := range all {
		if seen[s.ID] {
			continue
		}
		seen[s.ID] = true
		title := s.Name
		if title == "" {
			title = s.FirstUser
		}
		if r := []rune(strings.Join(strings.Fields(title), " ")); len(r) > 40 {
			title = string(r[:40]) + "…"
		} else {
			title = string(r)
		}
		if title == "" {
			title = "pi chat"
		}
		out = append(out, ai.ChatMeta{ID: s.ID, Title: title, Engine: "pi", Mode: "chat", Model: s.Model,
			Folder: s.Cwd, Updated: s.Mod.Unix(), State: ai.StateIdle})
	}
	return out, err
}

// sessionInfo is what a session file says about itself.
type sessionInfo struct {
	Path, ID, Cwd, Name, FirstUser, Model string
	Mod                                   time.Time
}

// scan reads every session in SessionDir, newest first.
func (e *Engine) scan() ([]sessionInfo, error) {
	ents, err := os.ReadDir(e.SessionDir)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var out []sessionInfo
	read := func(dir, id string, ents []os.DirEntry) {
		for _, ent := range ents {
			if ent.IsDir() || !strings.HasSuffix(ent.Name(), ".jsonl") {
				continue
			}
			info, err := readHead(filepath.Join(dir, ent.Name()))
			if err != nil || info.ID == "" || id != "" && info.ID != id { // a wall's file speaks only for its own chat
				continue
			}
			out = append(out, info)
		}
	}
	read(e.SessionDir, "", ents)
	walls, _ := os.ReadDir(filepath.Join(e.SessionDir, "wall"))
	for _, w := range walls {
		if w.IsDir() && validID(w.Name()) {
			dir := filepath.Join(e.SessionDir, "wall", w.Name())
			sub, _ := os.ReadDir(dir)
			read(dir, w.Name(), sub)
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].Mod.After(out[j].Mod) })
	return out, nil
}

// sessionsOf: the files of one session id, newest first (a moved chat has one
// per folder).
func (e *Engine) sessionsOf(id string) []sessionInfo {
	all, _ := e.scan()
	return slices.DeleteFunc(all, func(s sessionInfo) bool { return s.ID != id })
}

type entry struct {
	Type     string     `json:"type"`
	ID       string     `json:"id"`
	ParentID *string    `json:"parentId"`
	Cwd      string     `json:"cwd"`
	Name     string     `json:"name"`
	Provider string     `json:"provider"`
	ModelID  string     `json:"modelId"`
	Message  *piMessage `json:"message"`
}

// headBytes bounds what the session list reads of each file: the header, the
// model and the first user message are at the start (a title is cut to 40
// runes anyway). readSession reads the whole file, only for the chat opened.
const headBytes = 256 << 10

// readHead reads a session file's header, name, model and first user message
// from its first headBytes.
func readHead(path string) (sessionInfo, error) {
	info := sessionInfo{Path: path}
	f, err := os.Open(path)
	if err != nil {
		return info, err
	}
	defer f.Close()
	if fi, err := f.Stat(); err == nil {
		info.Mod = fi.ModTime()
	}
	r := bufio.NewReaderSize(io.LimitReader(f, headBytes), 64<<10)
	for info.ID == "" || info.FirstUser == "" || info.Model == "" {
		line, err := readLine(r)
		var en entry
		if len(line) > 0 && json.Unmarshal(line, &en) == nil {
			switch {
			case en.Type == "session":
				info.ID, info.Cwd = en.ID, en.Cwd
			case en.Type == "session_info":
				info.Name = en.Name
			case en.Type == "model_change":
				info.Model = en.Provider + "/" + en.ModelID
			case en.Message != nil && en.Message.Role == "user" && info.FirstUser == "":
				info.FirstUser, _ = en.Message.texts()
			}
		}
		if err != nil {
			break
		}
	}
	return info, nil
}

// readSession parses a pi session file: its header, name, model and the
// messages on its active branch (leaf = the last entry, walked up by parentId).
// Message ids are pi's entry ids.
func readSession(path string) (sessionInfo, []ai.Message, error) {
	info := sessionInfo{Path: path}
	f, err := os.Open(path)
	if err != nil {
		return info, nil, err
	}
	defer f.Close()
	if fi, err := f.Stat(); err == nil {
		info.Mod = fi.ModTime()
	}
	var entries []entry
	r := bufio.NewReaderSize(f, 64<<10)
	for {
		line, err := readLine(r)
		var en entry
		if len(line) > 0 && json.Unmarshal(line, &en) == nil {
			switch en.Type {
			case "session":
				info.ID, info.Cwd = en.ID, en.Cwd
			case "session_info":
				info.Name = en.Name
			case "model_change":
				info.Model = en.Provider + "/" + en.ModelID
			}
			if en.ID != "" && en.Type != "session" {
				entries = append(entries, en)
			}
		}
		if err != nil {
			break
		}
	}
	byID := map[string]int{}
	for i, en := range entries {
		byID[en.ID] = i
	}
	var path_ []entry
	for i := len(entries) - 1; i >= 0; {
		path_ = append(path_, entries[i])
		if entries[i].ParentID == nil {
			break
		}
		j, ok := byID[*entries[i].ParentID]
		if !ok || j >= i {
			break
		}
		i = j
	}
	msgs := []ai.Message{}
	for i := len(path_) - 1; i >= 0; i-- {
		en := path_[i]
		if en.Type != "message" || en.Message == nil {
			continue
		}
		m := en.Message
		switch m.Role {
		case "user":
			text, _ := m.texts()
			if info.FirstUser == "" {
				info.FirstUser = text
			}
			msgs = append(msgs, ai.Message{ID: en.ID, Role: "user", Content: text, Time: m.Timestamp / 1000})
		case "assistant":
			msg := m.toMessage(en.ID)
			if msg.Content == "" && msg.Thinking == "" && msg.State == "" {
				continue // tool calls only (work mode)
			}
			if m.Provider != "" {
				info.Model = m.model()
			}
			msgs = append(msgs, msg)
		}
	}
	return info, msgs, nil
}

// Models lists `pi --list-models` as "<provider>/<model>" (provider filters),
// reused for 24 h unless refresh.
func (e *Engine) Models(ctx context.Context, provider string, refresh bool) ([]string, error) {
	ext := e.extensions() // extension-provided models only when chats load extensions
	prog := e.program()
	e.mu.Lock()
	list := e.models
	fresh := list != nil && e.modelsX == ext && e.modelsBin == prog && e.now().Sub(e.modelsAt) < modelsTTL
	e.mu.Unlock()
	if refresh || !fresh {
		bin, err := e.bin()
		if err != nil {
			return nil, err
		}
		ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, bin, append(append([]string{"--no-tools"}, plainArgs(ext)...), "--list-models")...)
		cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true, Pdeathsig: syscall.SIGTERM}
		cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) } // the group
		cmd.WaitDelay = 2 * time.Second
		var out, errb tail
		out.max, errb.max = 4<<20, 4<<10 // a model table is a few KiB
		cmd.Stdout, cmd.Stderr = &out, &errb
		if err := cmd.Run(); err != nil {
			if s := strings.TrimSpace(errb.String()); s != "" {
				return nil, errors.New("pi --list-models: " + scrub(s))
			}
			return nil, fmt.Errorf("pi --list-models: %v", err)
		}
		list = parseModels(out.String())
		e.mu.Lock()
		e.models, e.modelsAt, e.modelsX, e.modelsBin = list, e.now(), ext, prog
		e.mu.Unlock()
	}
	if provider == "" {
		return append([]string{}, list...), nil
	}
	out := []string{}
	for _, m := range list {
		if strings.HasPrefix(m, provider+"/") {
			out = append(out, m)
		}
	}
	return out, nil
}

// parseModels reads pi's model table (header "provider model context …").
func parseModels(s string) []string {
	out := []string{}
	for _, line := range strings.Split(s, "\n") {
		f := strings.Fields(line)
		if len(f) < 2 || (f[0] == "provider" && f[1] == "model") {
			continue
		}
		out = append(out, f[0]+"/"+f[1])
	}
	return out
}

// PickModel keeps a model pi lists; anything else falls back to pi's own
// default model (model ""), with a note. Unchecked when pi can't list.
func (e *Engine) PickModel(ctx context.Context, want string) (string, string) {
	if want == "" {
		return "", ""
	}
	list, err := e.Models(ctx, "", false)
	if err != nil || slices.Contains(list, want) {
		return want, ""
	}
	return "", fmt.Sprintf("pi has no model %q; using pi's default model.", want)
}

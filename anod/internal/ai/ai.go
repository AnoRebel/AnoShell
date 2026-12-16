// Package ai is anod's AI chat core: the chat index, chat history, events,
// provider keys and pending approvals, served to the sidebar over IPC. The
// engines (http, pi, acp) plug in through Engine.
//
// Idle: nothing here runs on its own. The only timer is the detach timer,
// armed only while no shell is attached and a chat is working or waiting.
package ai

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"ano/anod/internal/ipc"
	"ano/anod/internal/secrets"
)

// DetachTimeout: no shell attached this long → pending approvals are denied
// and running turns stopped.
const DetachTimeout = 10 * time.Minute

// Clock is injectable so tests drive the detach timer.
type Clock interface {
	Now() time.Time
	AfterFunc(d time.Duration, f func()) (stop func() bool)
}

type realClock struct{}

func (realClock) Now() time.Time { return time.Now() }
func (realClock) AfterFunc(d time.Duration, f func()) func() bool {
	return time.AfterFunc(d, f).Stop
}

// Defaults are the config's ai.default* values, read at each ai.new.
type Defaults struct {
	Engine, Mode, Model, Protection string
}

// ApprovalDone is the Data of an approval_done event.
type ApprovalDone struct {
	ID     string `json:"id"`
	Answer string `json:"answer"` // once | chat | deny | "" (ended unanswered)
}

// OpenResult is ai.open's reply: the chat, its messages (a reply still
// streaming has State "streaming") and its pending approvals.
type OpenResult struct {
	ChatMeta
	Messages  []Message  `json:"messages"`
	Approvals []Approval `json:"approvals"`
	Stats     any        `json:"stats,omitempty"` // the latest stats event this anod run
	Seq       uint64     `json:"seq"`             // events with seq <= this are in the snapshot
}

// NewResult is ai.new's reply. ModelNote (when set) says which model the
// engine picked instead of the requested/default one, and why.
type NewResult struct {
	ChatMeta
	ModelNote string `json:"modelNote,omitempty"`
}

// NewChat is ai.new's request; empty fields take the defaults.
type NewChat struct {
	Engine     string `json:"engine"`
	Mode       string `json:"mode"`
	Model      string `json:"model"`
	Folder     string `json:"folder"`
	Protection string `json:"protection"`
}

type Manager struct {
	Dir       string // $XDG_STATE_HOME/anoshell/ai
	LegacyDir string // $XDG_CACHE_HOME/anoshell/ai_chats (old client's saves)
	Home      string // default chat folder
	Broadcast func(name string, data any)
	Defaults  func() Defaults
	Clock     Clock
	Logf      func(format string, a ...any)

	ctx          context.Context
	mu           sync.Mutex // ponytail: one lock, disk writes under it; per-chat locks if it ever shows
	keysMigrated bool
	chats        map[string]*chatState
	engines      map[string]Engine
	attached     map[uint64]bool
	shownConns   map[uint64]bool // connections whose AI panel is on screen (ai.attach {shown})
	outq         []Event         // Emit: events waiting to be broadcast, in seq order
	draining     bool            // an Emit is broadcasting outq
	stopTimer    func() bool
	timerGen     int
}

type chatState struct {
	entry
	msgs    []Message
	loaded  bool
	started bool
	pending []Approval
	stats   any
	seq     uint64 // last Event.Seq of this chat (this anod run)
}

// agentID: an engine-supplied chat id the Manager accepts (never for http,
// whose ids name chat files).
var agentID = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$`)

func newID() string {
	b := make([]byte, 8)
	rand.Read(b)
	return hex.EncodeToString(b)
}

// AddEngine registers an engine under its name (http, pi, acp).
func (m *Manager) AddEngine(name string, e Engine) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.engines == nil {
		m.engines = map[string]Engine{}
	}
	m.engines[name] = e
}

// Load reads the index (importing old chat files, marking chats that were
// mid-turn "interrupted") and migrates the old keys file once. ctx is the
// context engine turns run under.
func (m *Manager) Load(ctx context.Context) error {
	if m.Clock == nil {
		m.Clock = realClock{}
	}
	if m.Logf == nil {
		m.Logf = func(string, ...any) {}
	}
	if m.Broadcast == nil {
		m.Broadcast = func(string, any) {}
	}
	if m.Defaults == nil {
		m.Defaults = func() Defaults { return Defaults{} }
	}
	m.ctx = ctx
	m.mu.Lock()
	m.chats, m.attached, m.shownConns = map[string]*chatState{}, map[uint64]bool{}, map[uint64]bool{} // usable even if Load fails
	if m.engines == nil {
		m.engines = map[string]Engine{}
	}
	m.mu.Unlock()
	idx, err := m.loadIndex()
	changed := false
	var bad *json.SyntaxError
	var badType *json.UnmarshalTypeError
	if errors.As(err, &bad) || errors.As(err, &badType) { // keep the broken file, start a fresh index
		aside := fmt.Sprintf("%s.bad-%d", m.indexPath(), m.Clock.Now().Unix())
		m.Logf("ai: %v; moved aside to %s", err, filepath.Base(aside))
		if err := os.Rename(m.indexPath(), aside); err != nil {
			return err
		}
		idx, changed = indexFile{Version: 1}, true
	} else if err != nil {
		return err
	}
	changed = m.importOrphans(&idx) || changed
	changed = m.importLegacy(&idx) || changed
	for i := range idx.Chats {
		if s := idx.Chats[i].State; s == StateWorking || s == StateWaiting {
			idx.Chats[i].State = StateInterrupted
			changed = true
		}
	}
	if !idx.KeysMigrated {
		if err := migrateKeys(m.Logf); err != nil {
			m.Logf("ai: old keys not migrated: %v", err)
		} else {
			idx.KeysMigrated, changed = true, true
		}
	}
	m.mu.Lock()
	m.keysMigrated = idx.KeysMigrated
	m.chats = map[string]*chatState{}
	for _, e := range idx.Chats {
		m.chats[e.ID] = &chatState{entry: e}
	}
	var err2 error
	if changed {
		err2 = m.saveLocked()
	}
	m.mu.Unlock()
	if err2 != nil {
		return err2
	}
	m.prune()
	return nil
}

// prune hands Pruner engines the chat ids the index holds.
func (m *Manager) prune() {
	m.mu.Lock()
	known := make(map[string]bool, len(m.chats))
	for id := range m.chats {
		known[id] = true
	}
	var ps []Pruner
	for _, e := range m.engines {
		if p, ok := e.(Pruner); ok {
			ps = append(ps, p)
		}
	}
	m.mu.Unlock()
	for _, p := range ps {
		p.Prune(known)
	}
}

func (m *Manager) saveLocked() error {
	idx := indexFile{Version: 1, KeysMigrated: m.keysMigrated}
	for _, c := range m.chats {
		idx.Chats = append(idx.Chats, c.entry)
	}
	sort.Slice(idx.Chats, func(i, j int) bool { return idx.Chats[i].Updated > idx.Chats[j].Updated })
	return m.saveIndex(idx)
}

func (m *Manager) persistLocked(c *chatState, msgs bool) {
	if msgs && c.File != "" && c.loaded {
		if err := saveMessages(c.File, c.Legacy, settled(c.msgs, StateStopped)); err != nil {
			m.Logf("ai: save chat %s: %v", c.ID, err)
		}
	}
	if err := m.saveLocked(); err != nil {
		m.Logf("ai: save index: %v", err)
	}
}

func (m *Manager) chatLocked(id string) (*chatState, error) {
	c := m.chats[id]
	if c == nil {
		return nil, fmt.Errorf("no chat %q", id)
	}
	if !c.loaded {
		if c.File != "" {
			msgs, err := loadMessages(c.File)
			if err != nil {
				return nil, err
			}
			c.msgs = settled(msgs, StateStopped) // a turn anod didn't see end
		}
		c.loaded = true
	}
	return c, nil
}

// settled returns msgs with every "streaming" message marked to (a copy when
// one is changed): nothing streams once a turn has ended or anod restarted.
func settled(msgs []Message, to string) []Message {
	out := msgs
	for i := range msgs {
		if msgs[i].State == "streaming" {
			if &out[0] == &msgs[0] {
				out = append([]Message(nil), msgs...)
			}
			out[i].State = to
		}
	}
	return out
}

// endTurnLocked: the turn is over (state not busy): drop pending approvals,
// settle streaming messages ("" after idle, "stopped" otherwise).
func (c *chatState) endTurnLocked() {
	c.pending = nil
	to := StateStopped
	if c.State == StateIdle {
		to = ""
	}
	c.msgs = settled(c.msgs, to)
}

// loadHistory asks a History engine for a chat without a message file.
func (m *Manager) loadHistory(id string) {
	m.mu.Lock()
	c := m.chats[id]
	if c == nil || c.loaded || c.File != "" {
		m.mu.Unlock()
		return
	}
	h, ok := m.engines[c.Engine].(Historian)
	m.mu.Unlock()
	if !ok {
		return
	}
	msgs, err := h.History(id)
	if err != nil {
		m.Logf("ai: history of %s: %v", id, err)
		return
	}
	m.mu.Lock()
	if !c.loaded {
		c.msgs, c.loaded = settled(msgs, StateStopped), true
	}
	m.mu.Unlock()
}

func busy(state string) bool { return state == StateWorking || state == StateWaiting }

// Emit records an engine event (history, approvals, state) and broadcasts it
// as "ai_event".
func (m *Manager) Emit(ev Event) {
	if s, ok := ev.Data.(string); ok && ev.Kind == KindError {
		ev.Data = RedactKeys(s)
	}
	m.mu.Lock()
	if c := m.chats[ev.Chat]; c != nil {
		c.seq++
		ev.Seq = c.seq
	}
	m.applyLocked(ev)
	m.rearmLocked()
	// Broadcast in seq order: one goroutine sends the queue; an Emit made
	// meanwhile (another goroutine, or a listener from inside Broadcast) queues.
	m.outq = append(m.outq, ev)
	if m.draining {
		m.mu.Unlock()
		return
	}
	m.draining = true
	finished := false
	defer func() { // a panic in Broadcast (unlocked then) must not leave draining set: every later event would queue forever
		if !finished {
			m.mu.Lock()
			m.draining = false
			m.mu.Unlock()
		}
	}()
	for len(m.outq) > 0 {
		next := m.outq[0]
		m.outq = m.outq[1:]
		m.mu.Unlock()
		m.Broadcast("ai_event", next)
		m.mu.Lock()
	}
	m.draining = false
	finished = true
	m.mu.Unlock()
}

func (m *Manager) applyLocked(ev Event) {
	c := m.chats[ev.Chat]
	if c == nil {
		return
	}
	now := m.Clock.Now().Unix()
	msgAt := func(id string) *Message {
		for i := range c.msgs {
			if c.msgs[i].ID == id {
				return &c.msgs[i]
			}
		}
		c.msgs = append(c.msgs, Message{ID: id, Role: "assistant", Model: c.Model, State: "streaming", Time: now})
		return &c.msgs[len(c.msgs)-1]
	}
	switch ev.Kind {
	case KindDelta, KindThinking:
		s, _ := ev.Data.(string)
		if ev.MsgID == "" {
			return
		}
		if msg := msgAt(ev.MsgID); ev.Kind == KindDelta {
			msg.Content += s
		} else {
			msg.Thinking += s
		}
	case KindMessage:
		msg, ok := ev.Data.(Message)
		if !ok {
			return
		}
		if msg.ID == "" {
			msg.ID = ev.MsgID
		}
		if msg.Time == 0 {
			msg.Time = now
		}
		*msgAt(msg.ID) = msg
		c.Updated = now
		m.persistLocked(c, true)
	case KindTool, KindPlan:
		id := ev.MsgID
		if id == "" {
			id = newID()
		}
		msg := msgAt(id)
		msg.Role, msg.Kind, msg.Data, msg.State = "tool", ev.Kind, ev.Data, ""
		m.persistLocked(c, true)
	case KindStats:
		c.stats = ev.Data
	case KindError:
		s, _ := ev.Data.(string)
		if ev.MsgID == "" {
			c.msgs = append(c.msgs, Message{ID: newID(), Role: "interface", Content: s, State: "error", Time: now})
		} else {
			msg := msgAt(ev.MsgID)
			msg.State, msg.Error = "error", s
		}
		c.Updated = now
		m.persistLocked(c, true)
	case KindApproval:
		a, ok := ev.Data.(Approval)
		if !ok {
			return
		}
		c.pending = slices.DeleteFunc(c.pending, func(p Approval) bool { return p.ID == a.ID })
		c.pending = append(c.pending, a)
	case KindApprovalDone:
		d, _ := ev.Data.(ApprovalDone)
		c.pending = slices.DeleteFunc(c.pending, func(p Approval) bool { return p.ID == d.ID })
	case KindState:
		s, _ := ev.Data.(string)
		switch s {
		case StateIdle, StateWorking, StateWaiting, StateStopped, StateInterrupted:
		default:
			return
		}
		c.State = s
		if !busy(s) {
			c.endTurnLocked()
		}
		c.Updated = now
		m.persistLocked(c, !busy(s))
	}
}

// RedactKeys replaces every stored provider key (8+ chars) in s with
// "[redacted]": engines scrub their errors, this is the last line before an
// error is stored and broadcast.
func RedactKeys(s string) string {
	ents, _ := os.ReadDir(secrets.Dir())
	for _, e := range ents {
		n := e.Name()
		if !strings.HasPrefix(n, "ai-") || strings.HasSuffix(n, ".json") {
			continue
		}
		if k, err := secrets.Get(n); err == nil && len(k) >= 8 {
			s = strings.ReplaceAll(s, k, "[redacted]")
		}
	}
	return s
}

// importSessions adds the sessions Sessioner engines know and the index
// doesn't (sessions are read without the lock).
func (m *Manager) importSessions() {
	m.mu.Lock()
	var ss []Sessioner
	for _, e := range m.engines {
		if s, ok := e.(Sessioner); ok {
			ss = append(ss, s)
		}
	}
	m.mu.Unlock()
	for _, s := range ss {
		list, err := s.Sessions()
		if err != nil {
			m.Logf("ai: sessions: %v", err)
		}
		m.mu.Lock()
		changed := false
		for _, meta := range list {
			if m.chats[meta.ID] != nil || !agentID.MatchString(meta.ID) || meta.Engine == "" || meta.Engine == "http" {
				continue
			}
			meta.State = StateIdle
			m.chats[meta.ID] = &chatState{entry: entry{ChatMeta: meta}}
			changed = true
		}
		if changed {
			if err := m.saveLocked(); err != nil {
				m.Logf("ai: save index: %v", err)
			}
		}
		m.mu.Unlock()
	}
}

// Chats lists the index (with the engines' own sessions added), newest first.
func (m *Manager) Chats() []ChatMeta {
	m.importSessions()
	m.prune()
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]ChatMeta, 0, len(m.chats))
	for _, c := range m.chats {
		out = append(out, c.ChatMeta)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Updated > out[j].Updated })
	return out
}

// Open returns a chat with its history and pending approvals (the replay a
// reattached sidebar draws from).
func (m *Manager) Open(id string) (OpenResult, error) {
	m.loadHistory(id)
	m.mu.Lock()
	defer m.mu.Unlock()
	c, err := m.chatLocked(id)
	if err != nil {
		return OpenResult{}, err
	}
	return OpenResult{ChatMeta: c.ChatMeta, Messages: append([]Message{}, c.msgs...),
		Approvals: append([]Approval{}, c.pending...), Stats: c.stats, Seq: c.seq}, nil
}

func checkFolder(dir string) (string, error) {
	if !filepath.IsAbs(dir) {
		return "", errors.New("folder must be an absolute path")
	}
	dir = filepath.Clean(dir)
	if fi, err := os.Stat(dir); err != nil || !fi.IsDir() {
		return "", fmt.Errorf("%s is not a folder", dir)
	}
	return dir, nil
}

// New creates a chat (nothing starts until its first message).
func (m *Manager) New(req NewChat) (NewResult, error) {
	d := m.Defaults()
	pick := func(vals ...string) string {
		for _, v := range vals {
			if v != "" {
				return v
			}
		}
		return ""
	}
	meta := ChatMeta{ID: newID(), Title: "New chat", State: StateIdle,
		Engine: pick(req.Engine, d.Engine, "http"), Mode: pick(req.Mode, d.Mode, "chat"), Model: pick(req.Model, d.Model)}
	if meta.Mode != "chat" && meta.Mode != "work" {
		return NewResult{}, errors.New("mode is chat or work")
	}
	if meta.Engine == "http" && meta.Mode == "work" {
		return NewResult{}, errors.New("the http engine only chats; pick pi or an agent for work mode")
	}
	if meta.Mode == "work" {
		meta.Protection = pick(req.Protection, d.Protection, "net")
		if meta.Protection == "sandbox" {
			meta.Protection = "wall"
		}
		if meta.Protection != "net" && meta.Protection != "wall" {
			return NewResult{}, errors.New("protection is net (the safety net) or wall (the sandbox)")
		}
	}
	folder, err := checkFolder(pick(req.Folder, m.Home))
	if err != nil {
		return NewResult{}, err
	}
	meta.Folder = folder
	m.mu.Lock()
	e := m.engines[meta.Engine]
	m.mu.Unlock()
	if e == nil {
		return NewResult{}, fmt.Errorf("engine %q isn't available", meta.Engine)
	}
	var note string
	if p, ok := e.(ModelPicker); ok { // may fetch a model list: not under the lock
		meta.Model, note = p.PickModel(m.ctx, meta.Model)
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	meta.Updated = m.Clock.Now().Unix()
	c := &chatState{entry: entry{ChatMeta: meta}, loaded: true}
	if _, own := e.(Historian); !own { // anod keeps the history (http, acp)
		c.File = filepath.Join(m.Dir, "chats", meta.ID+".json")
	}
	m.chats[meta.ID] = c
	m.persistLocked(c, false)
	return NewResult{ChatMeta: meta, ModelNote: note}, nil
}

// engineFor loads the chat and starts its engine once.
func (m *Manager) engineFor(id string) (Engine, error) {
	m.loadHistory(id)
	m.mu.Lock()
	c, err := m.chatLocked(id)
	if err != nil {
		m.mu.Unlock()
		return nil, err
	}
	e := m.engines[c.Engine]
	if e == nil {
		m.mu.Unlock()
		return nil, fmt.Errorf("engine %q isn't available", c.Engine)
	}
	if c.started {
		m.mu.Unlock()
		return e, nil
	}
	c.started = true
	snap := &Chat{ChatMeta: c.ChatMeta, Messages: append([]Message{}, c.msgs...)}
	m.mu.Unlock()
	if err := e.Start(m.ctx, snap); err != nil {
		m.mu.Lock()
		c.started = false
		m.mu.Unlock()
		return nil, err
	}
	return e, nil
}

// Send stores and shows the user's message, then hands it to the engine.
func (m *Manager) Send(id, text string) error {
	if strings.TrimSpace(text) == "" {
		return errors.New("empty message")
	}
	m.mu.Lock()
	c := m.chats[id]
	if c == nil {
		m.mu.Unlock()
		return fmt.Errorf("no chat %q", id)
	}
	if busy(c.State) {
		m.mu.Unlock()
		return errors.New("a turn is still running")
	}
	c.State = StateWorking // claimed under the lock: a second sender is refused
	m.mu.Unlock()
	m.Emit(Event{Chat: id, Kind: KindState, Data: StateWorking})
	e, err := m.engineFor(id)
	if err == nil {
		msg := Message{ID: newID(), Role: "user", Content: text, Time: m.Clock.Now().Unix()}
		m.Emit(Event{Chat: id, Kind: KindMessage, MsgID: msg.ID, Data: msg})
		err = e.Send(m.ctx, id, text)
	}
	if err != nil {
		m.Emit(Event{Chat: id, Kind: KindState, Data: StateIdle})
		return errors.New(RedactKeys(err.Error()))
	}
	return nil
}

func (m *Manager) startedEngine(id string) (Engine, bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	c := m.chats[id]
	if c == nil {
		return nil, false, fmt.Errorf("no chat %q", id)
	}
	return m.engines[c.Engine], c.started, nil
}

// Stop cancels the running turn.
func (m *Manager) Stop(id string) error {
	e, started, err := m.startedEngine(id)
	if err != nil || !started || e == nil {
		return err
	}
	return e.Stop(id)
}

// Fork opens a new chat with the history up to msgID.
func (m *Manager) Fork(id, msgID string) (ChatMeta, error) {
	m.mu.Lock()
	if c := m.chats[id]; c != nil && busy(c.State) {
		m.mu.Unlock()
		return ChatMeta{}, errors.New("a turn is still running")
	}
	m.mu.Unlock()
	e, err := m.engineFor(id)
	if err != nil {
		return ChatMeta{}, err
	}
	var nc *Chat
	if b, ok := e.(Brancher); ok {
		m.mu.Lock()
		msgs := m.chats[id].msgs
		i := slices.IndexFunc(msgs, func(msg Message) bool { return msg.ID == msgID })
		upto := append([]Message{}, msgs[:i+1]...)
		m.mu.Unlock()
		if i < 0 {
			return ChatMeta{}, errors.New("no such message")
		}
		nc, err = b.Branch(id, upto)
	} else {
		nc, err = e.Fork(id, msgID)
	}
	if err != nil {
		return ChatMeta{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	src := m.chats[id]
	if nc.Messages == nil { // the engine keeps no history of its own: copy ours
		i := slices.IndexFunc(src.msgs, func(msg Message) bool { return msg.ID == msgID })
		if i < 0 {
			return ChatMeta{}, errors.New("no such message")
		}
		nc.Messages = append([]Message{}, src.msgs[:i+1]...)
	}
	meta := nc.ChatMeta
	if _, branched := e.(Brancher); branched {
		// The id names the agent's session: never replaced. ai.chats may already have
		// imported that new session; an unopened entry of this engine is taken over.
		if !agentID.MatchString(meta.ID) {
			return ChatMeta{}, fmt.Errorf("the engine's fork id %q isn't usable", meta.ID)
		}
		if old := m.chats[meta.ID]; old != nil && (old.Engine != src.Engine || old.loaded || old.started) {
			return ChatMeta{}, errors.New("the fork's session id is already a chat")
		}
	} else {
		meta.ID = newID() // ids name chat files: never the engine's
	}
	if meta.Title == "" {
		meta.Title = src.Title + " (fork)"
	}
	for _, f := range []struct {
		dst *string
		src string
	}{
		{&meta.Engine, src.Engine}, {&meta.Mode, src.Mode}, {&meta.Model, src.Model},
		{&meta.Folder, src.Folder}, {&meta.Protection, src.Protection},
	} {
		if *f.dst == "" {
			*f.dst = f.src
		}
	}
	meta.State, meta.Updated = StateIdle, m.Clock.Now().Unix()
	c := &chatState{entry: entry{ChatMeta: meta}, msgs: settled(nc.Messages, StateStopped), loaded: true}
	if _, own := m.engines[meta.Engine].(Historian); !own {
		c.File = filepath.Join(m.Dir, "chats", meta.ID+".json")
	}
	m.chats[meta.ID] = c
	m.persistLocked(c, true)
	return meta, nil
}

// Close closes a chat's tab: its engine lets go and the history is unloaded
// (the chat stays in the index).
func (m *Manager) Close(id string) error {
	e, started, err := m.startedEngine(id)
	if err != nil {
		return err
	}
	if started && e != nil {
		if err := e.Close(id); err != nil {
			return err
		}
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	c := m.chats[id]
	if busy(c.State) {
		c.State = StateStopped
	}
	c.endTurnLocked()
	m.persistLocked(c, c.loaded)
	c.started, c.loaded, c.msgs, c.stats = false, false, nil, nil
	m.rearmLocked()
	return nil
}

// Rename sets a chat's title.
func (m *Manager) Rename(id, title string) error {
	title = strings.TrimSpace(title)
	if title == "" || len(title) > 200 {
		return errors.New("title is 1–200 characters")
	}
	m.mu.Lock()
	c := m.chats[id]
	if c == nil {
		m.mu.Unlock()
		return fmt.Errorf("no chat %q", id)
	}
	c.Title = title
	m.persistLocked(c, false)
	meta := c.ChatMeta
	m.mu.Unlock()
	m.Emit(Event{Chat: id, Kind: KindMeta, Data: meta})
	return nil
}

// SetModel changes a chat's model (the sidebar's model picker, /model). The
// engine lets go of the chat if it had started it, so the next send starts it
// again with the new model and the history so far. Refused while busy.
func (m *Manager) SetModel(id, model string) (ChatMeta, error) {
	model = strings.TrimSpace(model)
	if model == "" || len(model) > 300 {
		return ChatMeta{}, errors.New("model is 1–300 characters")
	}
	e, started, err := m.startedEngine(id)
	if err != nil {
		return ChatMeta{}, err
	}
	m.mu.Lock()
	if c := m.chats[id]; busy(c.State) {
		m.mu.Unlock()
		return ChatMeta{}, errors.New("a turn is still running")
	}
	m.mu.Unlock()
	if started && e != nil {
		if err := e.Close(id); err != nil {
			return ChatMeta{}, err
		}
	}
	m.mu.Lock()
	c := m.chats[id]
	c.started = false  // the engine let go; the next send starts it again
	if busy(c.State) { // a send got in while the engine was letting go
		m.mu.Unlock()
		return ChatMeta{}, errors.New("a turn is still running")
	}
	c.Model = model
	m.persistLocked(c, false)
	meta := c.ChatMeta
	m.mu.Unlock()
	m.Emit(Event{Chat: id, Kind: KindMeta, Data: meta})
	return meta, nil
}

// Move sets a chat's folder (the confirm card is the sidebar's). Like
// SetModel, the engine lets go of the chat, so the next send starts it in the
// new folder (pi forks its session there then). Refused while busy.
func (m *Manager) Move(id, folder string) error {
	dir, err := checkFolder(folder)
	if err != nil {
		return err
	}
	e, started, err := m.startedEngine(id)
	if err != nil {
		return err
	}
	m.mu.Lock()
	if busy(m.chats[id].State) {
		m.mu.Unlock()
		return errors.New("a turn is still running")
	}
	m.mu.Unlock()
	if started && e != nil {
		if err := e.Close(id); err != nil {
			return err
		}
	}
	m.mu.Lock()
	c := m.chats[id]
	c.started = false
	if busy(c.State) {
		m.mu.Unlock()
		return errors.New("a turn is still running")
	}
	c.Folder = dir
	m.persistLocked(c, false)
	meta := c.ChatMeta
	m.mu.Unlock()
	m.Emit(Event{Chat: id, Kind: KindMeta, Data: meta})
	return nil
}

// Approve answers a pending approval: once | chat | deny, or outside (run it
// outside the sandbox, once) where the card offers it.
func (m *Manager) Approve(id, approvalID, answer, note string) error {
	if answer != "once" && answer != "chat" && answer != "deny" && answer != "outside" {
		return errors.New("answer is once, chat, outside or deny")
	}
	m.mu.Lock()
	c := m.chats[id]
	if c == nil {
		m.mu.Unlock()
		return fmt.Errorf("no chat %q", id)
	}
	i := slices.IndexFunc(c.pending, func(a Approval) bool { return a.ID == approvalID })
	if i < 0 {
		m.mu.Unlock()
		return errors.New("no such pending approval")
	}
	if opts := c.pending[i].Options; answer != "deny" && !slices.Contains(opts, answer) {
		m.mu.Unlock()
		return fmt.Errorf("%q isn't offered for this approval", answer)
	}
	e := m.engines[c.Engine]
	m.mu.Unlock()
	if ap, ok := e.(Approver); ok {
		if err := ap.Approve(id, approvalID, answer, note); err != nil {
			return err
		}
	}
	m.Emit(Event{Chat: id, Kind: KindApprovalDone, Data: ApprovalDone{ID: approvalID, Answer: answer}})
	return nil
}

// Models lists an engine's models ([] when it can't list).
func (m *Manager) Models(engine, provider string, refresh bool) ([]string, error) {
	m.mu.Lock()
	e := m.engines[engine]
	m.mu.Unlock()
	if e == nil {
		return nil, fmt.Errorf("engine %q isn't available", engine)
	}
	if ml, ok := e.(ModelLister); ok {
		return ml.Models(m.ctx, provider, refresh)
	}
	return []string{}, nil
}

// Attach marks a shell connection as attached (ai.attach; repeat = update)
// and whether its AI panel is shown. When no connection shows one any more,
// Releaser engines let go of their idle processes.
func (m *Manager) Attach(conn uint64, shown bool) {
	m.mu.Lock()
	m.attached[conn] = true
	was := len(m.shownConns) > 0
	if shown {
		m.shownConns[conn] = true
	} else {
		delete(m.shownConns, conn)
	}
	m.rearmLocked()
	m.mu.Unlock()
	if was && !shown {
		m.releaseIfHidden()
	}
}

// Drop forgets a closed connection (wire to ipc.Server.OnDisconnect).
func (m *Manager) Drop(conn uint64) {
	m.mu.Lock()
	was := m.shownConns[conn]
	delete(m.shownConns, conn)
	if m.attached[conn] {
		delete(m.attached, conn)
		m.rearmLocked()
	}
	m.mu.Unlock()
	if was {
		m.releaseIfHidden()
	}
}

// Shown says whether any connected shell shows an AI panel (engines ask it
// when a turn ends: hidden → no process kept).
func (m *Manager) Shown() bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return len(m.shownConns) > 0
}

func (m *Manager) releaseIfHidden() {
	m.mu.Lock()
	if len(m.shownConns) > 0 {
		m.mu.Unlock()
		return
	}
	var rs []Releaser
	for _, e := range m.engines {
		if r, ok := e.(Releaser); ok {
			rs = append(rs, r)
		}
	}
	m.mu.Unlock()
	for _, r := range rs {
		r.Release()
	}
}

// rearmLocked runs the detach timer only while nobody is attached and a chat
// is working or waiting.
func (m *Manager) rearmLocked() {
	need := len(m.attached) == 0
	if need {
		need = false
		for _, c := range m.chats {
			if busy(c.State) {
				need = true
				break
			}
		}
	}
	switch {
	case need && m.stopTimer == nil:
		m.timerGen++
		gen := m.timerGen
		m.stopTimer = m.Clock.AfterFunc(DetachTimeout, func() { m.detached(gen) })
	case !need && m.stopTimer != nil:
		m.stopTimer()
		m.stopTimer = nil
	}
}

// detached: no shell for DetachTimeout → deny what's pending, stop the turns.
func (m *Manager) detached(gen int) {
	type pend struct{ chat, id string }
	var deny []pend
	var stop []string
	m.mu.Lock()
	if gen != m.timerGen || m.stopTimer == nil || len(m.attached) > 0 {
		m.mu.Unlock()
		return
	}
	m.stopTimer = nil
	for id, c := range m.chats {
		for _, a := range c.pending {
			deny = append(deny, pend{id, a.ID})
		}
		if busy(c.State) {
			stop = append(stop, id)
		}
	}
	m.mu.Unlock()
	m.Logf("ai: no shell attached for %v: denying %d approval(s), stopping %d turn(s)", DetachTimeout, len(deny), len(stop))
	for _, p := range deny {
		if err := m.Approve(p.chat, p.id, "deny", "No shell attached for 10 minutes"); err != nil {
			m.Logf("ai: deny %s: %v", p.chat, err)
		}
	}
	for _, id := range stop {
		if err := m.Stop(id); err != nil {
			m.Logf("ai: stop %s: %v", id, err)
		}
	}
}

// Serve registers the ai.* methods. Params are never logged (they carry keys
// and private text); error messages never echo them.
func (m *Manager) Serve(srv *ipc.Server) {
	type req struct {
		ID         string `json:"id"`
		Text       string `json:"text"`
		MsgID      string `json:"msgId"`
		Title      string `json:"title"`
		Folder     string `json:"folder"`
		ApprovalID string `json:"approvalId"`
		Answer     string `json:"answer"`
		Note       string `json:"note"`
		Provider   string `json:"provider"`
		Key        string `json:"key"`
		Engine     string `json:"engine"`
		Refresh    bool   `json:"refresh"`
		Model      string `json:"model"`
	}
	bad := func(err error) error { return ipc.Errorf(ipc.CodeBadInput, "%v", err) }
	h := func(method string, needID bool, f func(r req) (any, error)) {
		srv.Handle(method, func(p json.RawMessage) (any, error) {
			var r req
			if len(p) > 0 && json.Unmarshal(p, &r) != nil {
				return nil, ipc.Errorf(ipc.CodeBadInput, "%s: params must be a JSON object", method)
			}
			if needID && r.ID == "" {
				return nil, ipc.Errorf(ipc.CodeBadInput, "%s: want {id}", method)
			}
			return f(r)
		})
	}
	h("ai.chats", false, func(req) (any, error) { return m.Chats(), nil })
	h("ai.open", true, func(r req) (any, error) {
		o, err := m.Open(r.ID)
		if err != nil {
			return nil, bad(err)
		}
		return o, nil
	})
	srv.HandleSlow("ai.new", func(p json.RawMessage) (any, error) { // the model check may fetch a list
		var r NewChat
		if len(p) > 0 && json.Unmarshal(p, &r) != nil {
			return nil, ipc.Errorf(ipc.CodeBadInput, "ai.new: params must be a JSON object")
		}
		meta, err := m.New(r)
		if err != nil {
			return nil, bad(err)
		}
		return meta, nil
	})
	ok := func(err error) (any, error) {
		if err != nil {
			return nil, bad(err)
		}
		return true, nil
	}
	h("ai.send", true, func(r req) (any, error) { return ok(m.Send(r.ID, r.Text)) })
	h("ai.stop", true, func(r req) (any, error) { return ok(m.Stop(r.ID)) })
	h("ai.fork", true, func(r req) (any, error) {
		meta, err := m.Fork(r.ID, r.MsgID)
		if err != nil {
			return nil, bad(err)
		}
		return meta, nil
	})
	h("ai.close", true, func(r req) (any, error) { return ok(m.Close(r.ID)) })
	h("ai.rename", true, func(r req) (any, error) { return ok(m.Rename(r.ID, r.Title)) })
	h("ai.setModel", true, func(r req) (any, error) {
		meta, err := m.SetModel(r.ID, r.Model)
		if err != nil {
			return nil, bad(err)
		}
		return meta, nil
	})
	h("ai.move", true, func(r req) (any, error) { return ok(m.Move(r.ID, r.Folder)) })
	h("ai.approve", true, func(r req) (any, error) { return ok(m.Approve(r.ID, r.ApprovalID, r.Answer, r.Note)) })
	h("ai.setKey", false, func(r req) (any, error) { return ok(SetKey(r.Provider, r.Key)) })
	srv.HandleSlow("ai.models", func(p json.RawMessage) (any, error) {
		var r req
		if len(p) > 0 && json.Unmarshal(p, &r) != nil {
			return nil, ipc.Errorf(ipc.CodeBadInput, "ai.models: params must be a JSON object")
		}
		list, err := m.Models(r.Engine, r.Provider, r.Refresh)
		if err != nil {
			return nil, bad(err)
		}
		return list, nil
	})
	srv.HandleConn("ai.attach", func(conn uint64, p json.RawMessage) (any, error) {
		var r struct {
			Shown bool `json:"shown"`
		}
		if len(p) > 0 && json.Unmarshal(p, &r) != nil {
			return nil, ipc.Errorf(ipc.CodeBadInput, "ai.attach: params must be a JSON object")
		}
		m.Attach(conn, r.Shown)
		return true, nil
	})
}

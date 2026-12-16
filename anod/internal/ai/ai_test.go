package ai

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// fakeClock fires AfterFunc callbacks when Advance passes their deadline.
type fakeClock struct {
	mu     sync.Mutex
	now    time.Time
	timers []*fakeTimer
}

type fakeTimer struct {
	at      time.Time
	f       func()
	stopped bool
}

func (c *fakeClock) Now() time.Time { c.mu.Lock(); defer c.mu.Unlock(); return c.now }
func (c *fakeClock) AfterFunc(d time.Duration, f func()) func() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	t := &fakeTimer{at: c.now.Add(d), f: f}
	c.timers = append(c.timers, t)
	return func() bool { c.mu.Lock(); defer c.mu.Unlock(); was := !t.stopped; t.stopped = true; return was }
}
func (c *fakeClock) armed() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	n := 0
	for _, t := range c.timers {
		if !t.stopped {
			n++
		}
	}
	return n
}
func (c *fakeClock) Advance(d time.Duration) {
	c.mu.Lock()
	c.now = c.now.Add(d)
	var due []*fakeTimer
	for _, t := range c.timers {
		if !t.stopped && !t.at.After(c.now) {
			t.stopped = true
			due = append(due, t)
		}
	}
	c.mu.Unlock()
	for _, t := range due {
		t.f()
	}
}

// fakeEngine replies to every message with "echo: <text>" in two deltas, or,
// when the text is "ask", raises an approval and waits.
type fakeEngine struct {
	emit     func(Event)
	mu       sync.Mutex
	started  []string
	models   []string
	stopped  []string
	answers  []string
	sentText []string
}

func (f *fakeEngine) Start(_ context.Context, c *Chat) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.started = append(f.started, c.ID)
	f.models = append(f.models, c.Model)
	return nil
}
func (f *fakeEngine) Send(_ context.Context, id, text string) error {
	f.mu.Lock()
	f.sentText = append(f.sentText, text)
	f.mu.Unlock()
	f.emit(Event{Chat: id, Kind: KindState, Data: StateWorking})
	switch text {
	case "fail":
		f.emit(Event{Chat: id, Kind: KindDelta, MsgID: "r1", Data: "half an ans"})
		f.emit(Event{Chat: id, Kind: KindError, MsgID: "r1", Data: "429 rate limited"})
		f.emit(Event{Chat: id, Kind: KindError, Data: "provider unreachable"})
		f.emit(Event{Chat: id, Kind: KindState, Data: StateIdle})
		return nil
	case "tool":
		f.emit(Event{Chat: id, Kind: KindTool, MsgID: "t1", Data: map[string]any{"name": "read", "status": "running"}})
		f.emit(Event{Chat: id, Kind: KindTool, MsgID: "t1", Data: map[string]any{"name": "read", "status": "done"}})
		f.emit(Event{Chat: id, Kind: KindPlan, MsgID: "p1", Data: []string{"step 1"}})
		f.emit(Event{Chat: id, Kind: KindStats, Data: map[string]int{"in": 3}})
		f.emit(Event{Chat: id, Kind: KindState, Data: StateIdle})
		return nil
	case "hang":
		f.emit(Event{Chat: id, Kind: KindDelta, MsgID: "r1", Data: "partial"})
		return nil
	}
	if text == "ask" {
		f.emit(Event{Chat: id, Kind: KindDelta, MsgID: "r1", Data: "let me run "})
		f.emit(Event{Chat: id, Kind: KindApproval, Data: Approval{ID: "a1", Options: []string{"once", "chat", "deny"},
			Detail: map[string]string{"command": "ls -la"}}})
		f.emit(Event{Chat: id, Kind: KindState, Data: StateWaiting})
		return nil
	}
	f.emit(Event{Chat: id, Kind: KindDelta, MsgID: "r-" + text, Data: "echo: "})
	f.emit(Event{Chat: id, Kind: KindDelta, MsgID: "r-" + text, Data: text})
	f.emit(Event{Chat: id, Kind: KindMessage, MsgID: "r-" + text, Data: Message{Role: "assistant", Content: "echo: " + text}})
	f.emit(Event{Chat: id, Kind: KindState, Data: StateIdle})
	return nil
}
func (f *fakeEngine) Stop(id string) error {
	f.mu.Lock()
	f.stopped = append(f.stopped, id)
	f.mu.Unlock()
	f.emit(Event{Chat: id, Kind: KindState, Data: StateStopped})
	return nil
}
func (f *fakeEngine) Approve(id, aid, answer, note string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.answers = append(f.answers, aid+"="+answer)
	return nil
}
func (f *fakeEngine) Fork(id, msgID string) (*Chat, error) {
	return &Chat{ChatMeta: ChatMeta{ID: "../evil"}, Messages: []Message{{ID: "m1", Role: "user", Content: "forked"}}}, nil
}

// historyEngine is a fakeEngine whose chats live with the "agent".
type historyEngine struct{ fakeEngine }

func (h *historyEngine) History(string) ([]Message, error) {
	return []Message{{ID: "h1", Role: "user", Content: "from the agent"}, {ID: "h2", Role: "assistant", State: "streaming"}}, nil
}
func (f *fakeEngine) Close(string) error { return nil }

type env struct {
	m      *Manager
	eng    *fakeEngine
	clock  *fakeClock
	events []Event
	emu    sync.Mutex
	state  string
	cache  string
}

// setup isolates every XDG dir in t.TempDir and returns a loaded Manager with
// the fake engine registered as "http".
func setup(t *testing.T, before func(e *env)) *env {
	t.Helper()
	root := t.TempDir()
	for _, k := range []string{"XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"} {
		t.Setenv(k, filepath.Join(root, strings.ToLower(k)))
	}
	t.Setenv("HOME", root)
	e := &env{clock: &fakeClock{now: time.Unix(1_800_000_000, 0)},
		state: filepath.Join(root, "xdg_state_home", "anoshell", "ai"),
		cache: filepath.Join(root, "xdg_cache_home", "anoshell", "ai_chats")}
	if before != nil {
		before(e)
	}
	e.load(t, root)
	return e
}

func (e *env) load(t *testing.T, home string) {
	t.Helper()
	e.m = &Manager{Dir: e.state, LegacyDir: e.cache, Home: home, Clock: e.clock,
		Broadcast: func(name string, data any) {
			if name != "ai_event" {
				t.Errorf("broadcast %q", name)
			}
			e.emu.Lock()
			e.events = append(e.events, data.(Event))
			e.emu.Unlock()
		}}
	e.eng = &fakeEngine{emit: e.m.Emit}
	e.m.AddEngine("http", e.eng)
	if err := e.m.Load(context.Background()); err != nil {
		t.Fatal(err)
	}
}

func TestIndexRoundTripAtomic(t *testing.T) {
	e := setup(t, nil)
	meta, err := e.m.New(NewChat{})
	if err != nil {
		t.Fatal(err)
	}
	if meta.Engine != "http" || meta.Mode != "chat" || meta.State != StateIdle {
		t.Fatalf("defaults: %+v", meta)
	}
	if err := e.m.Rename(meta.ID, "Hello"); err != nil {
		t.Fatal(err)
	}
	if err := e.m.Send(meta.ID, "hi"); err != nil {
		t.Fatal(err)
	}
	// No temp files left; index and chat file are 0600.
	files, _ := filepath.Glob(filepath.Join(e.state, "*"))
	chats, _ := filepath.Glob(filepath.Join(e.state, "chats", "*"))
	for _, f := range append(files, chats...) {
		if strings.Contains(filepath.Base(f), ".tmp-") {
			t.Errorf("temp file left: %s", f)
		}
		if fi, _ := os.Stat(f); fi.Mode().IsRegular() && fi.Mode().Perm() != 0o600 {
			t.Errorf("%s mode %o", f, fi.Mode().Perm())
		}
	}
	// A fresh Manager (anod restart) sees the same chat and history.
	e.load(t, e.m.Home)
	list := e.m.Chats()
	if len(list) != 1 || list[0].ID != meta.ID || list[0].Title != "Hello" {
		t.Fatalf("after reload: %+v", list)
	}
	o, err := e.m.Open(meta.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(o.Messages) != 2 || o.Messages[0].Content != "hi" || o.Messages[1].Content != "echo: hi" || o.Messages[1].State != "" {
		t.Fatalf("messages: %+v", o.Messages)
	}
}

func TestOldChatFileImportedReadWrite(t *testing.T) {
	e := setup(t, func(e *env) {
		os.MkdirAll(e.cache, 0o755)
		os.WriteFile(filepath.Join(e.cache, "trip.json"),
			[]byte(`[{"role":"user","content":"plan a trip","model":"gemini-2.5-flash"},{"role":"assistant","content":"sure","model":"gemini-2.5-flash"}]`), 0o644)
	})
	list := e.m.Chats()
	if len(list) != 1 || list[0].Title != "trip" || list[0].Engine != "http" {
		t.Fatalf("import: %+v", list)
	}
	id := list[0].ID
	o, _ := e.m.Open(id)
	if len(o.Messages) != 2 || o.Messages[1].Content != "sure" {
		t.Fatalf("old messages: %+v", o.Messages)
	}
	if err := e.m.Send(id, "more"); err != nil {
		t.Fatal(err)
	}
	// Written back in place, old format (a bare array).
	var old []map[string]any
	b, _ := os.ReadFile(filepath.Join(e.cache, "trip.json"))
	if err := json.Unmarshal(b, &old); err != nil || len(old) != 4 {
		t.Fatalf("old file after send: %s (%v)", b, err)
	}
	// Not imported twice on the next start.
	e.load(t, e.m.Home)
	if n := len(e.m.Chats()); n != 1 {
		t.Fatalf("%d chats after reload", n)
	}
}

func TestSetKeyWritesSecretOnly(t *testing.T) {
	e := setup(t, nil)
	if err := SetKey("openai", "sk-test-not-real"); err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(os.Getenv("XDG_DATA_HOME"), "anoshell", "secrets", "ai-openai")
	fi, err := os.Stat(p)
	if err != nil || fi.Mode().Perm() != 0o600 {
		t.Fatalf("secret file: %v %v", fi, err)
	}
	if got, _ := Key("openai"); got != "sk-test-not-real" {
		t.Fatalf("key = %q", got)
	}
	// Nothing written to config, index or anywhere else.
	filepath.Walk(filepath.Dir(os.Getenv("XDG_DATA_HOME")), func(path string, info os.FileInfo, err error) error {
		if err == nil && info.Mode().IsRegular() && path != p {
			if b, _ := os.ReadFile(path); strings.Contains(string(b), "sk-test-not-real") {
				t.Errorf("key leaked into %s", path)
			}
		}
		return nil
	})
	if err := SetKey("../evil", "x"); err == nil || strings.Contains(err.Error(), "evil") {
		t.Errorf("bad provider id: %v", err)
	}
	_ = e
}

func TestOldKeysMigrateOnce(t *testing.T) {
	var keysFile string
	e := setup(t, func(e *env) {
		dir := filepath.Join(os.Getenv("XDG_DATA_HOME"), "anoshell", "secrets")
		os.MkdirAll(dir, 0o700)
		keysFile = filepath.Join(dir, "ai-keys.json")
		os.WriteFile(keysFile, []byte(`{"google_gemini":"g-fake","openai":"o-fake","mistral":"","unknown":"u-fake"}`), 0o600)
		SetKey("openai", "o-newer") // already set: not overwritten
	})
	for id, want := range map[string]string{"gemini": "g-fake", "openai": "o-newer", "mistral": "", "anthropic": ""} {
		if got, _ := Key(id); got != want {
			t.Errorf("%s = %q, want %q", id, got, want)
		}
	}
	if _, err := os.Stat(keysFile); err != nil {
		t.Error("old keys file was removed")
	}
	// Once: a later change to the old file isn't picked up again.
	SetKey("gemini", "")
	e.load(t, e.m.Home)
	if got, _ := Key("gemini"); got != "" {
		t.Errorf("migrated twice: gemini = %q", got)
	}
}

func TestDetachTimerDeniesAfterTenMinutes(t *testing.T) {
	e := setup(t, nil)
	meta, _ := e.m.New(NewChat{})
	if e.clock.armed() != 0 {
		t.Fatal("timer armed while idle")
	}
	e.m.Attach(7, true)
	e.m.Send(meta.ID, "ask")
	if e.clock.armed() != 0 {
		t.Fatal("timer armed while a shell is attached")
	}
	e.m.Drop(7)
	if e.clock.armed() != 1 {
		t.Fatal("timer not armed after detach with a waiting chat")
	}
	e.clock.Advance(9 * time.Minute)
	if len(e.eng.answers) != 0 {
		t.Fatal("denied early")
	}
	// A reattach within the window keeps the card.
	e.m.Attach(8, true)
	e.clock.Advance(5 * time.Minute)
	if len(e.eng.answers) != 0 || e.clock.armed() != 0 {
		t.Fatal("reattach didn't disarm")
	}
	e.m.Drop(8)
	e.clock.Advance(DetachTimeout)
	if len(e.eng.answers) != 1 || e.eng.answers[0] != "a1=deny" || len(e.eng.stopped) != 1 {
		t.Fatalf("answers %v stopped %v", e.eng.answers, e.eng.stopped)
	}
	o, _ := e.m.Open(meta.ID)
	if len(o.Approvals) != 0 || o.State != StateStopped || o.Messages[1].State != StateStopped || o.Messages[1].Content != "let me run " {
		t.Fatalf("after detach: %+v", o)
	}
	if e.clock.armed() != 0 {
		t.Fatal("timer still armed while idle")
	}
}

func TestReplayOnOpen(t *testing.T) {
	e := setup(t, nil)
	meta, _ := e.m.New(NewChat{})
	e.m.Attach(1, true)
	e.m.Send(meta.ID, "ask")
	// The shell reloads: a fresh ai.open replays the partial reply and the card.
	e.m.Drop(1)
	e.m.Attach(2, true)
	o, err := e.m.Open(meta.ID)
	if err != nil {
		t.Fatal(err)
	}
	if o.State != StateWaiting || len(o.Messages) != 2 || o.Messages[1].Content != "let me run " ||
		o.Messages[1].State != "streaming" || len(o.Approvals) != 1 || o.Approvals[0].ID != "a1" {
		t.Fatalf("replay: %+v", o)
	}
	if err := e.m.Approve(meta.ID, "a1", "always", ""); err == nil {
		t.Error("unknown answer accepted")
	}
	if err := e.m.Approve(meta.ID, "a1", "outside", ""); err == nil || !strings.Contains(err.Error(), "isn't offered") {
		t.Errorf("outside on a card that doesn't offer it: %v", err)
	}
	if err := e.m.Approve(meta.ID, "a1", "once", ""); err != nil {
		t.Fatal(err)
	}
	if o, _ := e.m.Open(meta.ID); len(o.Approvals) != 0 {
		t.Fatal("approval still pending")
	}
	if last := e.events[len(e.events)-1]; last.Kind != KindApprovalDone {
		t.Fatalf("last event %+v", last)
	}
}

func TestRestartMarksInterrupted(t *testing.T) {
	e := setup(t, nil)
	meta, _ := e.m.New(NewChat{})
	e.m.Send(meta.ID, "ask")
	e.load(t, e.m.Home)
	if s := e.m.Chats()[0].State; s != StateInterrupted {
		t.Fatalf("state %q", s)
	}
}

func TestNewValidates(t *testing.T) {
	e := setup(t, nil)
	for _, r := range []NewChat{{Engine: "http", Mode: "work"}, {Engine: "pi"}, {Mode: "x"}, {Folder: "rel/dir"}} {
		if _, err := e.m.New(r); err == nil {
			t.Errorf("%+v accepted", r)
		}
	}
	e.m.AddEngine("pi", e.eng)
	meta, err := e.m.New(NewChat{Engine: "pi", Mode: "work"})
	if err != nil || meta.Protection != "net" {
		t.Fatalf("%+v %v", meta, err)
	}
	for in, want := range map[string]string{"wall": "wall", "sandbox": "wall", "net": "net", "box": ""} {
		w, err := e.m.New(NewChat{Engine: "pi", Mode: "work", Protection: in})
		if (want == "") != (err != nil) || (err == nil && (w.Protection != want || !w.Wall() != (want == "net"))) {
			t.Errorf("protection %q: %+v %v", in, w, err)
		}
	}
	f, err := e.m.Fork(meta.ID, "m1")
	if err != nil || f.Engine != "pi" || f.ID == meta.ID {
		t.Fatalf("fork %+v %v", f, err)
	}
}

func TestCloseMidTurnLeavesNoStreaming(t *testing.T) {
	e := setup(t, nil)
	a, _ := e.m.New(NewChat{})
	b, _ := e.m.New(NewChat{})
	e.m.Send(a.ID, "hang") // still streaming
	if err := e.m.Close(a.ID); err != nil {
		t.Fatal(err)
	}
	// Another message landing while one streams writes the file too.
	e.m.Send(b.ID, "hang")
	e.m.Emit(Event{Chat: b.ID, Kind: KindMessage, MsgID: "x", Data: Message{Role: "interface", Content: "note"}})
	e.load(t, e.m.Home)
	for _, id := range []string{a.ID, b.ID} {
		o, err := e.m.Open(id)
		if err != nil {
			t.Fatal(err)
		}
		for _, msg := range o.Messages {
			if msg.State == "streaming" {
				t.Errorf("%s: streaming message after reload: %+v", id, msg)
			}
		}
		if o.Messages[1].Content != "partial" || o.Messages[1].State != StateStopped {
			t.Errorf("%s: partial = %+v", id, o.Messages[1])
		}
	}
}

func TestErrorKeepsPartialAndSurvivesReload(t *testing.T) {
	e := setup(t, nil)
	c, _ := e.m.New(NewChat{})
	if err := e.m.Send(c.ID, "fail"); err != nil {
		t.Fatal(err)
	}
	e.load(t, e.m.Home)
	o, _ := e.m.Open(c.ID)
	if len(o.Messages) != 3 || o.State != StateIdle {
		t.Fatalf("%+v", o)
	}
	if m := o.Messages[1]; m.Content != "half an ans" || m.State != "error" || m.Error != "429 rate limited" {
		t.Errorf("partial: %+v", m)
	}
	if m := o.Messages[2]; m.Role != "interface" || m.State != "error" || m.Content != "provider unreachable" {
		t.Errorf("chat error: %+v", m)
	}
}

func TestToolPlanStoredStatsInMemory(t *testing.T) {
	e := setup(t, nil)
	c, _ := e.m.New(NewChat{})
	e.m.Send(c.ID, "tool")
	o, _ := e.m.Open(c.ID)
	if len(o.Messages) != 3 || o.Messages[1].Role != "tool" || o.Messages[1].Kind != "tool" ||
		o.Messages[1].Data.(map[string]any)["status"] != "done" || o.Messages[2].Kind != "plan" {
		t.Fatalf("%+v", o.Messages)
	}
	if o.Stats == nil {
		t.Error("stats not returned")
	}
	e.load(t, e.m.Home)
	o, _ = e.m.Open(c.ID)
	if len(o.Messages) != 3 || o.Messages[1].Kind != "tool" || o.Stats != nil {
		t.Fatalf("after reload: %+v", o)
	}
}

func TestSendClaimsTurnForkRules(t *testing.T) {
	e := setup(t, nil)
	c, _ := e.m.New(NewChat{})
	e.m.Send(c.ID, "hang")
	if err := e.m.Send(c.ID, "again"); err == nil {
		t.Error("second turn started")
	}
	if _, err := e.m.Fork(c.ID, "m1"); err == nil {
		t.Error("fork of a busy chat")
	}
	e.m.Stop(c.ID)
	f, err := e.m.Fork(c.ID, "m1")
	if err != nil || f.ID == "../evil" || strings.Contains(f.ID, "/") {
		t.Fatalf("fork %+v %v", f, err)
	}
	if _, err := os.Stat(filepath.Join(e.state, "chats", f.ID+".json")); err != nil {
		t.Error(err)
	}
}

func TestCorruptIndexMovedAsideAndRebuilt(t *testing.T) {
	e := setup(t, nil)
	c, _ := e.m.New(NewChat{})
	e.m.Send(c.ID, "hi")
	idx := filepath.Join(e.state, "index.json")
	os.WriteFile(idx+".bad-1", []byte("older"), 0o600)
	os.WriteFile(idx, []byte("{not json"), 0o600)
	e.load(t, e.m.Home)
	if b, _ := os.ReadFile(idx + ".bad-1"); string(b) != "older" {
		t.Error("older .bad file overwritten")
	}
	bads, _ := filepath.Glob(idx + ".bad-*")
	if len(bads) != 2 {
		t.Errorf("bad files: %v", bads)
	}
	list := e.m.Chats()
	if len(list) != 1 || list[0].ID != c.ID {
		t.Fatalf("orphan not recovered: %+v", list)
	}
	if o, _ := e.m.Open(c.ID); len(o.Messages) != 2 {
		t.Errorf("messages %+v", o.Messages)
	}
}

func TestMalformedKeysFileMigratesOnceAndBothFilesRead(t *testing.T) {
	e := setup(t, func(e *env) {
		dir := filepath.Join(os.Getenv("XDG_DATA_HOME"), "anoshell", "secrets")
		os.MkdirAll(dir, 0o700)
		os.WriteFile(filepath.Join(dir, "ai-keys.json"), []byte(`{"openai":"first"}`), 0o600)
		old := filepath.Join(os.Getenv("XDG_CONFIG_HOME"), "quickshell", "ano")
		os.MkdirAll(old, 0o700)
		os.WriteFile(filepath.Join(old, "api_keys.json"), []byte(`{"openai":"second","anthropic":"a-fake"}`), 0o600)
	})
	if k, _ := Key("openai"); k != "first" {
		t.Errorf("openai = %q", k)
	}
	if k, _ := Key("anthropic"); k != "a-fake" {
		t.Errorf("anthropic = %q", k)
	}
	// Every key of secrets/ai-keys.json stored: it is removed; the old client's file stays.
	if _, err := os.Stat(filepath.Join(os.Getenv("XDG_DATA_HOME"), "anoshell", "secrets", "ai-keys.json")); err == nil {
		t.Error("the fully migrated ai-keys.json stayed")
	}
	if _, err := os.Stat(filepath.Join(os.Getenv("XDG_CONFIG_HOME"), "quickshell", "ano", "api_keys.json")); err != nil {
		t.Error("the old client's keys file was removed")
	}
	// Malformed: migration still marked done.
	e2 := setup(t, func(e *env) {
		dir := filepath.Join(os.Getenv("XDG_DATA_HOME"), "anoshell", "secrets")
		os.MkdirAll(dir, 0o700)
		os.WriteFile(filepath.Join(dir, "ai-keys.json"), []byte(`not json`), 0o600)
	})
	b, _ := os.ReadFile(filepath.Join(e2.state, "index.json"))
	if !strings.Contains(string(b), `"keysMigrated": true`) {
		t.Errorf("index: %s", b)
	}
	_ = e
}

func TestHistoryHookFillsAgentChats(t *testing.T) {
	e := setup(t, nil)
	h := &historyEngine{fakeEngine{emit: e.m.Emit}}
	e.m.AddEngine("pi", h)
	c, _ := e.m.New(NewChat{Engine: "pi"})
	e.m.mu.Lock()
	e.m.chats[c.ID].loaded = false // as after a restart
	e.m.mu.Unlock()
	o, _ := e.m.Open(c.ID)
	if len(o.Messages) != 2 || o.Messages[0].Content != "from the agent" || o.Messages[1].State != StateStopped {
		t.Fatalf("%+v", o.Messages)
	}
}

func TestErrorTextRedactsStoredKeys(t *testing.T) {
	e := setup(t, nil)
	const key = "sk-test-0123456789"
	if err := SetKey("openai", key); err != nil {
		t.Fatal(err)
	}
	SetKey("groq", "short") // under 8 chars: left alone (would redact ordinary words)
	c, _ := e.m.New(NewChat{})
	e.m.Emit(Event{Chat: c.ID, Kind: KindDelta, MsgID: "r1", Data: "partial"})
	e.m.Emit(Event{Chat: c.ID, Kind: KindError, MsgID: "r1", Data: "401: bad key " + key + " short"})
	e.m.Emit(Event{Chat: c.ID, Kind: KindError, Data: "again " + key})
	o, _ := e.m.Open(c.ID)
	b, _ := json.Marshal(o)
	e.emu.Lock()
	ev, _ := json.Marshal(e.events)
	e.emu.Unlock()
	for _, s := range []string{string(b), string(ev)} {
		if strings.Contains(s, key) || !strings.Contains(s, "[redacted]") || !strings.Contains(s, "short") {
			t.Fatalf("not redacted: %s", s)
		}
	}
	if o.Messages[0].Content != "partial" || o.Messages[0].State != "error" {
		t.Fatalf("%+v", o.Messages[0])
	}
}

func TestSetModelRestartsEngineWithHistory(t *testing.T) {
	e := setup(t, nil)
	c, _ := e.m.New(NewChat{Model: "a/one"})
	if err := e.m.Send(c.ID, "hi"); err != nil {
		t.Fatal(err)
	}
	meta, err := e.m.SetModel(c.ID, " b/two ")
	if err != nil || meta.Model != "b/two" {
		t.Fatalf("setModel %+v %v", meta, err)
	}
	if err := e.m.Send(c.ID, "again"); err != nil {
		t.Fatal(err)
	}
	e.emu.Lock()
	var metas []string
	for _, ev := range e.events {
		if ev.Kind == KindMeta {
			metas = append(metas, ev.Data.(ChatMeta).Model)
		}
	}
	e.emu.Unlock()
	if strings.Join(metas, ",") != "b/two" {
		t.Errorf("meta events %v", metas)
	}
	if got := strings.Join(e.eng.models, ","); got != "a/one,b/two" {
		t.Errorf("engine started with %q", got)
	}
	if o, _ := e.m.Open(c.ID); o.Model != "b/two" || len(o.Messages) != 4 {
		t.Errorf("open %+v", o)
	}
	e.m.Send(c.ID, "hang")
	if _, err := e.m.SetModel(c.ID, "c/three"); err == nil {
		t.Error("model changed mid-turn")
	}
	if _, err := e.m.SetModel(c.ID, ""); err == nil {
		t.Error("empty model taken")
	}
	e.m.Stop(c.ID)
	e.load(t, t.TempDir())
	if o, _ := e.m.Open(c.ID); o.Model != "b/two" {
		t.Errorf("model not saved: %q", o.Model)
	}
}

func TestEventSeqAndOpenSnapshot(t *testing.T) {
	e := setup(t, nil)
	a, _ := e.m.New(NewChat{})
	b, _ := e.m.New(NewChat{})
	e.m.Send(a.ID, "hang") // state, user message, state, delta
	e.m.Send(b.ID, "hi")
	o, _ := e.m.Open(a.ID)
	e.m.Emit(Event{Chat: a.ID, Kind: KindDelta, MsgID: "r1", Data: " more"})
	e.emu.Lock()
	defer e.emu.Unlock()
	want := map[string]uint64{}
	for _, ev := range e.events {
		want[ev.Chat]++
		if ev.Seq != want[ev.Chat] {
			t.Fatalf("event %+v: seq %d, want %d", ev, ev.Seq, want[ev.Chat])
		}
	}
	if o.Seq != want[a.ID]-1 || o.Messages[1].Content != "partial" {
		t.Fatalf("snapshot seq %d (events %d) %+v", o.Seq, want[a.ID], o.Messages)
	}
}

// agentEngine keeps its own sessions and branches them (as pi does).
type agentEngine struct {
	fakeEngine
	upto []Message
}

func (a *agentEngine) Sessions() ([]ChatMeta, error) {
	return []ChatMeta{{ID: "s-1", Engine: "pi", Mode: "chat", Title: "from a terminal", State: StateWorking},
		{ID: "../bad", Engine: "pi"}, {ID: "s-2", Engine: "http"}}, nil
}
func (a *agentEngine) Branch(id string, upto []Message) (*Chat, error) {
	a.upto = upto
	return &Chat{ChatMeta: ChatMeta{ID: "pi-session-2"}, Messages: []Message{{ID: "e1", Role: "user", Content: "x"}}}, nil
}

func TestAgentSessionsBranchAndMove(t *testing.T) {
	e := setup(t, nil)
	a := &agentEngine{fakeEngine: fakeEngine{emit: e.m.Emit}}
	e.m.AddEngine("pi", a)
	var got []string
	for _, c := range e.m.Chats() {
		got = append(got, c.ID+"/"+c.State)
	}
	if strings.Join(got, ",") != "s-1/idle" {
		t.Fatalf("imported %v", got)
	}
	c, _ := e.m.New(NewChat{Engine: "pi"})
	e.m.Send(c.ID, "one")
	e.m.Send(c.ID, "two")
	o, _ := e.m.Open(c.ID)
	fork, err := e.m.Fork(c.ID, o.Messages[1].ID)
	if err != nil || fork.ID != "pi-session-2" || len(a.upto) != 2 || a.upto[1].Content != "echo: one" {
		t.Fatalf("fork %+v %v upto %+v", fork, err, a.upto)
	}
	if _, err := e.m.Fork(c.ID, o.Messages[1].ID); err == nil {
		t.Error("a fork reused an open chat's id")
	}
	// ai.chats imported the fork's session before the fork returned: taken over.
	e.m.mu.Lock()
	delete(e.m.chats, "pi-session-2")
	e.m.chats["pi-session-2"] = &chatState{entry: entry{ChatMeta: ChatMeta{ID: "pi-session-2", Engine: "pi", Title: "imported"}}}
	e.m.mu.Unlock()
	if f, err := e.m.Fork(c.ID, o.Messages[1].ID); err != nil || f.ID != "pi-session-2" || f.Title == "imported" {
		t.Errorf("take-over %+v %v", f, err)
	}
	if err := e.m.Move(c.ID, t.TempDir()); err != nil {
		t.Fatal(err)
	}
	e.m.Send(c.ID, "three")
	if n := len(a.started); n != 2 || a.started[0] != c.ID || a.started[1] != c.ID {
		t.Errorf("engine not restarted after the move: %v", a.started)
	}
}

type releaseEngine struct {
	fakeEngine
	released int
}

func (r *releaseEngine) Release() { r.mu.Lock(); r.released++; r.mu.Unlock() }

func TestReleaseWhenNoPanelShown(t *testing.T) {
	e := setup(t, nil)
	r := &releaseEngine{fakeEngine: fakeEngine{emit: e.m.Emit}}
	e.m.AddEngine("pi", r)
	if e.m.Shown() {
		t.Fatal("shown with nobody attached")
	}
	e.m.Attach(1, true)
	e.m.Attach(2, true)
	e.m.Attach(1, false) // one shell still shows it
	if !e.m.Shown() || r.released != 0 {
		t.Fatalf("shown %v released %d", e.m.Shown(), r.released)
	}
	e.m.Drop(2)
	if e.m.Shown() || r.released != 1 {
		t.Fatalf("after the last panel went: shown %v released %d", e.m.Shown(), r.released)
	}
	e.m.Attach(3, false) // a hidden attach doesn't release again
	if r.released != 1 {
		t.Fatal("released twice")
	}
}

// An engine that keeps no history of its own (acp) gets a message file like
// http: its chat's messages come back after anod restarts, and a fork copies them.
func TestNonHistorianChatsKeepMessages(t *testing.T) {
	e := setup(t, nil)
	e.m.AddEngine("acp", e.eng)
	meta, err := e.m.New(NewChat{Engine: "acp"})
	if err != nil {
		t.Fatal(err)
	}
	if err := e.m.Send(meta.ID, "hi"); err != nil {
		t.Fatal(err)
	}
	e.load(t, filepath.Dir(e.state))
	e.m.AddEngine("acp", e.eng)
	r, err := e.m.Open(meta.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(r.Messages) != 2 || r.Messages[1].Content != "echo: hi" {
		t.Fatalf("after restart: %+v", r.Messages)
	}
	fm, err := e.m.Fork(meta.ID, r.Messages[1].ID)
	if err != nil {
		t.Fatal(err)
	}
	if fm.ID == "../evil" {
		t.Fatal("a fork id from the engine was kept")
	}
	e.load(t, filepath.Dir(e.state))
	e.m.AddEngine("acp", e.eng)
	if r, err := e.m.Open(fm.ID); err != nil || len(r.Messages) != 1 || r.Messages[0].Content != "forked" {
		t.Fatalf("fork after restart: %+v %v", r.Messages, err)
	}
}

type prunerEngine struct {
	fakeEngine
	mu    sync.Mutex
	known []map[string]bool
}

func (p *prunerEngine) Prune(known map[string]bool) {
	p.mu.Lock()
	p.known = append(p.known, known)
	p.mu.Unlock()
}

// Pruner engines get the index's chat ids at Load and on ai.chats.
func TestPrunerGetsIndexIDs(t *testing.T) {
	e := setup(t, nil)
	meta, err := e.m.New(NewChat{})
	if err != nil {
		t.Fatal(err)
	}
	p := &prunerEngine{}
	m := &Manager{Dir: e.state, LegacyDir: e.cache, Home: filepath.Dir(e.state), Clock: e.clock}
	m.AddEngine("acp", p)
	if err := m.Load(context.Background()); err != nil {
		t.Fatal(err)
	}
	m.Chats()
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.known) != 2 || !p.known[0][meta.ID] || !p.known[1][meta.ID] || len(p.known[1]) != 1 {
		t.Fatalf("prune calls: %v", p.known)
	}
}

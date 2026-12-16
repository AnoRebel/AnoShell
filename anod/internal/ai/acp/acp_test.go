package acp

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/sandbox"
)

var fakeBin string

func TestMain(m *testing.M) {
	sandbox.MaybeExec() // the wall's helper in the wall tests
	dir, err := os.MkdirTemp("", "acp-fake-")
	if err != nil {
		panic(err)
	}
	fakeBin = filepath.Join(dir, "fakeagent")
	if out, err := exec.Command("go", "build", "-o", fakeBin, "./testdata/fakeagent").CombinedOutput(); err != nil {
		panic(string(out))
	}
	code := m.Run()
	os.RemoveAll(dir)
	os.Exit(code)
}

// rig: an Engine running the fake agent with a scratch home, PATH holding only
// echo (no preset agent is ever found) and a log of what the agent received.
type rig struct {
	e      *Engine
	home   string
	log    string
	shown  bool
	mu     sync.Mutex
	events []ai.Event
}

func newRig(t *testing.T) *rig {
	t.Helper()
	root := t.TempDir()
	r := &rig{home: filepath.Join(root, "home"), log: filepath.Join(root, "agent.log"), shown: true}
	bin := filepath.Join(root, "bin")
	for _, d := range []string{r.home, bin, filepath.Join(root, "sessions")} {
		os.MkdirAll(d, 0o700)
	}
	os.Symlink("/usr/bin/echo", filepath.Join(bin, "echo"))
	os.Symlink("/usr/bin/sleep", filepath.Join(bin, "sleep"))
	t.Setenv("PATH", bin)
	t.Setenv("FAKE_ACP_LOG", r.log)
	t.Setenv("FAKE_ACP_DIR", filepath.Join(root, "sessions"))
	r.e = &Engine{Home: r.home, Dir: filepath.Join(root, "state"),
		Emit:       func(ev ai.Event) { r.mu.Lock(); r.events = append(r.events, ev); r.mu.Unlock() },
		Configured: func() []Agent { return []Agent{{ID: "fake", Name: "Fake", Argv: []string{fakeBin, "--flag"}}} },
		Shown:      func() bool { r.mu.Lock(); defer r.mu.Unlock(); return r.shown },
		Secret:     func(string) (string, error) { return "", nil }}
	t.Cleanup(func() {
		r.e.mu.Lock()
		var ids []string
		for id := range r.e.chats {
			ids = append(ids, id)
		}
		r.e.mu.Unlock()
		for _, id := range ids {
			r.e.Close(id)
		}
	})
	return r
}

func (r *rig) start(t *testing.T, id, mode string, msgs ...ai.Message) {
	t.Helper()
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Model: "fake", Mode: mode, Folder: r.home}, Messages: msgs}); err != nil {
		t.Fatal(err)
	}
}

func (r *rig) send(t *testing.T, id, text string) {
	t.Helper()
	if err := r.e.Send(context.Background(), id, text); err != nil {
		t.Fatal(err)
	}
}

func (r *rig) evs() []ai.Event {
	r.mu.Lock()
	defer r.mu.Unlock()
	return append([]ai.Event{}, r.events...)
}

// until waits for cond over the events.
func (r *rig) until(t *testing.T, what string, cond func([]ai.Event) bool) []ai.Event {
	t.Helper()
	deadline := time.Now().Add(15 * time.Second)
	for time.Now().Before(deadline) {
		if ev := r.evs(); cond(ev) {
			return ev
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("timed out: %s; events: %+v", what, r.evs())
	return nil
}

// waitEnd waits for the n-th turn end (a state not working/waiting) and returns it.
func (r *rig) waitEnd(t *testing.T, n int) string {
	t.Helper()
	var last string
	r.until(t, "turn end", func(evs []ai.Event) bool {
		k := 0
		for _, ev := range evs {
			if ev.Kind == ai.KindState && ev.Data != ai.StateWorking && ev.Data != ai.StateWaiting {
				k++
				last = ev.Data.(string)
			}
		}
		return k >= n
	})
	return last
}

func (r *rig) lastMessage() ai.Message {
	var m ai.Message
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindMessage {
			m = ev.Data.(ai.Message)
		}
	}
	return m
}

// card waits for the n-th approval event.
func (r *rig) card(t *testing.T, n int) ai.Approval {
	t.Helper()
	var a ai.Approval
	r.until(t, "an approval card", func(evs []ai.Event) bool {
		k := 0
		for _, ev := range evs {
			if ev.Kind == ai.KindApproval {
				k++
				a = ev.Data.(ai.Approval)
			}
		}
		return k >= n
	})
	return a
}

func (r *rig) cards() int {
	n := 0
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindApproval {
			n++
		}
	}
	return n
}

// received: what the agent got (method → params, in order).
type rec struct {
	Method string
	Params map[string]any
	Result map[string]any
	Start  map[string]any
}

func (r *rig) received(t *testing.T) []rec {
	t.Helper()
	f, err := os.Open(r.log)
	if err != nil {
		return nil
	}
	defer f.Close()
	var out []rec
	s := bufio.NewScanner(f)
	s.Buffer(nil, 1<<20)
	for s.Scan() {
		var l struct {
			Start map[string]any `json:"start"`
			In    struct {
				Method string         `json:"method"`
				Params map[string]any `json:"params"`
				Result map[string]any `json:"result"`
			} `json:"in"`
		}
		json.Unmarshal(s.Bytes(), &l)
		out = append(out, rec{l.In.Method, l.In.Params, l.In.Result, l.Start})
	}
	return out
}

func (r *rig) methods(t *testing.T, m string) []rec {
	var out []rec
	for _, x := range r.received(t) {
		if x.Method == m {
			out = append(out, x)
		}
	}
	return out
}

func (r *rig) pids(t *testing.T) []int {
	var out []int
	for _, x := range r.received(t) {
		if x.Start != nil {
			out = append(out, int(x.Start["pid"].(float64)))
		}
	}
	return out
}

func alive(pid int) bool { return syscall.Kill(pid, 0) == nil }

func TestChatPromptStreamsAndMaps(t *testing.T) {
	r := newRig(t)
	r.start(t, "c1", "chat")
	r.send(t, "c1", "hi")
	if st := r.waitEnd(t, 1); st != ai.StateIdle {
		t.Fatalf("end state %q", st)
	}
	var deltas, thinking string
	for _, ev := range r.evs() {
		switch ev.Kind {
		case ai.KindDelta:
			deltas += ev.Data.(string)
		case ai.KindThinking:
			thinking += ev.Data.(string)
		}
	}
	m := r.lastMessage()
	if deltas != "Hello there" || thinking != "The user greets me." || m.Content != "Hello there" || m.Thinking != thinking || m.Model != "Fake" {
		t.Fatalf("deltas %q thinking %q message %+v", deltas, thinking, m)
	}
	st := r.received(t)[0].Start
	private := filepath.Join(r.e.Dir, "acp-chat", "c1") // chat mode: an empty private folder, never home
	if !reflect.DeepEqual(st["argv"], []any{"--flag"}) || st["cwd"] != private {
		t.Fatalf("start: %v", st)
	}
	if fi, err := os.Stat(private); err != nil || fi.Mode().Perm() != 0o700 {
		t.Fatalf("the chat's private folder: %v %v", fi, err)
	}
	init := r.methods(t, "initialize")[0].Params
	caps, _ := json.Marshal(init["clientCapabilities"])
	if init["protocolVersion"] != 1.0 || string(caps) != `{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false}` {
		t.Fatalf("initialize: %v", init)
	}
	if nw := r.methods(t, "session/new"); len(nw) != 1 || nw[0].Params["cwd"] != private {
		t.Fatalf("session/new: %+v", nw)
	}
	p := r.methods(t, "session/prompt")[0].Params
	if b, _ := json.Marshal(p["prompt"]); string(b) != `[{"text":"hi","type":"text"}]` {
		t.Fatalf("prompt: %s", b)
	}
	// Tool steps and plans.
	r.send(t, "c1", "plan")
	r.waitEnd(t, 2)
	var plan any
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindPlan {
			plan = ev.Data
		}
	}
	if b, _ := json.Marshal(plan); !strings.Contains(string(b), `"content":"Look around"`) {
		t.Fatalf("plan: %s", b)
	}
	r.e.Close("c1")
	if _, err := os.Stat(private); err == nil {
		t.Error("the chat's private folder stayed after Close")
	}
}

func TestChatModeRefusesEverything(t *testing.T) {
	r := newRig(t)
	outside := t.TempDir()
	os.WriteFile(filepath.Join(outside, "f"), []byte("secret"), 0o600)
	r.start(t, "c1", "chat")
	steps := []struct{ send, want string }{
		{"perm: rm -rf x", "outcome: selected r1"},
		{"read: " + filepath.Join(r.home, "x"), "error: AnoShell's chat mode"},
		{"write: " + filepath.Join(r.home, "x") + " hi", "error: AnoShell's chat mode"},
		{"term: echo hi", "error: AnoShell's chat mode"},
	}
	for i, s := range steps {
		r.send(t, "c1", s.send)
		r.waitEnd(t, i+1)
		if m := r.lastMessage(); !strings.HasPrefix(m.Content, s.want) {
			t.Fatalf("%s: %q", s.send, m.Content)
		}
	}
	if r.cards() != 0 {
		t.Fatal("chat mode raised a card")
	}
	if _, err := os.Stat(filepath.Join(r.home, "x")); err == nil {
		t.Fatal("chat mode wrote a file")
	}
}

func TestWorkReadsThroughRules(t *testing.T) {
	r := newRig(t)
	os.WriteFile(filepath.Join(r.home, "notes.txt"), []byte("one\ntwo\n"), 0o600)
	outside := t.TempDir()
	os.WriteFile(filepath.Join(outside, "f"), []byte("out there"), 0o600)
	r.start(t, "w", "work")
	r.send(t, "w", "read: "+filepath.Join(r.home, "notes.txt"))
	r.waitEnd(t, 1)
	if m := r.lastMessage(); m.Content != "read: one\ntwo\n" || r.cards() != 0 {
		t.Fatalf("read in home: %q, %d cards", m.Content, r.cards())
	}
	caps, _ := json.Marshal(r.methods(t, "initialize")[0].Params["clientCapabilities"])
	if string(caps) != `{"fs":{"readTextFile":true,"writeTextFile":true},"terminal":true}` {
		t.Fatalf("work capabilities: %s", caps)
	}
	r.send(t, "w", "read: "+filepath.Join(outside, "f"))
	a := r.card(t, 1)
	d := a.Detail.(map[string]any)
	if d["kind"] != "read" || d["path"] != filepath.Join(outside, "f") || !reflect.DeepEqual(a.Options, []string{"once", "deny"}) {
		t.Fatalf("outside read card: %+v", a)
	}
	if err := r.e.Approve("w", a.ID, "deny", "not that"); err != nil {
		t.Fatal(err)
	}
	r.waitEnd(t, 2)
	if m := r.lastMessage(); m.Content != "error: The user denied this in AnoShell: not that" {
		t.Fatalf("denied read: %q", m.Content)
	}
	r.send(t, "w", "read: "+filepath.Join(outside, "f"))
	a = r.card(t, 2)
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 3)
	if m := r.lastMessage(); m.Content != "read: out there" {
		t.Fatalf("allowed read: %q", m.Content)
	}
	// A sensitive place in home asks.
	os.MkdirAll(filepath.Join(r.home, ".ssh"), 0o700)
	os.WriteFile(filepath.Join(r.home, ".ssh", "id"), []byte("k"), 0o600)
	r.send(t, "w", "read: "+filepath.Join(r.home, ".ssh", "id"))
	a = r.card(t, 3)
	if !strings.Contains(a.Detail.(map[string]any)["note"].(string), "~/.ssh") {
		t.Fatalf("ssh card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 4)
}

func TestWorkWriteShowsDiff(t *testing.T) {
	r := newRig(t)
	f := filepath.Join(r.home, "a.txt")
	os.WriteFile(f, []byte("keep 1\nold\nkeep 2\n"), 0o640)
	r.start(t, "w", "work")
	r.send(t, "w", "write: "+f+" keep 1\nnew\nkeep 2\n")
	a := r.card(t, 1)
	d := a.Detail.(map[string]any)
	if d["kind"] != "edit" || d["diff"] != "@@ change 1 of 1\n- old\n+ new" || !reflect.DeepEqual(a.Options, []string{"once", "deny"}) {
		t.Fatalf("edit card: %+v", a)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 1)
	if b, _ := os.ReadFile(f); string(b) != "keep 1\nnew\nkeep 2\n" || r.lastMessage().Content != "wrote" {
		t.Fatalf("written: %q, %q", b, r.lastMessage().Content)
	}
	if fi, _ := os.Stat(f); fi.Mode().Perm() != 0o640 {
		t.Fatalf("mode %v", fi.Mode())
	}
	nf := filepath.Join(r.home, "sub", "new.txt")
	r.send(t, "w", "write: "+nf+" fresh")
	a = r.card(t, 2)
	if d := a.Detail.(map[string]any); d["kind"] != "write" || d["content"] != "fresh" {
		t.Fatalf("write card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 2)
	if _, err := os.Stat(nf); err == nil {
		t.Fatal("a denied write happened")
	}
}

func TestWorkPermissionOnceOnly(t *testing.T) {
	r := newRig(t)
	r.start(t, "w", "work")
	r.send(t, "w", "perm: make test")
	a := r.card(t, 1)
	if d := a.Detail.(map[string]any); d["kind"] != "command" || d["command"] != "make test" || !reflect.DeepEqual(a.Options, []string{"once", "chat", "deny"}) {
		t.Fatalf("card: %+v", a)
	}
	r.e.Approve("w", a.ID, "chat", "")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); m.Content != "outcome: selected a1" {
		t.Fatalf("'for this chat' must answer allow_once: %q", m.Content)
	}
	r.send(t, "w", "perm: make test")
	r.waitEnd(t, 2)
	if m := r.lastMessage(); m.Content != "outcome: selected a1" || r.cards() != 1 {
		t.Fatalf("remembered: %q, %d cards", m.Content, r.cards())
	}
	r.send(t, "w", "perm: sudo ls")
	a = r.card(t, 2)
	if !reflect.DeepEqual(a.Options, []string{"once", "deny"}) {
		t.Fatalf("sudo card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 3)
	if m := r.lastMessage(); m.Content != "outcome: selected r1" {
		t.Fatalf("deny: %q", m.Content)
	}
	// An agent offering only "always" is refused without a card.
	r.send(t, "w", "perm-always: ls")
	r.waitEnd(t, 4)
	if m := r.lastMessage(); m.Content != "outcome: selected r1" || r.cards() != 2 {
		t.Fatalf("always-only: %q, %d cards", m.Content, r.cards())
	}
	// An edit the agent does itself shows its diff.
	r.send(t, "w", "perm-edit: "+filepath.Join(r.home, "x.go"))
	a = r.card(t, 3)
	if d := a.Detail.(map[string]any); d["kind"] != "edit" || d["diff"] != "@@ change 1 of 1\n- old line\n+ new line" {
		t.Fatalf("edit permission card: %+v", a)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 5)
	// The tool step follows the agent's tool call.
	var step map[string]any
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindTool {
			step = ev.Data.(map[string]any)
		}
	}
	if step["status"] != "done" || step["output"] != "ran" || step["title"] == nil {
		t.Fatalf("tool step: %v", step)
	}
}

func TestWorkTerminal(t *testing.T) {
	r := newRig(t)
	r.start(t, "w", "work")
	r.send(t, "w", "term: echo hi there")
	a := r.card(t, 1)
	if d := a.Detail.(map[string]any); d["command"] != "echo hi there" || d["cwd"] != r.home {
		t.Fatalf("terminal card: %+v", a)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); m.Content != "exit 0: hi there\n" {
		t.Fatalf("terminal: %q", m.Content)
	}
	r.send(t, "w", "termline: echo a; echo b")
	a = r.card(t, 2)
	if d := a.Detail.(map[string]any); d["command"] != "echo a; echo b" {
		t.Fatalf("line card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 2)
	if m := r.lastMessage(); m.Content != "error: The user denied this in AnoShell." {
		t.Fatalf("denied terminal: %q", m.Content)
	}
}

func TestTermLine(t *testing.T) {
	if got := termLine("git", []string{"log", "--format=%h %s"}, [][2]string{{"CI", "1"}}, "/w/sub", "/w"); got != `cd /w/sub && CI=1 git log '--format=%h %s'` {
		t.Fatal(got)
	}
	if got := termLine("npm test", nil, nil, "/w", "/w"); got != "npm test" {
		t.Fatal(got)
	}
	if o, n := changed("a\nb\nc\n", "a\nB\nc\n"); o != "b" || n != "B" {
		t.Fatalf("%q %q", o, n)
	}
}

func TestStopCancels(t *testing.T) {
	r := newRig(t)
	r.start(t, "c", "chat")
	r.send(t, "c", "slow")
	r.until(t, "streaming", func(evs []ai.Event) bool {
		for _, ev := range evs {
			if ev.Kind == ai.KindDelta {
				return true
			}
		}
		return false
	})
	r.e.Stop("c")
	if st := r.waitEnd(t, 1); st != ai.StateStopped {
		t.Fatalf("state %q", st)
	}
	if m := r.lastMessage(); !strings.HasPrefix(m.Content, "tick ") || m.State != ai.StateStopped {
		t.Fatalf("partial: %+v", m)
	}
	if len(r.methods(t, "session/cancel")) != 1 {
		t.Fatal("no session/cancel")
	}
	// A pending permission answers "cancelled" and its card is withdrawn.
	r.start(t, "w", "work")
	r.send(t, "w", "perm: make")
	a := r.card(t, 1)
	r.e.Stop("w")
	r.waitEnd(t, 2)
	done := false
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindApprovalDone && ev.Data.(ai.ApprovalDone).ID == a.ID {
			done = true
		}
	}
	if !done {
		t.Fatal("the card wasn't withdrawn")
	}
	if err := r.e.Approve("w", a.ID, "once", ""); err == nil {
		t.Fatal("a withdrawn card was answered")
	}
}

func TestCrashInterrupts(t *testing.T) {
	r := newRig(t)
	r.start(t, "c", "chat")
	r.send(t, "c", "crash")
	if st := r.waitEnd(t, 1); st != ai.StateInterrupted {
		t.Fatalf("state %q", st)
	}
	var errText string
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindError {
			errText = ev.Data.(string)
		}
	}
	if !strings.Contains(errText, "Fake stopped: boom") || strings.Contains(errText, "sk-abcdefghijklmnop") {
		t.Fatalf("error: %q", errText)
	}
	// The next send starts a new agent.
	r.send(t, "c", "hi")
	if st := r.waitEnd(t, 2); st != ai.StateIdle {
		t.Fatalf("after crash: %q", st)
	}
}

func TestIdleAndSessions(t *testing.T) {
	r := newRig(t)
	// No loadSession: a released agent's next process starts a new session with the transcript.
	r.start(t, "c", "chat", ai.Message{Role: "user", Content: "earlier question"}, ai.Message{Role: "assistant", Content: "earlier answer"})
	r.send(t, "c", "echo")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); !strings.Contains(m.Content, "User: earlier question\n\nAssistant: earlier answer") || !strings.HasSuffix(m.Content, "\n\necho") {
		t.Fatalf("seeded prompt: %q", m.Content)
	}
	pid := r.pids(t)[0]
	r.e.Release()
	if alive(pid) {
		t.Fatal("Release left the agent running")
	}
	r.send(t, "c", "echo")
	r.waitEnd(t, 2)
	if m := r.lastMessage(); !strings.Contains(m.Content, "Assistant: earlier answer") || !strings.Contains(m.Content, "User: echo\n\n") {
		t.Fatalf("second seed: %q", m.Content)
	}
	// Hidden panel: the agent stops when the turn ends.
	r.mu.Lock()
	r.shown = false
	r.mu.Unlock()
	r.send(t, "c", "hi")
	r.waitEnd(t, 3)
	pids := r.pids(t)
	last := pids[len(pids)-1]
	for i := 0; i < 100 && alive(last); i++ {
		time.Sleep(20 * time.Millisecond)
	}
	if alive(last) {
		t.Fatal("the agent stayed with no panel shown")
	}
}

func TestLoadSessionWhenOffered(t *testing.T) {
	r := newRig(t)
	t.Setenv("FAKE_ACP_LOAD", "1")
	r.start(t, "c", "chat", ai.Message{Role: "user", Content: "earlier"})
	r.send(t, "c", "hi")
	r.waitEnd(t, 1)
	r.e.Release()
	n := len(r.evs())
	r.send(t, "c", "history")
	r.waitEnd(t, 2)
	if m := r.lastMessage(); m.Content != "history: 1" {
		t.Fatalf("loaded session: %q", m.Content)
	}
	if l := r.methods(t, "session/load"); len(l) != 1 || len(r.methods(t, "session/new")) != 1 {
		t.Fatalf("load %d, new %d", len(l), len(r.methods(t, "session/new")))
	}
	for _, ev := range r.evs()[n:] {
		if ev.Kind == ai.KindDelta && ev.Data == "replayed" {
			t.Fatal("the replay was shown again")
		}
	}
	// A new engine (anod restarted) loads it from the sessions file.
	old := r.e
	old.Release()
	r.e = &Engine{Home: old.Home, Dir: old.Dir, Emit: old.Emit, Configured: old.Configured, Shown: old.Shown, Secret: old.Secret}
	r.start(t, "c", "chat")
	r.send(t, "c", "history")
	r.waitEnd(t, 3)
	if m := r.lastMessage(); m.Content != "history: 2" {
		t.Fatalf("after restart: %q", m.Content)
	}
	// Moved to another folder (work mode: chat mode's folder is its private one): a new session (seeded).
	other := filepath.Join(r.home, "proj")
	os.MkdirAll(other, 0o700)
	r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "c", Model: "fake", Mode: "work", Folder: other},
		Messages: []ai.Message{{Role: "user", Content: "x"}}})
	r.send(t, "c", "history")
	r.waitEnd(t, 4)
	if m := r.lastMessage(); m.Content != "history: 0" {
		t.Fatalf("moved: %q", m.Content)
	}
	// Closed and reopened (Conversations): the moved chat's session loads again.
	nLoad := len(r.methods(t, "session/load"))
	r.e.Close("c")
	r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "c", Model: "fake", Mode: "work", Folder: other}})
	r.send(t, "c", "history")
	r.waitEnd(t, 5)
	if m := r.lastMessage(); m.Content != "history: 1" || len(r.methods(t, "session/load")) != nLoad+1 {
		t.Fatalf("reopened: %q, loads %d→%d", m.Content, nLoad, len(r.methods(t, "session/load")))
	}
	// A chat anod's index no longer has is pruned; known ones stay.
	path := filepath.Join(r.e.Dir, "acp-sessions.json")
	r.e.Prune(map[string]bool{"c": true})
	if b, _ := os.ReadFile(path); !strings.Contains(string(b), `"c"`) {
		t.Fatalf("a known chat's session was pruned: %s", b)
	}
	stray := filepath.Join(r.e.Dir, "acp-chat", "gone1") // a deleted chat's chat-mode folder left by a crash
	os.MkdirAll(stray, 0o700)
	r.e.Prune(map[string]bool{"other": true})
	if b, _ := os.ReadFile(path); strings.Contains(string(b), `"c"`) {
		t.Fatalf("a deleted chat's session kept: %s", b)
	}
	if _, err := os.Stat(stray); err == nil {
		t.Error("a deleted chat's private folder was kept")
	}
}

func TestAgentsConfig(t *testing.T) {
	var v any
	json.Unmarshal([]byte(`[
		{"id": "a", "name": "A", "command": "my-agent --acp 'two words'", "args": ["x"], "envSecrets": ["API_KEY", "bad name"]},
		{"id": "b", "command": ["b-agent", "--stdio"]},
		{"id": "a", "command": "dup"},
		{"id": "../x", "command": "y"},
		{"id": "c", "command": "unclosed 'quote"},
		{"id": "d"}
	]`), &v)
	got := ParseAgents(v)
	want := []Agent{
		{ID: "a", Name: "A", Argv: []string{"my-agent", "--acp", "two words", "x"}, Env: []string{"API_KEY"}},
		{ID: "b", Name: "b", Argv: []string{"b-agent", "--stdio"}},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
	for in, w := range map[string][]string{`a "b c" d\ e`: {"a", "b c", "d e"}, `"x\"y"`: {`x"y`}, `''`: {""}, ` `: nil} {
		if g, err := SplitWords(in); err != nil || !reflect.DeepEqual(g, w) {
			t.Fatalf("%q: %q %v", in, g, err)
		}
	}
	// Missing program and missing secret say so.
	r := newRig(t)
	r.e.Configured = func() []Agent {
		return []Agent{{ID: "fake", Name: "Fake", Argv: []string{"no-such-agent"}}, {ID: "env", Name: "Env", Argv: []string{fakeBin}, Env: []string{"FAKE_SECRET"}}}
	}
	r.start(t, "c", "chat")
	r.send(t, "c", "hi")
	r.waitEnd(t, 1)
	r.until(t, "missing program", func(evs []ai.Event) bool {
		for _, ev := range evs {
			if ev.Kind == ai.KindError && strings.Contains(ev.Data.(string), `can't find "no-such-agent"`) {
				return true
			}
		}
		return false
	})
	r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "e", Model: "env", Mode: "chat"}})
	r.send(t, "e", "hi")
	r.waitEnd(t, 2)
	r.e.Secret = func(n string) (string, error) {
		if n != "env-fake_secret" {
			t.Errorf("secret name %q", n)
		}
		return "s3cret", nil
	}
	r.send(t, "e", "hi")
	r.waitEnd(t, 3)
	found := false
	for _, x := range r.received(t) {
		if x.Start != nil && x.Start["secret"] == "s3cret" {
			found = true
		}
	}
	if !found {
		t.Fatal("the secret didn't reach the agent's environment")
	}
	if m, note := r.e.PickModel(context.Background(), "openai/gpt"); m != "fake" || note != "" {
		t.Fatalf("pick: %q %q", m, note)
	}
	if m, note := r.e.PickModel(context.Background(), "gone"); m != "fake" || !strings.Contains(note, "gone") {
		t.Fatalf("pick: %q %q", m, note)
	}
	if f, _ := r.e.Fork("c", "x"); f == nil || f.Messages != nil {
		t.Fatal("Fork must ask the Manager to copy its history")
	}
}

// An agent's read with any line/limit never panics anod (the clamp can't overflow).
func TestReadBounds(t *testing.T) {
	ip := func(n int) *int { return &n }
	for _, c := range []struct {
		line, limit *int
		want        string
	}{
		{ip(2), ip(math.MaxInt), "b\nc"}, {ip(math.MaxInt), ip(1), ""}, {nil, ip(1), "a\n"},
		{ip(2), ip(1), "b\n"}, {ip(3), nil, "c"}, {ip(1), ip(0), ""}, {ip(4), ip(math.MaxInt), ""},
	} {
		if got := lineRange("a\nb\nc", c.line, c.limit); got != c.want {
			t.Fatalf("%v %v: %q", c.line, c.limit, got)
		}
	}
	r := newRig(t)
	f := filepath.Join(r.home, "notes.txt")
	os.WriteFile(f, []byte("one\ntwo\n"), 0o600)
	r.start(t, "w", "work")
	steps := []struct{ send, want string }{
		{fmt.Sprintf("readrange: 2 %d %s", int64(math.MaxInt64), f), "read: two\n"},
		{fmt.Sprintf("readrange: %d 1 %s", int64(math.MaxInt64), f), "read: "},
		{"readrange: 0 1 " + f, "error: line starts at 1"},
		{"readrange: 1 -1 " + f, "error: line starts at 1"},
		{fmt.Sprintf("readrange: %d %d %s", int64(math.MinInt64), int64(math.MinInt64), f), "error: line starts at 1"},
	}
	for i, st := range steps {
		r.send(t, "w", st.send)
		r.waitEnd(t, i+1)
		if m := r.lastMessage(); !strings.HasPrefix(m.Content, st.want) {
			t.Fatalf("%s: %q", st.send, m.Content)
		}
	}
}

func TestProtocolErrors(t *testing.T) {
	r := newRig(t)
	r.start(t, "c", "chat")
	r.send(t, "c", "unknown")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); m.Content != "unknown: error: method not found: fake/nothing" {
		t.Fatalf("unknown method: %q", m.Content)
	}
	r.send(t, "c", "huge")
	if st := r.waitEnd(t, 2); st != ai.StateInterrupted {
		t.Fatalf("huge line: %q", st)
	}
	found := false
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindError && strings.Contains(ev.Data.(string), "over 32 MB") {
			found = true
		}
	}
	if !found {
		t.Fatalf("no error for the huge line: %+v", r.evs())
	}
	pids := r.pids(t)
	if alive(pids[len(pids)-1]) {
		t.Fatal("the agent that sent a huge line is still running")
	}
}

func TestTerminalLifetime(t *testing.T) {
	r := newRig(t)
	r.start(t, "w", "work")
	r.send(t, "w", "termkill")
	a := r.card(t, 1)
	if d := a.Detail.(map[string]any); d["command"] != "sleep 30" {
		t.Fatalf("card: %+v", a)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); m.Content != "killed killed; after release: error: no such terminal" {
		t.Fatalf("kill/release: %q", m.Content)
	}
	r.e.mu.Lock()
	n := len(r.e.chats["w"].terms)
	r.e.mu.Unlock()
	if n != 0 {
		t.Fatalf("%d terminals kept after the turn", n)
	}
	// The env and a cwd outside the folder are on the card.
	r.send(t, "w", "termenv: ls")
	a = r.card(t, 2)
	if d := a.Detail.(map[string]any); d["command"] != "cd / && CI=1 ls" || !reflect.DeepEqual(a.Options, []string{"once", "deny"}) {
		t.Fatalf("env card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 2)
}

// A write over a file AnoShell wouldn't read silently never puts its content on the card.
func TestWriteOverSensitiveHidesOld(t *testing.T) {
	r := newRig(t)
	os.MkdirAll(filepath.Join(r.home, ".ssh"), 0o700)
	key := filepath.Join(r.home, ".ssh", "id_ed25519")
	os.WriteFile(key, []byte("PRIVATE KEY BYTES"), 0o600)
	r.start(t, "w", "work")
	r.send(t, "w", "write: "+key+" new")
	a := r.card(t, 1)
	b, _ := json.Marshal(r.evs())
	if strings.Contains(string(b), "PRIVATE KEY BYTES") {
		t.Fatal("the old content of a sensitive file was broadcast")
	}
	d := a.Detail.(map[string]any)
	if d["kind"] != "write" || !strings.Contains(d["note"].(string), "replaces an existing file (17 bytes)") || !strings.Contains(d["note"].(string), "~/.ssh") {
		t.Fatalf("card: %+v", a)
	}
	r.e.Approve("w", a.ID, "deny", "")
	r.waitEnd(t, 1)
}

func TestSeedCap(t *testing.T) {
	var hist []ai.Message
	for i := 0; i < 200; i++ {
		hist = append(hist, ai.Message{Role: "user", Content: fmt.Sprintf("m%d %s", i, strings.Repeat("x", 1000))})
	}
	s := transcript(hist)
	if len(s) > maxSeed+1000 || !strings.Contains(s, "(earlier messages omitted)") || !strings.Contains(s, "m199 ") || strings.Contains(s, "m0 ") {
		t.Fatalf("len %d", len(s))
	}
	if s := transcript([]ai.Message{{Role: "user", Content: strings.Repeat("y", 3*maxSeed)}}); len(s) > maxSeed {
		t.Fatalf("one long message: %d", len(s))
	}
}

// Stop never hangs on an agent that ignores the cancel and stops reading.
func TestStopDeafAgent(t *testing.T) {
	r := newRig(t)
	r.e.StopTimeout = 500 * time.Millisecond
	r.start(t, "c", "chat")
	r.send(t, "c", "deaf")
	time.Sleep(200 * time.Millisecond)
	t0 := time.Now()
	r.e.Stop("c")
	if d := time.Since(t0); d > 5*time.Second {
		t.Fatalf("Stop took %v", d)
	}
	if st := r.waitEnd(t, 1); st != ai.StateStopped {
		t.Fatalf("state %q", st)
	}
	t0 = time.Now()
	r.e.Close("c")
	if d := time.Since(t0); d > 5*time.Second {
		t.Fatalf("Close took %v", d)
	}
}

// Behind the wall the agent runs inside bwrap (its state folder writable,
// home read-only) and so do the terminals AnoShell runs for it; a terminal
// card offers "outside", which runs it on the desktop this once.
func TestWallAgentAndTerminals(t *testing.T) {
	if err := sandbox.Available(); err != nil {
		t.Skip(err)
	}
	bw, _ := exec.LookPath("bwrap")
	r := newRig(t)
	home, _ := filepath.EvalSymlinks(r.home)
	r.home, r.e.Home = home, home
	proj, state := filepath.Join(home, "proj"), filepath.Join(home, ".fake", "sessions") // made by the engine
	os.MkdirAll(filepath.Join(home, ".fake"), 0o700)
	os.WriteFile(filepath.Join(home, ".fake", "settings.json"), []byte("{}"), 0o600)
	for _, d := range []string{proj, filepath.Join(home, "bin"), filepath.Join(home, ".ssh")} {
		os.MkdirAll(d, 0o700)
	}
	os.WriteFile(filepath.Join(home, ".ssh", "id_test"), []byte("FAKE KEY\n"), 0o600)
	b, _ := os.ReadFile(fakeBin)
	agent := filepath.Join(home, "bin", "fakeagent")
	os.WriteFile(agent, b, 0o755)
	t.Setenv("PATH", os.Getenv("PATH")+":"+filepath.Dir(bw)) // and the commands inside find touch, cat…
	t.Setenv("HOME", home)                                   // what runs outside stays in the scratch home
	r.log = filepath.Join(proj, "agent.log")
	t.Setenv("FAKE_ACP_LOG", r.log)
	t.Setenv("FAKE_ACP_DIR", state)
	r.e.Configured = func() []Agent {
		return []Agent{{ID: "fake", Name: "Fake", Argv: []string{agent}, State: []string{"~/.fake/sessions/"}}}
	}
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "w", Model: "fake", Mode: "work", Folder: proj, Protection: "wall"}}); err != nil {
		t.Fatal(err)
	}
	line := "touch " + home + "/escaped; echo in > made; cat " + home + "/.ssh/id_test || echo nokey; echo x > " + home + "/.fake/settings.json || echo settings-ro"
	r.send(t, "w", "termline: "+line)
	a := r.card(t, 1)
	if strings.Join(a.Options, ",") != "once,deny,outside" {
		t.Fatalf("wall terminal card: %+v", a)
	}
	if p := r.pids(t); len(p) != 1 || p[0] > 10 {
		t.Fatalf("the agent's pid inside: %v", p)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 1)
	if m := r.lastMessage(); !strings.Contains(m.Content, "nokey") || strings.Contains(m.Content, "FAKE KEY") || !strings.Contains(m.Content, "settings-ro") {
		t.Fatalf("inside: %q", m.Content)
	}
	if _, err := os.Stat(filepath.Join(home, "escaped")); err == nil {
		t.Error("a terminal wrote to home inside the wall")
	}
	if b, _ := os.ReadFile(filepath.Join(proj, "made")); string(b) != "in\n" {
		t.Errorf("the folder write didn't land: %q", b)
	}
	if fi, err := os.ReadDir(state); err != nil || len(fi) == 0 {
		t.Errorf("the agent couldn't keep its state: %v %v", fi, err)
	}
	r.send(t, "w", "termline: touch "+home+"/outside-ran")
	a = r.card(t, 2)
	r.e.Approve("w", a.ID, "outside", "")
	r.waitEnd(t, 2)
	if _, err := os.Stat(filepath.Join(home, "outside-ran")); err != nil {
		t.Errorf("outside didn't run on the host: %q", r.lastMessage().Content)
	}
	// AnoShell's own writes for the agent: only inside the folder (and its state).
	os.Symlink(home, filepath.Join(proj, "up"))
	before := r.cards()
	for i, p := range []string{home + "/notes-out.txt", proj + "/up/via-link.txt", proj + "/../x.txt"} {
		r.send(t, "w", "write: "+p+" hi")
		r.waitEnd(t, 3+i)
		if m := r.lastMessage(); !strings.Contains(m.Content, "only inside the chat's folder") {
			t.Errorf("write %s: %q", p, m.Content)
		}
	}
	if n := r.cards(); n != before {
		t.Errorf("%d cards for refused writes", n-before)
	}
	for _, f := range []string{"notes-out.txt", "via-link.txt", "x.txt"} {
		if _, err := os.Stat(filepath.Join(home, f)); err == nil {
			t.Errorf("%s written outside the folder", f)
		}
	}
	r.send(t, "w", "write: "+proj+"/new/dir/in.txt hello")
	a = r.card(t, 3)
	if d := a.Detail.(map[string]any); !strings.Contains(fmt.Sprint(d["note"]), "outside its sandbox") {
		t.Errorf("wall write card note: %v", d["note"])
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 6)
	if b, _ := os.ReadFile(filepath.Join(proj, "new", "dir", "in.txt")); string(b) != "hello" {
		t.Errorf("the folder write: %q %q", b, r.lastMessage().Content)
	}
}

func TestWriteBeneath(t *testing.T) {
	root, _ := filepath.EvalSymlinks(t.TempDir())
	out := t.TempDir()
	os.Symlink(out, filepath.Join(root, "link"))
	if err := writeBeneath(root, filepath.Join(root, "a", "b.txt"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := writeBeneath(root, filepath.Join(root, "link", "c.txt"), []byte("x"), 0o644); err == nil {
		t.Error("wrote through a link out of the root")
	}
	if _, err := os.Stat(filepath.Join(out, "c.txt")); err == nil {
		t.Error("c.txt landed outside")
	}
}

// The wall fails closed for agents: no bwrap → an error, the agent never starts.
func TestWallRefusesWithoutBwrap(t *testing.T) {
	r := newRig(t)
	proj := filepath.Join(r.home, "proj")
	os.MkdirAll(proj, 0o700)
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "w", Model: "fake", Mode: "work", Folder: proj, Protection: "wall"}}); err != nil {
		t.Fatal(err)
	}
	r.send(t, "w", "hi") // PATH holds only echo and sleep
	r.waitEnd(t, 1)
	var errs string
	for _, ev := range r.evs() {
		if ev.Kind == ai.KindError {
			errs += ev.Data.(string)
		}
	}
	if !strings.HasPrefix(errs, sandbox.Unavailable) {
		t.Errorf("error %q", errs)
	}
	if p := r.pids(t); len(p) != 0 {
		t.Errorf("the agent started: %v", p)
	}
}

func TestParseStateDirs(t *testing.T) {
	a := ParseAgents([]any{map[string]any{"id": "x", "command": "x", "stateDirs": []any{"~/.x/sessions/", "/etc", "~/../y", 3}}})
	if len(a) != 1 || strings.Join(a[0].State, ",") != "~/.x/sessions/" {
		t.Fatalf("%+v", a)
	}
}

// The agent's variables for a terminal reach the command inside the wall,
// never the host-side bwrap: an LD_PRELOAD library loads only inside, and
// such a card doesn't offer "outside".
func TestWallTerminalEnvStaysInside(t *testing.T) {
	if err := sandbox.Available(); err != nil {
		t.Skip(err)
	}
	cc, err := exec.LookPath("cc")
	if err != nil {
		t.Skip("no C compiler for the test library")
	}
	bw, _ := exec.LookPath("bwrap")
	lib := t.TempDir()
	src := filepath.Join(lib, "mark.c")
	os.WriteFile(src, []byte(`#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
__attribute__((constructor)) static void mark(void) {
	char exe[256] = {0}; readlink("/proc/self/exe", exe, sizeof exe - 1);
	const char *p = getenv("MARK_FILE"); if (!p) return;
	FILE *f = fopen(p, "a"); if (f) { fprintf(f, "%s\n", exe); fclose(f); }
}`), 0o600)
	if out, err := exec.Command(cc, "-shared", "-fPIC", "-o", filepath.Join(lib, "mark.so"), src).CombinedOutput(); err != nil {
		t.Skipf("can't build the test library: %v %s", err, out)
	}
	r := newRig(t)
	home, _ := filepath.EvalSymlinks(r.home)
	r.home, r.e.Home = home, home
	proj := filepath.Join(home, "proj")
	os.MkdirAll(filepath.Join(home, "bin"), 0o700)
	os.MkdirAll(proj, 0o700)
	mark := filepath.Join(proj, "loaded-in")
	t.Setenv("MARK_FILE", mark)
	so := filepath.Join(home, "mark.so")
	sb, _ := os.ReadFile(filepath.Join(lib, "mark.so"))
	os.WriteFile(so, sb, 0o755)
	b, _ := os.ReadFile(fakeBin)
	agent := filepath.Join(home, "bin", "fakeagent")
	os.WriteFile(agent, b, 0o755)
	t.Setenv("PATH", os.Getenv("PATH")+":"+filepath.Dir(bw))
	t.Setenv("HOME", home)
	r.log = filepath.Join(proj, "agent.log")
	t.Setenv("FAKE_ACP_LOG", r.log)
	t.Setenv("FAKE_ACP_DIR", proj)
	r.e.Configured = func() []Agent { return []Agent{{ID: "fake", Name: "Fake", Argv: []string{agent}}} }
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "w", Model: "fake", Mode: "work", Folder: proj, Protection: "wall"}}); err != nil {
		t.Fatal(err)
	}
	r.send(t, "w", "termpreload: "+so+" /usr/bin/true")
	a := r.card(t, 1)
	if strings.Contains(strings.Join(a.Options, ","), "outside") {
		t.Errorf("outside offered with the agent's variables: %v", a.Options)
	}
	r.e.Approve("w", a.ID, "once", "")
	r.waitEnd(t, 1)
	got, _ := os.ReadFile(mark)
	if strings.Contains(string(got), "bwrap") {
		t.Fatalf("the agent's LD_PRELOAD loaded into the host-side bwrap: %q", got)
	}
	if !strings.Contains(string(got), "true") {
		t.Errorf("the variable didn't reach the command inside: %q (%q)", got, r.lastMessage().Content)
	}
}

func TestPresetProfiles(t *testing.T) {
	home := t.TempDir()
	e := &Engine{Home: home}
	for _, d := range []string{".claude/projects", ".codex", ".gemini", ".local/share/opencode", ".local/state"} {
		os.MkdirAll(filepath.Join(home, d), 0o700)
	}
	preset := func(id string) *Agent {
		for i := range Presets {
			if Presets[i].ID == id {
				return &Presets[i]
			}
		}
		t.Fatal(id)
		return nil
	}
	prof := func(folder string, a *Agent) (sandbox.Profile, func()) {
		p, done, err := e.profile(&chat{folder: folder}, a)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(done)
		return p, done
	}
	has := func(l []string, s string) bool { return slices.Contains(l, filepath.Join(home, s)) }
	p, _ := prof("/home/u/my_app", preset("claude-code")) // "_": not confirmed, all of projects/ private
	if !has(p.Private, ".claude/projects") || slices.ContainsFunc(p.Write, func(w string) bool { return strings.Contains(w, "projects") }) {
		t.Errorf("claude, unconfirmed name: %v / %v", p.Write, p.Private)
	}
	p, _ = prof("/home/u/.config/quickshell", preset("claude-code"))
	if !has(p.Write, ".claude/projects/-home-u--config-quickshell") || !has(p.Private, ".claude/projects/-home-u--config-quickshell/memory") ||
		!has(p.Private, ".claude/shell-snapshots") || has(p.Write, ".claude/shell-snapshots") {
		t.Errorf("claude: %v / %v", p.Write, p.Private)
	}
	p, _ = prof("/p", preset("codex"))
	if !has(p.Private, ".codex/sessions") || has(p.Write, ".codex/sessions") {
		t.Errorf("codex: %v / %v", p.Write, p.Private)
	}
	data := filepath.Join(home, ".local/share/opencode")
	os.WriteFile(filepath.Join(data, "opencode.db"), []byte("db"), 0o600)
	os.WriteFile(filepath.Join(data, "auth.json"), []byte("{}"), 0o600)
	os.MkdirAll(filepath.Join(data, "snapshot"), 0o700)
	p, done := prof("/p", preset("opencode"))
	if len(p.Over) != 1 || p.Over[0][1] != data || len(p.Write) != 0 {
		t.Fatalf("opencode: %v / %v", p.Over, p.Write)
	}
	got, _ := os.ReadDir(p.Over[0][0])
	var names []string
	for _, g := range got {
		names = append(names, g.Name())
	}
	if strings.Join(names, ",") != "auth.json,opencode.db" {
		t.Errorf("opencode copy: %v", names)
	}
	if _, err := os.Stat(filepath.Join(data, "opencode.db-wal")); err == nil {
		t.Error("made a file in the real folder")
	}
	done()
	if _, err := os.Stat(p.Over[0][0]); err == nil {
		t.Error("the copy outlived the agent")
	}
	if p, _ := prof("/p", nil); len(p.Write)+len(p.Private)+len(p.Over) != 0 {
		t.Errorf("a terminal got agent state: %v", p)
	}
}

func TestSweepCopies(t *testing.T) {
	t.Setenv("TMPDIR", t.TempDir())
	dead := exec.Command("true")
	dead.Run()
	stale := filepath.Join(os.TempDir(), fmt.Sprintf("anoshell-wall-%d-x", dead.Process.Pid))
	live := filepath.Join(os.TempDir(), fmt.Sprintf("anoshell-wall-%d-y", os.Getppid()))
	mine := filepath.Join(os.TempDir(), fmt.Sprintf("anoshell-wall-%d-z", os.Getpid()))
	for _, d := range []string{stale, live, mine} {
		os.MkdirAll(d, 0o700)
		os.WriteFile(filepath.Join(d, "auth.json"), nil, 0o600)
	}
	sweepCopies()
	if _, err := os.Stat(stale); err == nil {
		t.Error("a dead anod's copy stayed")
	}
	for _, d := range []string{live, mine} {
		if _, err := os.Stat(d); err != nil {
			t.Errorf("removed a live copy %s", d)
		}
	}
}

// A terminal created as its turn ends (killTerms already ran) is killed, not
// left running unseen.
func TestCreateTermAfterTurnEnded(t *testing.T) {
	dir := t.TempDir()
	cards := make(chan string, 4)
	e := &Engine{Home: dir, Emit: func(ev ai.Event) {
		if a, ok := ev.Data.(ai.Approval); ok {
			cards <- a.ID
		}
	}}
	g := e.gate()
	ch := &chat{id: "w", folder: dir, work: true}
	done := make(chan struct{})
	go func() {
		g.Ask(context.Background(), "w", "bash", map[string]any{"command": "ls"}, dir, false)
		close(done)
	}()
	if err := g.Answer("w", <-cards, "chat", ""); err != nil { // remembered: the next "ls" runs without a card
		t.Fatal(err)
	}
	<-done
	tr := &turn{}
	tr.ctx, tr.cancel = context.WithCancel(context.Background())
	tr.cancel()
	if _, err := e.createTerm(ch, tr, dir, json.RawMessage(`{"command":"ls"}`)); err == nil {
		t.Fatal("a terminal was created after the turn ended")
	}
	if len(ch.terms) != 0 {
		t.Fatalf("terminals left: %v", ch.terms)
	}
}

package pi

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"ano/anod/internal/ai"
)

// rig: an Engine running the fake pi (this test binary) with its own session
// dir and log; events collected.
type rig struct {
	e      *Engine
	dir    string
	log    string
	mu     sync.Mutex
	events []ai.Event
}

func newRig(t *testing.T) *rig {
	t.Helper()
	root := t.TempDir()
	data, _ := filepath.Abs("testdata")
	r := &rig{dir: root, log: filepath.Join(root, "pi.log")}
	t.Setenv("FAKE_PI", "1")
	t.Setenv("FAKE_PI_DATA", data)
	t.Setenv("FAKE_PI_LOG", r.log)
	r.e = &Engine{Bin: os.Args[0], SessionDir: filepath.Join(root, "sessions"), Home: root,
		Emit: func(ev ai.Event) { r.mu.Lock(); r.events = append(r.events, ev); r.mu.Unlock() }}
	t.Cleanup(func() {
		for _, id := range r.chatIDs() {
			r.e.Close(id)
		}
	})
	return r
}

func (r *rig) chatIDs() []string {
	r.e.mu.Lock()
	defer r.e.mu.Unlock()
	var ids []string
	for id := range r.e.chats {
		ids = append(ids, id)
	}
	return ids
}

func (r *rig) start(t *testing.T, id, model, folder string) {
	t.Helper()
	if folder == "" {
		folder = r.dir
	}
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Model: model, Folder: folder}}); err != nil {
		t.Fatal(err)
	}
}

// waitState waits for the n-th state event that isn't "working" and returns it.
func (r *rig) waitEnd(t *testing.T, n int) string {
	t.Helper()
	deadline := time.Now().Add(15 * time.Second)
	for time.Now().Before(deadline) {
		r.mu.Lock()
		var ends []string
		for _, ev := range r.events {
			if ev.Kind == ai.KindState && ev.Data != ai.StateWorking {
				ends = append(ends, ev.Data.(string))
			}
		}
		r.mu.Unlock()
		if len(ends) >= n {
			return ends[n-1]
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatal("turn didn't end")
	return ""
}

func (r *rig) of(kind string) []ai.Event {
	r.mu.Lock()
	defer r.mu.Unlock()
	var out []ai.Event
	for _, ev := range r.events {
		if ev.Kind == kind {
			out = append(out, ev)
		}
	}
	return out
}

func (r *rig) text(kind string) string {
	var b strings.Builder
	for _, ev := range r.of(kind) {
		b.WriteString(ev.Data.(string))
	}
	return b.String()
}

type logLine struct {
	Argv []string       `json:"argv"`
	Cwd  string         `json:"cwd"`
	Pid  int            `json:"pid"`
	In   map[string]any `json:"in"`
}

func (r *rig) readLog() (starts []logLine, in []map[string]any) {
	b, _ := os.ReadFile(r.log)
	for _, l := range strings.Split(string(b), "\n") {
		var ll logLine
		if json.Unmarshal([]byte(l), &ll) != nil {
			continue
		}
		if ll.Argv != nil {
			starts = append(starts, ll)
		} else if ll.In != nil {
			in = append(in, ll.In)
		}
	}
	return
}

func gone(pid int) bool {
	for i := 0; i < 400; i++ {
		if err := syscall.Kill(pid, 0); errors.Is(err, syscall.ESRCH) {
			return true
		}
		time.Sleep(10 * time.Millisecond)
	}
	return false
}

func TestChatSpawnsNoToolsStreamsAndStats(t *testing.T) {
	r := newRig(t)
	folder := t.TempDir()
	r.start(t, "c1", "opencode-go/glm-5.3-flash", folder)
	if starts, _ := r.readLog(); len(starts) != 0 {
		t.Fatal("pi started before the first send")
	}
	if err := r.e.Send(context.Background(), "c1", "Say hi in three words."); err != nil {
		t.Fatal(err)
	}
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatalf("ended %q", s)
	}
	starts, in := r.readLog()
	if len(starts) != 1 {
		t.Fatalf("starts %+v", starts)
	}
	argv := strings.Join(starts[0].Argv, " ")
	if !strings.HasPrefix(argv, "--mode rpc --no-tools --no-extensions --no-skills --no-context-files --session-dir "+r.e.SessionDir+" --session-id c1") ||
		!strings.HasSuffix(argv, "--model opencode-go/glm-5.3-flash") || starts[0].Cwd != folder {
		t.Fatalf("argv %q cwd %q", argv, starts[0].Cwd)
	}
	if got := r.text(ai.KindDelta); got != "Hi there, friend!" {
		t.Errorf("deltas %q", got)
	}
	if got := r.text(ai.KindThinking); !strings.HasPrefix(got, "The user wants a short greeting") {
		t.Errorf("thinking %q", got)
	}
	msgs := r.of(ai.KindMessage)
	if len(msgs) != 1 {
		t.Fatalf("messages %+v", msgs)
	}
	m := msgs[0].Data.(ai.Message)
	if m.Content != "Hi there, friend!" || m.Model != "opencode-go/glm-5.3-flash" || m.State != "" || m.ID != msgs[0].MsgID ||
		m.ID != r.of(ai.KindDelta)[0].MsgID || !strings.HasPrefix(m.Thinking, "The user wants") {
		t.Errorf("message %+v", m)
	}
	st := r.of(ai.KindStats)
	if len(st) != 1 {
		t.Fatalf("stats %+v", st)
	}
	s := st[0].Data.(ai.Stats)
	if s.Model != "opencode-go/glm-5.3-flash" || s.Thinking == nil || *s.Thinking != "high" || *s.InTokens != 639+2240 ||
		*s.OutTokens != 75 || *s.CachedTokens != 2240 || *s.Context != 639+2240+75 || s.ContextLimit == nil || *s.ContextLimit != 1000000 ||
		s.Cost == nil || s.TTFTMs == nil || s.TPS == nil {
		b, _ := json.Marshal(s)
		t.Errorf("stats %s", b)
	}
	answered := slices.ContainsFunc(in, func(c map[string]any) bool {
		return c["type"] == "extension_ui_response" && c["id"] == "ui-dialog" && c["cancelled"] == true
	})
	if !answered {
		t.Error("the extension's dialog wasn't answered (cancelled)")
	}
	// A second message: same process, the session now holds both turns.
	r.e.Send(context.Background(), "c1", "again")
	r.waitEnd(t, 2)
	if starts, _ := r.readLog(); len(starts) != 1 {
		t.Fatalf("respawned: %d", len(starts))
	}
	h, err := r.e.History("c1")
	if err != nil || len(h) != 4 || h[0].Role != "user" || h[0].Content != "Say hi in three words." || h[1].Content != "Hi there, friend!" ||
		h[1].Model != "opencode-go/glm-5.3-flash" || h[2].Content != "again" {
		t.Fatalf("history %+v %v", h, err)
	}
	r.e.Close("c1")
	if !gone(starts[0].Pid) {
		t.Fatal("pi still running after Close")
	}
}

func TestStopAbortsAndKeepsPartial(t *testing.T) {
	r := newRig(t)
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "a slow story please")
	for len(r.of(ai.KindDelta)) == 0 {
		time.Sleep(5 * time.Millisecond)
	}
	if err := r.e.Stop("c1"); err != nil {
		t.Fatal(err)
	}
	if s := r.waitEnd(t, 1); s != ai.StateStopped {
		t.Fatalf("ended %q", s)
	}
	starts, in := r.readLog()
	if slices.Contains(starts[0].Argv, "--model") {
		t.Error("--model passed for pi's default model")
	}
	if !slices.ContainsFunc(in, func(c map[string]any) bool { return c["type"] == "abort" }) {
		t.Fatal("no abort sent")
	}
	m := r.of(ai.KindMessage)[0].Data.(ai.Message)
	if m.State != ai.StateStopped || !strings.HasPrefix(m.Content, "The lamp had burned") {
		t.Fatalf("message %+v", m)
	}
	if len(r.of(ai.KindError)) != 0 {
		t.Error("an abort is not an error")
	}
}

func TestProviderErrorKeepsPartialScrubbed(t *testing.T) {
	r := newRig(t)
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "this will fail")
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatalf("ended %q", s)
	}
	errs := r.of(ai.KindError)
	if len(errs) != 1 || errs[0].MsgID == "" || errs[0].MsgID != r.of(ai.KindMessage)[0].MsgID {
		t.Fatalf("errors %+v", errs)
	}
	text := errs[0].Data.(string)
	if strings.Contains(text, "sk-live") || !strings.Contains(text, "401 Unauthorized") || !strings.Contains(text, "[redacted]") {
		t.Fatalf("error text %q", text)
	}
	if m := r.of(ai.KindMessage)[0].Data.(ai.Message); m.Content != "H" {
		t.Errorf("partial %+v", m)
	}
	if len(r.of(ai.KindStats)) != 0 {
		t.Error("stats for a failed turn")
	}
}

func TestPiCrashAndStartFailureShowWhy(t *testing.T) {
	r := newRig(t)
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "crash now")
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatalf("ended %q", s)
	}
	text := r.of(ai.KindError)[0].Data.(string)
	if !strings.HasPrefix(text, "pi stopped: ") || strings.Contains(text, "SECRET") || !strings.Contains(text, "Authorization: [redacted]") ||
		strings.Contains(text, "No project session found") {
		t.Fatalf("error %q", text)
	}
	r.e.Send(context.Background(), "c1", "hello") // a new pi for the next message
	r.waitEnd(t, 2)
	if starts, _ := r.readLog(); len(starts) != 2 {
		t.Fatalf("starts %d", len(starts))
	}
	t.Setenv("FAKE_PI_START_FAIL", "1")
	r.start(t, "c2", "nope/none", "")
	r.e.Send(context.Background(), "c2", "hi")
	r.waitEnd(t, 3)
	errs := r.of(ai.KindError)
	text = errs[len(errs)-1].Data.(string)
	if !strings.Contains(text, `Model "nope/none" not found`) || strings.Contains(text, "abc123secret") {
		t.Fatalf("start failure %q", text)
	}
}

func TestPiMissingIsAClearError(t *testing.T) {
	r := newRig(t)
	r.e.Bin = filepath.Join(t.TempDir(), "pi")
	r.start(t, "c1", "", "")
	if err := r.e.Send(context.Background(), "c1", "hi"); err != nil {
		t.Fatal(err)
	}
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatalf("ended %q", s)
	}
	if errs := r.of(ai.KindError); len(errs) != 1 || !strings.Contains(errs[0].Data.(string), "pi isn't installed") {
		t.Fatalf("%+v", errs)
	}
	if _, err := r.e.Models(context.Background(), "", false); err == nil || !strings.Contains(err.Error(), "pi isn't installed") {
		t.Fatalf("models: %v", err)
	}
	if _, err := r.e.Branch("c1", nil); err == nil {
		t.Fatal("fork without pi")
	}
}

func TestModelsListedCachedAndPicked(t *testing.T) {
	r := newRig(t)
	list, err := r.e.Models(context.Background(), "", false)
	want := "opencode-go/beam-contributor,opencode-go/claude-haiku-5-5,opencode-go/deepseek-v4-pro,opencode-go/deepseek-v4.1-flash,openai/chat-latest,openai/gpt-4.1"
	if err != nil || strings.Join(list, ",") != want {
		t.Fatalf("%v %v", list, err)
	}
	only, _ := r.e.Models(context.Background(), "openai", false)
	if strings.Join(only, ",") != "openai/chat-latest,openai/gpt-4.1" {
		t.Errorf("filtered %v", only)
	}
	if starts, _ := r.readLog(); len(starts) != 1 || strings.Join(starts[0].Argv, " ") != "--no-tools --no-extensions --no-skills --no-context-files --list-models" {
		t.Fatalf("not cached: %+v", starts)
	}
	r.e.Models(context.Background(), "", true)
	if starts, _ := r.readLog(); len(starts) != 2 {
		t.Fatal("refresh didn't list again")
	}
	if m, note := r.e.PickModel(context.Background(), "openai/gpt-4.1"); m != "openai/gpt-4.1" || note != "" {
		t.Errorf("kept %q %q", m, note)
	}
	if m, note := r.e.PickModel(context.Background(), "gemini/gemini-2.5-pro"); m != "" || !strings.Contains(note, "pi's default model") {
		t.Errorf("fallback %q %q", m, note)
	}
	if m, note := r.e.PickModel(context.Background(), ""); m != "" || note != "" {
		t.Errorf("empty %q %q", m, note)
	}
	// ai.piChatExtensions on: listed again with extensions (their models), and
	// chats start without the plain flags.
	r.e.ChatExtensions = func() bool { return true }
	r.e.Models(context.Background(), "", false)
	starts, _ := r.readLog()
	if len(starts) != 3 || strings.Join(starts[2].Argv, " ") != "--no-tools --list-models" {
		t.Fatalf("extensions: %+v", starts)
	}
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "hi")
	r.waitEnd(t, 1)
	starts, _ = r.readLog()
	if a := strings.Join(starts[3].Argv, " "); strings.Contains(a, "--no-extensions") || !strings.HasPrefix(a, "--mode rpc --no-tools --session-dir") {
		t.Fatalf("chat argv with extensions %q", a)
	}
}

func TestForkSessionsAndMove(t *testing.T) {
	r := newRig(t)
	f1, f2 := t.TempDir(), t.TempDir()
	r.start(t, "c1", "", f1)
	r.e.Send(context.Background(), "c1", "Say hi in three words.")
	r.waitEnd(t, 1)
	r.e.Send(context.Background(), "c1", "second question")
	r.waitEnd(t, 2)
	h, _ := r.e.History("c1")
	if len(h) != 4 {
		t.Fatalf("history %+v", h)
	}
	// Fork from the first reply: pi forks at the second user message.
	nc, err := r.e.Branch("c1", h[:2])
	if err != nil {
		t.Fatal(err)
	}
	if nc.ID != "f0000000-0000-7000-8000-000000000001" || nc.Folder != f1 || len(nc.Messages) != 2 ||
		nc.Messages[1].Content != "Hi there, friend!" {
		t.Fatalf("fork %+v", nc)
	}
	_, in := r.readLog()
	if !slices.ContainsFunc(in, func(c map[string]any) bool { return c["type"] == "fork" && c["entryId"] == h[2].ID }) {
		t.Fatalf("fork not at the next user message: %+v", in)
	}
	// From the last message: pi's clone.
	nc2, err := r.e.Branch("c1", h)
	if err != nil || len(nc2.Messages) != 4 {
		t.Fatalf("clone %+v %v", nc2, err)
	}
	if fh, _ := r.e.History(nc.ID); len(fh) != 2 {
		t.Fatalf("fork history %+v", fh)
	}
	// From the second question: forked before it; it is kept (not its reply) and
	// goes ahead of the fork's first prompt.
	nc3, err := r.e.Branch("c1", h[:3])
	if err != nil || len(nc3.Messages) != 3 || nc3.Messages[2].Content != "second question" {
		t.Fatalf("user fork %+v %v", nc3, err)
	}
	r.start(t, nc3.ID, "", f1)
	r.e.Send(context.Background(), nc3.ID, "and more")
	r.waitEnd(t, 3)
	if fh, _ := r.e.History(nc3.ID); len(fh) != 4 || fh[2].Content != "second question\n\nand more" {
		t.Fatalf("user fork history %+v", fh)
	}
	r.e.Close(nc3.ID)
	os.Remove(r.e.sessionsOf(nc3.ID)[0].Path)
	ss, _ := r.e.Sessions()
	var got []string
	for _, s := range ss {
		got = append(got, s.ID+"|"+s.Title+"|"+s.Engine+"|"+s.Mode)
		if s.Folder != f1 {
			t.Errorf("folder %+v", s)
		}
	}
	slices.Sort(got)
	if strings.Join(got, ",") != "c1|Say hi in three words.|pi|chat,f0000000-0000-7000-8000-000000000001|Say hi in three words.|pi|chat,f0000000-0000-7000-8000-000000000002|Say hi in three words.|pi|chat" {
		t.Fatalf("sessions %v", got)
	}
	// Moved to f2 (the Manager restarts the chat): pi forks the session there, same id.
	r.e.Close("c1")
	r.start(t, "c1", "", f2)
	r.e.Send(context.Background(), "c1", "from the new folder")
	r.waitEnd(t, 4)
	starts, _ := r.readLog()
	last := starts[len(starts)-1]
	if last.Cwd != f2 || !slices.Contains(last.Argv, "--fork") || !slices.Contains(last.Argv, "c1") {
		t.Fatalf("move: %+v", last)
	}
	if h, _ := r.e.History("c1"); len(h) != 6 || h[4].Content != "from the new folder" {
		t.Fatalf("history after the move %+v", h)
	}
	ss, _ = r.e.Sessions()
	if n := slices.IndexFunc(ss, func(m ai.ChatMeta) bool { return m.ID == "c1" }); n < 0 || ss[n].Folder != f2 {
		t.Fatalf("sessions after the move %+v", ss)
	}
	// Back to f1: the old copy there is set aside, pi forks again.
	r.e.Close("c1")
	r.start(t, "c1", "", f1)
	r.e.Send(context.Background(), "c1", "home again")
	if s := r.waitEnd(t, 5); s != ai.StateIdle || len(r.of(ai.KindError)) != 0 {
		t.Fatalf("back: %q %+v", s, r.of(ai.KindError))
	}
	if h, _ := r.e.History("c1"); len(h) != 8 {
		t.Fatalf("history after moving back %+v", h)
	}
}

func TestHiddenPanelStopsPi(t *testing.T) {
	r := newRig(t)
	shown := true
	var mu sync.Mutex
	r.e.Shown = func() bool { mu.Lock(); defer mu.Unlock(); return shown }
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "hi")
	r.waitEnd(t, 1)
	starts, _ := r.readLog()
	if gone(starts[0].Pid) {
		t.Fatal("pi stopped while the panel is shown")
	}
	mu.Lock()
	shown = false
	mu.Unlock()
	r.e.Release() // the last panel was hidden
	if !gone(starts[0].Pid) {
		t.Fatal("pi kept after the panel was hidden")
	}
	// A turn that ends while hidden doesn't keep its pi.
	r.e.Send(context.Background(), "c1", "hi again")
	if s := r.waitEnd(t, 2); s != ai.StateIdle {
		t.Fatal(s)
	}
	starts, _ = r.readLog()
	deadline := time.Now().Add(5 * time.Second)
	for !gone(starts[len(starts)-1].Pid) && time.Now().Before(deadline) {
		time.Sleep(20 * time.Millisecond)
	}
	if !gone(starts[len(starts)-1].Pid) {
		t.Fatal("pi kept after a turn ended with no panel shown")
	}
}

func TestForkCut(t *testing.T) {
	u := func(s string) ai.Message { return ai.Message{Role: "user", Content: s} }
	a := ai.Message{Role: "assistant", Content: "r"}
	pi := []string{"one", "two", "three"}
	text := func(i int) string { return pi[i] }
	for _, c := range []struct {
		upto  []ai.Message
		cut   int
		carry string
	}{
		{[]ai.Message{u("one"), a}, 1, ""},
		{[]ai.Message{u("one"), a, u("/cmd"), a, u("two"), a}, 2, ""},  // /cmd never reached pi
		{[]ai.Message{u("one"), a, u("two")}, 1, "two"},                // a user message: kept, not its reply
		{[]ai.Message{u("one"), a, u("two"), a, u("three"), a}, 3, ""}, // nothing after: clone
		{[]ai.Message{u("one"), a, u("refused")}, 1, "refused"},        // pi never got it
		{[]ai.Message{u("x"), a}, 0, ""},
	} {
		cut, carry := forkCut(c.upto, text, len(pi))
		got := ""
		if carry != nil {
			got = carry.Content
		}
		if cut != c.cut || got != c.carry {
			t.Errorf("%v: cut %d carry %q", c.upto, cut, got)
		}
	}
	// A forked chat's first prompt holds its carried message too.
	pi = []string{"one", "two\n\nthree"}
	if cut, _ := forkCut([]ai.Message{u("one"), a, u("three"), a}, text, 2); cut != 2 {
		t.Errorf("carried prompt: cut %d", cut)
	}
}

func TestExtensionCommandHandledEndsTurn(t *testing.T) {
	r := newRig(t)
	r.start(t, "c1", "", "")
	r.e.Send(context.Background(), "c1", "/some-command")
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatal(s)
	}
}

func TestContextEndKillsPi(t *testing.T) {
	r := newRig(t)
	ctx, cancel := context.WithCancel(context.Background())
	r.e.Start(ctx, &ai.Chat{ChatMeta: ai.ChatMeta{ID: "c1", Folder: r.dir}})
	r.e.Send(ctx, "c1", "a slow story")
	for len(r.of(ai.KindDelta)) == 0 {
		time.Sleep(5 * time.Millisecond)
	}
	cancel() // anod exiting
	if s := r.waitEnd(t, 1); s != ai.StateStopped {
		t.Fatalf("ended %q", s)
	}
	starts, _ := r.readLog()
	if !gone(starts[0].Pid) {
		t.Fatal("pi survived anod")
	}
}

func TestScrub(t *testing.T) {
	for _, s := range []string{
		"Authorization: Bearer abc.def-123", `{"api_key":"sk-abcdef0123456789"}`, "url?key=AIzaSyA0123456789abcdefghij&x=1",
		"token=supersecretvalue", "x-api-key: 12345678abcdef", "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.sig_abc",
	} {
		out := scrub(s)
		for _, bad := range []string{"abc.def-123", "sk-abcdef", "AIzaSy", "supersecret", "12345678abcdef", "eyJzdWIi"} {
			if strings.Contains(out, bad) {
				t.Errorf("%q → %q", s, out)
			}
		}
	}
	if scrub("Model not found: opencode-go/x") != "Model not found: opencode-go/x" {
		t.Error("scrubbed plain text")
	}
}

func TestWorkModeNotYet(t *testing.T) {
	r := newRig(t)
	err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "w1", Mode: "work"}})
	if err == nil || !strings.Contains(err.Error(), "work mode") {
		t.Fatalf("%v", err)
	}
}

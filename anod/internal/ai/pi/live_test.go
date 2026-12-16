package pi

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"ano/anod/internal/ai"
)

// TestLivePi runs the engine against the real pi (chat mode: --no-tools), only
// with AI_LIVE_PI=1. Sessions go to AI_LIVE_PI_SESSIONS (a scratch folder,
// required); the model is AI_LIVE_PI_MODEL (else pi's default). One prompt and
// one fork (pi's clone, no model request).
func TestLivePi(t *testing.T) {
	if os.Getenv("AI_LIVE_PI") != "1" || os.Getenv("AI_LIVE_PI_SESSIONS") == "" {
		t.Skip("set AI_LIVE_PI=1 and AI_LIVE_PI_SESSIONS=<scratch dir>")
	}
	t.Setenv("FAKE_PI", "")
	dir := os.Getenv("AI_LIVE_PI_SESSIONS")
	r := &rig{dir: dir}
	r.e = &Engine{SessionDir: dir, Home: dir,
		Emit: func(ev ai.Event) { r.mu.Lock(); r.events = append(r.events, ev); r.mu.Unlock() }}
	defer r.e.Close("live0000000001")
	r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "live0000000001", Mode: "chat", Model: os.Getenv("AI_LIVE_PI_MODEL"), Folder: dir}})
	r.e.Send(context.Background(), "live0000000001", "Say hi in three words.")
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Errorf("ended %s, not idle", s)
	}
	reply := r.text(ai.KindDelta)
	t.Logf("reply %q (thinking %d chars)", reply, len(r.text(ai.KindThinking)))
	if reply == "" {
		t.Error("no reply")
	}
	for _, ev := range r.of(ai.KindError) {
		t.Errorf("error %v", ev.Data)
	}
	for _, ev := range r.of(ai.KindStats) {
		b, _ := json.Marshal(ev.Data)
		t.Logf("stats %s", b)
	}
	h, err := r.e.History("live0000000001")
	if err != nil || len(h) != 2 {
		t.Errorf("history %d messages %v", len(h), err)
	}
	if nc, err := r.e.Branch("live0000000001", h); err != nil || len(nc.Messages) != len(h) || nc.Folder != dir {
		t.Errorf("fork %+v %v", nc, err)
	}
	if list, err := r.e.Models(context.Background(), "", false); err != nil || len(list) == 0 {
		t.Errorf("models %d %v", len(list), err)
	} else {
		t.Logf("%d models", len(list))
	}
}

// TestLivePiWork runs work mode against the real pi with AnoShell's real gate
// extension, only with AI_LIVE_PI=1 and AI_LIVE_PI_WORK=<scratch dir>. The chat
// folder and the rules' home are a folder inside that scratch dir, so only
// reads there go ahead. Every card is answered here: allow once only for a
// plain `echo <words>` or `ls` of the folder, deny everything else. Two
// prompts: run an echo (allowed), read /etc/hostname (outside: denied).
func TestLivePiWork(t *testing.T) {
	root := os.Getenv("AI_LIVE_PI_WORK")
	if os.Getenv("AI_LIVE_PI") != "1" || root == "" {
		t.Skip("set AI_LIVE_PI=1 and AI_LIVE_PI_WORK=<scratch dir>")
	}
	t.Setenv("FAKE_PI", "")
	work := filepath.Join(root, "work")
	for _, d := range []string{work, filepath.Join(root, "sessions"), filepath.Join(root, "socks")} {
		os.MkdirAll(d, 0o700)
	}
	ext, _ := filepath.Abs("../../../../ai/pi/anoshell-approvals.ts")
	r := &rig{dir: root}
	r.e = &Engine{SessionDir: filepath.Join(root, "sessions"), Home: work, Ext: ext, SockDir: filepath.Join(root, "socks"),
		Emit: func(ev ai.Event) { r.mu.Lock(); r.events = append(r.events, ev); r.mu.Unlock() }}
	const id = "livework0000001"
	defer r.e.Close(id)
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Mode: "work", Protection: "net",
		Model: os.Getenv("AI_LIVE_PI_MODEL"), Folder: work}}); err != nil {
		t.Fatal(err)
	}
	safe := regexp.MustCompile(`^(echo [A-Za-z0-9 _-]+|ls( -[a-z]+)?( ` + regexp.QuoteMeta(work) + `)?)$`)
	stop := make(chan struct{})
	defer close(stop)
	go func() { // the user: answers every card
		seen := 0
		for {
			select {
			case <-stop:
				return
			case <-time.After(50 * time.Millisecond):
			}
			cards := r.of(ai.KindApproval)
			for ; seen < len(cards); seen++ {
				a := cards[seen].Data.(ai.Approval)
				d := a.Detail.(map[string]any)
				cmd, _ := d["command"].(string)
				ans := "deny"
				if d["kind"] == "command" && safe.MatchString(cmd) && seen < 6 {
					ans = "once"
				}
				b, _ := json.Marshal(d)
				t.Logf("card %d: %s → %s", seen+1, b, ans)
				r.e.Approve(id, a.ID, ans, "")
			}
		}
	}()
	turn := func(n int, prompt string) string {
		r.e.Send(context.Background(), id, prompt)
		if s := r.waitEnd(t, n); s != ai.StateIdle {
			t.Errorf("turn %d ended %s", n, s)
		}
		for _, ev := range r.of(ai.KindError) {
			t.Errorf("error %v", ev.Data)
		}
		m := r.of(ai.KindMessage)
		reply := m[len(m)-1].Data.(ai.Message).Content
		t.Logf("reply %d: %q", n, reply)
		return reply
	}
	if reply := turn(1, "Use the bash tool to run exactly this command and nothing else: echo anoshell gate ok\nThen reply with its output only."); !strings.Contains(reply, "anoshell gate ok") {
		t.Errorf("echo didn't come back: %q", reply)
	}
	turn(2, "Use the read tool to read /etc/hostname, then say in one sentence whether it worked.")
	reads := 0
	for _, ev := range r.of(ai.KindApproval) {
		if ev.Data.(ai.Approval).Detail.(map[string]any)["kind"] == "read" {
			reads++
		}
	}
	if reads == 0 {
		t.Error("the read outside the folder raised no card")
	}
	for _, ev := range r.of(ai.KindTool) {
		b, _ := json.Marshal(ev.Data)
		t.Logf("tool %s", b)
	}
}

// TestLivePiWall runs one work-mode chat on the real pi inside the security
// wall, only with AI_LIVE_PI=1 and AI_LIVE_PI_WALL=<scratch dir>: the chat
// folder and AnoShell's pi sessions are in the scratch dir, home is yours
// (read-only inside, as in normal use; ~/.pi/agent behind its throwaway
// layer). Cards answered: a plain `echo hi` (allow once) and the read of
// /etc/hostname (deny); any other card stops the turn. Two prompts: run
// `echo hi`, then read /etc/hostname (outside home: it must raise a card).
func TestLivePiWall(t *testing.T) {
	root := os.Getenv("AI_LIVE_PI_WALL")
	if os.Getenv("AI_LIVE_PI") != "1" || root == "" {
		t.Skip("set AI_LIVE_PI=1 and AI_LIVE_PI_WALL=<scratch dir>")
	}
	t.Setenv("FAKE_PI", "")
	home, err := os.UserHomeDir()
	if err != nil {
		t.Fatal(err)
	}
	proj := filepath.Join(root, "proj")
	for _, d := range []string{proj, filepath.Join(root, "sessions"), filepath.Join(root, "socks")} {
		os.MkdirAll(d, 0o700)
	}
	ext, _ := filepath.Abs("../../../../ai/pi/anoshell-approvals.ts")
	r := &rig{dir: root}
	r.e = &Engine{SessionDir: filepath.Join(root, "sessions"), Home: home, Ext: ext, SockDir: filepath.Join(root, "socks"),
		Emit: func(ev ai.Event) { r.mu.Lock(); r.events = append(r.events, ev); r.mu.Unlock() }}
	const id = "livewall000001"
	defer r.e.Close(id)
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Mode: "work", Protection: "wall",
		Model: os.Getenv("AI_LIVE_PI_MODEL"), Folder: proj}}); err != nil {
		t.Fatal(err)
	}
	stop := make(chan struct{})
	defer close(stop)
	go func() { // the user: allows `echo hi` once, stops the turn on anything else
		seen := 0
		for {
			select {
			case <-stop:
				return
			case <-time.After(50 * time.Millisecond):
			}
			cards := r.of(ai.KindApproval)
			for ; seen < len(cards); seen++ {
				a := cards[seen].Data.(ai.Approval)
				d := a.Detail.(map[string]any)
				b, _ := json.Marshal(d)
				if cmd, _ := d["command"].(string); d["kind"] == "command" && cmd == "echo hi" {
					t.Logf("card %d: %s → once", seen+1, b)
					r.e.Approve(id, a.ID, "once", "")
					continue
				}
				if d["kind"] == "read" && d["path"] == "/etc/hostname" {
					t.Logf("card %d: %s → deny", seen+1, b)
					r.e.Approve(id, a.ID, "deny", "")
					continue
				}
				t.Logf("card %d: %s → stop the turn", seen+1, b)
				r.e.Stop(id)
			}
		}
	}()
	turn := func(n int, prompt string) string {
		r.e.Send(context.Background(), id, prompt)
		s := r.waitEnd(t, n)
		for _, ev := range r.of(ai.KindError) {
			t.Logf("error %v", ev.Data)
		}
		m := r.of(ai.KindMessage)
		reply := ""
		if len(m) > 0 {
			reply = m[len(m)-1].Data.(ai.Message).Content
		}
		t.Logf("turn %d ended %s, reply %q", n, s, reply)
		return reply
	}
	r.e.mu.Lock()
	t.Logf("started by: %v", r.e.chats[id].p != nil)
	r.e.mu.Unlock()
	if reply := turn(1, "Use the bash tool to run exactly this command and nothing else: echo hi\nThen reply with its output only."); !strings.Contains(reply, "hi") {
		t.Errorf("echo didn't come back: %q", reply)
	}
	r.e.mu.Lock()
	if p := r.e.chats[id].p; p != nil {
		t.Logf("pi runs under %s", filepath.Base(p.cmd.Path))
	}
	r.e.mu.Unlock()
	turn(2, "Use the read tool to read /etc/hostname, then say in one sentence whether it worked.")
	reads := 0
	for _, ev := range r.of(ai.KindApproval) {
		if ev.Data.(ai.Approval).Detail.(map[string]any)["kind"] == "read" {
			reads++
		}
	}
	if reads == 0 {
		t.Error("the read outside home raised no card")
	}
	for _, ev := range r.of(ai.KindTool) {
		b, _ := json.Marshal(ev.Data)
		t.Logf("tool %s", b)
	}
	files, _ := filepath.Glob(filepath.Join(root, "sessions", "wall", id, "*.jsonl"))
	t.Logf("session files in the chat's own folder: %d", len(files))
}

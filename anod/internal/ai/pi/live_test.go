package pi

import (
	"context"
	"encoding/json"
	"os"
	"testing"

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

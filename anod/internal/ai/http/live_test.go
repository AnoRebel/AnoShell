package http

import (
	"encoding/json"
	"fmt"
	"io"
	nethttp "net/http"
	"os"
	"strings"
	"testing"
	"time"

	"ano/anod/internal/ai"
)

// TestLive is a one-off check against real servers, skipped unless AI_LIVE=1.
// Each part runs only when its variable is set:
//   - AI_LIVE_OPENCODE_KEYFILE: a file holding an OpenCode Go key (read here,
//     sent only in request headers); chats through the openai and anthropic
//     API types.
//   - AI_LIVE_OLLAMA_URL: an Ollama base URL ending in /v1 (no key);
//     AI_LIVE_OLLAMA_MODEL picks the model (default: a small-looking one).
//
// It logs only status codes, URLs, model counts/ids, stats and end states,
// and refuses to log anything holding the key's first 6 characters.
func TestLive(t *testing.T) {
	if os.Getenv("AI_LIVE") != "1" {
		t.Skip("live check: AI_LIVE=1")
	}
	key := ""
	if f := os.Getenv("AI_LIVE_OPENCODE_KEYFILE"); f != "" {
		b, err := os.ReadFile(f)
		if err != nil {
			t.Fatal("can't read AI_LIVE_OPENCODE_KEYFILE")
		}
		key = strings.TrimSpace(string(b))
	}
	say := func(format string, a ...any) {
		s := fmt.Sprintf(format, a...)
		if len(key) >= 6 && strings.Contains(s, key[:6]) {
			t.Fatal("a log line would contain the key; not printed")
		}
		t.Log(s)
	}
	cl := &nethttp.Client{Timeout: 20 * time.Second,
		CheckRedirect: func(*nethttp.Request, []*nethttp.Request) error { return errRedirect }}

	// (a) which base URL answers GET /models
	base := ""
	for _, u := range []string{"https://opencode.ai/zen/go/v1", "https://opencode.ai/inference/go/openai/v1"} {
		if key == "" {
			break
		}
		req, _ := nethttp.NewRequest("GET", u+"/models", nil)
		req.Header.Set("Authorization", "Bearer "+key)
		resp, err := cl.Do(req)
		if err != nil {
			say("GET %s/models: transport error", u)
			continue
		}
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
		resp.Body.Close()
		say("GET %s/models: %d", u, resp.StatusCode)
		if resp.StatusCode == 200 {
			list, _ := parseModels("openai", body)
			var raw struct{ Data []struct{ ID string } }
			json.Unmarshal(body, &raw)
			ids := []string{}
			for _, m := range list {
				ids = append(ids, m.ID)
			}
			say("base %s: %d models listed, %d after the non-chat filter: %v", u, len(raw.Data), len(ids), ids[:min(8, len(ids))])
			base = u
			break
		}
	}
	ollama := os.Getenv("AI_LIVE_OLLAMA_URL")

	r := setup(t, Provider{ID: "opencode-go", Type: "openai", Name: "OpenCode Go", BaseURL: base},
		Provider{ID: "opencode-go-anthropic", Type: "anthropic", Name: "OpenCode Go (Anthropic)", BaseURL: strings.TrimSuffix(base, "/v1")},
		Provider{ID: "ollama", BaseURL: ollama})
	ai.SetKey("opencode-go", key) // into this test's temp XDG dirs
	ai.SetKey("opencode-go-anthropic", key)

	chat := func(model string) bool {
		c, err := r.m.New(ai.NewChat{Model: model})
		if err != nil {
			say("new %s: %v", model, err)
			return false
		}
		if err := r.m.Send(c.ID, "Say hi in three words."); err != nil {
			say("send %s: %v", model, err)
			return false
		}
		var o ai.OpenResult
		for range 1200 {
			if o, _ = r.m.Open(c.ID); o.State != ai.StateWorking {
				break
			}
			time.Sleep(50 * time.Millisecond)
		}
		deltas := 0
		for _, ev := range r.kinds(c.ID) {
			if ev.Kind == ai.KindDelta {
				deltas++
			}
		}
		if o.State == ai.StateWorking {
			r.m.Stop(c.ID)
		}
		m := o.Messages[len(o.Messages)-1]
		st, _ := json.Marshal(o.Stats)
		say("chat %s: end state %s, reply state %q, %d deltas, reply %q, thinking %d chars, error %q", model, o.State, m.State, deltas, m.Content, len(m.Thinking), m.Error)
		say("stats %s", st)
		return o.State == ai.StateIdle && m.State == "" && m.Content != ""
	}
	pick := func(ids []string, prefs ...string) []string {
		var out []string
		for _, p := range prefs {
			for _, id := range ids {
				if strings.Contains(strings.ToLower(id), p) && len(out) < 2 {
					out = append(out, id)
				}
			}
		}
		if len(out) == 0 && len(ids) > 0 {
			out = ids[:1]
		}
		return out
	}

	if base != "" {
		ids, _ := r.m.Models("http", "opencode-go", false) // cached from no earlier run: one GET
		for i := range ids {
			ids[i] = strings.TrimPrefix(ids[i], "opencode-go/")
		}
		// (b) openai type
		for _, id := range pick(ids, "kimi", "glm") {
			if chat("opencode-go/" + id) {
				break
			}
		}
		// anthropic type: its list, then a model the /messages endpoint takes
		aids, err := r.m.Models("http", "opencode-go-anthropic", true)
		say("anthropic-style list (GET /v1/models, x-api-key): %d models, err %v", len(aids), err)
		for _, id := range pick(ids, "minimax", "claude") {
			if chat("opencode-go-anthropic/" + id) {
				break
			}
		}
	}

	if ollama != "" {
		ids, err := r.m.Models("http", "ollama", false)
		say("ollama %s: %d models %v, err %v", ollama, len(ids), ids[:min(8, len(ids))], err)
		for i := range ids {
			ids[i] = strings.TrimPrefix(ids[i], "ollama/")
		}
		prefs := []string{":0.5b", ":1b", "1.5b", "1.7b", ":3b", "mini", "small", "tiny"}
		if m := os.Getenv("AI_LIVE_OLLAMA_MODEL"); m != "" {
			prefs = []string{m}
		}
		for _, id := range pick(ids, prefs...) {
			if chat("ollama/" + id) {
				break
			}
		}
	}
}

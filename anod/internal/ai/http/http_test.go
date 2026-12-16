package http

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	nethttp "net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"ano/anod/internal/ai"
)

const testKey = "sk-SECRET-0123456789"

// fake is a provider server replaying recorded SSE fixtures.
type fake struct {
	srv     *httptest.Server
	mu      sync.Mutex
	reqs    []*nethttp.Request
	bodies  []string
	hits    map[string]int
	status  int    // non-zero: answer every chat request with this status
	errBody string // body for status
	fixture string // SSE file for chat requests
	hang    bool   // after the first event, wait for the client to go away
	gone    chan struct{}
	lists   map[string]string                          // path → model list JSON
	gate    func(body string) (status int, msg string) // non-zero status: refuse this request
	raw     []byte                                     // chat reply body instead of fixture
}

func (f *fake) hit(path string) int { f.mu.Lock(); defer f.mu.Unlock(); return f.hits[path] }

func newFake(t *testing.T) *fake {
	f := &fake{hits: map[string]int{}, gone: make(chan struct{}, 1), lists: map[string]string{}}
	f.srv = httptest.NewServer(nethttp.HandlerFunc(f.serve))
	t.Cleanup(f.srv.Close)
	return f
}

func (f *fake) serve(w nethttp.ResponseWriter, r *nethttp.Request) {
	b, _ := io.ReadAll(r.Body)
	f.mu.Lock()
	f.reqs = append(f.reqs, r.Clone(context.Background()))
	f.bodies = append(f.bodies, string(b))
	f.hits[r.URL.Path]++
	status, errBody, fixture, hang, raw := f.status, f.errBody, f.fixture, f.hang, f.raw
	list, isList := f.lists[r.URL.Path]
	if f.gate != nil {
		if st, msg := f.gate(string(b)); st != 0 {
			status, errBody = st, msg
		}
	}
	f.mu.Unlock()
	if r.Method == "GET" {
		if !isList {
			nethttp.NotFound(w, r)
			return
		}
		io.WriteString(w, list)
		return
	}
	if status != 0 {
		w.WriteHeader(status)
		io.WriteString(w, errBody)
		return
	}
	data := raw
	if data == nil {
		var err error
		if data, err = os.ReadFile(filepath.Join("testdata", fixture)); err != nil {
			panic(err)
		}
	}
	w.Header().Set("Content-Type", "text/event-stream")
	if hang {
		first, _, _ := strings.Cut(string(data), "\n\n")
		io.WriteString(w, first+"\n\n")
		w.(nethttp.Flusher).Flush()
		<-r.Context().Done()
		f.gone <- struct{}{}
		return
	}
	w.Write(data)
}

func (f *fake) last() (*nethttp.Request, string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.reqs[len(f.reqs)-1], f.bodies[len(f.bodies)-1]
}

type rig struct {
	m      *ai.Manager
	e      *Engine
	root   string
	mu     sync.Mutex
	events []ai.Event
	now    time.Time
	set    Settings
	onEv   func(ai.Event) // called after recording each event (outside r.mu)
}

// setup: every XDG dir in a temp dir, a Manager with this engine as "http".
func setup(t *testing.T, providers ...Provider) *rig {
	t.Helper()
	root := t.TempDir()
	for _, k := range []string{"XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"} {
		t.Setenv(k, filepath.Join(root, strings.ToLower(k)))
	}
	t.Setenv("HOME", root)
	// local presets point at a closed port: tests never reach a real Ollama/LM Studio
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	dead := "http://" + ln.Addr().String()
	ln.Close()
	providers = append(providers, Provider{ID: "ollama", BaseURL: dead}, Provider{ID: "lmstudio", BaseURL: dead})
	temp := 0.3
	r := &rig{root: root, now: time.Unix(1_800_000_000, 0),
		set: Settings{Providers: providers, Temperature: &temp, SystemPrompt: "Be brief."}}
	r.m = &ai.Manager{Dir: filepath.Join(root, "state", "ai"), LegacyDir: filepath.Join(root, "none"), Home: root,
		Broadcast: func(_ string, d any) {
			r.mu.Lock()
			r.events = append(r.events, d.(ai.Event))
			on := r.onEv
			r.mu.Unlock()
			if on != nil {
				on(d.(ai.Event))
			}
		}}
	r.e = &Engine{Emit: r.m.Emit, Key: ai.Key, CacheDir: filepath.Join(root, "xdg_cache_home", "anoshell", "ai"),
		Settings: func() Settings { r.mu.Lock(); defer r.mu.Unlock(); return r.set },
		Now: func() time.Time {
			r.mu.Lock()
			defer r.mu.Unlock()
			r.now = r.now.Add(100 * time.Millisecond)
			return r.now
		}}
	r.m.AddEngine("http", r.e)
	if err := r.m.Load(context.Background()); err != nil {
		t.Fatal(err)
	}
	return r
}

func (r *rig) advance(d time.Duration) { r.mu.Lock(); r.now = r.now.Add(d); r.mu.Unlock() }

// turn sends text in a new or given chat and waits for the turn to end.
func (r *rig) turn(t *testing.T, id, model, text string) ai.OpenResult {
	t.Helper()
	if id == "" {
		c, err := r.m.New(ai.NewChat{Model: model})
		if err != nil {
			t.Fatal(err)
		}
		id = c.ID
	}
	if err := r.m.Send(id, text); err != nil {
		t.Fatal(err)
	}
	return r.wait(t, id)
}

func (r *rig) wait(t *testing.T, id string) ai.OpenResult {
	t.Helper()
	for range 500 {
		o, err := r.m.Open(id)
		if err != nil {
			t.Fatal(err)
		}
		if o.State != ai.StateWorking && o.State != ai.StateWaiting {
			return o
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("turn never ended")
	return ai.OpenResult{}
}

func (r *rig) kinds(chat string) []ai.Event {
	r.mu.Lock()
	defer r.mu.Unlock()
	var out []ai.Event
	for _, e := range r.events {
		if e.Chat == chat {
			out = append(out, e)
		}
	}
	return out
}

func TestStreamsPerAPI(t *testing.T) {
	for _, tc := range []struct {
		typ, fixture, path string
		in, out, cached    int
		cost               bool
	}{
		{"openai", "openai.sse", "/chat/completions", 12, 5, 4, true},
		{"anthropic", "anthropic.sse", "/v1/messages", 12, 5, 2, false},
		{"gemini", "gemini.sse", "/v1beta/models/m-1:streamGenerateContent", 12, 5, 4, false},
	} {
		t.Run(tc.typ, func(t *testing.T) {
			f := newFake(t)
			f.fixture = tc.fixture
			r := setup(t, Provider{ID: tc.typ, BaseURL: f.srv.URL})
			ai.SetKey(tc.typ, testKey)
			o := r.turn(t, "", tc.typ+"/m-1", "hi there")
			if o.State != ai.StateIdle || len(o.Messages) != 2 {
				t.Fatalf("%+v", o)
			}
			reply := o.Messages[1]
			if reply.Content != "Hello world" || reply.Thinking != "Let me think" || reply.State != "" || reply.Model != tc.typ+"/m-1" {
				t.Fatalf("reply %+v", reply)
			}
			var deltas, thinks int
			for _, ev := range r.kinds(o.ID) {
				switch ev.Kind {
				case ai.KindDelta:
					deltas++
				case ai.KindThinking:
					thinks++
				}
			}
			if deltas < 2 || thinks < 1 {
				t.Fatalf("%d deltas %d thinking", deltas, thinks)
			}
			st, _ := o.Stats.(Stats)
			if st.Model != tc.typ+"/m-1" || st.InTokens == nil || *st.InTokens != tc.in || *st.OutTokens != tc.out ||
				st.CachedTokens == nil || *st.CachedTokens != tc.cached || st.TTFTMs == nil || st.TPS == nil ||
				st.Context == nil || *st.Context != tc.in+tc.out || (st.Cost != nil) != tc.cost || st.Thinking != nil {
				b, _ := json.Marshal(o.Stats)
				t.Fatalf("stats %s", b)
			}
			b, _ := json.Marshal(st)
			if !strings.Contains(string(b), `"contextLimit":null`) {
				t.Fatalf("missing stats must be null: %s", b)
			}
			req, body := f.last()
			if req.URL.Path != tc.path || strings.Contains(req.URL.RawQuery, testKey) {
				t.Fatalf("url %s", req.URL)
			}
			if !strings.Contains(body, "Be brief.") || !strings.Contains(body, "0.3") || !strings.Contains(body, "hi there") {
				t.Fatalf("body %s", body)
			}
			auth := map[string]string{"openai": "Authorization", "anthropic": "X-Api-Key", "gemini": "X-Goog-Api-Key"}[tc.typ]
			if got := req.Header.Get(auth); !strings.HasSuffix(got, testKey) {
				t.Fatalf("%s = %q", auth, got)
			}
			// the next turn carries the history
			r.turn(t, o.ID, "", "again")
			_, body = f.last()
			if !strings.Contains(body, "hi there") || !strings.Contains(body, "Hello world") || !strings.Contains(body, "again") {
				t.Fatalf("history not sent: %s", body)
			}
		})
	}
}

func TestErrorsKeepPartialAndEndIdle(t *testing.T) {
	for _, tc := range []struct {
		name, typ, fixture string
		status             int
		errBody            string
		partial, want      string
	}{
		{"401", "openai", "", 401, `{"error":{"message":"Incorrect API key provided: ` + testKey + `","type":"invalid_request_error"}}`, "", "401 Unauthorized: Incorrect API key provided: [redacted]"},
		{"429", "anthropic", "", 429, `{"type":"error","error":{"type":"rate_limit_error","message":"Number of request tokens has exceeded your rate limit"}}`, "", "429 Too Many Requests: Number of request tokens"},
		{"500", "gemini", "", 500, `{"error":{"code":500,"message":"Internal error encountered.","status":"INTERNAL"}}`, "", "500 Internal Server Error: Internal error encountered."},
		{"500 not json", "openai", "", 500, `<html>oops</html>`, "", "500 Internal Server Error: no details"},
		{"malformed line", "openai", "openai-malformed.sse", 0, "", "Hello ", "malformed"},
		{"error event", "anthropic", "anthropic-overloaded.sse", 0, "", "Hello ", "Overloaded"},
		{"error chunk", "openai", "openrouter-error.sse", 0, "", "Hello ", "Rate limit exceeded upstream"},
		{"openai eof before [DONE]", "openai", "openai-eof.sse", 0, "", "Hello ", "broke off"},
		{"anthropic eof before message_stop", "anthropic", "anthropic-eof.sse", 0, "", "Hello ", "broke off"},
		{"stream_options named", "openai", "", 400, `{"error":{"message":"Unrecognized request argument supplied: stream_options"}}`, "", "400 Bad Request"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newFake(t)
			f.status, f.errBody, f.fixture = tc.status, tc.errBody, tc.fixture
			r := setup(t, Provider{ID: tc.typ, BaseURL: f.srv.URL})
			ai.SetKey(tc.typ, testKey)
			o := r.turn(t, "", tc.typ+"/m-1", "my private prompt")
			if o.State != ai.StateIdle || len(o.Messages) != 2 {
				t.Fatalf("%+v", o)
			}
			m := o.Messages[1]
			if m.State != "error" || m.Content != tc.partial || !strings.Contains(m.Error, tc.want) {
				t.Fatalf("%+v", m)
			}
			for _, bad := range []string{testKey, f.srv.URL, "my private prompt", "Bearer"} {
				if strings.Contains(m.Error, bad) {
					t.Fatalf("error carries %q: %s", bad, m.Error)
				}
			}
			// the chat goes on: a later turn works
			f.mu.Lock()
			f.status, f.fixture = 0, tc.typ+".sse"
			f.mu.Unlock()
			if o := r.turn(t, o.ID, "", "next"); o.Messages[len(o.Messages)-1].Content != "Hello world" {
				t.Fatalf("%+v", o.Messages)
			}
		})
	}
}

func TestTransportErrorCarriesNoURL(t *testing.T) {
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	dead := "http://" + ln.Addr().String()
	ln.Close()
	r := setup(t, Provider{ID: "gemini", BaseURL: dead + "/secretpath"})
	ai.SetKey("gemini", testKey)
	o := r.turn(t, "", "gemini/m-1", "hello")
	m := o.Messages[1]
	if m.State != "error" || !strings.Contains(m.Error, "can't reach") || strings.Contains(m.Error, "secretpath") ||
		strings.Contains(m.Error, "streamGenerateContent") || strings.Contains(m.Error, testKey) {
		t.Fatalf("%q", m.Error)
	}
}

func TestNoKeyIsAnErrorInTheChat(t *testing.T) {
	f := newFake(t)
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	ai.SetKey("openai", testKey)
	c, _ := r.m.New(ai.NewChat{Model: "openai/m-1"})
	ai.SetKey("openai", "") // removed after the chat was made
	o := r.turn(t, c.ID, "", "hi")
	if m := o.Messages[1]; m.State != "error" || !strings.Contains(m.Error, "has no key") || o.State != ai.StateIdle {
		t.Fatalf("%+v %s", m, o.State)
	}
	// no provider usable at all: the chat gets no model and says so
	c, _ = r.m.New(ai.NewChat{})
	o = r.turn(t, c.ID, "", "hi")
	if m := o.Messages[1]; c.Model != "" || c.ModelNote != "" || !strings.Contains(m.Error, "No model picked") {
		t.Fatalf("%+v %+v", c, m)
	}
}

func TestGeminiRetriesWithoutThinking(t *testing.T) {
	f := newFake(t)
	f.fixture = "gemini.sse"
	r := setup(t, Provider{ID: "gemini", BaseURL: f.srv.URL})
	ai.SetKey("gemini", testKey)
	f.mu.Lock()
	f.gate = func(body string) (int, string) {
		if strings.Contains(body, "thinkingConfig") {
			return 400, `{"error":{"code":400,"message":"Thinking is not supported for this model."}}`
		}
		return 0, ""
	}
	f.mu.Unlock()
	o := r.turn(t, "", "gemini/m-1", "hi")
	if calls := f.hit("/v1beta/models/m-1:streamGenerateContent"); calls != 2 || o.Messages[1].Content != "Hello world" {
		t.Fatalf("%d %+v", calls, o.Messages[1])
	}
}

func TestStopAbortsAndMarksStopped(t *testing.T) {
	f := newFake(t)
	f.fixture, f.hang = "openai-malformed.sse", true // first event ("Hello ") only, then hangs
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	ai.SetKey("openai", testKey)
	c, _ := r.m.New(ai.NewChat{Model: "openai/m-1"})
	if err := r.m.Send(c.ID, "hi"); err != nil {
		t.Fatal(err)
	}
	for range 500 { // wait for the partial text
		if o, _ := r.m.Open(c.ID); len(o.Messages) == 2 && o.Messages[1].Content == "Hello " {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := r.m.Stop(c.ID); err != nil {
		t.Fatal(err)
	}
	select {
	case <-f.gone:
	case <-time.After(5 * time.Second):
		t.Fatal("request not aborted")
	}
	o, _ := r.m.Open(c.ID)
	if o.State != ai.StateStopped || o.Messages[1].State != ai.StateStopped || o.Messages[1].Content != "Hello " {
		t.Fatalf("%+v", o)
	}
}

func TestForkCopiesHistory(t *testing.T) {
	f := newFake(t)
	f.fixture = "openai.sse"
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	ai.SetKey("openai", testKey)
	o := r.turn(t, "", "openai/m-1", "first question")
	o = r.turn(t, o.ID, "", "second question")
	if len(o.Messages) != 4 {
		t.Fatalf("%+v", o.Messages)
	}
	fk, err := r.m.Fork(o.ID, o.Messages[1].ID) // up to the first reply
	if err != nil {
		t.Fatal(err)
	}
	fo, _ := r.m.Open(fk.ID)
	if len(fo.Messages) != 2 || fo.Messages[0].Content != "first question" || fo.Messages[1].Content != "Hello world" || fo.Model != "openai/m-1" {
		t.Fatalf("%+v", fo)
	}
	r.turn(t, fk.ID, "", "branch")
	_, body := f.last()
	if !strings.Contains(body, "first question") || strings.Contains(body, "second question") || !strings.Contains(body, "branch") {
		t.Fatalf("fork history: %s", body)
	}
	if _, err := r.m.Fork(o.ID, "nope"); err == nil {
		t.Fatal("fork at an unknown message accepted")
	}
	if src, _ := r.m.Open(o.ID); len(src.Messages) != 4 {
		t.Fatal("source changed")
	}
}

func TestModelListFetchedAndCached24h(t *testing.T) {
	f := newFake(t)
	f.lists["/models"] = `{"object":"list","data":[{"id":"gpt-x","context_length":128000},{"id":"text-embedding-3"},{"id":"whisper-1"},{"id":"gpt-y"}]}`
	f.lists["/v1/models"] = `{"data":[{"id":"claude-a","display_name":"A","max_input_tokens":200000},{"id":"claude-b"}],"has_more":false}`
	f.lists["/v1beta/models"] = `{"models":[{"name":"models/embedding-001","supportedGenerationMethods":["embedContent"]},{"name":"models/gemini-x","inputTokenLimit":1048576,"supportedGenerationMethods":["generateContent","countTokens"]}]}`
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL}, Provider{ID: "anthropic", BaseURL: f.srv.URL}, Provider{ID: "gemini", BaseURL: f.srv.URL})
	for _, p := range []string{"openai", "anthropic", "gemini"} {
		ai.SetKey(p, testKey)
	}
	ctx := context.Background()
	got := map[string][]string{}
	for _, p := range []string{"openai", "anthropic", "gemini"} {
		l, err := r.m.Models("http", p, false)
		if err != nil {
			t.Fatal(err)
		}
		got[p] = l
	}
	want := map[string]string{"openai": "[openai/gpt-x openai/gpt-y]", "anthropic": "[anthropic/claude-a anthropic/claude-b]", "gemini": "[gemini/gemini-x]"}
	for p, w := range want {
		if fmt.Sprint(got[p]) != w {
			t.Fatalf("%s: %v", p, got[p])
		}
	}
	if fi, err := os.Stat(filepath.Join(r.root, "xdg_cache_home", "anoshell", "ai", "models-openai.json")); err != nil || fi.Mode().Perm() != 0o600 {
		t.Fatalf("cache file: %v", err)
	}
	if l := r.e.contextLimit("gemini", "gemini-x"); l == nil || *l != 1048576 {
		t.Fatal("context limit not kept")
	}
	if l := r.e.contextLimit("anthropic", "claude-a"); l == nil || *l != 200000 {
		t.Fatal("anthropic context limit not kept")
	}
	r.e.Models(ctx, "openai", false)
	r.advance(23 * time.Hour)
	r.e.Models(ctx, "openai", false)
	if f.hit("/models") != 1 {
		t.Fatalf("not cached: %d hits", f.hit("/models"))
	}
	r.advance(2 * time.Hour)
	r.e.Models(ctx, "openai", false)
	if f.hit("/models") != 2 {
		t.Fatalf("not refetched after 24 h: %d", f.hit("/models"))
	}
	r.e.Models(ctx, "openai", true)
	if f.hit("/models") != 3 {
		t.Fatalf("refresh ignored: %d", f.hit("/models"))
	}
	req, _ := f.last()
	if req.Header.Get("Authorization") != "Bearer "+testKey {
		t.Fatal("list request not authorized")
	}
	all, _ := r.e.Models(ctx, "", false)
	if len(all) != 5 {
		t.Fatalf("all: %v", all)
	}
}

func TestLocalProvidersNeedNoKey(t *testing.T) {
	f := newFake(t)
	f.fixture = "openai.sse"
	f.lists["/v1/models"] = `{"object":"list","data":[{"id":"llama3"}]}`
	r := setup(t, Provider{ID: "ollama", BaseURL: f.srv.URL + "/v1"}, Provider{ID: "lmstudio", BaseURL: f.srv.URL + "/v1"})
	o := r.turn(t, "", "ollama/llama3", "hi")
	if o.Messages[1].Content != "Hello world" {
		t.Fatalf("%+v", o.Messages[1])
	}
	req, _ := f.last()
	if req.Header.Get("Authorization") != "" {
		t.Fatal("auth header sent to a local server")
	}
	for range 2 {
		if l, err := r.m.Models("http", "lmstudio", false); err != nil || fmt.Sprint(l) != "[lmstudio/llama3]" {
			t.Fatalf("%v %v", l, err)
		}
	}
	if f.hit("/v1/models") != 2 {
		t.Fatal("a local list must be asked each time (that's the detection)")
	}
	if _, err := os.Stat(filepath.Join(r.root, "xdg_cache_home", "anoshell", "ai", "models-lmstudio.json")); err == nil {
		t.Fatal("local list cached")
	}
	// not running: a quick, plain error
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	dead := "http://" + ln.Addr().String()
	ln.Close()
	r.set.Providers = []Provider{{ID: "ollama", BaseURL: dead}}
	start := time.Now()
	if _, err := r.m.Models("http", "ollama", false); err == nil || time.Since(start) > 1500*time.Millisecond {
		t.Fatalf("%v after %v", err, time.Since(start))
	}
}

func TestPickModelFallback(t *testing.T) {
	f := newFake(t)
	f.lists["/v1beta/models"] = `{"models":[{"name":"models/gemini-x","supportedGenerationMethods":["generateContent"]}]}`
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	dead := "http://" + ln.Addr().String()
	ln.Close()
	r := setup(t, Provider{ID: "gemini", BaseURL: f.srv.URL},
		Provider{ID: "ollama", BaseURL: dead}, Provider{ID: "lmstudio", BaseURL: dead})
	ctx := context.Background()

	if m, note := r.e.PickModel(ctx, "gemini-2.5-flash"); m != "" || !strings.Contains(note, "Settings") {
		t.Fatalf("nothing usable: %q %q", m, note)
	}
	ai.SetKey("gemini", testKey)
	if m, note := r.e.PickModel(ctx, "gemini/gemini-2.5-pro"); m != "gemini/gemini-2.5-pro" || note != "" {
		t.Fatalf("usable default changed: %q %q", m, note)
	}
	for _, want := range []string{"", "gemini-2.5-flash", "openai/gpt-x", "nope/x"} {
		m, note := r.e.PickModel(ctx, want)
		if m != "gemini/gemini-x" || (want == "") != (note == "") || (note != "" && !strings.Contains(note, "gemini/gemini-x")) {
			t.Fatalf("%q → %q %q", want, m, note)
		}
	}
	// provider down after 24 h: the stale list still names a model
	f.mu.Lock()
	f.status, f.errBody = 503, `{"error":{"message":"down"}}`
	delete(f.lists, "/v1beta/models")
	f.mu.Unlock()
	r.advance(48 * time.Hour)
	if m, _ := r.e.PickModel(ctx, ""); m != "gemini/gemini-x" {
		t.Fatalf("stale cache not used: %q", m)
	}
	f.mu.Lock()
	f.status = 0
	f.lists["/v1beta/models"] = `{"models":[{"name":"models/gemini-x","supportedGenerationMethods":["generateContent"]}]}`
	f.mu.Unlock()
	// ai.new reports it
	c, err := r.m.New(ai.NewChat{Model: "gemini-2.5-flash"})
	if err != nil || c.Model != "gemini/gemini-x" || !strings.Contains(c.ModelNote, `"gemini-2.5-flash"`) {
		t.Fatalf("%+v %v", c, err)
	}
	// keyless local server that answers comes after keyed providers
	ai.SetKey("gemini", "")
	g := newFake(t)
	g.lists["/v1/models"] = `{"data":[{"id":"qwen"}]}`
	r.set.Providers = []Provider{{ID: "gemini", BaseURL: f.srv.URL}, {ID: "ollama", BaseURL: dead}, {ID: "lmstudio", BaseURL: g.srv.URL + "/v1"}}
	if m, _ := r.e.PickModel(ctx, ""); m != "lmstudio/qwen" {
		t.Fatalf("local: %q", m)
	}
}

func TestPresets(t *testing.T) {
	ids := []string{}
	for _, p := range ProviderPresets() {
		ids = append(ids, p.ID)
		if p.NeedsKey == (p.ID == "ollama" || p.ID == "lmstudio") {
			t.Errorf("%s needsKey %v", p.ID, p.NeedsKey)
		}
	}
	if fmt.Sprint(ids) != "[openai anthropic gemini openrouter groq mistral deepseek xai opencode-go opencode-go-anthropic ollama lmstudio]" {
		t.Fatal(ids)
	}
}

// A send made the moment the idle event arrives must be taken (the engine
// finished its bookkeeping before reporting idle).
func TestSendRightOnIdle(t *testing.T) {
	f := newFake(t)
	f.fixture = "openai.sse"
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	ai.SetKey("openai", testKey)
	c, _ := r.m.New(ai.NewChat{Model: "openai/m-1"})
	errc := make(chan error, 1)
	var once sync.Once
	r.mu.Lock()
	r.onEv = func(ev ai.Event) {
		if ev.Chat == c.ID && ev.Kind == ai.KindState && ev.Data == ai.StateIdle {
			once.Do(func() { errc <- r.m.Send(c.ID, "second") })
		}
	}
	r.mu.Unlock()
	if err := r.m.Send(c.ID, "first"); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-errc:
		if err != nil {
			t.Fatalf("send on idle refused: %v", err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("no idle")
	}
	o := r.wait(t, c.ID)
	if len(o.Messages) != 4 || o.Messages[3].Content != "Hello world" {
		t.Fatalf("%+v", o.Messages)
	}
	_, body := f.last()
	if !strings.Contains(body, "first") || !strings.Contains(body, "Hello world") || !strings.Contains(body, "second") {
		t.Fatalf("history: %s", body)
	}
}

func TestStreamOptionsRetryOnlyWhenNamed(t *testing.T) {
	for _, tc := range []struct {
		msg   string
		calls int
	}{{"Extra inputs are not permitted: stream_options", 2}, {"model is required", 1}} {
		f := newFake(t)
		f.fixture = "openai.sse"
		f.gate = func(body string) (int, string) {
			if strings.Contains(body, "stream_options") {
				return 422, `{"error":{"message":"` + tc.msg + `"}}`
			}
			return 0, ""
		}
		r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
		ai.SetKey("openai", testKey)
		r.turn(t, "", "openai/m-1", "hi")
		if n := f.hit("/chat/completions"); n != tc.calls {
			t.Fatalf("%q: %d requests", tc.msg, n)
		}
	}
}

func TestIdleStreamEndsAsError(t *testing.T) {
	f := newFake(t)
	f.fixture, f.hang = "openai-malformed.sse", true // "Hello ", then silence
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	r.e.IdleTimeout = 200 * time.Millisecond
	ai.SetKey("openai", testKey)
	o := r.turn(t, "", "openai/m-1", "hi")
	if m := o.Messages[1]; o.State != ai.StateIdle || m.State != "error" || m.Content != "Hello " || !strings.Contains(m.Error, "stopped sending") {
		t.Fatalf("%s %+v", o.State, m)
	}
}

func TestOverlongLineIsMalformed(t *testing.T) {
	f := newFake(t)
	f.raw = []byte(`data: {"choices":[{"delta":{"content":"Hello "}}]}` + "\n\ndata: " + strings.Repeat("x", 9<<20) + "\n\n")
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL})
	ai.SetKey("openai", testKey)
	o := r.turn(t, "", "openai/m-1", "hi")
	if m := o.Messages[1]; m.State != "error" || m.Content != "Hello " || !strings.Contains(m.Error, "broke off") {
		t.Fatalf("%+v", m)
	}
}

func TestKeyNeverFollowsRedirectsOrPlainHTTP(t *testing.T) {
	other := newFake(t)
	other.fixture = "openai.sse"
	redir := httptest.NewServer(nethttp.RedirectHandler(other.srv.URL+"/chat/completions", nethttp.StatusTemporaryRedirect))
	defer redir.Close()
	r := setup(t, Provider{ID: "openai", BaseURL: redir.URL}, Provider{ID: "mistral", BaseURL: "http://192.0.2.1/v1"})
	ai.SetKey("openai", testKey)
	ai.SetKey("mistral", testKey)
	o := r.turn(t, "", "openai/m-1", "hi")
	if m := o.Messages[1]; !strings.Contains(m.Error, "redirected") || other.hit("/chat/completions") != 0 {
		t.Fatalf("%+v", m)
	}
	o = r.turn(t, "", "mistral/m-1", "hi")
	if m := o.Messages[1]; !strings.Contains(m.Error, "plain http") {
		t.Fatalf("%+v", m)
	}
	if _, err := r.m.Models("http", "mistral", true); err == nil || !strings.Contains(err.Error(), "plain http") {
		t.Fatal(err)
	}
}

type rtFunc func(*nethttp.Request) (*nethttp.Response, error)

func (f rtFunc) RoundTrip(r *nethttp.Request) (*nethttp.Response, error) { return f(r) }

// OpenCode gets our user agent and the chat id as x-opencode-session; other
// providers get the user agent only. (No network: a fake transport.)
func TestOpenCodeSessionHeader(t *testing.T) {
	r := setup(t, Provider{ID: "opencode-go", BaseURL: "https://opencode.ai/zen/go/v1"}, Provider{ID: "openai", BaseURL: "https://api.openai.com/v1"})
	ai.SetKey("opencode-go", testKey)
	ai.SetKey("openai", testKey)
	data, _ := os.ReadFile("testdata/openai.sse")
	var mu sync.Mutex
	got := map[string]nethttp.Header{}
	r.e.Client = &nethttp.Client{Transport: rtFunc(func(q *nethttp.Request) (*nethttp.Response, error) {
		mu.Lock()
		got[q.URL.Hostname()] = q.Header.Clone()
		mu.Unlock()
		return &nethttp.Response{StatusCode: 200, Status: "200 OK", Header: nethttp.Header{}, Body: io.NopCloser(strings.NewReader(string(data)))}, nil
	})}
	o := r.turn(t, "", "opencode-go/kimi", "hi")
	r.turn(t, "", "openai/gpt", "hi")
	mu.Lock()
	defer mu.Unlock()
	if h := got["opencode.ai"]; h.Get("x-opencode-session") != o.ID || h.Get("User-Agent") != UserAgent {
		t.Fatalf("%v", h)
	}
	if h := got["api.openai.com"]; h.Get("x-opencode-session") != "" || h.Get("User-Agent") != UserAgent {
		t.Fatalf("%v", h)
	}
}

func TestAnthropicInputInMessageDelta(t *testing.T) {
	tr := &turn{e: &Engine{Emit: func(ai.Event) {}}}
	anthropicAPI{}.event(tr, "message_start", []byte(`{"type":"message_start","message":{"usage":{"input_tokens":0,"output_tokens":0}}}`))
	anthropicAPI{}.event(tr, "message_delta", []byte(`{"type":"message_delta","usage":{"input_tokens":40,"cache_read_input_tokens":8,"output_tokens":6}}`))
	if *tr.in != 48 || *tr.cached != 8 || *tr.out != 6 {
		t.Fatal(*tr.in, *tr.cached, *tr.out)
	}
}

// A LAN Ollama added under its own id over http needs no key and is reached.
func TestKeylessLANProvider(t *testing.T) {
	f := newFake(t)
	f.fixture = "openai.sse"
	r := setup(t, Provider{ID: "ollama-lan", Type: "openai", BaseURL: f.srv.URL + "/v1"}, Provider{ID: "custom", Type: "openai", BaseURL: "https://llm.example/v1"},
		Provider{ID: "lan", Type: "openai", BaseURL: "http://192.0.2.10:11434/v1"})
	for _, p := range r.e.Providers() {
		if ((p.ID == "ollama-lan" || p.ID == "lan") && p.NeedsKey) || (p.ID == "custom" && !p.NeedsKey) {
			t.Fatalf("%+v", p)
		}
	}
	if o := r.turn(t, "", "ollama-lan/llama", "hi"); o.Messages[1].Content != "Hello world" {
		t.Fatalf("%+v", o.Messages[1])
	}
}

func TestProviderListForSettings(t *testing.T) {
	f := newFake(t)
	f.lists["/models"] = `{"data":[{"id":"gpt-x"},{"id":"gpt-y"}]}`
	r := setup(t, Provider{ID: "openai", BaseURL: f.srv.URL}, Provider{ID: "mine", Name: "Mine", BaseURL: "https://example.invalid/v1"})
	ai.SetKey("openai", testKey)
	if _, err := r.e.Models(context.Background(), "openai", false); err != nil {
		t.Fatal(err)
	}
	hits := f.hit("/models")
	list := r.e.ProviderList()
	if f.hit("/models") != hits {
		t.Fatal("ProviderList went to the network")
	}
	by := map[string]ProviderInfo{}
	for _, p := range list {
		by[p.ID] = p
	}
	if o := by["openai"]; !o.Configured || !o.HasKey || fmt.Sprint(o.Models) != "[gpt-x gpt-y]" || o.Fetched == 0 {
		t.Fatalf("openai: %+v", o)
	}
	if m := by["mine"]; !m.Configured || m.HasKey || !m.NeedsKey || m.Models == nil || m.Name != "Mine" {
		t.Fatalf("custom: %+v", m)
	}
	if g := by["groq"]; g.Configured || g.HasKey || g.BaseURL == "" {
		t.Fatalf("preset not offered: %+v", g)
	}
	b, _ := json.Marshal(list)
	if strings.Contains(string(b), testKey) {
		t.Fatal("key in the provider list")
	}
}

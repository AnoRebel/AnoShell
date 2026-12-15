// Package http is the AI sidebar's default engine: plain chat with an
// OpenAI-compatible, Anthropic or Gemini API over HTTPS, streamed as SSE.
// It keeps no process and no timer: one request per turn.
package http

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	nethttp "net/http"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"ano/anod/internal/ai"
)

// Settings is what a turn reads from config (ai.providers, ai.temperature,
// ai.systemPrompt), fetched at each turn.
type Settings struct {
	Providers    []Provider
	Temperature  *float64
	SystemPrompt string
}

type Engine struct {
	Emit     func(ai.Event)
	Settings func() Settings
	Key      func(provider string) (string, error) // ai.Key
	Client   *nethttp.Client
	CacheDir string           // $XDG_CACHE_HOME/anoshell/ai (model lists)
	Now      func() time.Time // injectable for tests
	// IdleTimeout ends a stream that sends nothing this long (default 2 min).
	IdleTimeout time.Duration

	mu    sync.Mutex
	chats map[string]*chat
}

type chat struct {
	model  string // "<providerId>/<modelId>"
	hist   []msg
	cancel context.CancelFunc
	done   chan struct{}
}

// msg is one turn of the history sent to the provider.
type msg struct{ role, text string } // role: user | assistant

func (e *Engine) now() time.Time {
	if e.Now != nil {
		return e.Now()
	}
	return time.Now()
}

// defaultClient waits at most 60 s for a reply to start.
var defaultClient = func() *nethttp.Client {
	tr := nethttp.DefaultTransport.(*nethttp.Transport).Clone()
	tr.ResponseHeaderTimeout = 60 * time.Second
	return &nethttp.Client{Transport: tr}
}()

func (e *Engine) client() *nethttp.Client {
	if e.Client != nil {
		return e.Client
	}
	return defaultClient
}

var errRedirect = errors.New("redirect refused")

// idleBody closes the body when nothing arrives for d (fired says it did).
type idleBody struct {
	io.ReadCloser
	d     time.Duration
	t     *time.Timer
	fired atomic.Bool
}

func newIdleBody(r io.ReadCloser, d time.Duration) *idleBody {
	b := &idleBody{ReadCloser: r, d: d}
	b.t = time.AfterFunc(d, func() { b.fired.Store(true); r.Close() })
	return b
}

func (b *idleBody) Read(p []byte) (int, error) {
	n, err := b.ReadCloser.Read(p)
	if n > 0 && !b.fired.Load() {
		b.t.Reset(b.d)
	}
	return n, err
}

func (b *idleBody) Close() error { b.t.Stop(); return b.ReadCloser.Close() }

func (e *Engine) Start(_ context.Context, c *ai.Chat) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.chats == nil {
		e.chats = map[string]*chat{}
	}
	ch := &chat{model: c.Model}
	for _, m := range c.Messages {
		if (m.Role == "user" || m.Role == "assistant") && m.Content != "" {
			ch.hist = append(ch.hist, msg{m.Role, m.Content})
		}
	}
	e.chats[c.ID] = ch
	return nil
}

func (e *Engine) Send(ctx context.Context, chatID, text string) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	ch := e.chats[chatID]
	if ch == nil {
		return errors.New("chat not started")
	}
	if ch.done != nil {
		return errors.New("a turn is still running")
	}
	ch.hist = append(ch.hist, msg{"user", text})
	tctx, cancel := context.WithCancel(ctx)
	ch.cancel, ch.done = cancel, make(chan struct{})
	t := &turn{e: e, chat: chatID, msgID: newID(), model: ch.model, hist: append([]msg{}, ch.hist...)}
	// end runs before the final state event: once the Manager shows the chat
	// idle, the engine already takes the next Send.
	t.end = func(reply string) {
		cancel()
		e.mu.Lock()
		if reply != "" {
			ch.hist = append(ch.hist, msg{"assistant", reply})
		}
		ch.cancel, ch.done = nil, nil
		e.mu.Unlock()
	}
	go func(done chan struct{}) {
		defer close(done)
		t.run(tctx)
	}(ch.done)
	return nil
}

// Stop cancels the running turn and waits until it has emitted "stopped".
func (e *Engine) Stop(chatID string) error {
	e.mu.Lock()
	ch := e.chats[chatID]
	var done chan struct{}
	if ch != nil && ch.cancel != nil {
		ch.cancel()
		done = ch.done
	}
	e.mu.Unlock()
	if done != nil {
		<-done
	}
	return nil
}

// Fork: the Manager copies its stored history (Messages nil).
func (e *Engine) Fork(string, string) (*ai.Chat, error) { return &ai.Chat{}, nil }

func (e *Engine) Close(chatID string) error {
	e.Stop(chatID)
	e.mu.Lock()
	delete(e.chats, chatID)
	e.mu.Unlock()
	return nil
}

// Stats is the stats event's Data; nil fields are what the provider didn't report.
type Stats struct {
	Model        string   `json:"model"`
	Thinking     *string  `json:"thinking"`
	InTokens     *int     `json:"inTokens"`
	OutTokens    *int     `json:"outTokens"`
	CachedTokens *int     `json:"cachedTokens"`
	TPS          *float64 `json:"tps"`
	TTFTMs       *int64   `json:"ttftMs"`
	Context      *int     `json:"context"`
	ContextLimit *int     `json:"contextLimit"`
	Cost         *float64 `json:"cost"`
}

// turn is one request/response; the API parsers feed it.
type turn struct {
	e            *Engine
	chat, msgID  string
	model        string
	hist         []msg
	end          func(reply string) // engine bookkeeping, before the final state
	start, first time.Time
	content      strings.Builder
	thinking     strings.Builder
	in, out      *int
	cached       *int
	cost         *float64
}

func (t *turn) emit(kind string, data any) {
	t.e.Emit(ai.Event{Chat: t.chat, Kind: kind, MsgID: t.msgID, Data: data})
}

func (t *turn) mark() {
	if t.first.IsZero() {
		t.first = t.e.now()
	}
}

func (t *turn) text(s string) {
	if s == "" {
		return
	}
	t.mark()
	t.content.WriteString(s)
	t.emit(ai.KindDelta, s)
}

func (t *turn) think(s string) {
	if s == "" {
		return
	}
	t.mark()
	t.thinking.WriteString(s)
	t.emit(ai.KindThinking, s)
}

func intp(v int) *int { return &v }

// run streams one reply and emits its events; the reply (partial when
// stopped or failed) goes to t.end before the final state event.
func (t *turn) run(ctx context.Context) {
	t.emit(ai.KindState, ai.StateWorking)
	t.start = t.e.now()
	err := t.stream(ctx)
	reply := t.content.String()
	final := ai.Message{ID: t.msgID, Role: "assistant", Content: reply, Thinking: t.thinking.String(), Model: t.model}
	switch {
	case ctx.Err() != nil: // Stop (or anod shutting down): keep what arrived
		final.State = ai.StateStopped
		t.emit(ai.KindMessage, final)
		t.emitStats()
		t.end(reply)
		t.emit(ai.KindState, ai.StateStopped)
	case err != nil:
		t.emit(ai.KindError, err.Error())
		t.end(reply)
		t.e.Emit(ai.Event{Chat: t.chat, Kind: ai.KindState, Data: ai.StateIdle})
	default:
		t.emit(ai.KindMessage, final)
		t.emitStats()
		t.end(reply)
		t.emit(ai.KindState, ai.StateIdle)
	}
}

func (t *turn) emitStats() {
	end := t.e.now()
	s := Stats{Model: t.model, InTokens: t.in, OutTokens: t.out, CachedTokens: t.cached, Cost: t.cost}
	if !t.first.IsZero() {
		ms := t.first.Sub(t.start).Milliseconds()
		s.TTFTMs = &ms
		if d := end.Sub(t.first).Seconds(); t.out != nil && d > 0 {
			tps := float64(*t.out) / d
			s.TPS = &tps
		}
	}
	if t.in != nil && t.out != nil {
		s.Context = intp(*t.in + *t.out)
	}
	if p, m, ok := strings.Cut(t.model, "/"); ok {
		s.ContextLimit = t.e.contextLimit(p, m)
	}
	t.e.Emit(ai.Event{Chat: t.chat, Kind: ai.KindStats, Data: s})
}

// stream sends the request for the chat's provider and parses the reply.
func (t *turn) stream(ctx context.Context) error {
	pid, model, ok := strings.Cut(t.model, "/")
	if !ok || model == "" {
		return errors.New("No model picked for this chat: add a provider key in Settings → AI, then start a new chat")
	}
	p, ok := t.e.provider(pid)
	if !ok {
		return fmt.Errorf("Provider %q isn't set up in Settings → AI", pid)
	}
	key, err := t.e.key(p)
	if err != nil {
		return err
	}
	set := t.e.settings()
	var api apiKind
	switch p.Type {
	case "openai":
		api = openaiAPI{}
	case "anthropic":
		api = anthropicAPI{}
	case "gemini":
		api = geminiAPI{}
	default:
		return fmt.Errorf("%s: unknown API type %q", p.Name, p.Type)
	}
	body, path := api.request(model, t.hist, set)
	for retry := true; ; retry = false {
		resp, err := t.e.do(ctx, p, key, t.chat, "POST", path, body)
		if err != nil {
			return err
		}
		if resp.StatusCode/100 != 2 {
			herr := httpError(p, resp, key)
			if nb := api.retryBody(resp.StatusCode, herr, body); retry && nb != nil {
				body = nb
				continue
			}
			return herr
		}
		idle := t.e.IdleTimeout
		if idle <= 0 {
			idle = 2 * time.Minute
		}
		rb := newIdleBody(resp.Body, idle)
		defer rb.Close()
		done, err := readSSE(rb, func(event string, data []byte) (bool, error) {
			return api.event(t, event, data)
		})
		switch {
		case rb.fired.Load():
			return fmt.Errorf("%s: the provider stopped sending (nothing for %v)", p.Name, idle)
		case errors.Is(err, bufio.ErrTooLong):
			err = errMalformed
		case err == nil && !done && api.needsEnd():
			err = errMalformed // the stream ended without its end marker
		}
		if err != nil {
			return scrub(fmt.Errorf("%s: %w", p.Name, err), key)
		}
		return nil
	}
}

// apiKind is one of the three wire formats.
type apiKind interface {
	request(model string, hist []msg, set Settings) (body any, path string)
	// event handles one SSE event; done = the stream is complete.
	event(t *turn, event string, data []byte) (done bool, err error)
	// retryBody: a request body to retry once with after a failed request (nil: don't).
	retryBody(status int, err error, body any) any
	// needsEnd: the stream has an end marker; ending without it is an error.
	needsEnd() bool
}

func (e *Engine) settings() Settings {
	if e.Settings == nil {
		return Settings{}
	}
	return e.Settings()
}

func (e *Engine) key(p Provider) (string, error) {
	k := ""
	if e.Key != nil {
		var err error
		if k, err = e.Key(p.ID); err != nil {
			return "", fmt.Errorf("%s: can't read its key", p.Name)
		}
	}
	if k == "" && p.NeedsKey {
		return "", fmt.Errorf("%s has no key: add one in Settings → AI or with /key", p.Name)
	}
	return k, nil
}

// UserAgent names AnoShell to providers (OpenCode Go asks clients to).
const UserAgent = "anoshell-ai/1"

// do sends one request with the provider's auth header. Errors never carry
// the URL, headers or body. session (the chat id) goes to OpenCode as
// x-opencode-session, the stable per-conversation id it routes and caches by.
func (e *Engine) do(ctx context.Context, p Provider, key, session, method, path string, body any) (*nethttp.Response, error) {
	var rd io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return nil, err
		}
		rd = bytes.NewReader(b)
	}
	req, err := nethttp.NewRequestWithContext(ctx, method, strings.TrimRight(p.BaseURL, "/")+path, rd)
	if err != nil {
		return nil, fmt.Errorf("%s: bad base URL", p.Name)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("User-Agent", UserAgent)
	if h := req.URL.Hostname(); session != "" && (h == "opencode.ai" || strings.HasSuffix(h, ".opencode.ai")) {
		req.Header.Set("x-opencode-session", session)
	}
	c := *e.client()
	if key != "" {
		if req.URL.Scheme != "https" && !isLocal(p.BaseURL) {
			return nil, fmt.Errorf("%s: its base URL isn't https; AnoShell won't send your key over plain http", p.Name)
		}
		c.CheckRedirect = func(*nethttp.Request, []*nethttp.Request) error { return errRedirect }
		switch p.Type {
		case "anthropic":
			req.Header.Set("x-api-key", key)
		case "gemini":
			req.Header.Set("x-goog-api-key", key) // never ?key= in the URL
		default:
			req.Header.Set("Authorization", "Bearer "+key)
		}
	}
	if p.Type == "anthropic" {
		req.Header.Set("anthropic-version", "2023-06-01")
	}
	resp, err := c.Do(req)
	if errors.Is(err, errRedirect) {
		return nil, fmt.Errorf("%s: the provider redirected the request; AnoShell doesn't follow redirects with your key (check the base URL)", p.Name)
	}
	if err != nil {
		var uerr *url.Error
		if errors.As(err, &uerr) { // url.Error carries the URL: drop it
			err = uerr.Err
		}
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, scrub(fmt.Errorf("%s: can't reach the provider: %v", p.Name, err), key)
	}
	return resp, nil
}

// httpError is "<Provider>: <status>: <the provider's own message>".
func httpError(p Provider, resp *nethttp.Response, key string) error {
	defer resp.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
	msg := providerMessage(b)
	if msg == "" {
		msg = "no details"
	}
	return scrub(fmt.Errorf("%s: %s: %s", p.Name, resp.Status, msg), key)
}

// providerMessage digs the message out of {"error":{"message"}} or
// {"error":"..."} (all three APIs and Ollama use one of these).
func providerMessage(b []byte) string {
	var v struct {
		Error   json.RawMessage `json:"error"`
		Message string          `json:"message"`
	}
	if json.Unmarshal(b, &v) != nil {
		return ""
	}
	var s string
	if json.Unmarshal(v.Error, &s) == nil {
		return s
	}
	var o struct {
		Message string `json:"message"`
	}
	if json.Unmarshal(v.Error, &o) == nil && o.Message != "" {
		return o.Message
	}
	return v.Message
}

func scrub(err error, key string) error {
	if key == "" || !strings.Contains(err.Error(), key) {
		return err
	}
	return errors.New(strings.ReplaceAll(err.Error(), key, "[redacted]"))
}

var errMalformed = errors.New("the reply broke off (malformed data from the provider)")

// readSSE calls f per event (data lines joined) until f says done or the
// body ends; done reports whether f said so.
func readSSE(r io.Reader, f func(event string, data []byte) (bool, error)) (bool, error) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 64<<10), 8<<20)
	var event string
	var data []byte
	for sc.Scan() {
		line := strings.TrimRight(sc.Text(), "\r")
		if line == "" {
			if len(data) > 0 {
				done, err := f(event, data)
				if err != nil || done {
					return done, err
				}
			}
			event, data = "", nil
			continue
		}
		field, val, _ := strings.Cut(line, ":")
		val = strings.TrimPrefix(val, " ")
		switch field {
		case "event":
			event = val
		case "data":
			if data != nil {
				data = append(data, '\n')
			}
			data = append(data, val...)
		}
	}
	if err := sc.Err(); err != nil {
		return false, err
	}
	if len(data) > 0 {
		return f(event, data)
	}
	return false, nil
}

// decode parses one event's JSON; failure is a malformed stream.
func decode(data []byte, v any) error {
	if json.Unmarshal(data, v) != nil {
		return errMalformed
	}
	return nil
}

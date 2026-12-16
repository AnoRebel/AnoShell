package http

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

// Provider is one entry of ai.providers (never a key) or a preset.
type Provider struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Type     string `json:"type"` // openai (compatible) | anthropic | gemini
	BaseURL  string `json:"baseUrl"`
	NeedsKey bool   `json:"needsKey"`
}

// ProviderPresets are offered when adding a provider (base URL pre-filled).
func ProviderPresets() []Provider {
	return []Provider{
		{"openai", "OpenAI", "openai", "https://api.openai.com/v1", true},
		{"anthropic", "Anthropic", "anthropic", "https://api.anthropic.com", true},
		{"gemini", "Gemini", "gemini", "https://generativelanguage.googleapis.com", true},
		{"openrouter", "OpenRouter", "openai", "https://openrouter.ai/api/v1", true},
		{"groq", "Groq", "openai", "https://api.groq.com/openai/v1", true},
		{"mistral", "Mistral", "openai", "https://api.mistral.ai/v1", true},
		{"deepseek", "DeepSeek", "openai", "https://api.deepseek.com/v1", true},
		{"xai", "xAI", "openai", "https://api.x.ai/v1", true},
		// OpenCode Go serves every model on both APIs; two entries because the
		// Anthropic-style path (/v1/messages) hangs off a different base.
		{"opencode-go", "OpenCode Go", "openai", "https://opencode.ai/zen/go/v1", true},
		{"opencode-go-anthropic", "OpenCode Go (Anthropic)", "anthropic", "https://opencode.ai/zen/go", true},
		{"ollama", "Ollama", "openai", "http://localhost:11434/v1", false},
		{"lmstudio", "LM Studio", "openai", "http://localhost:1234/v1", false},
	}
}

func isLocal(base string) bool {
	u, err := url.Parse(base)
	if err != nil {
		return false
	}
	h := u.Hostname()
	ip := net.ParseIP(h)
	return h == "localhost" || (ip != nil && ip.IsLoopback())
}

// Providers: the configured ones (blanks filled from the preset of the same
// id), then the presets not configured, so a migrated key works before
// Settings lists its provider.
func (e *Engine) Providers() []Provider {
	presets := ProviderPresets()
	byID := map[string]Provider{}
	for _, p := range presets {
		byID[p.ID] = p
	}
	var out []Provider
	seen := map[string]bool{}
	for _, c := range e.settings().Providers {
		if c.ID == "" || seen[c.ID] {
			continue
		}
		p, preset := byID[c.ID]
		if c.Name != "" {
			p.Name = c.Name
		}
		if c.Type != "" {
			p.Type = c.Type
		}
		if c.BaseURL != "" {
			p.BaseURL = c.BaseURL
		}
		p.ID = c.ID
		if p.Name == "" {
			p.Name = c.ID
		}
		if !preset {
			// a custom server over plain http (LAN Ollama, LM Studio…) is keyless:
			// a key never goes over http anyway
			p.NeedsKey = strings.HasPrefix(p.BaseURL, "https://") && !isLocal(p.BaseURL)
		}
		seen[p.ID] = true
		out = append(out, p)
	}
	for _, p := range presets {
		if !seen[p.ID] {
			out = append(out, p)
		}
	}
	return out
}

// ProviderInfo is one row of Settings' provider list (ai.providers). Never a key.
type ProviderInfo struct {
	Provider
	Configured bool     `json:"configured"` // listed in ai.providers (else an unused preset)
	HasKey     bool     `json:"hasKey"`     // usable: a key is set, or none is needed
	Models     []string `json:"models"`     // the cached model list (local servers: never cached)
	Fetched    int64    `json:"fetched"`    // when that list was fetched (unix s; 0 = none)
}

// ProviderList is every provider (configured, then the other presets) with
// its key state and cached model list. It never goes to the network.
func (e *Engine) ProviderList() []ProviderInfo {
	conf := map[string]bool{}
	for _, c := range e.settings().Providers {
		conf[c.ID] = true
	}
	out := []ProviderInfo{}
	for _, p := range e.Providers() {
		i := ProviderInfo{Provider: p, Configured: conf[p.ID], HasKey: e.hasKey(p), Models: []string{}}
		if c, ok := e.readCache(p.ID); ok {
			i.Fetched = c.Fetched
			for _, m := range c.Models {
				i.Models = append(i.Models, m.ID)
			}
		}
		out = append(out, i)
	}
	return out
}

func (e *Engine) provider(id string) (Provider, bool) {
	for _, p := range e.Providers() {
		if p.ID == id {
			return p, true
		}
	}
	return Provider{}, false
}

// hasKey: the provider can be used without asking for a key.
func (e *Engine) hasKey(p Provider) bool {
	if !p.NeedsKey || e.Key == nil {
		return !p.NeedsKey
	}
	k, err := e.Key(p.ID)
	return err == nil && k != ""
}

// ModelTTL is how long a provider's model list is cached.
const ModelTTL = 24 * time.Hour

type modelInfo struct {
	ID           string `json:"id"`
	ContextLimit *int   `json:"contextLimit,omitempty"`
}

type modelCache struct {
	Fetched int64       `json:"fetched"` // unix s
	Models  []modelInfo `json:"models"`
}

func (e *Engine) cachePath(pid string) string {
	return filepath.Join(e.CacheDir, "models-"+pid+".json")
}

func (e *Engine) readCache(pid string) (modelCache, bool) {
	var c modelCache
	b, err := os.ReadFile(e.cachePath(pid))
	if err != nil || json.Unmarshal(b, &c) != nil {
		return c, false
	}
	return c, true
}

// models returns a provider's model list: from the 24 h cache unless refresh;
// local (keyless) servers are always asked, with a 1 s timeout, never cached
// (that's how a running Ollama/LM Studio is detected).
func (e *Engine) models(ctx context.Context, p Provider, refresh bool) ([]modelInfo, error) {
	local := !p.NeedsKey
	if !local && !refresh {
		if c, ok := e.readCache(p.ID); ok && e.now().Sub(time.Unix(c.Fetched, 0)) < ModelTTL {
			return c.Models, nil
		}
	}
	key, err := e.key(p)
	if err != nil {
		return nil, err
	}
	timeout := 15 * time.Second
	if local {
		timeout = time.Second
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	var path string
	switch p.Type {
	case "anthropic":
		path = "/v1/models?limit=1000"
	case "gemini":
		path = "/v1beta/models?pageSize=1000"
	default:
		path = "/models"
	}
	// ponytail: first page only (1000 models); follow next-page tokens if a provider ever lists more.
	resp, err := e.do(ctx, p, key, "", "GET", path, nil)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, fmt.Errorf("%s isn't answering", p.Name)
		}
		return nil, err
	}
	if resp.StatusCode/100 != 2 {
		return nil, httpError(p, resp, key)
	}
	defer resp.Body.Close()
	b, err := io.ReadAll(io.LimitReader(resp.Body, 32<<20))
	if err != nil {
		return nil, fmt.Errorf("%s: the model list broke off", p.Name)
	}
	list, err := parseModels(p.Type, b)
	if err != nil {
		return nil, fmt.Errorf("%s: %v", p.Name, err)
	}
	if !local {
		c := modelCache{Fetched: e.now().Unix(), Models: list}
		if b, err := json.Marshal(c); err == nil && os.MkdirAll(e.CacheDir, 0o700) == nil {
			tmp := e.cachePath(p.ID) + ".tmp"
			if os.WriteFile(tmp, b, 0o600) == nil {
				os.Rename(tmp, e.cachePath(p.ID))
			}
		}
	}
	return list, nil
}

// notChat drops the obvious non-chat models OpenAI-style lists mix in.
// ponytail: name heuristic; the user can still type any id.
var notChat = regexp.MustCompile(`(?i)embed|whisper|tts|dall-e|moderation|davinci|babbage|transcribe|realtime|image|audio|rerank`)

func parseModels(typ string, b []byte) ([]modelInfo, error) {
	var out []modelInfo
	switch typ {
	case "gemini":
		var v struct {
			Models []struct {
				Name             string   `json:"name"`
				InputTokenLimit  int      `json:"inputTokenLimit"`
				SupportedMethods []string `json:"supportedGenerationMethods"`
			} `json:"models"`
		}
		if json.Unmarshal(b, &v) != nil {
			return nil, errors.New("unreadable model list")
		}
		for _, m := range v.Models {
			if !slices.Contains(m.SupportedMethods, "generateContent") {
				continue
			}
			mi := modelInfo{ID: strings.TrimPrefix(m.Name, "models/")}
			if m.InputTokenLimit > 0 {
				mi.ContextLimit = intp(m.InputTokenLimit)
			}
			out = append(out, mi)
		}
	default: // openai-compatible and anthropic: {data:[{id, context_length?, max_input_tokens?}]}
		var v struct {
			Data []struct {
				ID             string `json:"id"`
				ContextLength  int    `json:"context_length"`   // OpenRouter, Groq
				MaxInputTokens int    `json:"max_input_tokens"` // Anthropic
			} `json:"data"`
		}
		if json.Unmarshal(b, &v) != nil {
			return nil, errors.New("unreadable model list")
		}
		for _, m := range v.Data {
			if m.ID == "" || (typ == "openai" && notChat.MatchString(m.ID)) {
				continue
			}
			mi := modelInfo{ID: m.ID}
			if n := max(m.ContextLength, m.MaxInputTokens); n > 0 {
				mi.ContextLimit = intp(n)
			}
			out = append(out, mi)
		}
	}
	return out, nil
}

// contextLimit from the cached list (nil when not cached or not reported).
func (e *Engine) contextLimit(pid, model string) *int {
	c, _ := e.readCache(pid)
	for _, m := range c.Models {
		if m.ID == model {
			return m.ContextLimit
		}
	}
	return nil
}

// Models lists "<providerId>/<modelId>" for one provider, or ("") for every
// provider that has a key plus local servers that answer (their errors skipped).
func (e *Engine) Models(ctx context.Context, provider string, refresh bool) ([]string, error) {
	out := []string{}
	if provider != "" {
		p, ok := e.provider(provider)
		if !ok {
			return nil, errors.New("no such provider")
		}
		list, err := e.models(ctx, p, refresh)
		if err != nil {
			return nil, err
		}
		for _, m := range list {
			out = append(out, p.ID+"/"+m.ID)
		}
		return out, nil
	}
	for _, p := range e.Providers() {
		if !e.hasKey(p) {
			continue
		}
		list, _ := e.models(ctx, p, refresh)
		for _, m := range list {
			out = append(out, p.ID+"/"+m.ID)
		}
	}
	return out, nil
}

// PickModel keeps want when it is "<providerId>/<modelId>" of a provider that
// can be used (key set, or keyless); otherwise the first model of the first
// provider with a key, then of the first local server that answers. The note
// says what was picked and why.
func (e *Engine) PickModel(ctx context.Context, want string) (string, string) {
	why := "No default model is set"
	if pid, m, ok := strings.Cut(want, "/"); want != "" && (!ok || m == "") {
		why = fmt.Sprintf("The default model %q isn't \"provider/model\"", want)
	} else if ok {
		p, found := e.provider(pid)
		switch {
		case !found:
			why = fmt.Sprintf("The default model's provider %q isn't set up", pid)
		case !e.hasKey(p):
			why = fmt.Sprintf("%s (default model %q) has no key", p.Name, want)
		default:
			return want, ""
		}
	}
	for _, pass := range []bool{true, false} { // keyed providers first, then local servers
		for _, p := range e.Providers() {
			if p.NeedsKey != pass || !e.hasKey(p) {
				continue
			}
			pctx, cancel := context.WithTimeout(ctx, 5*time.Second) // ai.new waits on this
			list, err := e.models(pctx, p, false)
			cancel()
			if err != nil { // unreachable now: a stale list still names a model
				c, _ := e.readCache(p.ID)
				list = c.Models
			}
			if len(list) > 0 {
				picked := p.ID + "/" + list[0].ID
				return picked, note(want, fmt.Sprintf("%s; using %s.", why, picked))
			}
		}
	}
	return "", note(want, why+", and no provider with a key or local server (Ollama, LM Studio) answered: add a key in Settings → Services → AI.")
}

// note: only a model the user asked for (configured or requested) that
// couldn't be used is worth a note; an automatic pick is shown quietly.
func note(want, s string) string {
	if want == "" {
		return ""
	}
	return s
}

func newID() string {
	b := make([]byte, 8)
	rand.Read(b)
	return hex.EncodeToString(b)
}

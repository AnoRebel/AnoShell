// Package quote serves the Quote piece's joke: one HTTP GET to icanhazdadjoke.com
// (text/plain, a generic User-Agent, nothing about the user), at most one fetch
// every 10 minutes, kept in $XDG_CACHE_HOME/anoshell/quote.json so the last one
// shows offline and after a restart.
package quote

import (
	"encoding/json"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

const (
	DefaultURL  = "https://icanhazdadjoke.com/"
	minInterval = 10 * time.Minute // between fetches
	forceAfter  = 30 * time.Second // a click ("another") is honoured after this
)

type Service struct {
	URL    string
	Path   string
	Client *http.Client
	Now    func() time.Time
	mu     sync.Mutex
	// lastAttempt: when a fetch was last tried, kept in memory so a failing site is asked at the same
	// pace as a working one (10 min, 30 s for a click) instead of on every call.
	lastAttempt time.Time
}

// Result is quote.next's reply. Cached: the text came from the cache, not a fetch;
// Offline: a fetch was due and failed (Text is then the last joke, "" if none).
type Result struct {
	Text      string `json:"text"`
	FetchedAt int64  `json:"fetchedAt"` // unix ms of the fetch Text came from
	Cached    bool   `json:"cached"`
	Offline   bool   `json:"offline"`
}

// New: the real site, cache under cacheDir/anoshell, 10 s timeout.
func New(cacheDir string) *Service {
	return &Service{URL: DefaultURL, Path: filepath.Join(cacheDir, "anoshell", "quote.json"),
		Client: &http.Client{Timeout: 10 * time.Second}, Now: time.Now}
}

func (s *Service) Next(force bool) Result {
	s.mu.Lock()
	defer s.mu.Unlock()
	var last Result
	if b, err := os.ReadFile(s.Path); err == nil {
		json.Unmarshal(b, &last)
	}
	now := s.Now()
	if last.Text != "" {
		age := now.Sub(time.UnixMilli(last.FetchedAt))
		if age < minInterval && !(force && age >= forceAfter) {
			last.Cached = true
			return last
		}
	}
	if since := now.Sub(s.lastAttempt); !s.lastAttempt.IsZero() && since < minInterval && !(force && since >= forceAfter) {
		last.Cached, last.Offline = last.Text != "", true
		return last
	}
	s.lastAttempt = now
	text, err := s.fetch()
	if err != nil {
		last.Cached, last.Offline = last.Text != "", true
		return last
	}
	res := Result{Text: text, FetchedAt: now.UnixMilli()}
	if err := os.MkdirAll(filepath.Dir(s.Path), 0o700); err == nil {
		b, _ := json.Marshal(res)
		os.WriteFile(s.Path, b, 0o600)
	}
	return res
}

func (s *Service) fetch() (string, error) {
	req, err := http.NewRequest(http.MethodGet, s.URL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Accept", "text/plain")
	req.Header.Set("User-Agent", "AnoShell-quote")
	resp, err := s.Client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", io.ErrUnexpectedEOF
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, 4096))
	if err != nil {
		return "", err
	}
	text := strings.TrimSpace(string(b))
	if text == "" {
		return "", io.ErrUnexpectedEOF
	}
	return text, nil
}

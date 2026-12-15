package quote

import (
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
)

func setup(t *testing.T, handler func(n int32, w http.ResponseWriter, r *http.Request)) (*Service, *atomic.Int32, *time.Time) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Accept") != "text/plain" || r.Header.Get("User-Agent") != "AnoShell-quote" {
			t.Errorf("headers: %v", r.Header)
		}
		handler(hits.Add(1), w, r)
	}))
	t.Cleanup(srv.Close)
	now := time.Unix(1_700_000_000, 0)
	return &Service{URL: srv.URL, Path: filepath.Join(t.TempDir(), "anoshell", "quote.json"), Client: srv.Client(), Now: func() time.Time { return now }}, &hits, &now
}

func joke(n int32, w http.ResponseWriter, _ *http.Request) {
	w.Write([]byte("joke " + string(rune('0'+n)) + "\n"))
}

func TestRateLimitAndForce(t *testing.T) {
	s, hits, now := setup(t, joke)
	if r := s.Next(false); r.Text != "joke 1" || r.Cached || r.Offline {
		t.Fatalf("first %+v", r)
	}
	*now = now.Add(5 * time.Minute) // inside the 10 minutes: cached, even for a click under 30 s
	if r := s.Next(false); r.Text != "joke 1" || !r.Cached {
		t.Fatalf("within interval %+v", r)
	}
	*now = now.Add(-4*time.Minute - 45*time.Second) // 15 s after the fetch
	if r := s.Next(true); r.Text != "joke 1" || !r.Cached || hits.Load() != 1 {
		t.Fatalf("forced under 30 s %+v hits %d", r, hits.Load())
	}
	*now = now.Add(30 * time.Second)
	if r := s.Next(true); r.Text != "joke 2" || r.Cached {
		t.Fatalf("forced after 30 s %+v", r)
	}
	*now = now.Add(9 * time.Minute)
	if r := s.Next(false); r.Text != "joke 2" || !r.Cached || hits.Load() != 2 {
		t.Fatalf("9 minutes after a fetch is still cached: %+v", r)
	}
	*now = now.Add(2 * time.Minute) // 10+ minutes since the last fetch
	if r := s.Next(false); r.Text != "joke 3" || r.Cached {
		t.Fatalf("after 10 min %+v", r)
	}
}

func TestOfflineKeepsLastAndCacheSurvivesRestart(t *testing.T) {
	fail := false
	s, _, now := setup(t, func(n int32, w http.ResponseWriter, r *http.Request) {
		if fail {
			http.Error(w, "down", http.StatusBadGateway)
			return
		}
		joke(n, w, r)
	})
	if r := s.Next(false); r.Text != "joke 1" {
		t.Fatalf("%+v", r)
	}
	fail = true
	*now = now.Add(time.Hour)
	if r := s.Next(false); r.Text != "joke 1" || !r.Offline || !r.Cached {
		t.Fatalf("offline should return the last joke: %+v", r)
	}
	// A new service (anod restarted) reads the same file.
	s2 := &Service{URL: "http://127.0.0.1:1", Path: s.Path, Client: &http.Client{Timeout: time.Second}, Now: s.Now}
	if r := s2.Next(false); r.Text != "joke 1" || !r.Offline {
		t.Fatalf("restart %+v", r)
	}
}

func TestOfflineWithNoCacheAndEmptyBody(t *testing.T) {
	s, _, _ := setup(t, func(_ int32, w http.ResponseWriter, _ *http.Request) { w.Write([]byte("  \n")) })
	if r := s.Next(false); r.Text != "" || !r.Offline {
		t.Fatalf("empty body %+v", r)
	}
}

func TestFailedAttemptsAreRateLimitedToo(t *testing.T) {
	s, hits, now := setup(t, func(_ int32, w http.ResponseWriter, _ *http.Request) { http.Error(w, "down", http.StatusBadGateway) })
	s.Next(false)
	s.Next(false)
	*now = now.Add(20 * time.Second)
	s.Next(true) // a click too soon after the attempt
	if hits.Load() != 1 {
		t.Fatalf("a failing site was asked %d times within 30 s", hits.Load())
	}
	*now = now.Add(15 * time.Second)
	s.Next(true) // 35 s: a click is honoured
	if hits.Load() != 2 {
		t.Fatalf("a click after 30 s should ask again: %d", hits.Load())
	}
	*now = now.Add(11 * time.Minute)
	s.Next(false)
	if hits.Load() != 3 {
		t.Fatalf("after 10 minutes it asks again: %d", hits.Load())
	}
}

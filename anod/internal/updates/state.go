package updates

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// State is what outlives a check or an update, in
// $XDG_STATE_HOME/anoshell/updates.json: anod's last fetch and notification,
// a rebuild that still has to happen, and what the last update still needs
// (a restart, logging out), so Settings shows it after the reload the
// update itself causes.
type State struct {
	Checked  int64   `json:"checked"`           // unix seconds of the last fetch
	Notified string  `json:"notified"`          // channel:sha of the last notification
	Rebuild  string  `json:"rebuild,omitempty"` // HEAD whose anod rebuild hasn't succeeded yet
	Pending  *Result `json:"pending,omitempty"` // the last update, with the actions it still needs
}

var stateMu sync.Mutex // Load-modify-Save from anod's handlers and the daily loop

// StatePath is where State lives.
func StatePath() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "state")
	}
	return filepath.Join(d, "anoshell", "updates.json")
}

// LoadState reads the state (empty when missing or unreadable).
func LoadState() State {
	var s State
	if b, err := os.ReadFile(StatePath()); err == nil {
		json.Unmarshal(b, &s)
	}
	return s
}

// Save writes the state.
func (s State) Save() error {
	b, _ := json.Marshal(s)
	path := StatePath()
	os.MkdirAll(filepath.Dir(path), 0o700)
	// Temp file + rename: a reader never sees half-written JSON, a crash never empties it.
	f, err := os.CreateTemp(filepath.Dir(path), "."+filepath.Base(path)+".tmp-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err := f.Write(b); err != nil {
		f.Close()
		return err
	}
	if err := f.Chmod(0o600); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

// UpdateState applies f to the stored state and saves it.
func UpdateState(f func(*State)) State {
	stateMu.Lock()
	defer stateMu.Unlock()
	s := LoadState()
	f(&s)
	s.Save()
	return s
}

// Settle drops the pending actions that have happened: a restart, once an
// anod started after the update is running; everything, once the session
// is another one than the update's (logged out and back in).
func (s *State) Settle(anodStarted time.Time, session string) {
	p := s.Pending
	if p == nil {
		return
	}
	if p.Session != "" && session != "" && p.Session != session {
		s.Pending = nil
		return
	}
	var keep []Action
	for _, a := range p.Actions {
		if a.Kind == "restart" && anodStarted.Unix() > p.At {
			continue
		}
		keep = append(keep, a)
	}
	p.Actions = keep
	if len(keep) == 0 {
		s.Pending = nil
	}
}

// outstanding is what of an update's actions still needs the user: a
// restart or logging out (the reload and the compositor reload happen by
// themselves).
func outstanding(as []Action) []Action {
	var out []Action
	for _, a := range as {
		if a.Kind == "restart" || a.Kind == "logout" {
			out = append(out, a)
		}
	}
	return out
}

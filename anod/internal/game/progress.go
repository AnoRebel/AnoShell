// SPDX-License-Identifier: GPL-3.0-or-later

// Package game is the progress engine behind the lock screen and power menu
// game layer: XP, levels, ranks, a daily streak and trophies, saved in its own
// JSON file. The trophies, ranks and unlock bonus rules are derived from
// dhrruvsharma's services/LockStats.qml (GPL-3.0).
package game

import (
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"math"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const (
	activeXPPerHour = 60
	minLockedForXP  = 5 * time.Minute
	maxPaidPerDay   = 8
	streakSeconds   = 30 * 60
	trophyXP        = 40
)

// State is the saved progress plus the derived fields (Level, Rank, NextLevelXP).
type State struct {
	XP            int      `json:"xp"`
	Level         int      `json:"level"`
	Rank          string   `json:"rank"`
	NextLevelXP   int      `json:"nextLevelXP"`
	Streak        int      `json:"streak"`
	BestStreak    int      `json:"bestStreak"`
	Unlocks       int      `json:"unlocks"`
	ActiveSeconds int      `json:"activeSeconds"`
	Todos         int      `json:"todos"`
	Focus         int      `json:"focus"`
	Updates       int      `json:"updates"`
	FlawlessRun   int      `json:"flawlessRun"`
	BestKPS       float64  `json:"bestKps"`
	Trophies      []Trophy `json:"trophies"`
	BootID        string   `json:"bootId"`
	PacmanOffset  int64    `json:"pacmanOffset"`

	Day         string         `json:"day"`        // local day AddActive last counted
	DaySeconds  int            `json:"daySeconds"` // active seconds on Day
	StreakDay   string         `json:"streakDay"`  // last day that reached 30 min
	BonusDay    string         `json:"bonusDay"`   // last day the daily unlock bonus was paid
	XPRemainder float64        `json:"xpRemainder"`
	PaidDay     string         `json:"paidDay"`   // day PaidCount refers to
	PaidCount   int            `json:"paidCount"` // unlocks that paid XP on PaidDay
	EventDay    string         `json:"eventDay"`  // day EventPaid refers to
	EventPaid   map[string]int `json:"eventPaid"` // events that paid XP on EventDay, by kind
}

// Attempt describes one successful unlock.
type Attempt struct {
	LockedAt    time.Time `json:"lockedAt"`
	UnlockedAt  time.Time `json:"unlockedAt"`
	Failures    int       `json:"failures"`
	Corrections int       `json:"corrections"`
	TypeMs      int       `json:"typeMs"`
	Length      int       `json:"length"`
	LivesLeft   int       `json:"livesLeft"` // informational: anod sets it to MaxLives − Failures
	MaxLives    int       `json:"maxLives"`
}

type RewardLine struct {
	Label string `json:"label"`
	XP    int    `json:"xp"`
}

type Reward struct {
	XP          int          `json:"xp"`
	Lines       []RewardLine `json:"lines"`
	LevelUp     bool         `json:"levelUp"`
	NewTrophies []Trophy     `json:"newTrophies"`
}

// Store reads and writes one progress file. Now defaults to time.Now.
type Store struct {
	Path string
	Now  func() time.Time
	mu   sync.Mutex
}

// XPForLevel is where level starts: 50·L·(L−1).
func XPForLevel(level int) int { return 50 * level * (level - 1) }

func LevelFor(xp int) int {
	if xp < 0 {
		xp = 0
	}
	l := int((1 + math.Sqrt(1+0.08*float64(xp))) / 2)
	// guard float rounding at exact boundaries
	for XPForLevel(l+1) <= xp {
		l++
	}
	for l > 1 && XPForLevel(l) > xp {
		l--
	}
	return max(l, 1)
}

func (s *Store) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

func dayKey(t time.Time) string { return t.Format("2006-01-02") }

func yesterdayKey(t time.Time) string { return dayKey(t.AddDate(0, 0, -1)) }

func (st *State) derive() {
	st.Level = LevelFor(st.XP)
	st.Rank = RankFor(st.Level)
	st.NextLevelXP = XPForLevel(st.Level + 1)
	if st.Trophies == nil {
		st.Trophies = []Trophy{}
	}
}

// Has reports whether the trophy id is earned.
func (st *State) Has(id string) bool { return st.has(id) }

func (st *State) has(id string) bool {
	for _, t := range st.Trophies {
		if t.ID == id {
			return true
		}
	}
	return false
}

// earn adds every trophy in cond that is true and not yet owned, in Defs order.
func (st *State) earn(now time.Time, cond map[string]bool) []Trophy {
	var got []Trophy
	for _, d := range Defs {
		if cond[d.ID] && !st.has(d.ID) {
			d.EarnedAt = now.Format(time.RFC3339)
			st.Trophies = append(st.Trophies, d)
			got = append(got, d)
		}
	}
	return got
}

// progressTrophies are the ones that follow from totals rather than one event.
func (st *State) progressTrophies() map[string]bool {
	return map[string]bool{
		"on_fire": st.Streak >= 7, "unstoppable": st.Streak >= 30,
		"centurion": st.Unlocks >= 100, "gatekeeper": st.Unlocks >= 1000,
		"double_digits": st.Level >= 10, "veteran": st.Level >= 25, "legend": st.Level >= 50,
		"hundred_hours": st.ActiveSeconds >= 100*3600, "focus_50": st.Focus >= 50,
	}
}

func merge(a, b map[string]bool) map[string]bool {
	if a == nil {
		a = map[string]bool{}
	}
	for k, v := range b {
		if v {
			a[k] = true
		}
	}
	return a
}

// awardTrophies books trophy XP (unless noXP) and returns the new trophies.
func (st *State) awardTrophies(now time.Time, cond map[string]bool, noXP bool) []Trophy {
	got := st.earn(now, merge(cond, st.progressTrophies()))
	if !noXP {
		st.XP += len(got) * trophyXP
	}
	st.derive()
	// a trophy's XP can lift the level into another level trophy
	if more := st.earn(now, st.progressTrophies()); len(more) > 0 {
		if !noXP {
			st.XP += len(more) * trophyXP
		}
		st.derive()
		got = append(got, more...)
	}
	return got
}

// usable parses a progress file: valid JSON holding a non-empty object (a file of
// `null` or `{}` is as good as lost, and must not pass for a save).
func usable(b []byte, st *State) bool {
	var m map[string]json.RawMessage
	if json.Unmarshal(b, &m) != nil || len(m) == 0 {
		return false
	}
	return json.Unmarshal(b, st) == nil
}

// load reads the file, falling back to Path+".bak" if it is missing or corrupt
// (a corrupt one is kept as Path+".corrupt"). Both falling back and starting
// fresh over a lost file are logged; only a first run (neither file) is quiet.
func (s *Store) load() (State, error) {
	var st State
	b, err := os.ReadFile(s.Path)
	corrupt := false
	if err == nil && !usable(b, &st) {
		st, corrupt = State{}, true
		os.Rename(s.Path, s.Path+".corrupt") // keep it for inspection
		err = os.ErrNotExist
	}
	if errors.Is(err, os.ErrNotExist) {
		// missing or corrupt: the last good save, else a fresh start
		bb, e := os.ReadFile(s.Path + ".bak")
		switch {
		case e == nil && usable(bb, &st):
			log.Printf("game: %s %s; using %s.bak", s.Path, map[bool]string{true: "is corrupt (kept as .corrupt)", false: "is missing"}[corrupt], s.Path)
		case e == nil || corrupt:
			st = State{}
			log.Printf("game: %s is unreadable and has no usable .bak; starting fresh", s.Path)
		default:
			st = State{} // first run
		}
	} else if err != nil {
		return st, err
	}
	// A streak only lives if the last qualifying day was today or yesterday.
	now := s.now()
	if st.StreakDay != dayKey(now) && st.StreakDay != yesterdayKey(now) && st.StreakDay < dayKey(now) {
		st.Streak = 0
	}
	st.derive()
	return st, nil
}

func (s *Store) Load() (State, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.load()
}

// atomicWrite writes via a temp file and a rename; with sync it fsyncs first. Only the
// daily .bak is synced: an fsync can take hundreds of ms on a busy disk, and game.unlock
// answers within 300 ms; ext4 and btrfs already flush a file replaced by rename.
func atomicWrite(path string, b []byte, sync bool) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp := path + ".tmp"
	f, err := os.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	_, err = f.Write(b)
	if err == nil && sync {
		err = f.Sync() // on disk before the rename, so a power cut can't leave it empty
	}
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(tmp)
		return err
	}
	return os.Rename(tmp, path)
}

// bakEvery is how often the previous good file is copied to Path+".bak".
const bakEvery = 24 * time.Hour

// save writes atomically, first keeping the previous good file as Path+".bak"
// when the .bak is missing, unusable or a day old (so a bad save can't roll it
// over within the day).
func (s *Store) save(st State) error {
	var tmp State
	if old, err := os.ReadFile(s.Path); err == nil && usable(old, &tmp) {
		bak := s.Path + ".bak"
		fi, err := os.Stat(bak)
		stale := err != nil || time.Since(fi.ModTime()) >= bakEvery // wall time, as the file's
		if !stale {
			if bb, err := os.ReadFile(bak); err != nil || !usable(bb, &tmp) {
				stale = true
			}
		}
		if stale {
			if err := atomicWrite(bak, old, true); err != nil {
				return err
			}
		}
	}
	b, err := json.MarshalIndent(st, "", "  ")
	if err != nil {
		return err
	}
	return atomicWrite(s.Path, b, false)
}

// AddActive records seconds of active use: XP, the day's total and the streak.
func (s *Store) AddActive(seconds int) (State, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.load()
	if err != nil || seconds <= 0 {
		return st, err
	}
	now := s.now()
	today := dayKey(now)
	// A clock that moved backwards keeps counting on the stored day.
	if st.Day == "" || today > st.Day {
		st.Day, st.DaySeconds = today, 0
	}
	st.DaySeconds += seconds
	st.ActiveSeconds += seconds
	st.XPRemainder += float64(seconds) * activeXPPerHour / 3600
	whole := int(st.XPRemainder)
	st.XP += whole
	st.XPRemainder -= float64(whole)
	if st.DaySeconds >= streakSeconds && st.StreakDay < st.Day {
		if st.StreakDay == yesterdayKey(mustDay(st.Day, now)) {
			st.Streak++
		} else {
			st.Streak = 1
		}
		st.StreakDay = st.Day
		st.BestStreak = max(st.BestStreak, st.Streak)
	}
	st.derive()
	st.awardTrophies(now, nil, false)
	return st, s.save(st)
}

func mustDay(key string, fallback time.Time) time.Time {
	t, err := time.ParseInLocation("2006-01-02", key, fallback.Location())
	if err != nil {
		return fallback
	}
	return t
}

// Unlock books one successful unlock. XP only flows when the session was
// locked for at least 5 minutes; trophy counts always do.
func (s *Store) Unlock(a Attempt) (Reward, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.load()
	if err != nil {
		return Reward{}, err
	}
	before := st.Level
	at := a.UnlockedAt
	if at.IsZero() {
		at = s.now()
	}
	away := time.Duration(0)
	if !a.LockedAt.IsZero() {
		away = max(at.Sub(a.LockedAt), 0)
	}
	today := dayKey(at)
	var r Reward
	add := func(label string, xp int) { r.Lines = append(r.Lines, RewardLine{label, xp}) }

	flawless := a.Failures == 0 && a.Corrections == 0
	kps := 0.0
	if a.Length >= 4 && a.TypeMs > 0 {
		kps = float64(a.Length) / (float64(a.TypeMs) / 1000)
	}
	clutch := a.Failures > 0 && a.MaxLives > 1 && a.MaxLives-a.Failures == 1

	if st.PaidDay != today {
		st.PaidDay, st.PaidCount = today, 0
	}
	if away >= minLockedForXP && st.PaidCount < maxPaidPerDay {
		st.PaidCount++
		add("UNLOCKED", 20)
		if st.BonusDay != today {
			add("DAILY BONUS", 25)
			st.BonusDay = today
		}
		if flawless {
			add("FLAWLESS", 10)
		}
		if kps >= 8 {
			add("LIGHTNING FINGERS", 15)
		} else if kps >= 5 {
			add("QUICK HANDS", 8)
		}
		if kps > 0 && st.BestKPS > 0 && kps > st.BestKPS {
			add("NEW RECORD", 10)
		}
		if clutch {
			add("CLUTCH", 15)
		} else if a.Failures > 0 {
			add("COMEBACK", 5)
		}
		if away >= 2*time.Hour {
			add("WELL RESTED", 30)
		} else if away >= 30*time.Minute {
			add("RESTED", 12)
		}
		base := 0
		for _, l := range r.Lines {
			base += l.XP
		}
		mult := 1 + float64(min(max(st.Streak-1, 0), 10))*0.05
		if extra := int(math.Round(float64(base)*mult)) - base; extra > 0 {
			add(fmt.Sprintf("STREAK x%.2f", mult), extra)
		}
		for _, l := range r.Lines {
			st.XP += l.XP
		}
	}

	st.Unlocks++
	if flawless {
		st.FlawlessRun++
	} else {
		st.FlawlessRun = 0
	}
	if kps > st.BestKPS {
		st.BestKPS = kps
	}
	st.derive()
	h := at.Hour()
	r.NewTrophies = st.awardTrophies(at, map[string]bool{
		"player_one": true, "night_owl": h < 5, "early_bird": h >= 5 && h < 7,
		"weekend": at.Weekday() == time.Saturday || at.Weekday() == time.Sunday,
		"blink":   !a.LockedAt.IsZero() && away < 10*time.Second, "well_rested": away >= 2*time.Hour,
		"speed_demon": kps >= 8, "clutch": clutch, "perfectionist": st.FlawlessRun >= 10,
		"pi": h == 3 && at.Minute() == 14,
	}, away < minLockedForXP)
	if away >= minLockedForXP {
		for range r.NewTrophies {
			add("TROPHY", trophyXP)
		}
	}
	for _, l := range r.Lines {
		r.XP += l.XP
	}
	r.LevelUp = st.Level > before
	if r.NewTrophies == nil {
		r.NewTrophies = []Trophy{}
	}
	if r.Lines == nil {
		r.Lines = []RewardLine{}
	}
	return r, s.save(st)
}

// eventXP is what a finished to-do, focus session or update is worth.
var eventXP = map[string]int{"todo": 10, "focus": 25, "update": 40, "boot": 0, "uptime_week": 0, "inbox_zero": 0}

// eventPaidPerDay caps the events that pay XP per local day (no farming by
// ticking a to-do on and off); later ones still count for trophies.
var eventPaidPerDay = map[string]int{"todo": 10, "focus": 16}

// trophyOnly events exist only to award the trophy of the same id.
var trophyOnly = map[string]bool{"uptime_week": true, "inbox_zero": true}

// Event books a real-machine event: "todo", "focus", "update" or "boot". The
// trophy-only kinds "uptime_week" and "inbox_zero" are accepted too.
func (s *Store) Event(kind string) (State, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.load()
	if err != nil {
		return st, err
	}
	xp, ok := eventXP[kind]
	if !ok {
		return st, fmt.Errorf("game: unknown event %q", kind)
	}
	// Trophy-only events change nothing once their trophy is earned (no rewrite, nothing to farm).
	if trophyOnly[kind] && st.has(kind) {
		return st, nil
	}
	if limit, capped := eventPaidPerDay[kind]; capped {
		if today := dayKey(s.now()); st.EventDay != today || st.EventPaid == nil {
			st.EventDay, st.EventPaid = today, map[string]int{}
		}
		if st.EventPaid[kind] >= limit {
			xp = 0
		} else {
			st.EventPaid[kind]++
		}
	}
	st.XP += xp
	switch kind {
	case "todo":
		st.Todos++
	case "focus":
		st.Focus++
	case "update":
		st.Updates++
	}
	st.derive()
	st.awardTrophies(s.now(), map[string]bool{
		"full_update": kind == "update", "respawn": kind == "boot",
		"uptime_week": kind == "uptime_week", "inbox_zero": kind == "inbox_zero",
	}, false)
	return st, s.save(st)
}

// Mutate edits the saved state under the store lock (the daemon's bookkeeping:
// boot id, log offsets). It grants no XP.
func (s *Store) Mutate(f func(*State)) (State, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	st, err := s.load()
	if err != nil {
		return st, err
	}
	f(&st)
	return st, s.save(st)
}

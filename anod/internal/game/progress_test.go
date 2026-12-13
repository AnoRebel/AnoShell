// SPDX-License-Identifier: GPL-3.0-or-later

package game

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

type clock struct{ t time.Time }

func (c *clock) now() time.Time { return c.t }

func newStore(t *testing.T, start time.Time) (*Store, *clock) {
	c := &clock{start}
	return &Store{Path: filepath.Join(t.TempDir(), "game.json"), Now: c.now}, c
}

var noon = time.Date(2026, 3, 10, 12, 0, 0, 0, time.Local) // a Tuesday

func hasTrophy(st State, id string) bool { return st.has(id) }

func TestLevelCurve(t *testing.T) {
	for _, c := range []struct{ lvl, xp int }{{1, 0}, {2, 100}, {5, 1000}, {10, 4500}} {
		if XPForLevel(c.lvl) != c.xp || LevelFor(c.xp) != c.lvl || LevelFor(c.xp-1) != max(c.lvl-1, 1) {
			t.Fatalf("level %d", c.lvl)
		}
	}
	if RankFor(1) != "ROOKIE" || RankFor(12) != "GATEKEEPER" || RankFor(99) != "MYTHIC" {
		t.Fatal("ranks")
	}
}

func TestActiveTimeIs60XPPerHour(t *testing.T) {
	s, _ := newStore(t, noon)
	st, err := s.AddActive(3600)
	if err != nil || st.XP != 60 {
		t.Fatalf("xp %d err %v", st.XP, err)
	}
}

func TestUnlockXPNeedsFiveMinutesLocked(t *testing.T) {
	s, _ := newStore(t, noon)
	r, _ := s.Unlock(Attempt{LockedAt: noon, UnlockedAt: noon.Add(5*time.Minute - time.Second)})
	if r.XP != 0 {
		t.Fatalf("short lock gave %d xp", r.XP)
	}
	r, _ = s.Unlock(Attempt{LockedAt: noon, UnlockedAt: noon.Add(5 * time.Minute)})
	if r.XP <= 0 {
		t.Fatal("5 min lock gave no xp")
	}
}

func TestTrophiesStillCountShortLocks(t *testing.T) {
	s, _ := newStore(t, noon)
	for i := 0; i < 3; i++ {
		s.Unlock(Attempt{LockedAt: noon, UnlockedAt: noon.Add(9 * time.Second)})
	}
	st, _ := s.Load()
	if st.Unlocks != 3 || !hasTrophy(st, "blink") || st.XP != 0 {
		t.Fatalf("unlocks %d xp %d", st.Unlocks, st.XP)
	}
}

func TestStreakNeeds30MinutesPerDay(t *testing.T) {
	s, c := newStore(t, noon)
	s.AddActive(1800)
	c.t = noon.AddDate(0, 0, 1)
	st, _ := s.AddActive(1740)
	if st.Streak != 1 {
		t.Fatalf("streak %d", st.Streak)
	}
	st, _ = s.AddActive(60)
	if st.Streak != 2 || st.BestStreak != 2 {
		t.Fatalf("streak %d", st.Streak)
	}
	c.t = noon.AddDate(0, 0, 4) // missed days
	if st, _ = s.Load(); st.Streak != 0 {
		t.Fatalf("stale streak %d", st.Streak)
	}
}

func TestClockBackwardsDoesNotBreakStreak(t *testing.T) {
	s, c := newStore(t, noon)
	s.AddActive(1800)
	c.t = noon.AddDate(0, 0, 1)
	s.AddActive(1800)
	c.t = noon.AddDate(0, 0, -3)
	st, _ := s.AddActive(600)
	if st.Streak != 2 {
		t.Fatalf("streak %d", st.Streak)
	}
	c.t = noon.AddDate(0, 0, 2)
	if st, _ = s.AddActive(1800); st.Streak != 3 {
		t.Fatalf("streak %d", st.Streak)
	}
}

func TestCorruptFileKeepsBackup(t *testing.T) {
	s, _ := newStore(t, noon)
	s.AddActive(3600)
	s.AddActive(3600) // second save writes a .bak of the first
	bak, _ := os.ReadFile(s.Path + ".bak")
	if len(bak) == 0 {
		t.Fatal("no backup written")
	}
	os.WriteFile(s.Path, []byte("{garbage"), 0o600)
	st, err := s.Load()
	if err != nil || st.XP != 60 {
		t.Fatalf("xp %d err %v", st.XP, err)
	}
	// saving after a corrupt load must not clobber the good .bak with garbage
	s.AddActive(3600)
	if st, _ = s.Load(); st.XP != 120 {
		t.Fatalf("xp %d", st.XP)
	}
}

func TestEmptyMainFileDoesNotReplaceBackup(t *testing.T) {
	for _, junk := range []string{"null", "{}", ""} {
		s, _ := newStore(t, noon)
		s.AddActive(3600)
		s.AddActive(3600) // .bak = the first save (60 XP)
		os.WriteFile(s.Path, []byte(junk), 0o600)
		if st, _ := s.Load(); st.XP != 60 {
			t.Fatalf("%q: xp %d, want the .bak's 60", junk, st.XP)
		}
		os.WriteFile(s.Path, []byte(junk), 0o600)
		s.Mutate(func(*State) {})
		bak, _ := os.ReadFile(s.Path + ".bak")
		var st State
		if !usable(bak, &st) || st.XP != 60 {
			t.Fatalf("%q: .bak overwritten: %s", junk, bak)
		}
	}
}

func TestBackupRotatesAtMostDaily(t *testing.T) {
	s, _ := newStore(t, noon)
	s.AddActive(3600)
	s.AddActive(3600) // .bak written (60 XP)
	s.AddActive(3600) // .bak fresh: kept
	var st State
	bak, _ := os.ReadFile(s.Path + ".bak")
	if usable(bak, &st); st.XP != 60 {
		t.Fatalf(".bak rewritten within the day: xp %d", st.XP)
	}
	old := time.Now().Add(-25 * time.Hour)
	os.Chtimes(s.Path+".bak", old, old)
	s.AddActive(3600) // a day old: rotated to the previous save (180 XP)
	bak, _ = os.ReadFile(s.Path + ".bak")
	if usable(bak, &st); st.XP != 180 {
		t.Fatalf(".bak not rotated after a day: xp %d", st.XP)
	}
}

func TestClutchFromMaxLivesAndFailures(t *testing.T) {
	s, _ := newStore(t, noon)
	// livesLeft as pushed (stale: 3) is ignored; 3 lives − 2 failures = the last one.
	r, _ := s.Unlock(Attempt{LockedAt: noon.Add(-time.Hour), UnlockedAt: noon, Failures: 2, LivesLeft: 3, MaxLives: 3})
	clutch := false
	for _, l := range r.Lines {
		clutch = clutch || l.Label == "CLUTCH"
	}
	if !clutch {
		t.Fatalf("no CLUTCH: %+v", r.Lines)
	}
}

func TestPiOClockAndRespawnTrophies(t *testing.T) {
	s, _ := newStore(t, noon)
	at := time.Date(2026, 3, 10, 3, 14, 0, 0, time.Local)
	r, _ := s.Unlock(Attempt{LockedAt: at.Add(-time.Hour), UnlockedAt: at})
	found := false
	for _, tr := range r.NewTrophies {
		found = found || tr.ID == "pi"
	}
	if !found {
		t.Fatal("no pi")
	}
	st, _ := s.Event("boot")
	if !hasTrophy(st, "respawn") {
		t.Fatal("no respawn")
	}
	if _, err := s.Event("nope"); err == nil {
		t.Fatal("unknown event accepted")
	}
}

func TestFreshStartIsLevelOne(t *testing.T) {
	s, _ := newStore(t, noon)
	st, err := s.Load()
	if err != nil || st.Level != 1 || st.XP != 0 || st.Rank != "ROOKIE" || st.NextLevelXP != 100 {
		t.Fatalf("%+v %v", st, err)
	}
}

func TestUnlockBonusLines(t *testing.T) {
	s, _ := newStore(t, noon)
	r, _ := s.Unlock(Attempt{LockedAt: noon.Add(-3 * time.Hour), UnlockedAt: noon, Length: 16, TypeMs: 1000, LivesLeft: 3, MaxLives: 3})
	labels := map[string]bool{}
	sum := 0
	for _, l := range r.Lines {
		labels[l.Label] = true
		sum += l.XP
	}
	for _, want := range []string{"UNLOCKED", "DAILY BONUS", "FLAWLESS", "LIGHTNING FINGERS", "WELL RESTED", "TROPHY"} {
		if !labels[want] {
			t.Fatalf("missing %s in %v", want, r.Lines)
		}
	}
	if sum != r.XP {
		t.Fatalf("lines sum %d != xp %d", sum, r.XP)
	}
	st, _ := s.Load()
	if st.XP != r.XP {
		t.Fatalf("state xp %d != %d", st.XP, r.XP)
	}
}

func TestProgressTrophiesWithNilCondDoNotPanic(t *testing.T) {
	s, _ := newStore(t, noon)
	s.AddActive(60)
	st, _ := s.Load()
	st.Streak, st.StreakDay, st.Unlocks, st.ActiveSeconds = 30, st.Day, 1000, 100*3600-30
	s.save(st)
	st, err := s.AddActive(60)
	if err != nil || !hasTrophy(st, "hundred_hours") || !hasTrophy(st, "centurion") || !hasTrophy(st, "unstoppable") {
		t.Fatalf("%v %+v", err, st.Trophies)
	}
}

func TestUnlockXPCappedAtEightPerDay(t *testing.T) {
	s, c := newStore(t, noon)
	unlock := func() Reward {
		r, _ := s.Unlock(Attempt{LockedAt: c.t.Add(-10 * time.Minute), UnlockedAt: c.t})
		return r
	}
	for i := 0; i < 8; i++ {
		if unlock().XP <= 0 {
			t.Fatalf("unlock %d paid nothing", i+1)
		}
	}
	xp := func() int { st, _ := s.Load(); return st.XP }
	before := xp()
	if r := unlock(); len(r.Lines) != 0 || xp() != before {
		t.Fatalf("9th paid: %+v", r)
	}
	if st, _ := s.Load(); st.Unlocks != 9 {
		t.Fatalf("unlocks %d", st.Unlocks)
	}
	c.t = c.t.AddDate(0, 0, 1)
	if unlock().XP <= 0 {
		t.Fatal("next day did not pay")
	}
}

func TestZeroLockedAtPaysNothing(t *testing.T) {
	s, _ := newStore(t, noon)
	r, _ := s.Unlock(Attempt{UnlockedAt: noon})
	st, _ := s.Load()
	if r.XP != 0 || st.Unlocks != 1 || hasTrophy(st, "well_rested") || hasTrophy(st, "blink") {
		t.Fatalf("%+v %v", r, st.Trophies)
	}
}

// eventCapTest: n paid events of kind a day, then 0 XP but still counted; paid again the next day.
func eventCapTest(t *testing.T, kind string, n int, count func(State) int) {
	s, c := newStore(t, noon)
	xp := func() int { st, _ := s.Load(); return st.XP }
	for i := 0; i < n; i++ {
		before := xp()
		if _, err := s.Event(kind); err != nil {
			t.Fatal(err)
		}
		if xp() <= before {
			t.Fatalf("%s %d paid nothing", kind, i+1)
		}
	}
	before := xp()
	st, _ := s.Event(kind)
	if st.XP != before || xp() != before {
		t.Fatalf("%s %d paid: %d -> %d", kind, n+1, before, xp())
	}
	if count(st) != n+1 {
		t.Fatalf("%s counted %d, want %d", kind, count(st), n+1)
	}
	c.t = c.t.AddDate(0, 0, 1)
	before = xp()
	if _, err := s.Event(kind); err != nil || xp() <= before {
		t.Fatalf("%s next day did not pay", kind)
	}
}

func TestTodoXPCappedPerDay(t *testing.T) {
	eventCapTest(t, "todo", 10, func(st State) int { return st.Todos })
}

func TestFocusXPCappedPerDay(t *testing.T) {
	eventCapTest(t, "focus", 16, func(st State) int { return st.Focus })
}

func TestInboxZeroOnceAndNotFarmable(t *testing.T) {
	s := &Store{Path: filepath.Join(t.TempDir(), "g.json")}
	st, err := s.Event("inbox_zero")
	if err != nil || !st.Has("inbox_zero") {
		t.Fatalf("first inbox zero: %v %+v", err, st.Trophies)
	}
	xp := st.XP // the trophy's 40
	for range 20 {
		st, _ = s.Event("inbox_zero")
	}
	if st.XP != xp || len(st.Trophies) != 1 {
		t.Errorf("repeated inbox zero: XP %d→%d, %d trophies", xp, st.XP, len(st.Trophies))
	}
}

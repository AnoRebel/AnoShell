package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ano/anod/internal/game"
)

func newGameSvc(t *testing.T) *gameSvc {
	d := t.TempDir()
	return &gameSvc{
		store:    &game.Store{Path: filepath.Join(d, "game.json")},
		pacman:   filepath.Join(d, "pacman.log"),
		bootID:   filepath.Join(d, "boot_id"),
		proc:     d, // no stat: CPU unknown
		userName: func() (string, string) { return "u", "U" },
		avatar:   func() string { return "" },
		tick:     10 * time.Millisecond,
	}
}

func TestGameUnlockReturnsReward(t *testing.T) {
	g := newGameSvc(t)
	now := time.Now()
	raw, _ := json.Marshal(game.Attempt{LockedAt: now.Add(-10 * time.Minute), UnlockedAt: now, MaxLives: 3, LivesLeft: 3, Length: 8})
	start := time.Now()
	res, err := g.unlock(raw)
	if err != nil {
		t.Fatal(err)
	}
	if d := time.Since(start); d > 50*time.Millisecond {
		t.Errorf("unlock took %v", d)
	}
	if r := res.(game.Reward); r.XP <= 0 || len(r.Lines) == 0 {
		t.Errorf("reward %+v", r)
	}
	if _, err := g.unlock(json.RawMessage(`{"LockedAt":"nope"}`)); err == nil {
		t.Error("bad times accepted")
	}
}

func TestGameWatchStopsWithoutLeases(t *testing.T) {
	g := newGameSvc(t)
	pushes := make(chan game.Live, 100)
	g.push = func(l game.Live) { pushes <- l }
	g.watch(1, nil)
	g.watch(2, nil)
	select {
	case <-pushes:
	case <-time.After(time.Second):
		t.Fatal("no push while leased")
	}
	g.unwatch(1, nil)
	g.mu.Lock()
	running := g.running
	g.mu.Unlock()
	if !running {
		t.Fatal("stopped with a lease left")
	}
	g.drop(2) // connection closed
	g.mu.Lock()
	running = g.running
	g.mu.Unlock()
	if running {
		t.Fatal("still running with no leases")
	}
	time.Sleep(50 * time.Millisecond)
	for len(pushes) > 0 {
		<-pushes
	}
	time.Sleep(50 * time.Millisecond)
	if len(pushes) != 0 {
		t.Error("pushes continued after the last lease")
	}
}

func TestGameBootOncePerBoot(t *testing.T) {
	g := newGameSvc(t)
	os.WriteFile(g.bootID, []byte("abc\n"), 0o644)
	g.bootCheck()
	g.bootCheck()
	st, _ := g.store.Load()
	if st.BootID != "abc" || !strings.Contains(trophyIDs(st), "respawn") {
		t.Fatalf("boot state %+v", st)
	}
	xp := st.XP
	g.bootCheck()
	if st2, _ := g.store.Load(); st2.XP != xp {
		t.Error("boot fired twice")
	}
	os.WriteFile(g.bootID, []byte("def\n"), 0o644)
	g.bootCheck()
	if st3, _ := g.store.Load(); st3.BootID != "def" {
		t.Errorf("new boot not counted: %+v", st3)
	}
}

func trophyIDs(st game.State) string {
	var s []string
	for _, tr := range st.Trophies {
		s = append(s, tr.ID)
	}
	return strings.Join(s, ",")
}

func TestGameUpdatesFromPacmanLog(t *testing.T) {
	g := newGameSvc(t)
	g.scanUpdates() // absent file: nothing
	log1 := "[a] [PACMAN] Running 'pacman -Syu'\n[a] [PACMAN] starting full system upgrade\n[a] [ALPM] transaction completed\n" +
		"[b] [PACMAN] starting full system upgrade\n[b] [ALPM] transaction completed\n" +
		"[c] [PACMAN] starting full system upgrade\n"
	os.WriteFile(g.pacman, []byte(log1), 0o644)
	g.scanUpdates()
	if st, _ := g.store.Load(); st.Updates != 2 {
		t.Fatalf("updates %d, want 2", st.Updates)
	}
	g.scanUpdates() // nothing new; the open upgrade is not counted twice
	f, _ := os.OpenFile(g.pacman, os.O_APPEND|os.O_WRONLY, 0)
	f.WriteString("[c] [ALPM] transaction completed\n")
	f.Close()
	g.scanUpdates()
	if st, _ := g.store.Load(); st.Updates != 3 {
		t.Fatalf("updates %d, want 3", st.Updates)
	}
	// rotated: the file is shorter than the offset
	os.WriteFile(g.pacman, []byte("[d] [PACMAN] starting full system upgrade\n[d] [ALPM] transaction completed\n"), 0o644)
	g.scanUpdates()
	if st, _ := g.store.Load(); st.Updates != 4 {
		t.Fatalf("updates %d, want 4", st.Updates)
	}
}

func TestGameFirstRunSkipsOldUpgrades(t *testing.T) {
	g := newGameSvc(t)
	os.WriteFile(g.pacman, []byte("starting full system upgrade\ntransaction completed\n"), 0o644)
	os.WriteFile(g.bootID, []byte("x"), 0o644)
	g.bootCheck()
	g.scanUpdates()
	if st, _ := g.store.Load(); st.Updates != 0 {
		t.Errorf("history farmed: %d", st.Updates)
	}
}

func TestGameProfileShape(t *testing.T) {
	g := newGameSvc(t)
	res, err := g.profile(nil)
	if err != nil {
		t.Fatal(err)
	}
	m := res.(map[string]any)
	for _, k := range []string{"state", "live", "user"} {
		if _, ok := m[k]; !ok {
			t.Errorf("missing %s", k)
		}
	}
	if m["live"].(game.Live).Stamina != -1 {
		t.Error("stamina without CPU should be -1")
	}
}

func TestVersionToken(t *testing.T) {
	for in, want := range map[string]string{
		"Hyprland 0.41.2 built from branch main\nx": "0.41.2",
		"NVIM v0.10.0":        "0.10.0",
		"fish, version 3.7.1": "3.7.1",
		"":                    "",
	} {
		if got := versionToken(in); got != want {
			t.Errorf("%q: %q want %q", in, got, want)
		}
	}
}

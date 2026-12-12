package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"ano/anod/internal/game"
	"ano/anod/internal/stats"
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
	st, _ := g.store.Load()
	// First run: the baseline only, no Respawn and no XP without a reboot.
	if st.BootID != "abc" || strings.Contains(trophyIDs(st), "respawn") || st.XP != 0 {
		t.Fatalf("first run awarded: %+v", st)
	}
	g.bootCheck()
	os.WriteFile(g.bootID, []byte("def\n"), 0o644)
	g.bootCheck()
	st3, _ := g.store.Load()
	if st3.BootID != "def" || !strings.Contains(trophyIDs(st3), "respawn") {
		t.Fatalf("reboot not counted: %+v", st3)
	}
	xp := st3.XP
	g.bootCheck()
	if st4, _ := g.store.Load(); st4.XP != xp {
		t.Error("boot fired twice")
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
	g.store.Mutate(func(s *game.State) { s.BootID = "x" }) // baseline set, as bootCheck does
	g.scanUpdates()                                        // absent file: nothing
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
	for _, k := range []string{"state", "live", "user", "catalog"} {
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

func TestGameProfileKeysAreLowerCamel(t *testing.T) {
	g := newGameSvc(t)
	g.sources.Env = func(k string) string {
		return map[string]string{"XDG_CURRENT_DESKTOP": "niri", "SHELL": "/bin/zsh", "EDITOR": "nvim"}[k]
	}
	res, err := g.profile(nil)
	if err != nil {
		t.Fatal(err)
	}
	b, _ := json.Marshal(res)
	var m struct {
		Live map[string]any `json:"live"`
	}
	json.Unmarshal(b, &m)
	for _, k := range []string{"hp", "mp", "stamina", "hpSource", "lives", "maxLives", "class", "equipment"} {
		if _, ok := m.Live[k]; !ok {
			t.Errorf("live.%s missing: %s", k, b)
		}
	}
	eq, _ := m.Live["equipment"].([]any)
	if len(eq) == 0 {
		t.Fatalf("no equipment: %s", b)
	}
	for _, k := range []string{"slot", "name", "detail"} {
		if _, ok := eq[0].(map[string]any)[k]; !ok {
			t.Errorf("equipment.%s missing", k)
		}
	}
	raw := json.RawMessage(`{"lockedAt":"2026-03-10T12:00:00Z","unlockedAt":"2026-03-10T12:10:00Z","failures":0,"corrections":1,"typeMs":900,"length":8,"livesLeft":3,"maxLives":3}`)
	res, err = g.unlock(raw)
	if err != nil || res.(game.Reward).XP <= 0 {
		t.Fatalf("lowerCamel unlock: %v %+v", err, res)
	}
}

func TestGameFirstProfileDoesNotBackfill(t *testing.T) {
	g := newGameSvc(t) // no bootCheck ran
	os.WriteFile(g.pacman, []byte("[PACMAN] starting full system upgrade\n[ALPM] transaction completed\n"), 0o644)
	g.profile(nil)
	if st, _ := g.store.Load(); st.Updates != 0 {
		t.Errorf("backfilled %d updates", st.Updates)
	}
}

func TestGameUnknownRootFreeIsNotPenalised(t *testing.T) {
	g := newGameSvc(t)
	g.sources.BatteryDir = t.TempDir()
	zero := 0.0
	if hp := g.liveFrom(nil, &stats.Sample{Temp: stats.Temp{C: &zero}}).HP; hp != 100 {
		t.Errorf("HP %d without a / disk in the sample, want 100", hp)
	}
}

func TestGameAbortedUpgradeIsNotCredited(t *testing.T) {
	g := newGameSvc(t)
	os.WriteFile(g.pacman, []byte("[PACMAN] Running 'pacman -Syu'\n[PACMAN] starting full system upgrade\n"+
		"[PACMAN] Running 'pacman -S foo'\n[ALPM] transaction completed\n"), 0o644)
	g.scanUpdates() // fresh state: offset init is a no-op here, so rewind it
	g.store.Mutate(func(s *game.State) { s.BootID, s.PacmanOffset = "x", 0 })
	g.scanUpdates()
	if st, _ := g.store.Load(); st.Updates != 0 {
		t.Errorf("credited %d", st.Updates)
	}
}

func TestGameProfileCatalogHasHiddenFlag(t *testing.T) {
	g := newGameSvc(t)
	res, err := g.profile(nil)
	if err != nil {
		t.Fatal(err)
	}
	b, _ := json.Marshal(res)
	var m struct {
		Catalog []map[string]any `json:"catalog"`
	}
	json.Unmarshal(b, &m)
	if len(m.Catalog) != len(game.Defs) {
		t.Fatalf("catalog has %d trophies, want %d", len(m.Catalog), len(game.Defs))
	}
	hidden := map[string]bool{}
	for _, tr := range m.Catalog {
		if h, ok := tr["hidden"]; !ok {
			t.Fatalf("hidden missing on %v", tr["id"])
		} else if h == true {
			hidden[tr["id"].(string)] = true
		}
	}
	if len(hidden) != 2 || !hidden["pi"] || !hidden["respawn"] {
		t.Errorf("hidden trophies = %v, want pi and respawn", hidden)
	}
}

func TestGameActiveCreditsTimeOnce(t *testing.T) {
	g := newGameSvc(t)
	for range 30 { // an hour of one-minute reports, 120 s each
		if _, err := g.active(json.RawMessage(`{"seconds":120}`)); err != nil {
			t.Fatal(err)
		}
	}
	st, _ := g.store.Load()
	if st.ActiveSeconds != 3600 || st.XP != 60 {
		t.Errorf("active %d s, %d XP; want 3600 s, 60 XP", st.ActiveSeconds, st.XP)
	}
	if st.Streak != 1 {
		t.Errorf("streak %d after an hour, want 1", st.Streak)
	}
	for _, bad := range []string{`{"seconds":0}`, `{"seconds":121}`, `{}`, `nope`} {
		if _, err := g.active(json.RawMessage(bad)); err == nil {
			t.Errorf("%s accepted", bad)
		}
	}
}

func TestGameUptimeWeekOnce(t *testing.T) {
	g := newGameSvc(t)
	up := filepath.Join(g.proc, "uptime")
	os.WriteFile(up, []byte("600000.00 1.00\n"), 0o644) // just under 7 days
	g.uptimeCheck()
	if st, _ := g.store.Load(); st.Has("uptime_week") {
		t.Fatal("Long Haul before a week")
	}
	os.WriteFile(up, []byte("604801.00 1.00\n"), 0o644)
	g.uptimeCheck()
	st, _ := g.store.Load()
	if !st.Has("uptime_week") {
		t.Fatal("no Long Haul after a week")
	}
	xp := st.XP
	fi1, _ := os.Stat(g.store.Path)
	time.Sleep(10 * time.Millisecond)
	for range 5 {
		g.uptimeCheck()
	}
	st, _ = g.store.Load()
	fi2, _ := os.Stat(g.store.Path)
	n := 0
	for _, tr := range st.Trophies {
		if tr.ID == "uptime_week" {
			n++
		}
	}
	if n != 1 || st.XP != xp || !fi2.ModTime().Equal(fi1.ModTime()) {
		t.Errorf("repeated checks: %d trophies, XP %d→%d, file rewritten %v", n, xp, st.XP, !fi2.ModTime().Equal(fi1.ModTime()))
	}
}

func TestGameEventRefusesAnodOnlyKinds(t *testing.T) {
	g := newGameSvc(t)
	for _, k := range []string{"boot", "update", "uptime_week"} {
		if _, err := g.event(json.RawMessage(`{"kind":"` + k + `"}`)); err == nil {
			t.Errorf("%s accepted over IPC", k)
		}
	}
	if st, _ := g.store.Load(); st.XP != 0 || len(st.Trophies) != 0 {
		t.Errorf("refused events changed state: %+v", st)
	}
	if _, err := g.event(json.RawMessage(`{"kind":"todo"}`)); err != nil {
		t.Errorf("todo refused: %v", err)
	}
}

func TestGameUnlockFillsMaxLivesFromFaillock(t *testing.T) {
	g := newGameSvc(t)
	conf := filepath.Join(g.proc, "faillock.conf")
	os.WriteFile(conf, []byte("deny = 4\n"), 0o644)
	g.sources.FaillockConf = conf
	now := time.Now()
	// No live stats (the default lock screen holds no lease): maxLives 0 from the shell.
	raw, _ := json.Marshal(game.Attempt{LockedAt: now.Add(-time.Hour), UnlockedAt: now, Failures: 3})
	res, err := g.unlock(raw)
	if err != nil {
		t.Fatal(err)
	}
	if st, _ := g.store.Load(); !st.Has("clutch") {
		t.Errorf("4 lives − 3 failures is a clutch: %+v", res)
	}
}

func TestProcUptimeCachesThePid(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(filepath.Join(d, "stat"), []byte("cpu 1 2 3 4\nbtime 1000\n"), 0o644)
	mk := func(pid, comm string) {
		os.MkdirAll(filepath.Join(d, pid), 0o755)
		os.WriteFile(filepath.Join(d, pid, "comm"), []byte(comm+"\n"), 0o644)
		fields := strings.Repeat("0 ", 18) + "500" // start time: 5 s after boot
		os.WriteFile(filepath.Join(d, pid, "stat"), []byte(pid+" ("+comm+") S "+fields+" 0 0\n"), 0o644)
	}
	mk("10", "Hyprland")
	now := time.Unix(1000+65, 0)
	if u := procUptime(d, "hyprland", now); u != time.Minute {
		t.Fatalf("uptime %v", u)
	}
	// A new pid only shows if the cached one stops matching: then it is found by a scan.
	mk("20", "Hyprland")
	os.WriteFile(filepath.Join(d, "10", "comm"), []byte("other\n"), 0o644)
	if u := procUptime(d, "hyprland", now); u != time.Minute || uptimePID.pid != "20" {
		t.Fatalf("after restart: %v pid %s", u, uptimePID.pid)
	}
}

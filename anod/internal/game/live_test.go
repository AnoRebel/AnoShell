// SPDX-License-Identifier: GPL-3.0-or-later

package game

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"testing"
	"time"
)

var t0 = time.Unix(1_800_000_000, 0)

func write(t *testing.T, dir, name, body string) string {
	t.Helper()
	p := filepath.Join(dir, name)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
	return p
}

func tally(recs ...[2]int64) string { // {ageSeconds, status}
	var b []byte
	for _, r := range recs {
		rec := make([]byte, 64)
		binary.LittleEndian.PutUint16(rec[54:], uint16(r[1]))
		binary.LittleEndian.PutUint64(rec[56:], uint64(t0.Unix()-r[0]))
		b = append(b, rec...)
	}
	return string(b)
}

func TestLivesFromFaillock(t *testing.T) {
	d := t.TempDir()
	s := Sources{
		Now:          func() time.Time { return t0 },
		FaillockConf: write(t, d, "f.conf", "# c\ndeny = 5\nfail_interval = 900\n"),
		Faillock:     write(t, d, "u", tally([2]int64{10, 1}, [2]int64{20, 1}, [2]int64{30, 1})),
	}
	if l := s.Live(); l.Lives != 2 || l.MaxLives != 5 {
		t.Fatalf("got %d/%d", l.Lives, l.MaxLives)
	}
}

func TestLivesDefaultsWhenFilesMissing(t *testing.T) {
	d := t.TempDir()
	l := Sources{FaillockConf: d + "/no", Faillock: d + "/no"}.Live()
	if l.Lives != 3 || l.MaxLives != 3 {
		t.Fatalf("got %d/%d", l.Lives, l.MaxLives)
	}
}

func TestOldFailuresDontCount(t *testing.T) {
	d := t.TempDir()
	s := Sources{
		Now:      func() time.Time { return t0 },
		Faillock: write(t, d, "u", tally([2]int64{5000, 1}, [2]int64{10, 0}, [2]int64{10, 1})),
	}
	if l := s.Live(); l.Lives != 2 {
		t.Fatalf("lives %d, want 2", l.Lives)
	}
}

func TestDenyZeroMeansUnlimited(t *testing.T) {
	d := t.TempDir()
	l := Sources{FaillockConf: write(t, d, "f", "deny=0")}.Live()
	if l.Lives != 0 || l.MaxLives != 0 {
		t.Fatalf("got %d/%d", l.Lives, l.MaxLives)
	}
}

func TestHPUsesBatteryWhenPresent(t *testing.T) {
	d := t.TempDir()
	write(t, d, "AC/type", "Mains\n")
	write(t, d, "BAT0/type", "Battery\n")
	write(t, d, "BAT0/capacity", "73\n")
	l := Sources{BatteryDir: d}.Live()
	if l.HP != 73 || l.HPSource != "battery" {
		t.Fatalf("got %d %s", l.HP, l.HPSource)
	}
}

func TestHPHealthWithoutBattery(t *testing.T) {
	s := Sources{
		BatteryDir:  t.TempDir(),
		Temps:       func() []float64 { return []float64{40, 95} },
		RootFree:    func() float64 { return 5 },
		FailedUnits: func() int { return 9 },
	}
	l := s.Live()
	if l.HPSource != "health" || l.HP < 0 || l.HP > 100 {
		t.Fatalf("got %d %s", l.HP, l.HPSource)
	}
	healthy := Sources{BatteryDir: t.TempDir(), Temps: func() []float64 { return []float64{40} },
		RootFree: func() float64 { return 60 }, FailedUnits: func() int { return 0 }}.Live()
	if healthy.HP != 100 || l.HP >= healthy.HP {
		t.Fatalf("healthy %d, sick %d", healthy.HP, l.HP)
	}
}

func TestMPFromMeminfo(t *testing.T) {
	d := t.TempDir()
	s := Sources{Meminfo: write(t, d, "m", "MemTotal: 1000 kB\nMemFree: 1 kB\nMemAvailable: 250 kB\n"),
		CPU: func() float64 { return 30 }}
	l := s.Live()
	if l.MP != 25 || l.Stamina != 70 {
		t.Fatalf("mp %d stamina %d", l.MP, l.Stamina)
	}
}

func TestEquipmentNames(t *testing.T) {
	d := t.TempDir()
	env := map[string]string{"XDG_CURRENT_DESKTOP": "Hyprland", "TERM_PROGRAM": "kitty", "SHELL": "/bin/zsh", "EDITOR": "/usr/bin/nvim"}
	s := Sources{
		OSRelease: write(t, d, "os", "NAME=\"Arch Linux\"\nID=arch\n"),
		Env:       func(k string) string { return env[k] },
		Version: CachedVersion(func(b string) string {
			return map[string]string{"hyprland": "0.50", "kitty": "0.35", "zsh": "5.9", "nvim": "0.10"}[b]
		}),
		Uptime: func() time.Duration { return 90 * time.Minute },
	}
	l := s.Live()
	got := map[string]Item{}
	for _, it := range l.Equipment {
		got[it.Slot] = it
	}
	if got["armor"].Name != "Hyprland" || got["armor"].Detail != "0.50, up 1h30m" {
		t.Errorf("armor %+v", got["armor"])
	}
	if got["weapon"].Name != "kitty + zsh" || got["weapon"].Detail != "kitty 0.35, zsh 5.9" ||
		got["trinket"].Name != "nvim" || got["trinket"].Detail != "0.10" {
		t.Errorf("items %+v", got)
	}
	if l.Class != "Arch Linux · Hyprland" {
		t.Errorf("class %q", l.Class)
	}
}

func TestCachedVersionRunsOnce(t *testing.T) {
	n := 0
	v := CachedVersion(func(string) string { n++; return "1" })
	v("a")
	v("a")
	if n != 1 {
		t.Fatalf("ran %d times", n)
	}
}

func TestUptimeFormat(t *testing.T) {
	for d, want := range map[time.Duration]string{
		12*time.Minute + 40*time.Second: "12m",
		90 * time.Minute:                "1h30m",
		76 * time.Hour:                  "3d 4h",
	} {
		if got := fmtUptime(d); got != want {
			t.Errorf("%v: %q want %q", d, got, want)
		}
	}
}

func TestUnknownStatsAreMinusOne(t *testing.T) {
	l := Sources{Meminfo: t.TempDir() + "/none"}.Live()
	if l.Stamina != -1 || l.MP != -1 {
		t.Fatalf("stamina %d mp %d", l.Stamina, l.MP)
	}
}

func TestConfInlineComment(t *testing.T) {
	d := t.TempDir()
	s := Sources{FaillockConf: write(t, d, "f", "deny = 5 # x\nfail_interval = 60 # y\n"),
		Now:      func() time.Time { return t0 },
		Faillock: write(t, d, "u", tally([2]int64{30, 1}, [2]int64{120, 1}))}
	if l := s.Live(); l.MaxLives != 5 || l.Lives != 4 {
		t.Fatalf("got %d/%d", l.Lives, l.MaxLives)
	}
}

func TestUnlockTimeFromFaillockConf(t *testing.T) {
	d := t.TempDir()
	for _, c := range []struct {
		conf string
		want int
	}{
		{"deny = 3\nunlock_time = 120\n", 120},
		{"# unlock_time = 5\ndeny = 3\n", 600}, // unset: pam_faillock's default
		{"unlock_time = never\n", 0},           // only an admin unlocks it
		{"unlock_time = 0 # comment\n", 0},
	} {
		s := Sources{FaillockConf: write(t, d, "f.conf", c.conf), Faillock: d + "/no"}
		if got := s.Live().UnlockTime; got != c.want {
			t.Errorf("%q: unlockTime %d, want %d", c.conf, got, c.want)
		}
	}
	if got := (Sources{FaillockConf: d + "/missing", Faillock: d + "/no"}).Live().UnlockTime; got != 600 {
		t.Errorf("no faillock.conf: unlockTime %d, want 600", got)
	}
}

func TestUnreadableFaillockIsUnknown(t *testing.T) {
	d := t.TempDir()
	conf := write(t, d, "f.conf", "deny = 3\n")
	if l := (Sources{FaillockConf: conf, Faillock: d}).Live(); l.Lives != -1 || l.MaxLives != 3 { // a directory: read fails
		t.Errorf("unreadable record: lives %d/%d, want -1/3", l.Lives, l.MaxLives)
	}
	if l := (Sources{FaillockConf: conf, Faillock: d + "/none"}).Live(); l.Lives != 3 {
		t.Errorf("no record: lives %d, want 3", l.Lives)
	}
}

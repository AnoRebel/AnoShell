// SPDX-License-Identifier: GPL-3.0-or-later

package game

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"strings"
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
		Version:   CachedVersion(func(string) string { return "0.50" }),
		Uptime:    func() time.Duration { return 90 * time.Minute },
	}
	l := s.Live()
	got := map[string]Item{}
	for _, it := range l.Equipment {
		got[it.Slot] = it
	}
	if got["armor"].Name != "Hyprland" || !strings.Contains(got["armor"].Detail, "0.50") || !strings.Contains(got["armor"].Detail, "1h30m") {
		t.Errorf("armor %+v", got["armor"])
	}
	if got["weapon"].Name != "kitty + zsh" || got["trinket"].Name != "nvim" {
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

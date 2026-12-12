// SPDX-License-Identifier: GPL-3.0-or-later

package game

import (
	"encoding/binary"
	"errors"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Item is one equipment slot: "armor" (compositor), "weapon" (terminal +
// shell) or "trinket" (editor).
type Item struct {
	Slot   string `json:"slot"`
	Name   string `json:"name"`
	Detail string `json:"detail"`
}

// Live is the real machine state shown as a game character.
// MP and Stamina are -1 when unknown (meminfo unreadable, no CPU sampler);
// the shell hides them rather than showing a made-up value.
// MaxLives == 0 means faillock is disabled (deny = 0): the shell treats
// MaxLives 0 as "no limit" and Lives is then 0 as well. Lives is -1 when
// faillock's record exists but can't be read (unknown: the shell hides it).
// UnlockTime is faillock.conf's unlock_time in seconds (pam_faillock's 600
// when unset); 0 means a lockout lasts until an admin resets it.
type Live struct {
	HP         int    `json:"hp"`
	MP         int    `json:"mp"`
	Stamina    int    `json:"stamina"`
	HPSource   string `json:"hpSource"` // "battery" | "health"
	Lives      int    `json:"lives"`
	MaxLives   int    `json:"maxLives"`
	UnlockTime int    `json:"unlockTime"`
	Class      string `json:"class"`
	Equipment  []Item `json:"equipment"`
}

// Sources are the inputs for Live. Every field is optional; missing data
// degrades to sane defaults. CPU, Temps, RootFree and FailedUnits come from
// the stats sampler (Task 3 wires them).
type Sources struct {
	Faillock, FaillockConf, BatteryDir, Meminfo, OSRelease string
	CPU                                                    func() float64   // percent busy 0-100
	FailedUnits                                            func() int       // failed systemd units
	Temps                                                  func() []float64 // degrees C
	RootFree                                               func() float64   // percent free on /
	Now                                                    func() time.Time // default time.Now
	Env                                                    func(string) string
	Terminal                                               string                  // configured terminal fallback
	Version                                                func(bin string) string // nil = no versions
	Uptime                                                 func() time.Duration    // compositor uptime, nil = unknown
}

func (s Sources) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

func (s Sources) env(k string) string {
	if s.Env != nil {
		return s.Env(k)
	}
	return os.Getenv(k)
}

func clampPct(v float64) int {
	if v < 0 {
		return 0
	}
	if v > 100 {
		return 100
	}
	return int(v + 0.5)
}

// Live samples every source.
func (s Sources) Live() Live {
	l := Live{}
	l.Lives, l.MaxLives = s.lives()
	l.UnlockTime = confUnlockTime(s.FaillockConf)
	l.HP, l.HPSource = s.hp()
	l.MP = s.mp()
	l.Stamina = -1
	if s.CPU != nil {
		l.Stamina = clampPct(100 - s.CPU())
	}
	l.Equipment = s.equipment()
	distro := osReleaseName(s.OSRelease)
	comp := s.compositor()
	switch {
	case distro != "" && comp != "":
		l.Class = distro + " · " + comp
	case distro != "":
		l.Class = distro
	default:
		l.Class = comp
	}
	return l
}

// confInt reads "key = value" integers from faillock.conf.
func confInt(path, key string, def int) int {
	b, err := os.ReadFile(path)
	if err != nil {
		return def
	}
	out := def
	for _, ln := range strings.Split(string(b), "\n") {
		ln = strings.TrimSpace(ln)
		if ln == "" || ln[0] == '#' {
			continue
		}
		k, v, ok := strings.Cut(ln, "=")
		if !ok || strings.TrimSpace(k) != key {
			continue
		}
		v, _, _ = strings.Cut(v, "#")
		if n, err := strconv.Atoi(strings.TrimSpace(v)); err == nil {
			out = n
		}
	}
	return out
}

// MaxLives is faillock.conf's deny (pam_faillock's 3 when unset), 0 when faillock is off.
func MaxLives(conf string) int { return max(confInt(conf, "deny", 3), 0) }

// confUnlockTime is unlock_time from faillock.conf: "never" is 0 (as pam_faillock reads it),
// unset or unreadable is pam_faillock's default, 600.
func confUnlockTime(path string) int {
	b, err := os.ReadFile(path)
	if err != nil {
		return 600
	}
	out := 600
	for _, ln := range strings.Split(string(b), "\n") {
		ln = strings.TrimSpace(ln)
		if ln == "" || ln[0] == '#' {
			continue
		}
		k, v, ok := strings.Cut(ln, "=")
		if !ok || strings.TrimSpace(k) != "unlock_time" {
			continue
		}
		v, _, _ = strings.Cut(v, "#")
		v = strings.TrimSpace(v)
		if v == "never" {
			out = 0
		} else if n, err := strconv.Atoi(v); err == nil && n >= 0 {
			out = n
		}
	}
	return out
}

// lives = deny minus valid tally records newer than fail_interval.
// Tally record (pam_faillock faillock.h): 64 bytes little-endian:
// char source[52]; uint16 reserved; uint16 status; uint64 time.
func (s Sources) lives() (lives, max int) {
	max = confInt(s.FaillockConf, "deny", 3)
	if max <= 0 {
		return 0, 0
	}
	interval := int64(confInt(s.FaillockConf, "fail_interval", 900))
	b, err := os.ReadFile(s.Faillock)
	if errors.Is(err, os.ErrNotExist) {
		return max, max // no record: no failures since boot
	}
	if err != nil {
		return -1, max // unreadable: unknown, not "full"
	}
	now := s.now().Unix()
	fails := 0
	for ; len(b) >= 64; b = b[64:] {
		status := binary.LittleEndian.Uint16(b[54:56])
		t := int64(binary.LittleEndian.Uint64(b[56:64]))
		if status&1 != 0 && now-t < interval {
			fails++
		}
	}
	if fails > max {
		fails = max
	}
	return max - fails, max
}

func readInt(path string) (int, bool) {
	b, err := os.ReadFile(path)
	if err != nil {
		return 0, false
	}
	n, err := strconv.Atoi(strings.TrimSpace(string(b)))
	return n, err == nil
}

// hp is the battery percentage; without a battery it is a health score:
// start at 100, subtract 2 per degree the hottest sensor is above 70 C
// (max 40), 2 per percentage point of free space on / below 20% (max 30)
// and 10 per failed systemd unit (max 30); clamped to 0-100.
func (s Sources) hp() (int, string) {
	ents, _ := os.ReadDir(s.BatteryDir)
	for _, e := range ents {
		d := filepath.Join(s.BatteryDir, e.Name())
		t, err := os.ReadFile(filepath.Join(d, "type"))
		if err != nil || strings.TrimSpace(string(t)) != "Battery" {
			continue
		}
		if c, ok := readInt(filepath.Join(d, "capacity")); ok {
			return clampPct(float64(c)), "battery"
		}
	}
	pen := func(v, per, max float64) float64 {
		if v < 0 {
			v = 0
		}
		if v*per > max {
			return max
		}
		return v * per
	}
	h := 100.0
	if s.Temps != nil {
		hot := 0.0
		for _, t := range s.Temps() {
			if t > hot {
				hot = t
			}
		}
		h -= pen(hot-70, 2, 40)
	}
	if s.RootFree != nil {
		h -= pen(20-s.RootFree(), 2, 30)
	}
	if s.FailedUnits != nil {
		h -= pen(float64(s.FailedUnits()), 10, 30)
	}
	return clampPct(h), "health"
}

// mp is MemAvailable / MemTotal as a percentage.
func (s Sources) mp() int {
	b, err := os.ReadFile(s.Meminfo)
	if err != nil {
		return -1
	}
	var total, avail float64
	for _, ln := range strings.Split(string(b), "\n") {
		f := strings.Fields(ln)
		if len(f) < 2 {
			continue
		}
		v, _ := strconv.ParseFloat(f[1], 64)
		switch f[0] {
		case "MemTotal:":
			total = v
		case "MemAvailable:":
			avail = v
		}
	}
	if total == 0 {
		return -1
	}
	return clampPct(avail / total * 100)
}

func osReleaseName(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	for _, ln := range strings.Split(string(b), "\n") {
		if v, ok := strings.CutPrefix(ln, "NAME="); ok {
			return strings.Trim(strings.TrimSpace(v), `"'`)
		}
	}
	return ""
}

func (s Sources) compositor() string {
	d := s.env("XDG_CURRENT_DESKTOP")
	if i := strings.IndexByte(d, ':'); i >= 0 {
		d = d[:i]
	}
	return d
}

var terminalEnv = []struct{ key, name string }{
	{"KITTY_WINDOW_ID", "kitty"},
	{"ALACRITTY_WINDOW_ID", "alacritty"},
	{"WEZTERM_EXECUTABLE", "wezterm"},
}

func (s Sources) terminal() string {
	for _, k := range []string{"TERM_PROGRAM", "TERMINAL"} {
		if v := s.env(k); v != "" {
			return filepath.Base(v)
		}
	}
	for _, t := range terminalEnv {
		if s.env(t.key) != "" {
			return t.name
		}
	}
	return s.Terminal
}

func (s Sources) equipment() []Item {
	var eq []Item
	if c := s.compositor(); c != "" {
		it := Item{Slot: "armor", Name: c}
		var parts []string
		{
			if v := s.version(strings.ToLower(c)); v != "" {
				parts = append(parts, v)
			}
		}
		if s.Uptime != nil {
			if u := s.Uptime(); u > 0 {
				parts = append(parts, "up "+fmtUptime(u))
			}
		}
		it.Detail = strings.Join(parts, ", ")
		eq = append(eq, it)
	}
	term, sh := s.terminal(), filepath.Base(s.env("SHELL"))
	if sh == "." {
		sh = ""
	}
	if w := strings.Trim(term+" + "+sh, " +"); w != "" {
		var vs []string
		for _, b := range []string{term, sh} {
			if b == "" {
				continue
			}
			if v := s.version(b); v != "" {
				vs = append(vs, b+" "+v)
			}
		}
		eq = append(eq, Item{Slot: "weapon", Name: w, Detail: strings.Join(vs, ", ")})
	}
	ed := s.env("EDITOR")
	if ed == "" {
		ed = s.env("VISUAL")
	}
	if ed != "" {
		eb := filepath.Base(ed)
		eq = append(eq, Item{Slot: "trinket", Name: eb, Detail: s.version(eb)})
	}
	return eq
}

// CachedVersion returns a Version func that runs `<bin> --version` once per
// binary and caches the first output line for the process lifetime.
func CachedVersion(run func(bin string) string) func(string) string {
	cache := map[string]string{}
	var mu sync.Mutex
	return func(bin string) string {
		mu.Lock()
		defer mu.Unlock()
		if v, ok := cache[bin]; ok {
			return v
		}
		v := run(bin)
		cache[bin] = v
		return v
	}
}

func (s Sources) version(bin string) string {
	if s.Version == nil {
		return ""
	}
	return s.Version(bin)
}

// fmtUptime renders "up 12m", "1h30m" or "3d 4h" style durations.
func fmtUptime(d time.Duration) string {
	m := int(d.Minutes())
	switch {
	case m >= 1440:
		return strconv.Itoa(m/1440) + "d " + strconv.Itoa(m%1440/60) + "h"
	case m >= 60:
		return strconv.Itoa(m/60) + "h" + strconv.Itoa(m%60) + "m"
	}
	return strconv.Itoa(m) + "m"
}

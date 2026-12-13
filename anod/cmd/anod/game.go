// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"ano/anod/internal/game"
	"ano/anod/internal/ipc"
	"ano/anod/internal/stats"
)

// gameSvc serves game.*: progress (internal/game.Store) and the live "character"
// sheet. CPU, temperatures and free space come from the stats hub's samples
// while a game lease holds a stats lease; one-shot profiles read /proc/stat twice.
type gameSvc struct {
	store    *game.Store
	hub      *stats.Hub // nil in tests
	push     func(game.Live)
	tick     time.Duration // default 2 s
	pacman   string        // /var/log/pacman.log
	bootID   string        // /proc/sys/kernel/random/boot_id
	proc     string        // "/proc"
	sources  game.Sources  // static parts; CPU etc. are filled per call
	userName func() (name, real string)
	avatar   func() string
	failed   func() int

	mu      sync.Mutex
	leases  map[uint64]uint64 // conn -> stats lease id (0 without a hub)
	last    *stats.Sample
	stop    chan struct{}
	pacMu   sync.Mutex
	failMu  sync.Mutex
	failAt  time.Time
	failN   int
	running bool
}

func (g *gameSvc) tickEvery() time.Duration {
	if g.tick > 0 {
		return g.tick
	}
	return 2 * time.Second
}

// onSample keeps the newest stats sample.
func (g *gameSvc) onSample(s stats.Sample) {
	g.mu.Lock()
	g.last = &s
	g.mu.Unlock()
}

func (g *gameSvc) liveFrom(cpu func() float64, last *stats.Sample) game.Live {
	src := g.sources
	src.CPU = cpu
	if last != nil {
		src.Temps = func() []float64 {
			if last.Temp.C == nil {
				return nil
			}
			return []float64{*last.Temp.C}
		}
		src.RootFree = nil // unknown unless the sample has "/": no made-up penalty
		for _, d := range last.Disks {
			if d.Mount == "/" && d.Size > 0 {
				free := 100 * float64(d.Size-d.Used) / float64(d.Size)
				src.RootFree = func() float64 { return free }
			}
		}
	}
	src.FailedUnits = g.failedUnits
	return src.Live()
}

// live: from the latest stats sample while leased, else a 250 ms /proc/stat delta.
func (g *gameSvc) live() game.Live {
	g.mu.Lock()
	last, leased := g.last, len(g.leases) > 0
	g.mu.Unlock()
	if leased && last != nil && last.CPU.Total != nil {
		v := *last.CPU.Total * 100
		return g.liveFrom(func() float64 { return v }, last)
	}
	v, ok := g.cpuDelta(250 * time.Millisecond)
	if !ok {
		return g.liveFrom(nil, nil)
	}
	return g.liveFrom(func() float64 { return v }, nil)
}

func (g *gameSvc) cpuDelta(wait time.Duration) (float64, bool) {
	read := func() (busy, total uint64, ok bool) {
		b, err := os.ReadFile(filepath.Join(g.procDir(), "stat"))
		if err != nil {
			return
		}
		line, _, _ := strings.Cut(string(b), "\n")
		f := strings.Fields(line)
		if len(f) < 5 || f[0] != "cpu" {
			return
		}
		var idle uint64
		for i, s := range f[1:] {
			n, _ := strconv.ParseUint(s, 10, 64)
			if i >= 8 { // guest times are already inside user/nice
				break
			}
			total += n
			if i == 3 || i == 4 {
				idle += n
			}
		}
		return total - idle, total, true
	}
	b1, t1, ok := read()
	if !ok {
		return 0, false
	}
	time.Sleep(wait)
	b2, t2, ok := read()
	if !ok || t2 <= t1 {
		return 0, false
	}
	return 100 * float64(b2-b1) / float64(t2-t1), true
}

func (g *gameSvc) procDir() string {
	if g.proc != "" {
		return g.proc
	}
	return "/proc"
}

func (g *gameSvc) failedUnits() int {
	g.failMu.Lock()
	defer g.failMu.Unlock()
	if time.Since(g.failAt) < 60*time.Second {
		return g.failN
	}
	n := 0
	if g.failed != nil {
		n = g.failed()
	}
	g.failAt, g.failN = time.Now(), n
	return n
}

func countFailedUnits() int {
	n := 0
	for _, args := range [][]string{{"--failed", "--no-legend", "--plain"}, {"--user", "--failed", "--no-legend", "--plain"}} {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		out, err := exec.CommandContext(ctx, "systemctl", args...).Output()
		cancel()
		if err != nil {
			continue
		}
		for _, ln := range strings.Split(string(out), "\n") {
			if strings.TrimSpace(ln) != "" {
				n++
			}
		}
	}
	return n
}

func (g *gameSvc) profile(json.RawMessage) (any, error) {
	g.scanUpdates()
	g.uptimeCheck()
	st, err := g.store.Load()
	if err != nil {
		return nil, ipc.Errorf(ipc.CodeFailed, "%v", err)
	}
	name, real := g.userName()
	return map[string]any{
		"state":   st,
		"catalog": game.Defs,
		"live":    g.live(),
		"user":    map[string]string{"name": name, "realName": real, "avatar": g.avatar()},
	}, nil
}

func (g *gameSvc) unlock(raw json.RawMessage) (any, error) {
	var a game.Attempt
	if err := json.Unmarshal(raw, &a); err != nil {
		return nil, ipc.Errorf(ipc.CodeBadInput, "want an attempt with RFC 3339 times: %v", err)
	}
	// Clutch counts lives from faillock's deny and this lock's failures, not a pushed value
	// that may be stale (or absent: the default lock screen holds no game lease).
	if a.MaxLives <= 0 && g.sources.FaillockConf != "" {
		a.MaxLives = game.MaxLives(g.sources.FaillockConf)
	}
	a.LivesLeft = max(0, a.MaxLives-a.Failures)
	r, err := g.store.Unlock(a)
	if err != nil {
		return nil, ipc.Errorf(ipc.CodeFailed, "%v", err)
	}
	return r, nil
}

// anodOnlyEvents come from anod's own checks (boot id, pacman.log, /proc/uptime), never over IPC.
var anodOnlyEvents = map[string]bool{"boot": true, "update": true, "uptime_week": true}

func (g *gameSvc) event(raw json.RawMessage) (any, error) {
	var p struct {
		Kind string `json:"kind"`
	}
	if err := json.Unmarshal(raw, &p); err != nil || p.Kind == "" {
		return nil, ipc.Errorf(ipc.CodeBadInput, "want {kind}")
	}
	if anodOnlyEvents[p.Kind] {
		return nil, ipc.Errorf(ipc.CodeBadInput, "%q is raised by anod itself", p.Kind)
	}
	st, err := g.store.Event(p.Kind)
	if err != nil {
		return nil, ipc.Errorf(ipc.CodeBadInput, "%v", err)
	}
	return st, nil
}

// active credits seconds of active use (XP, the day's total, the streak). The shell sends
// one count per tick whichever of screen time and FocusTime is on, so time is never
// counted twice; at most 120 s per call, like screentime.add.
func (g *gameSvc) active(raw json.RawMessage) (any, error) {
	var p struct {
		Seconds int `json:"seconds"`
	}
	if err := json.Unmarshal(raw, &p); err != nil || p.Seconds <= 0 || p.Seconds > 120 {
		return nil, ipc.Errorf(ipc.CodeBadInput, "want {seconds} (1-120)")
	}
	if _, err := g.store.AddActive(p.Seconds); err != nil {
		return nil, ipc.Errorf(ipc.CodeFailed, "%v", err)
	}
	g.uptimeCheck()
	return true, nil
}

const uptimeWeek = 7 * 24 * time.Hour

// uptimeCheck books the Long Haul trophy ("uptime_week") once the system has been up a
// week. Called with the shell's active-time reports and profiles: no timer of its own.
func (g *gameSvc) uptimeCheck() {
	f := strings.Fields(readFile(filepath.Join(g.procDir(), "uptime")))
	if len(f) == 0 {
		return
	}
	secs, err := strconv.ParseFloat(f[0], 64)
	if err != nil || time.Duration(secs*float64(time.Second)) < uptimeWeek {
		return
	}
	if st, err := g.store.Load(); err != nil || st.Has("uptime_week") {
		return
	}
	if _, err := g.store.Event("uptime_week"); err != nil {
		log.Printf("game: uptime event: %v", err)
	}
}

// watch leases the 2 s "game" push for a connection (one lease per connection).
func (g *gameSvc) watch(conn uint64, _ json.RawMessage) (any, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	if _, ok := g.leases[conn]; ok {
		return true, nil
	}
	var id uint64
	if g.hub != nil {
		id = g.hub.Watch(conn, 2000, false)
	}
	if g.leases == nil {
		g.leases = map[uint64]uint64{}
	}
	g.leases[conn] = id
	if !g.running {
		g.running, g.stop = true, make(chan struct{})
		go g.loop(g.stop)
	}
	return true, nil
}

func (g *gameSvc) unwatch(conn uint64, _ json.RawMessage) (any, error) {
	g.drop(conn)
	return true, nil
}

// drop ends a connection's lease; the push loop stops with the last one.
func (g *gameSvc) drop(conn uint64) {
	g.mu.Lock()
	defer g.mu.Unlock()
	id, ok := g.leases[conn]
	if !ok {
		return
	}
	delete(g.leases, conn)
	if g.hub != nil && id != 0 {
		g.hub.Unwatch(id)
	}
	if len(g.leases) == 0 && g.running {
		close(g.stop)
		g.running, g.last = false, nil
	}
}

func (g *gameSvc) loop(stop chan struct{}) {
	t := time.NewTicker(g.tickEvery())
	defer t.Stop()
	for {
		select {
		case <-stop:
			return
		case <-t.C:
			if g.push != nil {
				g.push(g.live())
			}
		}
	}
}

// bootCheck fires the "boot" event once per boot. The very first run only sets the
// baseline (boot id, the pacman offset at the end of the log): no Respawn without a
// reboot, and past upgrades earn nothing.
func (g *gameSvc) bootCheck() {
	id := strings.TrimSpace(readFile(g.bootID))
	if id == "" {
		return
	}
	st, err := g.store.Load()
	if err != nil || st.BootID == id {
		return
	}
	first := st.BootID == ""
	_, err = g.store.Mutate(func(s *game.State) {
		s.BootID = id
		if first && s.PacmanOffset == 0 {
			if fi, e := os.Stat(g.pacman); e == nil {
				s.PacmanOffset = fi.Size()
			}
		}
	})
	if err == nil && !first {
		_, err = g.store.Event("boot")
	}
	if err != nil {
		log.Printf("game: boot event: %v", err)
	}
}

func readFile(p string) string { b, _ := os.ReadFile(p); return string(b) }

// scanUpdates counts completed full upgrades in pacman.log since the saved
// offset and fires one "update" event for each.
func (g *gameSvc) scanUpdates() {
	g.pacMu.Lock()
	defer g.pacMu.Unlock()
	f, err := os.Open(g.pacman)
	if err != nil {
		return
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil {
		return
	}
	st, err := g.store.Load()
	if err != nil {
		return
	}
	if st.BootID == "" {
		return // bootCheck hasn't set the baseline: never backfill history
	}
	off := st.PacmanOffset
	if off > fi.Size() || off < 0 {
		off = 0 // rotated
	}
	if _, err := f.Seek(off, io.SeekStart); err != nil {
		return
	}
	n, next := countUpgrades(f, off)
	if next != st.PacmanOffset {
		if _, err := g.store.Mutate(func(s *game.State) { s.PacmanOffset = next }); err != nil {
			log.Printf("game: pacman offset: %v", err)
			return
		}
	}
	for range n {
		if _, err := g.store.Event("update"); err != nil {
			log.Printf("game: update event: %v", err)
			return
		}
	}
}

// countUpgrades counts "starting full system upgrade" lines followed by
// "transaction completed". next is where to resume: past the last whole line,
// or at an upgrade that has started but not finished.
func countUpgrades(r io.Reader, start int64) (n int, next int64) {
	br := bufio.NewReader(r)
	pos, pending := start, int64(-1)
	for {
		line, err := br.ReadBytes('\n')
		if err != nil { // a half-written last line waits for the next scan
			break
		}
		switch {
		case bytes.Contains(line, []byte("[PACMAN] Running")): // a new command: an unfinished upgrade was aborted
			pending = -1
		case bytes.Contains(line, []byte("starting full system upgrade")):
			pending = pos
		case pending >= 0 && bytes.Contains(line, []byte("transaction completed")):
			n++
			pending = -1
		}
		pos += int64(len(line))
	}
	if pending >= 0 {
		return n, pending
	}
	return n, pos
}

// versionToken is the first word of out's first line that has a digit, without a leading "v".
func versionToken(out string) string {
	line, _, _ := strings.Cut(strings.TrimSpace(out), "\n")
	for _, w := range strings.Fields(line) {
		w = strings.Trim(w, ",;()")
		if strings.ContainsAny(w, "0123456789") {
			return strings.TrimPrefix(w, "v")
		}
	}
	return ""
}

// versionArgs: how each compositor reports its version; anything else is `<bin> --version`.
var versionArgs = map[string][]string{
	"hyprland": {"hyprctl", "version"},
	"niri":     {"niri", "--version"},
	"sway":     {"sway", "--version"},
	"mango":    {"mango", "-v"},
}

func runVersion(bin string) string {
	args, ok := versionArgs[strings.ToLower(bin)]
	if !ok {
		args = []string{bin, "--version"}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, args[0], args[1:]...).Output()
	if err != nil {
		return ""
	}
	return versionToken(string(out))
}

// uptimePID caches the pid procUptime found, so a leased 2 s tick reads one
// process's files instead of walking all of /proc.
var uptimePID struct {
	sync.Mutex
	dir, name, pid string
}

// procUptime is how long the process called name (case-insensitive) has run, from
// /proc/<pid>/stat's start time and /proc/stat's btime. Assumes CLK_TCK = 100.
func procUptime(procDir, name string, now time.Time) time.Duration {
	if name == "" {
		return 0
	}
	var btime int64
	for _, ln := range strings.Split(readFile(filepath.Join(procDir, "stat")), "\n") {
		if v, ok := strings.CutPrefix(ln, "btime "); ok {
			btime, _ = strconv.ParseInt(strings.TrimSpace(v), 10, 64)
		}
	}
	if btime == 0 {
		return 0
	}
	since := func(pid string) (time.Duration, bool) {
		if !strings.EqualFold(strings.TrimSpace(readFile(filepath.Join(procDir, pid, "comm"))), name) {
			return 0, false
		}
		s := readFile(filepath.Join(procDir, pid, "stat"))
		i := strings.LastIndexByte(s, ')') // comm may hold spaces
		if i < 0 {
			return 0, false
		}
		f := strings.Fields(s[i+1:])
		if len(f) < 20 {
			return 0, false
		}
		ticks, err := strconv.ParseInt(f[19], 10, 64) // field 22 overall
		if err != nil {
			return 0, false
		}
		return now.Sub(time.Unix(btime, 0).Add(time.Duration(ticks) * 10 * time.Millisecond)), true
	}
	uptimePID.Lock()
	defer uptimePID.Unlock()
	if uptimePID.dir == procDir && uptimePID.name == name && uptimePID.pid != "" {
		if d, ok := since(uptimePID.pid); ok {
			return d
		}
	}
	uptimePID.dir, uptimePID.name, uptimePID.pid = procDir, name, ""
	ents, _ := os.ReadDir(procDir)
	for _, e := range ents {
		if _, err := strconv.Atoi(e.Name()); err != nil {
			continue
		}
		if d, ok := since(e.Name()); ok {
			uptimePID.pid = e.Name()
			return d
		}
	}
	return 0
}

func currentUser() (name, real string) {
	name = os.Getenv("USER")
	if u, err := user.Current(); err == nil {
		if name == "" {
			name = u.Username
		}
		real, _, _ = strings.Cut(u.Name, ",")
	}
	return name, real
}

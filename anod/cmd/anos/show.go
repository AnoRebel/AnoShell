package main

// What start, stop and restart print. In a terminal: a dot running up and down
// a pill while each step works, then one line saying what happened. Anywhere
// else (a script, a compositor's startup, NO_COLOR): the plain sentences.

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"charm.land/lipgloss/v2"
)

var fancy = func() bool {
	fi, err := os.Stdout.Stat()
	return err == nil && fi.Mode()&os.ModeCharDevice != 0 && os.Getenv("NO_COLOR") == "" && os.Getenv("TERM") != "dumb"
}()

var (
	showBrand  = lipgloss.NewStyle().Foreground(lipgloss.Color("#BD93F9"))
	showAccent = lipgloss.NewStyle().Foreground(lipgloss.Color("#FF79C6")).Bold(true)
	showOK     = lipgloss.NewStyle().Foreground(lipgloss.Color("#50FA7B")).Bold(true)
	showMuted  = lipgloss.NewStyle().Foreground(lipgloss.Color("#7B7F9E"))
)

const pillWidth = 7

// pillAt is where the dot is on a frame: there and back.
func pillAt(frame int) int {
	n := frame % (2 * (pillWidth - 1))
	if n >= pillWidth {
		n = 2*(pillWidth-1) - n
	}
	return n
}

func pillFrame(frame int) string {
	at := pillAt(frame)
	return showBrand.Render("("+strings.Repeat(" ", at)) + showAccent.Render("●") + showBrand.Render(strings.Repeat(" ", pillWidth-1-at)+")")
}

// step runs f, with the pill beside what it is doing.
func step(what string, f func()) {
	if !fancy {
		f()
		return
	}
	done := make(chan struct{})
	go func() { defer close(done); f() }()
	tick := time.NewTicker(45 * time.Millisecond)
	defer tick.Stop()
	for i := 0; ; i++ {
		fmt.Printf("\r\x1b[K %s %s\r", pillFrame(i), showMuted.Render(what))
		select {
		case <-done:
			fmt.Print("\r\x1b[K")
			return
		case <-tick.C:
		}
	}
}

// say prints the outcome: nice (and a detail) in a terminal, else plain.
func say(plain, nice, detail string) {
	if !fancy {
		fmt.Println(plain)
		return
	}
	line := " " + showOK.Render("✓") + " " + nice
	if detail != "" {
		line += "  " + showMuted.Render(detail)
	}
	fmt.Println(line)
}

// leaveGreeting tells the shell about to start to say hello ("start") or that
// it is back ("back"): modules/common/ShellGreeter.qml reads and removes it. A
// shell started any other way (after a crash, a reload) finds none.
func leaveGreeting(kind string) {
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if dir == "" {
		return // no private directory: no greeting
	}
	os.WriteFile(filepath.Join(dir, "anoshell-greeting"), []byte(kind+"\n"), 0o600)
}

// farewell lets the running shell say goodbye and waits for it (at most 5 s;
// an older shell, or one with it off, answers nothing to wait for).
func farewell(kind string) {
	out, err := shellCall("shell", "farewell", kind)
	if err != nil {
		return
	}
	if ms, err := strconv.Atoi(out); err == nil && ms > 0 {
		time.Sleep(min(time.Duration(ms)*time.Millisecond, 5*time.Second))
	}
}

// waitDrawn waits until the shell's bar is up (terminal only: scripts get
// their prompt back as soon as anod answers).
func waitDrawn() bool {
	for end := time.Now().Add(12 * time.Second); time.Now().Before(end); time.Sleep(150 * time.Millisecond) {
		if out, err := shellCall("shell", "settled"); err == nil && out == "true" {
			return true
		}
	}
	return false
}

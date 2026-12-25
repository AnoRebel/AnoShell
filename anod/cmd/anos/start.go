package main

// anos start | stop | restart: one command for a compositor's startup line.
// start runs `anod --supervise`, which starts `qs -c ano`, restarts it after
// crashes and raises its open-file limit.

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"

	"ano/anod/internal/ipc"
)

// anodPath finds anod on PATH, else next to this ano (a compositor's startup
// PATH often lacks ~/.local/bin).
func anodPath() (string, error) {
	if p, err := exec.LookPath("anod"); err == nil {
		return p, nil
	}
	if self, err := os.Executable(); err == nil {
		p := filepath.Join(filepath.Dir(self), "anod")
		if _, err := os.Stat(p); err == nil {
			return p, nil
		}
	}
	return "", fmt.Errorf("anod not found (install it with anod/install.sh or your package manager)")
}

// anodStatus returns anod's status, or ok=false when none answers.
func anodStatus() (st struct {
	PID        int `json:"pid"`
	Supervisor *struct {
		State string `json:"state"`
		PID   int    `json:"pid"`
	} `json:"supervisor"`
}, ok bool) {
	raw, err := ipc.CallTimeout(ipc.DefaultSocketPath(), "status", nil, 2*time.Second)
	if err != nil {
		return st, false
	}
	return st, json.Unmarshal(raw, &st) == nil
}

func startCmd(args []string) int { return startAs("start", args) }

// startAs starts AnoShell; greeting is what the shell says once drawn.
func startAs(greeting string, args []string) int {
	fs := flag.NewFlagSet("start", flag.ExitOnError)
	detach := fs.Bool("d", false, "start in the background and return once it answers")
	fs.Parse(args)

	// The systemd user units (anos setup service enable) start AnoShell instead:
	// never a second shell beside them.
	if serviceInstalled() {
		if serviceActive() {
			fmt.Println("already running as the systemd user service (anoshell.service)")
			return 0
		}
		if serviceEnabled() {
			leaveGreeting(greeting)
			began := time.Now()
			if c := startService(); c != 0 {
				return c
			}
			started("started the AnoShell user service", greeting, "as a user service", began)
			return 0
		}
	}
	if st, ok := anodStatus(); ok {
		if st.Supervisor != nil {
			fmt.Printf("already running (anod %d, shell %d)\n", st.PID, st.Supervisor.PID)
			return 0
		}
		fmt.Fprintf(os.Stderr, "anos: anod %d is running without the shell supervisor; use: anos restart\n", st.PID)
		return 1
	}
	anod, err := anodPath()
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos:", err)
		return 1
	}
	argv := []string{anod, "--supervise"}
	leaveGreeting(greeting)
	began := time.Now()
	if !*detach {
		// Replace ano so the compositor (or terminal) owns anod directly.
		err = syscall.Exec(anod, argv, os.Environ())
		fmt.Fprintln(os.Stderr, "anos:", err)
		return 1
	}
	c := exec.Command(anod, argv[1:]...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true} // outlives this terminal
	if err := c.Start(); err != nil {                  // anod logs to ~/.local/state/ano/anod.log
		fmt.Fprintln(os.Stderr, "anos:", err)
		return 1
	}
	c.Process.Release()
	pid := 0
	step("waking anod", func() {
		for range 50 {
			if st, ok := anodStatus(); ok {
				pid = st.PID
				return
			}
			time.Sleep(100 * time.Millisecond)
		}
	})
	if pid != 0 {
		started(fmt.Sprintf("started (anod %d)", pid), greeting, fmt.Sprintf("anod %d", pid), began)
		return 0
	}
	fmt.Fprintln(os.Stderr, "anos: anod didn't answer within 5 s; see ~/.local/state/ano/anod.log")
	return 1
}

// started reports a start: plain at once, or in a terminal once the bar is up.
func started(plain, greeting, detail string, began time.Time) {
	if fancy {
		drawn := false
		step("drawing the shell", func() { drawn = waitDrawn() })
		if !drawn {
			say(plain, "AnoShell is starting", detail+" · still drawing; `anos doctor` says why if it stays away")
			return
		}
	}
	nice := "AnoShell is up"
	if greeting == "back" {
		nice = "AnoShell is back"
	}
	say(plain, nice, fmt.Sprintf("in %.1f s · %s", time.Since(began).Seconds(), detail))
}

// stopCmd stops AnoShell; kind ("stop" or "restart") is what the shell says first.
func stopCmd(kind string) int {
	step("saying goodbye", func() { farewell(kind) })
	if serviceInstalled() && (systemctlQuiet("is-active", "anoshell.service") || systemctlQuiet("is-active", "anod.service")) {
		var err error
		step("stopping", func() { err = systemctl(append([]string{"stop"}, serviceUnits...)...) })
		if err != nil {
			fmt.Fprintln(os.Stderr, "anos: systemctl --user stop:", err)
			return 1
		}
		asleep("stopped (the systemd user service)", kind)
		return 0
	}
	stopped := false
	if _, ok := anodStatus(); ok {
		// anod stops the shell it supervises on the way out.
		ipc.Call(ipc.DefaultSocketPath(), "shutdown", nil)
		step("stopping", func() {
			for range 50 {
				if _, ok := anodStatus(); !ok {
					return
				}
				time.Sleep(100 * time.Millisecond)
			}
		})
		if _, ok := anodStatus(); ok {
			fmt.Fprintln(os.Stderr, "anos: anod didn't stop within 5 s")
			return 1
		}
		stopped = true
	}
	// A shell started on its own (`qs -c ano`), not by anod.
	if exec.Command("qs", "kill", "-c", "ano").Run() == nil {
		stopped = true
	}
	if stopped {
		asleep("stopped", kind)
	} else {
		fmt.Println("not running")
	}
	return 0
}

// asleep reports a stop; a restart goes straight on to its start.
func asleep(plain, kind string) {
	if fancy && kind == "restart" {
		return
	}
	say(plain, "AnoShell is asleep", "wake it with: anos start -d")
}

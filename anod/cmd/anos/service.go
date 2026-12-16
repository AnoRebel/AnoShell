package main

// anos setup service enable|disable|status: AnoShell as systemd user units,
// an alternative to `anos start` in the compositor's autostart.
//
//   anod.service      the daemon (no --supervise: systemd restarts the shell)
//   anoshell.service  qs -c ano; Requires= and After= anod.service
//
// Both are PartOf= and WantedBy= graphical-session.target (systemd.special(7)):
// they start when the session's target is reached and stop with it. Not every
// compositor reaches that target (docs/installation.md), so `anos start`, still
// in every bundled config's autostart, starts the units itself when they are
// enabled, after importing the session's environment, and never starts a
// second shell beside them.

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

var serviceUnits = []string{"anod.service", "anoshell.service"}

func unitDir() string {
	return filepath.Join(configHome(), "systemd", "user")
}

func configHome() string {
	c := os.Getenv("XDG_CONFIG_HOME")
	if c == "" {
		h, _ := os.UserHomeDir()
		c = filepath.Join(h, ".config")
	}
	return c
}

// unitText renders the two units with the installed binaries' paths.
func unitText(anod, qs string) map[string]string {
	limits := "StartLimitIntervalSec=60\nStartLimitBurst=5\n"
	return map[string]string{
		"anod.service": "# Written by `anos setup service enable`; `anos setup service disable` removes it.\n" +
			"[Unit]\nDescription=AnoShell daemon (anod)\nDocumentation=https://anoshell.anorebel.net/docs/installation\n" +
			"PartOf=graphical-session.target\nAfter=graphical-session.target\n" + limits +
			"\n[Service]\nExecStart=" + anod + "\nRestart=on-failure\nRestartSec=2\n" +
			"\n[Install]\nWantedBy=graphical-session.target\n",
		"anoshell.service": "# Written by `anos setup service enable`; `anos setup service disable` removes it.\n" +
			"[Unit]\nDescription=AnoShell (qs -c ano)\nDocumentation=https://anoshell.anorebel.net/docs/installation\n" +
			"PartOf=graphical-session.target\nRequires=anod.service\nAfter=anod.service graphical-session.target\n" + limits +
			// The open-file limit anod --supervise raises for the shell.
			"\n[Service]\nExecStart=" + qs + " -c ano\nLimitNOFILE=65536\nRestart=on-failure\nRestartSec=2\n" +
			"\n[Install]\nWantedBy=graphical-session.target\n",
	}
}

func systemctl(args ...string) error {
	c := exec.Command("systemctl", append([]string{"--user"}, args...)...)
	c.Stdout, c.Stderr = os.Stdout, os.Stderr
	return c.Run()
}

// systemctlTimeout bounds systemctlQuiet: long for start/stop/restart (a busy
// manager at login must not read as "not active" and start a second shell),
// 2 s for doctor (which sets it), where a silent manager would hold each
// question ~25 s.
var systemctlTimeout = 15 * time.Second

// systemctlQuiet asks the user manager a yes/no question.
func systemctlQuiet(args ...string) bool {
	ctx, cancel := context.WithTimeout(context.Background(), systemctlTimeout)
	defer cancel()
	return exec.CommandContext(ctx, "systemctl", append([]string{"--user", "--quiet"}, args...)...).Run() == nil
}

// serviceInstalled: our unit files are there.
func serviceInstalled() bool {
	_, err := os.Stat(filepath.Join(unitDir(), "anoshell.service"))
	return err == nil
}

// serviceEnabled / serviceActive: the shell's unit (only asked when installed).
func serviceEnabled() bool {
	return serviceInstalled() && systemctlQuiet("is-enabled", "anoshell.service")
}
func serviceActive() bool {
	return serviceInstalled() && systemctlQuiet("is-active", "anoshell.service")
}

// sessionEnv names the variables the units need from the compositor's
// session: the display, the backend's socket, and what the shell reads.
var sessionEnv = []string{"WAYLAND_DISPLAY", "DISPLAY", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "XDG_SESSION_DESKTOP",
	"HYPRLAND_INSTANCE_SIGNATURE", "NIRI_SOCKET", "SWAYSOCK", "MANGO_INSTANCE_SIGNATURE", "LABWC_PID", "UMBRIEL_SOCKET",
	"XCURSOR_THEME", "XCURSOR_SIZE", "QT_QPA_PLATFORMTHEME", "QT_QPA_PLATFORM"}

// startService hands the session's environment to the user manager (unsetting
// what an earlier session of another compositor left there, so the shell
// can't pick the wrong backend), then (re)starts the units. Only called when
// anoshell.service isn't active.
func startService() int {
	var set, unset []string
	for _, k := range sessionEnv {
		if v, ok := os.LookupEnv(k); ok && v != "" {
			set = append(set, k+"="+v)
		} else {
			unset = append(unset, k)
		}
	}
	if len(unset) > 0 {
		systemctl(append([]string{"unset-environment"}, unset...)...)
	}
	if len(set) > 0 {
		if err := systemctl(append([]string{"set-environment"}, set...)...); err != nil {
			fmt.Fprintln(os.Stderr, "anos: systemctl --user set-environment:", err)
			return 1
		}
	}
	// Units from an earlier session that didn't stop them (no
	// graphical-session.target, a TTY switch, lingering) may have hit the start
	// limit or left an anod bound to that session: clear and restart both.
	systemctl("reset-failed", "anod.service", "anoshell.service")
	if err := systemctl("restart", "anod.service", "anoshell.service"); err != nil {
		fmt.Fprintln(os.Stderr, "anos: systemctl --user restart anod.service anoshell.service:", err)
		return 1
	}
	fmt.Println("started the AnoShell user service")
	return 0
}

func serviceCmd(args []string) int {
	usage := "usage: anos setup service enable [--dry-run] | disable [--dry-run] | status"
	if len(args) == 0 {
		fmt.Fprintln(os.Stderr, usage)
		return 2
	}
	dry := len(args) > 1 && args[1] == "--dry-run"
	dir := unitDir()
	switch args[0] {
	case "enable":
		anod := binPath("anod")
		if _, err := os.Stat(anod); err != nil {
			if p, err := exec.LookPath("anod"); err == nil {
				anod = p
			} else {
				fmt.Fprintln(os.Stderr, "anos: anod isn't installed")
				return 1
			}
		}
		qs, err := exec.LookPath("qs")
		if err != nil {
			fmt.Fprintln(os.Stderr, "anos: qs (Quickshell) isn't on PATH")
			return 1
		}
		units := unitText(anod, qs)
		for _, u := range serviceUnits {
			p := filepath.Join(dir, u)
			fmt.Println("→ write", p)
			if dry {
				continue
			}
			if err := os.MkdirAll(dir, 0o755); err != nil {
				fmt.Fprintln(os.Stderr, "anos:", err)
				return 1
			}
			if err := os.WriteFile(p, []byte(units[u]), 0o644); err != nil {
				fmt.Fprintln(os.Stderr, "anos:", err)
				return 1
			}
		}
		fmt.Println("→ systemctl --user daemon-reload; systemctl --user enable", strings.Join(serviceUnits, " "))
		if dry {
			return 0
		}
		if err := systemctl("daemon-reload"); err != nil {
			fmt.Fprintln(os.Stderr, "anos: systemctl --user daemon-reload:", err)
			return 1
		}
		if err := systemctl(append([]string{"enable"}, serviceUnits...)...); err != nil {
			fmt.Fprintln(os.Stderr, "anos: systemctl --user enable:", err)
			return 1
		}
		fmt.Println("enabled: AnoShell starts with your graphical session (the bundled configs' `anos start` starts it where the session doesn't)")
		return 0
	case "disable":
		fmt.Println("→ systemctl --user disable --now", strings.Join(serviceUnits, " "), "; remove the unit files")
		if dry {
			return 0
		}
		if serviceInstalled() {
			systemctl(append([]string{"disable", "--now"}, serviceUnits...)...)
		}
		for _, u := range serviceUnits {
			if err := os.Remove(filepath.Join(dir, u)); err != nil && !os.IsNotExist(err) {
				fmt.Fprintln(os.Stderr, "anos:", err)
				return 1
			}
		}
		systemctl("daemon-reload")
		fmt.Println("disabled: start AnoShell from your compositor's autostart (`anos start`)")
		return 0
	case "status":
		if !serviceInstalled() {
			fmt.Println("not installed (AnoShell starts from your compositor's autostart: `anos start`)")
			return 0
		}
		for _, u := range serviceUnits {
			en, _ := exec.Command("systemctl", "--user", "is-enabled", u).Output()
			ac, _ := exec.Command("systemctl", "--user", "is-active", u).Output()
			fmt.Printf("%-17s %s, %s\n", u, strings.TrimSpace(string(en)), strings.TrimSpace(string(ac)))
		}
		return 0
	}
	fmt.Fprintln(os.Stderr, usage)
	return 2
}

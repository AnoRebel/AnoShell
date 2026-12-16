package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

// compCheck runs comp's own config checker on its config under cfgHome (and
// with it, the user's files it loads). ran is false when there is no checker
// or config; out is the checker's findings.
func compCheck(comp, cfgHome string, timeout time.Duration) (ran, ok bool, out string) {
	type checker struct {
		bin, cfg string
		args     []string
		env      []string
		bad      *regexp.Regexp // findings that fail even with exit status 0
	}
	var c checker
	switch comp {
	case "hyprland":
		c = checker{bin: "Hyprland", cfg: "hypr/hyprland.lua", args: []string{"--verify-config", "-c"}, bad: regexp.MustCompile(`(?i)error`)}
	case "niri":
		c = checker{bin: "niri", cfg: "niri/config.kdl", args: []string{"validate", "-c"}}
	case "sway":
		// -C still creates a backend: headless, so it never touches the session's seat.
		c = checker{bin: "sway", cfg: "sway/config", args: []string{"-C", "-c"},
			env: []string{"WLR_BACKENDS=headless", "WLR_RENDERER=pixman", "WLR_LIBINPUT_NO_DEVICES=1"}, bad: regexp.MustCompile(`\[ERROR\]`)}
	case "mango":
		c = checker{bin: "mango", cfg: "mango/config.conf", args: []string{"-p", "-c"}}
	case "umbriel":
		c = checker{bin: "umbriel", cfg: "umbriel/config.toml", args: []string{"config", "validate", "-c"}, bad: regexp.MustCompile(`(?i)warning|invalid|error`)}
	case "labwc":
		// No checker: your startup lines must at least parse.
		c = checker{bin: "sh", cfg: "anoshell/compositors/labwc/custom-autostart", args: []string{"-n"}}
	default:
		return false, false, ""
	}
	path := filepath.Join(cfgHome, c.cfg)
	if _, err := os.Stat(path); err != nil || !have(c.bin) {
		return false, false, ""
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, c.bin, append(c.args, path)...)
	cmd.Env = append(os.Environ(), c.env...)
	cmd.WaitDelay = time.Second // a child holding the output pipe open can't outlast the timeout
	b, err := cmd.CombinedOutput()
	out = strings.TrimSpace(string(b))
	ok = err == nil && (c.bad == nil || !c.bad.MatchString(out))
	if ctx.Err() != nil {
		out = "the checker timed out"
	}
	return true, ok, out
}

// lastLines is the end of a checker's output, for a one-line report.
func lastLines(s string, n int) string {
	l := strings.Split(s, "\n")
	if len(l) > n {
		l = l[len(l)-n:]
	}
	return strings.Join(l, " / ")
}

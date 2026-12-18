package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
	"ano/anod/internal/keybinds"
	"ano/anod/internal/updates"
)

// registerUpdates serves Settings → Updates and `anos update` (internal/updates).
//
//	updates.status    {channel?}               → Status (as last checked; no network)
//	updates.check     {channel?}               → Status after fetching the channel
//	updates.apply     {channel?, allowSwitch?} → Result + {compositorReloaded, message}
//	updates.restart                            → true (restarts anod and the shell, detached)
//	updates.changelog                          → [Section] of the checkout's CHANGELOG.md
//
// The status is also broadcast as the "updates.status" event after each check
// and apply, and apply's answer as "updates.applied". With updates.autoCheck (default on) anod checks once a day and
// notifies once per new version.
func registerUpdates(ctx context.Context, srv *ipc.Server) {
	u := &updater{srv: srv, state: filepath.Join(xdgState(), "anoshell", "updates.json")}
	u.load()
	srv.HandleSlow("updates.status", func(raw json.RawMessage) (any, error) {
		return u.status(u.channel(raw), false), nil
	})
	srv.HandleSlow("updates.check", func(raw json.RawMessage) (any, error) {
		return u.status(u.channel(raw), true), nil
	})
	srv.HandleSlow("updates.apply", func(raw json.RawMessage) (any, error) {
		var p struct {
			AllowSwitch bool `json:"allowSwitch"`
		}
		json.Unmarshal(raw, &p)
		return u.apply(u.channel(raw), p.AllowSwitch)
	})
	srv.Handle("updates.restart", func(json.RawMessage) (any, error) { return true, restartDetached() })
	srv.Handle("updates.changelog", func(json.RawMessage) (any, error) {
		b, err := os.ReadFile(filepath.Join(config.ShellDir(), "CHANGELOG.md"))
		if err != nil {
			return []updates.Section{}, nil
		}
		return updates.Parse(string(b)), nil
	})
	go u.daily(ctx)
}

type updater struct {
	srv   *ipc.Server
	state string
	mu    sync.Mutex // one git operation at a time
	// Persisted: when the last fetch ran and which target was notified.
	Checked  int64  `json:"checked"`
	Notified string `json:"notified"`
}

func (u *updater) load() {
	if b, err := os.ReadFile(u.state); err == nil {
		json.Unmarshal(b, u)
	}
}

func (u *updater) save() {
	b, _ := json.Marshal(u)
	os.MkdirAll(filepath.Dir(u.state), 0o700)
	if err := os.WriteFile(u.state, b, 0o600); err != nil {
		log.Printf("updates: %v", err)
	}
}

// channel: the request's, else updates.channel when you set it, else the
// checkout's branch (updates.ResolveChannel).
func (u *updater) channel(raw json.RawMessage) string {
	var p struct {
		Channel string `json:"channel"`
	}
	json.Unmarshal(raw, &p)
	if p.Channel == "" {
		p.Channel = userChannel()
	}
	return updates.ResolveChannel(config.ShellDir(), p.Channel)
}

// userChannel is updates.channel from the user's own config ("" when unset:
// the bundled default doesn't count, so a dev checkout stays on dev).
func userChannel() string {
	m, _ := config.Load(config.UserPath())
	return config.String(m, "updates.channel", "")
}

func (u *updater) status(channel string, fetch bool) updates.Status {
	u.mu.Lock()
	defer u.mu.Unlock()
	dir := config.ShellDir()
	if config.Packaged() {
		return updates.Status{Channel: channel, Error: "AnoShell came from a package here: update it with your package manager", Changelog: []updates.Section{}, Commits: []string{}, Actions: []updates.Action{}}
	}
	var fetchErr error
	if fetch {
		if fetchErr = updates.Fetch(dir, channel); fetchErr == nil {
			u.Checked = time.Now().Unix()
			u.save()
		}
	}
	st := updates.Inspect(dir, channel)
	st.Checked = u.Checked
	if fetchErr != nil {
		st.Error = "couldn't check: " + firstLine(fetchErr.Error())
	}
	if fetch {
		u.srv.Broadcast("updates.status", st)
	}
	return st
}

func firstLine(s string) string {
	for i, c := range s {
		if c == '\n' {
			return s[:i]
		}
	}
	return s
}

func (u *updater) apply(channel string, allowSwitch bool) (any, error) {
	u.mu.Lock()
	dir := config.ShellDir()
	if config.Packaged() {
		u.mu.Unlock()
		return nil, ipc.Errorf(ipc.CodeFailed, "AnoShell came from a package here: update it with your package manager")
	}
	res, err := updates.Apply(dir, channel, allowSwitch, log.Printf)
	u.mu.Unlock()
	if err != nil {
		return nil, ipc.Errorf(ipc.CodeFailed, "%v", err)
	}
	out := map[string]any{"result": res}
	for _, a := range res.Actions {
		if a.Kind == "compositor" && a.Compositor == keybinds.SessionCompositor() {
			msg, err := reloadCompositor(a.Compositor)
			if err != nil {
				msg = fmt.Sprintf("couldn't reload %s: %v", a.Compositor, err)
			}
			out["compositorReloaded"] = msg
		}
	}
	if res.Rebuilt {
		// The new anos carries the new config schema (as anos setup refresh does).
		if _, err := os.Stat(config.UserPath()); err == nil {
			if b, err := exec.Command(anosPath(), "config", "migrate").CombinedOutput(); err != nil {
				log.Printf("updates: config migrate: %v: %s", err, b)
			}
		}
	}
	u.srv.Broadcast("updates.status", u.status(channel, false))
	u.srv.Broadcast("updates.applied", out) // Settings shows what's left, also after `anos update`
	return out, nil
}

// daily checks once a day while updates.autoCheck is on (an hourly look at
// when the last check ran, so a suspended laptop catches up on wake).
func (u *updater) daily(ctx context.Context) {
	select {
	case <-ctx.Done():
		return
	case <-time.After(2 * time.Minute): // not during login
	}
	t := time.NewTicker(time.Hour)
	defer t.Stop()
	for {
		m, _ := config.Effective()
		if config.Bool(m, "updates.autoCheck", true) && !config.Packaged() && time.Since(time.Unix(u.Checked, 0)) > 24*time.Hour {
			ch := u.channel(nil)
			st := u.status(ch, true)
			u.notifyOnce(st)
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// notifyOnce tells the user about an update the first time a check finds it.
func (u *updater) notifyOnce(st updates.Status) {
	if st.Error != "" || !st.Available || st.Switch {
		return
	}
	sha, _ := updates.Git(config.ShellDir(), "rev-parse", st.Target)
	key := st.Channel + ":" + sha
	u.mu.Lock()
	seen := u.Notified == key
	if !seen {
		u.Notified = key
		u.save()
	}
	u.mu.Unlock()
	if seen {
		return
	}
	title := "AnoShell " + st.Latest + " is available"
	if st.Channel == "dev" && st.Latest == st.Installed {
		title = fmt.Sprintf("AnoShell dev: %d new change(s)", st.Behind)
	}
	if err := exec.Command("notify-send", "-a", "Ano Shell", "-i", "system-software-update", title,
		"Settings → Updates shows what changed and installs it.").Run(); err != nil {
		log.Printf("updates: notify: %v", err)
	}
}

// reloadCompositor makes the running compositor re-read its config.
func reloadCompositor(name string) (string, error) {
	switch name {
	case "hyprland":
		return "Hyprland reloaded", exec.Command("hyprctl", "reload").Run()
	case "sway":
		return "sway reloaded", exec.Command("swaymsg", "reload").Run()
	case "labwc":
		return "labwc reloaded", exec.Command("labwc", "--reconfigure").Run()
	case "niri":
		return "niri reloads its config by itself", nil
	case "mango":
		c, err := net.DialTimeout("unix", os.Getenv("MANGO_INSTANCE_SIGNATURE"), 2*time.Second)
		if err != nil {
			return "", err
		}
		defer c.Close()
		_, err = c.Write([]byte("dispatch reload_config\n"))
		return "mango reloaded", err
	}
	return "reload " + name + "'s config to pick up the change", nil
}

func anosPath() string {
	if p, err := exec.LookPath("anos"); err == nil {
		return p
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, ".local", "bin", "anos")
}

// restartDetached restarts anod and the shell from outside anod: systemd
// restarts its unit (anoshell.service follows), otherwise `anos restart` in a
// session of its own outlives this anod.
func restartDetached() error {
	if os.Getenv("INVOCATION_ID") != "" { // started by systemd
		return exec.Command("systemctl", "--user", "--no-block", "restart", "anod.service").Run()
	}
	c := exec.Command(anosPath(), "restart")
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := c.Start(); err != nil {
		return err
	}
	return c.Process.Release()
}

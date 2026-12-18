package main

// anos update: Settings → Updates from a terminal. anod does the work when
// it runs (so the shell sees the result); otherwise internal/updates here.

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"strings"
	"time"

	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
	"ano/anod/internal/updates"
)

const updateUsage = `usage: anos update [--check] [--channel stable|dev] [--allow-switch] [--json]

  Fast-forwards the shell checkout to its update channel (updates.channel:
  stable = the newest release, dev = the dev branch), rebuilds anod + anos
  when they changed, and says what else the update needs (a restart, a
  compositor reload, logging out). Uncommitted changes or local commits that
  diverge are refused (anos setup update --force handles those).

  --check          only check and show what changed
  --channel C      use this channel instead of updates.channel
  --allow-switch   a channel switch that leaves local commits may proceed
                   (they are kept on an ano-backup/<time> branch)
  --json           machine-readable output
`

func updateCmd(args []string) int {
	fs := flag.NewFlagSet("update", flag.ExitOnError)
	fs.Usage = func() { fmt.Fprint(os.Stderr, updateUsage) }
	check := fs.Bool("check", false, "only check")
	channel := fs.String("channel", "", "stable or dev")
	allow := fs.Bool("allow-switch", false, "allow a channel switch that leaves local commits")
	asJSON := fs.Bool("json", false, "JSON output")
	fs.Parse(args)
	if *channel != "" && *channel != "stable" && *channel != "dev" {
		fmt.Fprintln(os.Stderr, "anos update: --channel is stable or dev")
		return 2
	}
	if *channel == "" { // updates.channel when you set it, else the checkout's branch
		m, _ := config.Load(config.UserPath())
		*channel = updates.ResolveChannel(config.ShellDir(), config.String(m, "updates.channel", ""))
	}
	if config.Packaged() {
		fmt.Fprintf(os.Stderr, "anos update: the shell at %s came from a package; update it with your package manager\n", config.ShellDir())
		return 1
	}

	st, err := updateCheck(*channel)
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos update:", err)
		return 1
	}
	if *asJSON && *check {
		b, _ := json.MarshalIndent(st, "", "  ")
		fmt.Println(string(b))
		return 0
	}
	if st.Error != "" {
		fmt.Fprintln(os.Stderr, "anos update:", st.Error)
		return 1
	}
	if !st.Available {
		fmt.Printf("AnoShell %s is up to date (%s channel)\n", st.Installed, st.Channel)
		return 0
	}
	printOffer(st)
	if *check {
		return 0
	}
	if st.Diverged {
		fmt.Fprintf(os.Stderr, "anos update: %d local commit(s) diverge from %s; rebase or merge by hand (or `anos setup update --force`)\n", st.Ahead, st.Target)
		return 1
	}
	if st.NeedsConsent && !*allow {
		if !isTerminal() || !confirm(fmt.Sprintf("Switching to %s leaves %d local commit(s) behind (kept on a backup branch). Switch? [y/N] ", st.Target, st.Ahead)) {
			fmt.Fprintln(os.Stderr, "anos update: not switching (--allow-switch to agree)")
			return 1
		}
		*allow = true
	}
	res, compositor, err := updateApply(*channel, *allow)
	if err != nil {
		fmt.Fprintln(os.Stderr, "anos update:", err)
		return 1
	}
	if *asJSON {
		b, _ := json.MarshalIndent(res, "", "  ")
		fmt.Println(string(b))
		return 0
	}
	if res.UpToDate {
		fmt.Println("already up to date")
		return 0
	}
	if res.From == res.To {
		fmt.Printf("AnoShell %s: anod + anos rebuilt\n", res.Version)
	} else {
		fmt.Printf("updated %s → %s (AnoShell %s)\n", res.From, res.To, res.Version)
	}
	if res.Backup != "" {
		fmt.Printf("your local commits are on the branch %s\n", res.Backup)
	}
	for _, a := range res.Actions {
		switch a.Kind {
		case "reload":
			fmt.Println("· the shell reloads by itself")
		case "compositor":
			if compositor != "" {
				fmt.Println("· " + compositor)
			} else {
				fmt.Printf("· %s's bundled config changed (reloaded when it is the one running)\n", a.Compositor)
			}
		case "restart":
			fmt.Println("· anod + anos were rebuilt: run `anos restart` to use them")
		case "logout":
			fmt.Println("· log out and back in to finish: " + a.Why)
		}
	}
	return 0
}

func printOffer(st updates.Status) {
	if st.Rebuild && st.Behind == 0 && !st.Switch {
		fmt.Println("The last update's rebuild of anod + anos didn't finish; updating tries it again")
		return
	}
	if st.Switch {
		fmt.Printf("Switch to the %s channel: %s (AnoShell %s → %s)\n", st.Channel, st.Target, st.Installed, st.Latest)
	} else {
		fmt.Printf("AnoShell %s is available (installed %s, %d commit(s) behind %s)\n", st.Latest, st.Installed, st.Behind, st.Target)
	}
	for _, s := range st.Changelog {
		fmt.Printf("\n## %s %s\n%s\n", s.Version, s.Date, s.Body)
	}
	if len(st.Changelog) == 0 && len(st.Commits) > 0 {
		fmt.Println("\nChanges:")
		for _, c := range st.Commits {
			fmt.Println("  - " + c)
		}
	}
	if len(st.Actions) > 0 {
		var w []string
		for _, a := range st.Actions {
			w = append(w, a.Kind)
		}
		fmt.Printf("\nAfterwards: %s\n", strings.Join(w, ", "))
	}
	fmt.Println()
}

func updateCheck(channel string) (updates.Status, error) {
	var st updates.Status
	if raw, err := ipc.CallTimeout(ipc.DefaultSocketPath(), "updates.check", map[string]any{"channel": channel}, 3*time.Minute); err == nil {
		return st, json.Unmarshal(raw, &st)
	} else if !errors.Is(err, ipc.ErrNotRunning) && !strings.Contains(err.Error(), "unknown_method") {
		return st, plainErr(err)
	}
	dir := config.ShellDir()
	if err := updates.Fetch(dir, channel); err != nil {
		return st, fmt.Errorf("couldn't check: %w", err)
	}
	return updates.Inspect(dir, channel), nil
}

func updateApply(channel string, allow bool) (updates.Result, string, error) {
	var out struct {
		Result     updates.Result `json:"result"`
		Compositor string         `json:"compositorReloaded"`
	}
	raw, err := ipc.CallTimeout(ipc.DefaultSocketPath(), "updates.apply", map[string]any{"channel": channel, "allowSwitch": allow}, 20*time.Minute)
	if err == nil {
		err = json.Unmarshal(raw, &out)
		return out.Result, out.Compositor, err
	}
	if !errors.Is(err, ipc.ErrNotRunning) && !strings.Contains(err.Error(), "unknown_method") {
		return out.Result, "", plainErr(err)
	}
	res, err := updates.Apply(config.ShellDir(), channel, allow, func(f string, a ...any) { fmt.Printf(f+"\n", a...) })
	return res, "", err
}

// plainErr drops anod's error code ("failed: …") from the message.
func plainErr(err error) error {
	var e *ipc.Error
	if errors.As(err, &e) {
		return errors.New(e.Message)
	}
	return err
}

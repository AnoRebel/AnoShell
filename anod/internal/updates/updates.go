// Package updates checks the shell checkout against its update channel and
// applies an update: fast-forward only, never over uncommitted changes, the
// same rules as `anos setup update` without --force. anod runs it for
// Settings → Updates (and its daily check); `anos update` calls anod, or this
// package directly when anod isn't running.
//
// Channels: stable follows the newest release tag on the remote's main,
// dev follows the remote's dev branch.
package updates

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"ano/anod/internal/overrides"
)

// Branch is the branch a channel follows.
func Branch(channel string) string {
	if channel == "dev" {
		return "dev"
	}
	return "main"
}

// ResolveChannel is the channel to use: the one asked for (the request,
// --channel, or updates.channel in the user's config), else the checkout's
// own: dev on the dev branch, stable otherwise (as anod/install.sh picks).
func ResolveChannel(dir, explicit string) string {
	if explicit == "stable" || explicit == "dev" {
		return explicit
	}
	if b, _ := Git(dir, "branch", "--show-current"); b == "dev" {
		return "dev"
	}
	return "stable"
}

// Status is what a check found.
type Status struct {
	Channel      string    `json:"channel"`
	Branch       string    `json:"branch"`       // the checkout's branch
	Target       string    `json:"target"`       // what the channel offers: a tag (stable) or <remote>/dev
	Installed    string    `json:"installed"`    // the checkout's version
	Latest       string    `json:"latest"`       // the target's version
	Behind       int       `json:"behind"`       // target commits the checkout doesn't have
	Ahead        int       `json:"ahead"`        // local commits the target doesn't have
	Available    bool      `json:"available"`    // there is something to update to
	Switch       bool      `json:"switch"`       // applying moves the checkout to another branch
	NeedsConsent bool      `json:"needsConsent"` // that move leaves local commits (kept on a backup branch)
	Dirty        bool      `json:"dirty"`
	Changelog    []Section `json:"changelog"` // CHANGELOG.md sections between installed and latest
	Commits      []string  `json:"commits"`   // commit subjects, when the changelog has no new section
	Actions      []Action  `json:"actions"`   // what applying it needs afterwards
	Checked      int64     `json:"checked"`   // unix seconds of the last fetch (0: never)
	Error        string    `json:"error,omitempty"`
}

// Result is what Apply did.
type Result struct {
	From     string   `json:"from"`
	To       string   `json:"to"`
	Version  string   `json:"version"`
	Actions  []Action `json:"actions"`
	Rebuilt  bool     `json:"rebuilt"`
	Branch   string   `json:"branch"`
	Backup   string   `json:"backup,omitempty"` // branch keeping local commits a channel switch left
	UpToDate bool     `json:"upToDate"`
}

// ErrNeedsConsent: the channel switch would leave local commits behind.
var ErrNeedsConsent = errors.New("switching channels leaves local commits behind")

// Hooks the tests replace.
var (
	// Build rebuilds anod + anos after anod/ changed (install.sh, as anos setup does).
	Build = func(dir string, logf func(string, ...any)) error {
		args := []string{"install.sh"}
		if _, err := exec.LookPath("go"); err != nil {
			args = append(args, "--prebuilt")
		}
		c := exec.Command("bash", args...)
		c.Dir = filepath.Join(dir, "anod")
		out, err := c.CombinedOutput()
		if err != nil {
			return fmt.Errorf("rebuild anod: %w: %s", err, strings.TrimSpace(tail(string(out), 400)))
		}
		logf("%s", strings.TrimSpace(tail(string(out), 400)))
		return nil
	}
	// KeepLegacy moves old in-checkout compositor edits out of the way first.
	KeepLegacy = KeepLegacyEdits
)

func tail(s string, n int) string {
	if len(s) > n {
		return "…" + s[len(s)-n:]
	}
	return s
}

// Git runs git in dir and returns trimmed stdout; it never prompts.
func Git(dir string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	c := exec.CommandContext(ctx, "git", append([]string{"-C", dir}, args...)...)
	c.Env = append(os.Environ(), "GIT_TERMINAL_PROMPT=0", "GIT_ASKPASS=true")
	var stderr strings.Builder
	c.Stderr = &stderr
	out, err := c.Output()
	if err != nil && stderr.Len() > 0 {
		err = fmt.Errorf("%w: %s", err, strings.TrimSpace(stderr.String()))
	}
	return strings.TrimSpace(string(out)), err
}

// Remote is the remote the checkout follows (its branch's, else origin).
func Remote(dir string) string {
	if b, _ := Git(dir, "branch", "--show-current"); b != "" {
		if r, _ := Git(dir, "config", "branch."+b+".remote"); r != "" && r != "." {
			return r
		}
	}
	return "origin"
}

// Fetch brings the channel's branch and the tags from the remote.
func Fetch(dir, channel string) error {
	r, b := Remote(dir), Branch(channel)
	_, err := Git(dir, "fetch", "--quiet", "--tags", r, "+refs/heads/"+b+":refs/remotes/"+r+"/"+b)
	return err
}

// target is the ref the channel offers: the newest release tag on the
// remote's main (stable; the branch tip when it has none), the dev tip.
func target(dir, channel string) (string, error) {
	tip := Remote(dir) + "/" + Branch(channel)
	if _, err := Git(dir, "rev-parse", "--verify", "--quiet", tip+"^{commit}"); err != nil {
		return "", fmt.Errorf("%s isn't fetched (check first, or the remote has no %s branch)", tip, Branch(channel))
	}
	if channel != "dev" {
		if tag, err := Git(dir, "describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", tip); err == nil && tag != "" {
			return tag, nil
		}
	}
	return tip, nil
}

var versionRE = regexp.MustCompile(`(?m)^var Version = "([^"]+)"`)

// VersionAt is the release version recorded at a revision.
func VersionAt(dir, rev string) string {
	src, err := Git(dir, "show", rev+":anod/internal/version/version.go")
	if err != nil {
		return ""
	}
	if m := versionRE.FindStringSubmatch(src); m != nil {
		return m[1]
	}
	return ""
}

func count(dir, rng string) int {
	s, err := Git(dir, "rev-list", "--count", rng)
	if err != nil {
		return 0
	}
	var n int
	fmt.Sscan(s, &n)
	return n
}

func isAncestor(dir, a, b string) bool {
	_, err := Git(dir, "merge-base", "--is-ancestor", a, b)
	return err == nil
}

// Inspect compares the checkout with the channel's target as last fetched.
func Inspect(dir, channel string) Status {
	st := Status{Channel: channel, Changelog: []Section{}, Commits: []string{}, Actions: []Action{}}
	if _, err := Git(dir, "rev-parse", "--git-dir"); err != nil {
		st.Error = dir + " is not a git checkout"
		return st
	}
	st.Branch, _ = Git(dir, "branch", "--show-current")
	st.Installed = VersionAt(dir, "HEAD")
	dirty, _ := Git(dir, "status", "--porcelain", "--untracked-files=no")
	st.Dirty = dirty != ""
	t, err := target(dir, channel)
	if err != nil {
		st.Error = err.Error()
		return st
	}
	st.Target = t
	st.Latest = VersionAt(dir, t)
	st.Behind = count(dir, "HEAD.."+t)
	st.Ahead = count(dir, t+"..HEAD")
	st.Switch = st.Branch != Branch(channel)
	if st.Switch {
		st.NeedsConsent = !switchIsSafe(dir, channel, t)
	}
	st.Available = st.Behind > 0 || st.Switch
	if !st.Available {
		return st
	}
	if md, err := Git(dir, "show", t+":CHANGELOG.md"); err == nil {
		st.Changelog = Between(md, st.Installed, st.Latest, channel == "dev")
	}
	if len(st.Changelog) == 0 {
		if s, err := Git(dir, "log", "--no-merges", "--format=%s", "-n", "50", "HEAD.."+t); err == nil && s != "" {
			st.Commits = strings.Split(s, "\n")
		}
	}
	st.Actions = planRange(dir, "HEAD", t)
	return st
}

// switchIsSafe: moving to the channel's branch at t keeps every commit
// reachable from a branch: HEAD is in t, and so is the local branch if any.
func switchIsSafe(dir, channel, t string) bool {
	if !isAncestor(dir, "HEAD", t) {
		return false
	}
	local := "refs/heads/" + Branch(channel)
	if _, err := Git(dir, "rev-parse", "--verify", "--quiet", local); err == nil {
		return isAncestor(dir, local, t)
	}
	return true
}

// planRange is Plan for the changes between two revisions.
func planRange(dir, from, to string) []Action {
	s, err := Git(dir, "diff", "--name-only", from, to)
	if err != nil {
		return []Action{}
	}
	paths := strings.Fields(s)
	var env []string
	for _, p := range paths {
		if !strings.HasPrefix(p, "external/") || strings.HasPrefix(p, "external/templates/") {
			continue
		}
		old, _ := Git(dir, "show", from+":"+p)
		cur, _ := Git(dir, "show", to+":"+p)
		if EnvText(p, old) != EnvText(p, cur) {
			env = append(env, p)
		}
	}
	if a := Plan(paths, env); a != nil {
		return a
	}
	return []Action{}
}

// Apply updates the checkout to the channel's target (fetched before):
// a fast-forward on the channel's branch, or a move to that branch. A dirty
// checkout or diverged history is refused with the reason; a channel switch
// that leaves local commits needs allowSwitch (they go on a backup branch).
// When anod/ changed it rebuilds anod + anos.
func Apply(dir, channel string, allowSwitch bool, logf func(string, ...any)) (Result, error) {
	if logf == nil {
		logf = func(string, ...any) {}
	}
	KeepLegacy(dir, logf)
	st := Inspect(dir, channel)
	if st.Error != "" {
		return Result{}, errors.New(st.Error)
	}
	if st.Dirty {
		return Result{}, errors.New("the checkout has uncommitted changes; commit or stash them first (or `anos setup update --force` in a terminal)")
	}
	before, _ := Git(dir, "rev-parse", "HEAD")
	res := Result{From: short(before), Branch: Branch(channel)}
	if !st.Available && !st.Switch {
		res.To, res.UpToDate, res.Version = res.From, true, st.Installed
		return res, nil
	}
	if st.Switch {
		if st.NeedsConsent && !allowSwitch {
			return Result{}, fmt.Errorf("%w: %d local commit(s) aren't on %s; allow the switch to keep them on a backup branch", ErrNeedsConsent, st.Ahead, st.Target)
		}
		if st.NeedsConsent {
			res.Backup = "ano-backup/" + time.Now().Format("20060102-150405")
			if _, err := Git(dir, "branch", res.Backup, "HEAD"); err != nil {
				return Result{}, err
			}
			// The channel's own local branch may hold commits of its own too.
			local := "refs/heads/" + Branch(channel)
			if _, err := Git(dir, "rev-parse", "--verify", "--quiet", local); err == nil && !isAncestor(dir, local, st.Target) {
				if _, err := Git(dir, "branch", res.Backup+"-"+Branch(channel), local); err != nil {
					return Result{}, err
				}
			}
			logf("local commits kept on %s", res.Backup)
		}
		if _, err := Git(dir, "checkout", "--quiet", "-B", Branch(channel), st.Target); err != nil {
			return Result{}, fmt.Errorf("switch to %s: %w", Branch(channel), err)
		}
		Git(dir, "branch", "--quiet", "--set-upstream-to="+Remote(dir)+"/"+Branch(channel))
	} else if _, err := Git(dir, "merge", "--ff-only", "--quiet", st.Target); err != nil {
		return Result{}, fmt.Errorf("local commits diverge from %s; rebase or merge by hand (or `anos setup update --force`): %w", st.Target, err)
	}
	after, _ := Git(dir, "rev-parse", "HEAD")
	res.To, res.Version = short(after), VersionAt(dir, "HEAD")
	res.Actions = planRange(dir, before, after)
	for _, a := range res.Actions {
		if a.Kind == "restart" {
			if err := Build(dir, logf); err != nil {
				return res, err
			}
			res.Rebuilt = true
			break
		}
	}
	return res, nil
}

func short(sha string) string {
	if len(sha) > 9 {
		return sha[:9]
	}
	return sha
}

// KeepLegacyEdits copies your edits in the checkout's old
// external/hyprland/custom/*.lua (and any a --force update stashed) to
// ~/.config/anoshell/compositors/hyprland, then puts each tracked file that
// was copied back to the checkout's version, so it no longer blocks updates.
func KeepLegacyEdits(dir string, logf func(string, ...any)) {
	cfgHome, stateHome := overrides.Homes()
	res, err := overrides.Ensure(cfgHome, stateHome, dir)
	overrides.Report(res, err, logf)
	changed, _ := Git(dir, "diff", "--name-only", "HEAD", "--", "external/hyprland/custom")
	for _, rel := range strings.Fields(changed) {
		cur, err := os.ReadFile(filepath.Join(dir, rel))
		if err != nil {
			continue
		}
		if mine, err := os.ReadFile(filepath.Join(overrides.Dir(cfgHome), "hyprland", filepath.Base(rel))); err == nil && string(mine) == string(cur) {
			if _, err := Git(dir, "checkout", "HEAD", "--", rel); err == nil {
				logf("%s is in %s now; the checkout's copy is back to its version", rel, overrides.Dir(cfgHome))
			}
		}
	}
}

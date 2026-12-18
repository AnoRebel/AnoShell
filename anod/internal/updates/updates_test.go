package updates

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func kinds(as []Action) []string {
	var out []string
	for _, a := range as {
		out = append(out, a.Kind+a.Compositor)
	}
	return out
}

func TestPlan(t *testing.T) {
	for _, tc := range []struct {
		name  string
		paths []string
		env   []string
		want  []string
	}{
		{"qml only", []string{"modules/bar/Bar.qml", "scripts/x.sh"}, nil, []string{"reload"}},
		{"docs only", []string{"docs/updates.md", "CHANGELOG.md"}, nil, nil},
		{"anod", []string{"anod/cmd/anod/main.go"}, nil, []string{"restart"}},
		{"hyprland", []string{"external/hyprland/hyprland.lua"}, nil, []string{"compositorhyprland"}},
		{"templates", []string{"external/templates/niri/custom.kdl"}, nil, nil},
		{"env", []string{"external/hyprland/hyprland.lua"}, []string{"external/hyprland/hyprland.lua"}, []string{"compositorhyprland", "logout"}},
		{"systemd", []string{"systemd/anod.service"}, nil, []string{"logout"}},
		{"several, most disruptive last",
			[]string{"systemd/a.service", "anod/x.go", "external/niri/ano.kdl", "shell.qml", "external/hyprland/h.lua"}, nil,
			[]string{"reload", "compositorhyprland", "compositorniri", "restart", "logout"}},
	} {
		if got := kinds(Plan(tc.paths, tc.env)); !reflect.DeepEqual(got, tc.want) {
			t.Errorf("%s: got %v, want %v", tc.name, got, tc.want)
		}
	}
}

func TestEnvText(t *testing.T) {
	lua := "hl.config({})\nhl.env(\"A\", \"1\")\nhl.env(\n  \"B\",\n  table.concat({\"x\"}, \":\")\n)\nhl.bind()\n"
	if got := EnvText("h.lua", lua); !strings.Contains(got, `"A"`) || !strings.Contains(got, "table.concat") || strings.Contains(got, "bind") {
		t.Errorf("lua: %q", got)
	}
	kdl := "input {\n}\nenvironment {\n    QT \"wayland\"\n}\nbinds {}\n"
	if got := EnvText("ano.kdl", kdl); !strings.Contains(got, "QT") || strings.Contains(got, "binds") {
		t.Errorf("kdl: %q", got)
	}
	toml := "[general]\na = 1\n[environment]\nQT = \"x\"\n[binds]\nb = 2\n"
	if got := EnvText("ano.toml", toml); got != `QT = "x"` {
		t.Errorf("toml: %q", got)
	}
	conf := "gaps=1\nenv=QT,x\nexec dbus-update-activation-environment --all\n"
	if got := EnvText("ano.conf", conf); !strings.Contains(got, "env=QT,x") || !strings.Contains(got, "dbus-update") || strings.Contains(got, "gaps") {
		t.Errorf("conf: %q", got)
	}
}

const sampleLog = `# Changelog

Intro text.

## [Unreleased]
- Something on dev

## [0.4.0] - 2026-12-20
### New
- Updater

## [0.3.3] - 2026-12-18
- Fixes

## [0.3.2] - 2026-12-18
- More fixes
`

func TestChangelogBetween(t *testing.T) {
	versions := func(ss []Section) (out []string) {
		for _, s := range ss {
			out = append(out, s.Version)
		}
		return
	}
	if got := versions(Between(sampleLog, "0.3.2", "0.4.0", false)); !reflect.DeepEqual(got, []string{"0.4.0", "0.3.3"}) {
		t.Errorf("stable: %v", got)
	}
	if got := versions(Between(sampleLog, "0.4.0", "0.4.0", true)); !reflect.DeepEqual(got, []string{"Unreleased"}) {
		t.Errorf("dev: %v", got)
	}
	all := Parse(sampleLog)
	if len(all) != 4 || all[1].Date != "2026-12-20" || all[1].Body != "### New\n- Updater" {
		t.Errorf("parse: %+v", all)
	}
	if Compare("0.10.0", "0.9.9") <= 0 || Compare("0.3.3+abc", "0.3.3") != 0 || Compare("v1.0", "1.0.0") != 0 {
		t.Error("compare")
	}
}

// ── temp repos ───────────────────────────────────────────────────────────

func run(t *testing.T, dir string, args ...string) string {
	t.Helper()
	c := exec.Command("git", append([]string{"-C", dir}, args...)...)
	c.Env = append(os.Environ(), "GIT_AUTHOR_NAME=t", "GIT_AUTHOR_EMAIL=t@t", "GIT_COMMITTER_NAME=t", "GIT_COMMITTER_EMAIL=t@t", "GIT_CONFIG_GLOBAL=/dev/null")
	out, err := c.CombinedOutput()
	if err != nil {
		t.Fatalf("git %v: %v\n%s", args, err, out)
	}
	return strings.TrimSpace(string(out))
}

func write(t *testing.T, dir, rel, content string) {
	t.Helper()
	p := filepath.Join(dir, rel)
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func commit(t *testing.T, dir, msg string, files map[string]string) {
	t.Helper()
	for rel, c := range files {
		write(t, dir, rel, c)
	}
	run(t, dir, "add", "-A")
	run(t, dir, "commit", "-q", "-m", msg)
}

func ver(v string) string { return "package version\n\nvar Version = \"" + v + "\"\n" }

// A bare remote with main (tagged v0.1.0) and dev, a publisher clone and a
// user checkout on main.
func setup(t *testing.T) (pub, user string) {
	t.Helper()
	t.Setenv("XDG_CONFIG_HOME", t.TempDir()) // KeepLegacyEdits writes overrides here
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("GIT_CONFIG_GLOBAL", "/dev/null")
	t.Setenv("GIT_AUTHOR_NAME", "t")
	t.Setenv("GIT_AUTHOR_EMAIL", "t@t")
	t.Setenv("GIT_COMMITTER_NAME", "t")
	t.Setenv("GIT_COMMITTER_EMAIL", "t@t")
	root := t.TempDir()
	remote, pub, user := filepath.Join(root, "remote.git"), filepath.Join(root, "pub"), filepath.Join(root, "user")
	run(t, root, "init", "-q", "--bare", "-b", "main", remote)
	run(t, root, "clone", "-q", remote, pub)
	run(t, pub, "checkout", "-q", "-b", "main")
	commit(t, pub, "first", map[string]string{"anod/internal/version/version.go": ver("0.1.0"), "shell.qml": "a",
		"CHANGELOG.md": "# Changelog\n\n## [0.1.0] - 2026-11-20\n- First\n"})
	run(t, pub, "tag", "v0.1.0")
	run(t, pub, "push", "-q", "origin", "main", "--tags")
	run(t, pub, "push", "-q", "origin", "main:dev")
	run(t, root, "clone", "-q", "-b", "main", remote, user)
	return pub, user
}

func TestCheckAndApplyStable(t *testing.T) {
	Build = func(string, func(string, ...any)) error { return nil }
	pub, user := setup(t)
	// Untagged work on main isn't offered on stable; the release is.
	commit(t, pub, "release", map[string]string{"anod/internal/version/version.go": ver("0.2.0"), "shell.qml": "b",
		"external/hyprland/hyprland.lua": "hl.env(\"A\", \"1\")\n",
		"CHANGELOG.md":                   "# Changelog\n\n## [0.2.0] - 2026-12-01\n- Second\n\n## [0.1.0] - 2026-11-20\n- First\n"})
	run(t, pub, "tag", "v0.2.0")
	commit(t, pub, "wip", map[string]string{"shell.qml": "c"})
	run(t, pub, "push", "-q", "origin", "main", "--tags")

	if err := Fetch(user, "stable"); err != nil {
		t.Fatal(err)
	}
	st := Inspect(user, "stable")
	if !st.Available || st.Target != "v0.2.0" || st.Installed != "0.1.0" || st.Latest != "0.2.0" || st.Behind != 1 {
		t.Fatalf("status %+v", st)
	}
	if len(st.Changelog) != 1 || st.Changelog[0].Version != "0.2.0" {
		t.Errorf("changelog %+v", st.Changelog)
	}
	if got := kinds(st.Actions); !reflect.DeepEqual(got, []string{"reload", "compositorhyprland", "restart", "logout"}) {
		t.Errorf("actions %v", got)
	}

	// Dirty: refused, nothing moved.
	write(t, user, "shell.qml", "local edit")
	if _, err := Apply(user, "stable", false, nil); err == nil || !strings.Contains(err.Error(), "uncommitted") {
		t.Fatalf("dirty apply: %v", err)
	}
	run(t, user, "checkout", "--", "shell.qml")

	built := false
	Build = func(string, func(string, ...any)) error { built = true; return nil }
	res, err := Apply(user, "stable", false, nil)
	if err != nil || res.Version != "0.2.0" || !built || !res.Rebuilt {
		t.Fatalf("apply: %+v %v built=%v", res, err, built)
	}
	if got := run(t, user, "describe", "--tags"); got != "v0.2.0" {
		t.Errorf("HEAD at %s", got)
	}
	if res, err := Apply(user, "stable", false, nil); err != nil || !res.UpToDate {
		t.Errorf("second apply: %+v %v", res, err)
	}
}

func TestApplyRefusesDiverged(t *testing.T) {
	Build = func(string, func(string, ...any)) error { return nil }
	pub, user := setup(t)
	commit(t, pub, "upstream", map[string]string{"shell.qml": "b"})
	run(t, pub, "push", "-q", "origin", "main:dev")
	run(t, user, "checkout", "-q", "-b", "dev", "--track", "origin/dev")
	commit(t, user, "mine", map[string]string{"mine.txt": "x"})
	Fetch(user, "dev")
	if st := Inspect(user, "dev"); !st.Diverged || !st.Available {
		t.Fatalf("status should report the divergence before Update: %+v", st)
	}
	if _, err := Apply(user, "dev", false, nil); err == nil || !strings.Contains(err.Error(), "diverge") {
		t.Fatalf("want a diverged refusal, got %v", err)
	}
}

func TestChannelSwitch(t *testing.T) {
	Build = func(string, func(string, ...any)) error { return nil }
	pub, user := setup(t)
	commit(t, pub, "dev work", map[string]string{"shell.qml": "dev"})
	run(t, pub, "push", "-q", "origin", "main:dev")

	// stable → dev: a fast-forward, no consent needed.
	Fetch(user, "dev")
	st := Inspect(user, "dev")
	if !st.Switch || st.NeedsConsent || !st.Available {
		t.Fatalf("stable→dev %+v", st)
	}
	if res, err := Apply(user, "dev", false, nil); err != nil || res.Backup != "" {
		t.Fatalf("stable→dev apply %+v %v", res, err)
	}
	if b := run(t, user, "branch", "--show-current"); b != "dev" {
		t.Fatalf("on %s", b)
	}
	if ResolveChannel(user, "") != "dev" || ResolveChannel(user, "stable") != "stable" {
		t.Error("a dev checkout without a set channel should resolve to dev, a set one wins")
	}

	// dev → stable: dev's commit isn't in the release, so it needs consent.
	Fetch(user, "stable")
	if st := Inspect(user, "stable"); !st.NeedsConsent {
		t.Fatalf("dev→stable %+v", st)
	}
	if _, err := Apply(user, "stable", false, nil); !errors.Is(err, ErrNeedsConsent) {
		t.Fatalf("want ErrNeedsConsent, got %v", err)
	}
	if b := run(t, user, "branch", "--show-current"); b != "dev" {
		t.Fatalf("moved without consent: on %s", b)
	}
	res, err := Apply(user, "stable", true, nil)
	if err != nil || res.Backup == "" {
		t.Fatalf("with consent: %+v %v", res, err)
	}
	if b := run(t, user, "branch", "--show-current"); b != "main" {
		t.Errorf("on %s", b)
	}
	if got := run(t, user, "log", "-1", "--format=%s", res.Backup); got != "dev work" {
		t.Errorf("backup branch holds %q", got)
	}
}

// The release workflow force-moves its channel-* tags (and could move a v*
// one): a check must still fetch.
func TestFetchSurvivesMovedTags(t *testing.T) {
	pub, user := setup(t)
	run(t, pub, "tag", "channel-dev")
	run(t, pub, "push", "-q", "origin", "channel-dev")
	run(t, user, "fetch", "-q", "--tags", "origin")
	commit(t, pub, "more", map[string]string{"shell.qml": "z"})
	run(t, pub, "tag", "-f", "channel-dev")
	run(t, pub, "tag", "-f", "v0.1.0")
	run(t, pub, "push", "-q", "-f", "origin", "main", "main:dev", "channel-dev", "v0.1.0")
	if err := Fetch(user, "dev"); err != nil {
		t.Fatalf("fetch after a moved tag: %v", err)
	}
	if a, b := run(t, user, "rev-parse", "v0.1.0"), run(t, pub, "rev-parse", "v0.1.0"); a != b {
		t.Errorf("v0.1.0 not moved along: %s vs %s", a, b)
	}
}

// A build that fails after the fast-forward is owed: the status says so and
// the next Update retries it instead of reading up to date.
func TestFailedRebuildIsRetried(t *testing.T) {
	pub, user := setup(t)
	commit(t, pub, "daemon", map[string]string{"anod/x.go": "package x", "anod/internal/version/version.go": ver("0.2.0")})
	run(t, pub, "tag", "v0.2.0")
	run(t, pub, "push", "-q", "origin", "main", "--tags")
	Fetch(user, "stable")
	Build = func(string, func(string, ...any)) error { return errors.New("go: broken") }
	if _, err := Apply(user, "stable", false, nil); err == nil {
		t.Fatal("want the build error")
	}
	st := Inspect(user, "stable")
	if !st.Rebuild || !st.Available || st.Behind != 0 {
		t.Fatalf("status after a failed build: %+v", st)
	}
	built := false
	Build = func(string, func(string, ...any)) error { built = true; return nil }
	res, err := Apply(user, "stable", false, nil)
	if err != nil || !built || !res.Rebuilt || res.UpToDate {
		t.Fatalf("retry: %+v %v built=%v", res, err, built)
	}
	if st := Inspect(user, "stable"); st.Rebuild || st.Available {
		t.Errorf("still owed after a good build: %+v", st)
	}
	// What it still needs survives (a shell reload reads it back) until done.
	s := LoadState()
	if s.Pending == nil || len(s.Pending.Actions) != 1 || s.Pending.Actions[0].Kind != "restart" {
		t.Fatalf("pending %+v", s.Pending)
	}
	s.Settle(time.Unix(s.Pending.At-10, 0), "")
	if s.Pending == nil {
		t.Error("an anod started before the update doesn't settle the restart")
	}
	s.Settle(time.Unix(s.Pending.At+1, 0), "")
	if s.Pending != nil {
		t.Error("a restarted anod settles it")
	}
}

func TestSettleLogout(t *testing.T) {
	s := State{Pending: &Result{At: 100, Session: "a", Actions: []Action{{Kind: "restart"}, {Kind: "logout"}}}}
	s.Settle(time.Unix(200, 0), "a")
	if s.Pending == nil || len(s.Pending.Actions) != 1 || s.Pending.Actions[0].Kind != "logout" {
		t.Fatalf("restart only: %+v", s.Pending)
	}
	s.Settle(time.Unix(200, 0), "b")
	if s.Pending != nil {
		t.Error("a new session settles everything")
	}
}

func TestNewUnreleased(t *testing.T) {
	local := "## [Unreleased]\n### New\n- A\n\n## [0.1.0] - 2026-01-01\n- x\n"
	remote := "## [Unreleased]\n### New\n- A\n- B\n### Fixed\n- C\n\n## [0.1.0] - 2026-01-01\n- x\n"
	s := NewUnreleased(local, remote)
	if s == nil || s.Body != "### New\n- B\n\n### Fixed\n- C" {
		t.Fatalf("got %+v", s)
	}
	if NewUnreleased(remote, remote) != nil {
		t.Error("nothing new should be nil (the commit subjects are shown instead)")
	}
}

# Lock screens, power menus and the game layer: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** dhrruvsharma's 17 lock themes and 18 power menus as AnoShell packages, plus a game layer whose stats come from real machine data.

**Architecture:** A new Go package `anod/internal/game` owns progress (XP, level, streak, trophies) in its own state file and reads live stats (battery, memory, CPU, faillock, equipment). The shell gets one thin service (`services/Game.qml`), an extended lock `ctx`, a power menu host mirroring the lock host (package with fallback to the built-in ring), and a Settings "Player" page. His designs are ported one package per folder.

**Tech Stack:** Go 1.27 (anod), QML on Quickshell 0.3.x, anod's JSON-over-socket IPC.

**Spec:** `docs/superpowers/specs/2026-12-12-lock-power-game-layer-design.md`

## Global Constraints

- Port source: `~/.config/quickshell/dhrruvsharma/quickshell` (GPL-3.0). Every ported file starts with an SPDX GPL-3.0-or-later header naming his source file, "dhrruvsharma", and zesis-shell where his header already credits it. One README credits row.
- Level L starts at 50·L·(L−1) XP. Active time: 60 XP/hour. Unlock XP only after ≥ 5 min locked. No backfill: first run starts at level 1, 0 XP.
- Streak: consecutive days with ≥ 30 min active use.
- Lives = faillock `deny` (from `/etc/security/faillock.conf`, default 3) minus recent failures in `/var/run/faillock/$USER` within `fail_interval` (default 900 s).
- HP = battery %; without a battery, a health score (builder's formula) from temperatures, free space on `/`, failed systemd user+system units. MP = free memory %. Stamina = 100 − CPU %.
- Progress file: `$XDG_STATE_HOME/anoshell/game.json`, written atomically (temp + rename). Never `config.json`.
- Reward read-out after unlock: hold ≤ 3000 ms, any key/click releases, skipped with animations off/reduced; skipped if `game.unlock` doesn't answer in 300 ms.
- Power menu: one press on logout/reboot/shutdown/hibernate starts the ceremony; Esc or click cancels before it ends; the action runs when it ends. Lock/sleep act after their short beat. Confirmation off → ceremony plays, no cancel window. Kept rules: ignore a second press < 400 ms after the first, no input while fading out, anod's session hook first (`SessionScreen.endSession`).
- Hibernate is offered when `systemctl hibernate` is possible (logind `CanHibernate` = "yes").
- Only the selected lock screen / power menu loads. Packages fall back to the built-in one if they fail to load or aren't ready in 3 s.
- Each package folder ships a `qmldir` listing its own types (his "X is not a type" trap with URL-loaded folders).
- Testing: never engage a real session lock; never submit wrong passwords to PAM; rigs use `GSETTINGS_BACKEND=memory`; kill qs by PID only; no `sed -i` on QML.
- Every feature: README dependency row + `anos doctor` line.

## Review Focus

1. Corrupt or half-written `game.json` (crash mid-write, hand edit) → anod keeps the last good file (`.bak`), never resets progress to zero silently. Test in Task 1.
2. Clock jumps (suspend for days, timezone change, clock set backwards) → streak and active-time accrual don't go negative or double-count. Test in Task 1.
3. `/var/run/faillock/$USER` missing or unreadable, or faillock.conf absent → lives shows the configured `deny` (or 3), never 0 or an error on the lock screen. Test in Task 2.
4. anod not running while locked or opening the power menu → lock/power still work, stats hidden, no reward read-out. Test in Task 4 and 5.
5. A power package that throws during the ceremony or never finishes it → the host's own timer still runs (or cancels) the action; the menu can always be closed with Esc. Test in Task 5.

---

### Task 1: Progress engine (`anod/internal/game`)

**Files:**
- Create: `anod/internal/game/progress.go`, `anod/internal/game/trophies.go`
- Test: `anod/internal/game/progress_test.go`

**Interfaces:**
- Produces:
  - `type Store struct { Path string; Now func() time.Time }` (Now defaults to `time.Now`)
  - `func (s *Store) Load() (State, error)`; `func (s *Store) AddActive(seconds int) (State, error)`
  - `func (s *Store) Unlock(a Attempt) (Reward, error)` where `Attempt{LockedAt, UnlockedAt time.Time; Failures, Corrections, TypeMs, Length, LivesLeft, MaxLives int}`
  - `func (s *Store) Event(kind string) (State, error)` with kind ∈ `"todo" | "focus" | "update" | "boot"`
  - `type State struct { XP int; Level int; Rank string; NextLevelXP int; Streak int; Unlocks int; ActiveSeconds int; Trophies []Trophy; ... }`
  - `type Reward struct { XP int; Lines []RewardLine; LevelUp bool; NewTrophies []Trophy }` (`RewardLine{Label string; XP int}`, e.g. "FLAWLESS")
  - `func LevelFor(xp int) int`, `func XPForLevel(level int) int`, `func RankFor(level int) string`

- [ ] **Step 1: Write failing tests**

```go
func TestLevelCurve(t *testing.T) {
    for _, c := range []struct{ lvl, xp int }{{1, 0}, {2, 100}, {5, 1000}, {10, 4500}} {
        if XPForLevel(c.lvl) != c.xp || LevelFor(c.xp) != c.lvl { t.Fatalf("level %d", c.lvl) }
    }
}
func TestActiveTimeIs60XPPerHour(t *testing.T)        // AddActive(3600) → XP 60
func TestUnlockXPNeedsFiveMinutesLocked(t *testing.T)  // 4m59s → Reward.XP from unlock == 0; 5m → > 0
func TestTrophiesStillCountShortLocks(t *testing.T)    // 3 unlocks of 10 s → State.Unlocks == 3, "blink" earned
func TestStreakNeeds30MinutesPerDay(t *testing.T)      // day1 30m, day2 29m → streak 1; day2 30m → 2
func TestClockBackwardsDoesNotBreakStreak(t *testing.T)
func TestCorruptFileKeepsBackup(t *testing.T)         // write garbage to Path with valid Path+".bak" → Load returns .bak state
func TestPiOClockAndRespawnTrophies(t *testing.T)     // UnlockedAt 03:14 → "pi"; Event("boot") → "respawn"
func TestFreshStartIsLevelOne(t *testing.T)           // no file → Level 1, XP 0
```

- [ ] **Step 2: Run** `cd anod && go test ./internal/game/` → FAIL (package missing)
- [ ] **Step 3: Implement** in `progress.go` (curve, ranks, streak by local day key, atomic save writing `Path+".bak"` before rename) and `trophies.go` (his 16 ids from `services/LockStats.qml:39-54` with the same names/descriptions/icons, plus `uptime_week`, `hundred_hours`, `full_update`, `focus_50`, `inbox_zero`, `pi`, `respawn`). Unlock bonus lines follow his `evaluate()` (`LockStats.qml:135-221`): flawless, quick hands (≥ 8 keys/s), clutch (1 life left), streak multiplier, 40 XP per trophy. Ranks: reuse his `rankFor` table.
- [ ] **Step 4: Run** `go test ./internal/game/` → PASS
- [ ] **Step 5: Commit** `game: progress engine (XP, levels, streak, trophies)`

### Task 2: Live stats and equipment (`anod/internal/game`)

**Files:**
- Create: `anod/internal/game/live.go`
- Test: `anod/internal/game/live_test.go` (fixture files in `t.TempDir()`)

**Interfaces:**
- Produces: `type Sources struct { Faillock, FaillockConf, BatteryDir, Meminfo string; CPU func() float64; FailedUnits func() int; Temps func() []float64; RootFree func() float64 }` and `func (s Sources) Live() Live` where `Live{HP, MP, Stamina int; HPSource string /* "battery"|"health" */; Lives, MaxLives int; Class string; Equipment []Item}`; `Item{Slot, Name, Detail string}` with slots `armor`, `weapon`, `trinket`.
- Consumes: nothing from Task 1.

- [ ] **Step 1: Failing tests**: `TestLivesFromFaillock` (3 recent failures with deny=5 → 2/5), `TestLivesDefaultsWhenFilesMissing` (→ 3/3), `TestOldFailuresDontCount` (failure older than fail_interval ignored), `TestHPUsesBatteryWhenPresent`, `TestHPHealthWithoutBattery` (in 0–100), `TestMPFromMeminfo` (MemAvailable/MemTotal), `TestEquipmentNames` (env `XDG_CURRENT_DESKTOP=Hyprland`, `TERM_PROGRAM`/parent terminal, `SHELL=/bin/zsh`, `EDITOR=nvim` → armor "Hyprland", weapon contains "zsh", trinket "nvim").
- [ ] **Step 2: Run** → FAIL
- [ ] **Step 3: Implement.** faillock tally file is binary: records of `struct tally { char source[52]; uint16 reserved; uint16 status; uint64 time; }` (64 bytes; see `man faillock` / pam_faillock source); count records with `status & 0x1` (valid) and `time` within `fail_interval`. CPU, temps, disk come from the existing `anod/internal/stats` sampler (pass funcs; don't start a second sampler). Versions via `--version` of the binary, cached for the process lifetime.
- [ ] **Step 4: Run** → PASS
- [ ] **Step 5: Commit** `game: live stats from battery, memory, CPU, faillock; equipment`

### Task 3: anod wiring and `anos doctor`

**Files:**
- Modify: `anod/cmd/anod/main.go` (next to the screentime block, ~line 969)
- Modify: `anod/cmd/anos/doctor.go` (`runChecks`)
- Test: `anod/cmd/anod/game_ipc_test.go` (or extend the existing ipc test pattern), `anod/cmd/anos/doctor_test.go`

**Interfaces (IPC):**
- `game.profile` → `{ state: State, live: Live, user: {name, realName, avatar} }`
- `game.unlock` params `Attempt` (times as RFC 3339) → `Reward`
- `game.event` params `{kind}` → `State`
- `game.watch` (HandleConn, lease) / `game.unwatch` → pushes event `"game"` with `Live` every 2 s while leased; stops at zero leases
- Accrual: `screentime.add` handler also calls `game.Store.AddActive(seconds)`; `"boot"` event fired once per boot (compare `/proc/sys/kernel/random/boot_id` to the value stored in State)
- `"update"`: on `game.profile`, count `[ALPM] transaction completed` lines after a `starting full system upgrade` in `/var/log/pacman.log` since the last seen offset (stored in State); absent file → skip.

- [ ] **Step 1: Failing tests**: `TestGameUnlockReturnsReward`, `TestGameWatchStopsWithoutLeases`, `TestDoctorReportsGameFile` (doctor prints `game` row: OK with level, or warn "no progress yet" when absent).
- [ ] **Step 2: Run** `go test ./cmd/...` → FAIL
- [ ] **Step 3: Implement** the handlers; `game.unlock` is synchronous and must return in < 50 ms (no version probing on that path).
- [ ] **Step 4: Run** `go test ./...` and `go vet ./...` → PASS
- [ ] **Step 5: Commit** `anod: game.* methods, doctor row`

### Task 4: Shell service and lock context

**Files:**
- Create: `services/Game.qml` (Singleton)
- Modify: `modules/lock/LockContext.qml`, `modules/lock/LockScreen.qml` (outro/reward path around lines 86–97, 303, 369), `services/Todo.qml` (`save`: report items newly done), `services/Pomodoro.qml` (focus phase completed → `Game.event("focus")`)
- Test: `scripts/dev/test-game.sh` (rig: preview-mode lock with a fake anod reply, asserts via qs log lines)

**Interfaces:**
- Produces in `Game.qml`: `property var profile` (null without anod), `property var live`, `function refresh()`, `function hold(on: bool)` (lease while > 0), `function event(kind: string)`, `function unlock(attempt, cb)` (cb(null) after 300 ms timeout).
- Produces in `ctx` (LockContext): `readonly property var game` (= `Game.profile`, null without anod), `property var reward` (null until a reward arrives), `signal rewardDone()`, `function skipReward()`; attempt metadata collected by the host from `reportTyped` (length deltas → corrections, timing → TypeMs) and failures.
- LockScreen: after PAM success, call `Game.unlock`; if a reward arrives in ≤ 300 ms and animations are on, set `ctx.reward`, hold up to `max(outroMs, min(3000, package-requested))`, release on any key/click or timer; else existing `_release()`. Raise the 600 ms outro cap only for the reward hold; the plain outro keeps ≤ 600 ms.

- [ ] **Step 1: Failing rig test** (`test-game.sh`): preview lock with stubbed `game.unlock` → expects log `[lock] reward shown` then `[lock] released` within 3.1 s; with stub delayed 400 ms → `[lock] reward skipped`; with anod absent → no `ctx.game`, lock still usable.
- [ ] **Step 2: Run** → FAIL
- [ ] **Step 3: Implement**
- [ ] **Step 4: Run** → PASS; also `qmllint` via the repo's lint script on changed files
- [ ] **Step 5: Commit** `lock: game stats and skippable unlock reward in ctx`

### Task 5: Power menu packages and host

**Files:**
- Create: `services/PowerMenus.qml` (Singleton; `PackageRegistry { kind: "powermenus"; manifest: "powermenu.json" }`, `selected` from `session.powerMenu`, default `"default"`)
- Create: `modules/session/PowerMenuContext.qml`, `modules/session/PowerMenuHost.qml` (mirrors `LockSurfaceHost.qml`: 3 s ready timeout, `ctx` check, fallback to the ring)
- Modify: `modules/session/SessionScreen.qml` (host the package when selected; keep `run()`, `endSession()`, the 400 ms bounce guard)
- Modify: `anod/internal/atelier/atelier.go` (`Types`, `codeManifest`, built-in `default` entry pointing at `modules/session`), `pack.go`, `install.go` (the 9 `"lockscreens"` touchpoints get a `"powermenus"` sibling)
- Modify: `modules/common/Config.qml` (`session.powerMenu: "default"`), `anod/internal/config/schema.json`
- Test: `anod/internal/atelier/atelier_test.go` (powermenus type installs/packs/lists), `scripts/dev/test-powermenu.sh`

**Interfaces:**
- `ctx` for power packages: `actions` (array of `{key, icon, label, ceremony: bool}`; hibernate only when logind `CanHibernate` is "yes"), `current` (index), `chosen` (key or ""), `rite` (0→1, driven by the host), `riteMs` (package may request ≤ 2500; default 1800), `intro` (0→1), `world` (grabbed desktop image URL or ""), `game` (= `Game.profile`), `function choose(key)`, `function cancel()`, `function close()`, `function pick(index)`.
- The host owns the timers: `choose()` on a ceremony action starts the host's rite animation; at 1 the host calls `SessionScreen.run(key)`; `cancel()`/Esc before 1 runs it back. A package can't run an action itself.

- [ ] **Step 1: Failing tests**: Go `TestPowerMenusType`; rig `test-powermenu.sh` with a stub package: choose("reboot") then Esc at 50% → log `[power] cancelled`, no `run`; a package that throws in `Component.onCompleted` → log `[power] fallback` and the ring shows; with run stubbed (`ANOSHELL_POWER_DRYRUN=1` env → log instead of exec) choose("lock") → `[power] run lock`.
- [ ] **Step 2: Run** → FAIL
- [ ] **Step 3: Implement**; the dry-run env is the only way tests run actions.
- [ ] **Step 4: Run** `go test ./internal/atelier/` and the rig script → PASS
- [ ] **Step 5: Commit** `session: power menu packages with the built-in ring as fallback`

### Task 6: Settings "Player" page

**Files:**
- Create: `modules/settings/PlayerPage.qml`
- Modify: `modules/settings/SettingsRegistry.qml` (page "Player", after "Home"), `modules/settings/SettingsOverlayWindow.qml` (switch case), search keywords ("level", "xp", "trophies", "avatar", "profile picture")
- Modify: `modules/common/Directories.qml` only if needed (avatar path already resolves `user.avatarPath` then `~/.face`)

**Behaviour:** card (avatar, name, class, level, rank, XP bar to next level, streak), live HP/MP/Stamina/lives (`Game.hold(true)` while the page is visible), equipment, trophy grid (earned lit, others dimmed with their descriptions; hidden ones show "???" until earned), "Change picture" → file dialog → `cp -- <file> ~/.face` (argv, no shell) then refresh. Without anod: a one-line notice, avatar editing still works.

- [ ] **Step 1: Failing rig check**: open Settings page "Player" in the shot rig with a stub profile → screenshot contains the card (manual check) and log `[player] lease on` / `[player] lease off` when leaving.
- [ ] **Step 2–4:** implement, run, verify lease stops (anod log shows zero `game` leases)
- [ ] **Step 5: Commit** `settings: Player page`

### Task 7: Port the 17 lock screens

**Files:** `lockscreens/<id>/{lockscreen.json, main.qml, qmldir, preview.png, …}` for ids: `abyss arcade artdeco cosmos cyberpunk devaloka gothic grimoire newspaper observatory sekiro siege terminal wabisabi wasteland xianxia zen` (from `dhrruvsharma/quickshell/modules/lock/themes/`). Shared pieces his themes import (`modules/lock/{Glyph,RollDigit,Spark,HoldArea,LockInput,…}.qml`) go to `modules/lock/dh/` once, credited, imported by the packages.

**Mapping rule (apply per theme):** his `LockContext`/`LockTheme` fields → our `ctx`: password field → `ctx.submit/reportTyped`; lives → `ctx.game.live.lives/maxLives`; XP/streak/rank/trophies → `ctx.game.state`; reward overlays → `ctx.reward` (+ `ctx.skipReward()`); palette → `Appearance` colours; wallpaper → `ctx.wallpaper`. Where he uses something we lack, substitute a real value and note it in the package's README line.

Batches of 4–5 packages; per batch:
- [ ] **Step 1:** port; `preview.png` taken in the rig's preview mode (no real lock).
- [ ] **Step 2:** rig check per package: loads within 3 s (no fallback log), typing updates `typedLength`, a stubbed reward plays and skips on key.
- [ ] **Step 3:** commit `lockscreens: port <ids> from dhrruvsharma`

### Task 8: Port the 18 power menus

**Files:** `powermenus/<id>/{powermenu.json, main.qml, qmldir, preview.png}` for his `PlainPower` and the 17 themed scenes in `modules/power/` (`abyss broadsheet cosmos deco devaloka gothic grimoire hud neon observatory plain sekiro siege terminal wabi wasteland xianxia zen`), with `PowerScene`/`PowerHit`/`PowerAvatar`/`PowerGrade` shared in `modules/session/dh/`.

**Mapping rule:** his `menu.world/intro/actions/current/chosen/rite` → `ctx.world/intro/actions/current/chosen/rite`; his direct `systemctl` calls removed (host runs actions); five-slot layouts gain a sixth slot for hibernate when `ctx.actions.length === 6` (key H).

Same batch steps as Task 7 with `test-powermenu.sh` (dry-run) per package.

### Task 9: Docs and README

**Files:** `docs/lockscreens.md`, new `docs/powermenus.md`, `docs/game.md` (stats and where each comes from, trophies, pace), `README.md` (features, dependency rows: none new beyond `faillock` read access and logind; credits row), docs-site nav if it lists pages.

- [ ] **Step 1:** write; **Step 2:** docs-site build (`cd docs-site && bun run build`) → succeeds; **Step 3:** commit `docs: lock screens, power menus, game layer`

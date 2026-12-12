# Lock screens, power menus and the game layer: design

Project 1 of the dhrruvsharma port (2026-12-12). Later projects, in order: the
full themes (HUD, Mainframe, Neon Noir, maybe Broadsheet), launcher styles, the
workspace disc, the screenshot editor, widgets as pieces, dragging modules on
the bar and pill, the Style Book. Each gets its own design.

Source: `~/.config/quickshell/dhrruvsharma` (GPL-3.0, same as AnoShell). Code
may be ported with credit (SPDX header naming the source file and authors,
plus a CREDITS/README row). Where his files are themselves derived from
zesis-shell, keep that credit too.

## Intent

The user likes his themed lock screens and power menus (17 lock themes, 15
themed power scenes plus a plain one) and wants them as **choices in
AnoShell**, independent of whatever the desktop looks like. They also want his
**game layer** (XP, level, rank, streak, trophies, lives), but with every stat
**meaning something real about the machine**, plus a few small easter eggs.

Why: the whole port aims for his setup's character and its "separate parts
that work together" feel, without his resource use (about 2 GB; AnoShell idles
around 410 MB in the test rig and must stay well under his).

## Goals

1. Each of his lock themes is an AnoShell lock screen package, picked in
   Atelier like the existing ones (`lockscreens/<id>/lockscreen.json`).
2. Power menus become packages the same way; today's ring
   (`modules/session/SessionScreen.qml`) stays as the built-in default and
   the fallback.
3. A game engine in anod owns the stats, XP, trophies and their file; the
   shell only draws them and reports events.
4. Every stat shown reflects real data (table below).
5. Only the selected lock screen and power menu are loaded; the others cost
   nothing at runtime.

## Non-goals

- Porting his desktop themes here (project 2), his launcher (3), etc.
- Changing PAM, faillock settings or the lock's authentication path.
- Making lock screen and power menu choices follow a desktop theme. That
  pairing comes with project 2 as an optional "match" switch; here they are
  chosen independently.

## Anti-goals (failure even if it works)

- A lock screen that can leave the user unable to type a password. The 3 s
  fallback to the built-in lock must cover every new package.
- A power menu that can't be closed, or that runs an action from a stray
  click or bounced key.
- Stats that are made up, or that drift from the truth (e.g. "lives" that
  don't match faillock).
- Any measurable idle cost from packages that aren't selected, or a game
  engine that polls when nothing shows the stats.
- XP that can be farmed trivially (locking/unlocking in a loop).

## Constraints (from the project)

- **Lock packages:** `services/LockScreens.qml` (a `PackageRegistry`, kind
  `lockscreens`, manifest `lockscreen.json`), hosted by
  `modules/lock/LockSurfaceHost.qml`, which falls back to the built-in lock
  if the package fails to compile/load, isn't ready in 3 s, or has no `ctx`.
  A package gets `ctx` (`modules/lock/LockContext.qml`: `user`, `avatar`,
  `wallpaper`, `busy`, `error`, `fingerprint`, `capsLock`, `typedLength`,
  `leaving`, `layout`; `submit()`, `reportTyped()`, `wantOutro()`; signal
  `failed`). Existing packages: `default` (built-in), `simple`, `minimal`,
  `bioma-gate`.
- **His lock themes** read a richer context (his `LockContext`/`LockTheme`):
  lives, XP reward, streak, trophies, rank. Our `ctx` must grow to carry
  these, sourced from the game engine.
- **Qt trap he hit:** QML loaded by URL from folders Quickshell's module
  scanner never visits gets no synthesized qmldir, so sibling types fail at
  random ("X is not a type"). Packages must import their own folder or ship
  a qmldir; check this for every port.
- **Atelier** (`anod/internal/atelier`) knows types `themes, looks, pieces,
  plugins, lockscreens, wallpapers, rices`; a new type `powermenus` with
  manifest `powermenu.json` is added the same way (`Types`,
  `codeManifest`, pack, install, the built-in `default` entry).
- **anod** is the Go daemon; methods registered with `srv.Handle` /
  `srv.HandleConn`; leases for push streams (`stats.watch`/`stats.unwatch`).
  `stats` already samples CPU, memory, temperature, disks while leased;
  `screentime` already records per-app active time reported by the shell.
- **Atomic writes**, its own state file under
  `$XDG_STATE_HOME/anoshell/`. Never touch `config.json` for progress.
- **Test rules:** never engage a real session lock; never test wrong
  passwords against PAM (faillock locks the account for 10 min). Lock
  packages are tested in preview mode in the rig.
- Every feature: README dependency row and an `anos doctor` check.

## Approaches considered

1. **Chosen: game engine in anod, each design as its own package.** Real
   accounting across shell restarts and crashes, atomic saves in one
   process, reuse of anod's existing samplers; lock screens and power menus
   load one at a time with a fallback. Cost: 17 + 16 packages to port and a
   new package type.
2. Everything in the shell, like his. Faster to port, but time counts only
   while the shell runs, progress can be lost on a crash, and it duplicates
   readers anod already has.
3. Designs built into the shell. Simpler wiring, but every design is
   compiled in and costs memory whether used or not, with no fallback.

The user picked 1.

## The game layer

### Real stats

| Stat | Source |
|---|---|
| Avatar | `~/.face`, else AccountsService's icon; editable in Settings (writes `~/.face`) and used wherever the shell shows the user |
| Name | `$USER` (real name from AccountsService/GECOS if set) |
| Class | distro + compositor, e.g. "Arch · Hyprland" |
| HP | battery %; without a battery, a health score from temperatures, free disk on `/`, and failed systemd units |
| MP | free memory % |
| Stamina | CPU headroom (100 − CPU %) |
| Lives | wrong-password tries left before faillock locks the account, read from `/var/run/faillock/$USER` and faillock's `deny` (default 3) |
| XP / level | from real use (below) |
| Streak | consecutive days with at least 30 min of active use |
| Rank | title from level |

### Equipment

| Slot | Source |
|---|---|
| Armor | the compositor, with version and how long it's been running |
| Weapon | terminal + login shell, e.g. "kitty + zsh", with versions |
| Trinket | `$EDITOR` / `$VISUAL` |

### XP and pace

Level L starts at 50·L·(L−1) XP (his curve). Sources, all from real data:

- Active time at the machine (screen-time records): about 60 XP/hour.
- Unlocks: a small amount, only after at least 5 minutes locked (no farming).
- To-dos finished, focus sessions completed, system updates installed,
  daily streak bonus.

At about 6 active hours a day: level 10 in ~2 weeks, 25 in ~3 months, 50 in
~a year. The user asked for "realistic, average: weeks or months to reach
the high ranks."

### Trophies

His 16 (Player One, Night Owl, Early Bird, Weekend, Changed My Mind, Well
Rested, Speed Demon, Clutch, Perfectionist, On Fire, Unstoppable, Centurion,
Gatekeeper, Double Digits, Veteran, Legend), kept where they map to real
events, plus real-machine ones: longest uptime, first 100 hours, full system
update, 50 focus sessions, notification inbox zero.

### Easter eggs

- "Critical!" flash when the battery drops under 5%.
- Level-up fanfare on the next lock screen after a level-up.
- Hidden trophy for unlocking at 3:14 (π o'clock).
- "Respawn" trophy after a reboot.

## Power menus

His `PowerMenu` + `PowerScene` model: a scene grabs the desktop as its first
frame, plays an intro, shows five actions (lock, sleep, log out, restart,
shut down), and runs a ceremony before session-ending actions (Esc turns it
back). Keys: arrows/Tab, Enter/Space, 1–5 or L S O R P, Esc.

In AnoShell a power menu package gets a `ctx` like the lock's: the actions,
the current/armed one, the game stats, and functions to choose/cancel. The
host keeps today's safety rules from `SessionScreen.qml`: confirm window as a
timeout (not scaled by animation speed), no double-click/bounce as a second
press, Esc disarms before closing, no input while fading out, and tells anod
first (its logout/reboot/shutdown hook) before ending the session. If a
package fails to load, the built-in ring opens instead.

## Decisions after review (2026-12-12)

Decided by the user:

1. **The ceremony is the confirmation.** One press on log out / restart /
   shut down / hibernate starts the scene's ceremony (about 2 s); Esc or a
   click backs out before it ends, and the action runs when it finishes.
   Lock and sleep act at once after their short beat. With confirmation off
   in Settings (`session.confirmLogout` / `session.confirmShutdown`) the
   ceremony still plays but the action runs without the cancel window. The
   host keeps the other safety rules (no bounce/double-click as a press, no
   input while fading out, anod hook first).
2. **The reward screen after unlocking stays, skippable.** After the right
   password a package may hold up to about 3 s to show XP earned, bonuses,
   a level-up and new trophies; any key or click releases at once, and it is
   skipped when animations are off or reduced. The session is already
   unlocked in PAM terms before the read-out; the hold is only visual, and
   the host releases unconditionally after its cap. The reward is computed
   by anod (one call at unlock); if anod doesn't answer within 300 ms the
   read-out is skipped.
3. **Start fresh at level 1.** No backfill from screen-time history; the
   engine's clock starts on first run.
4. **Stats appear on the lock screen, the power menu, and a new "Player"
   page in Settings** (card, equipment, trophies, avatar editing). Stats are
   fetched when one of these opens (a one-shot call, plus a lease only while
   it stays open for live HP/MP/Stamina); nothing runs in the background
   beyond anod's existing screen-time recording.

My calls (the user can override):

5. **Hibernate stays.** Power menu packages get the action list from the
   host (`ctx.actions`) and show hibernate when the system supports it; his
   scenes gain a sixth slot where needed (key H).
6. **All 16 of his trophies stay.** The lock's `ctx` reports attempt
   metadata (typing speed from length changes, corrections, failed tries)
   to anod for Speed Demon, Perfectionist and Clutch. The 5-minute rule
   limits only unlock XP, not trophy counts.

## Left to the builder

- Exact anod method names and the state file's shape.
- The health-score formula for desktops.
- XP amounts beyond the hourly rate and the anti-farming rule.
- How each of his themes' extra visuals map onto our `ctx`; where one uses
  something we don't have, a sensible real substitute.
- Order of porting the 17 + 16 designs, and how many per wave.

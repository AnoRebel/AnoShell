# Testing

How AnoShell is tested beyond the [checks and unit tests](contributing.md#checks):
test shells that can't touch your desktop, nested and headless compositors,
screenshots and clips, frame timing, and the rig tests for lock screens, power
menus and the game layer. Read [the safety rules](#safety-rules) first: a test
shell runs as you, under your login session, and several things it does
reach past its own config.

## A headless rig

Most testing happens in a headless sway on the pixman renderer: no window on
your screen, no GPU, its own Wayland socket, and a test shell with its own XDG
directories. The rig test scripts in `scripts/dev/` each build one like this;
for poking around by hand, keep two small files in a scratch folder:

`env.sh`, sourced by every command that talks to the rig:

```sh
R=/absolute/path/to/rig          # absolute: Qt and GLib ignore a relative XDG path
export XDG_CONFIG_HOME=$R/cfg XDG_STATE_HOME=$R/state XDG_DATA_HOME=$R/data \
       XDG_CACHE_HOME=$R/cache XDG_RUNTIME_DIR=$R/run
export WAYLAND_DISPLAY=wayland-rig QT_QPA_PLATFORM=wayland
export GSETTINGS_BACKEND=memory ANOSHELL_NO_LIVE=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET SWAYSOCK DISPLAY
```

`up.sh`, which starts sway and the shell:

```sh
#!/bin/bash
source /absolute/path/to/rig/env.sh
mkdir -p $R/{cfg/quickshell,cfg/anoshell,state,data,cache,run}; chmod 700 $R/run
ln -sfn /path/to/your/checkout $R/cfg/quickshell/ano
[ -f $R/cfg/anoshell/config.json ] || echo '{"onboarding":{"seen":true}}' > $R/cfg/anoshell/config.json
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\n' > $R/sway.conf
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
  setsid sway -c $R/sway.conf >$R/sway.log 2>&1 & echo $! > $R/sway.pid
for i in $(seq 50); do [ -S $R/run/wayland-1 ] && break; sleep 0.1; done
ln -sf $R/run/wayland-1 $R/run/wayland-rig
setsid qs -c ano >$R/qs.log 2>&1 & echo $! > $R/qs.pid
```

What each part is for:

- **Absolute XDG paths.** A relative `XDG_CONFIG_HOME` is silently ignored and
  the test shell reads and writes your real `~/.config/anoshell/`. After
  starting one, check `/proc/<pid>/environ` shows the paths you meant.
- **`GSETTINGS_BACKEND=memory`.** dconf isn't covered by XDG paths: it goes
  over your session bus. Without this, a test shell (or a test anod) that sets
  the colour scheme, an icon theme or a cursor changes them on your real
  desktop. With it, gsettings writes stay inside the process.
- **`ANOSHELL_DEMO=1`.** Test-only: the Wi-Fi name, the uptime and the battery level show fixed made-up values (`Home Wi-Fi`, `2d, 3h`, 82%) instead of this machine's, so a rig picture shows nothing real. It does nothing when unset.
- **`ANOSHELL_NO_LIVE=1`.** The colour and terminal-look scripts signal running
  terminals to reload (kitty, Ghostty). In a rig those signals would reach your
  real terminals; this turns them off.
- **No compositor variables from your session.** Unset
  `HYPRLAND_INSTANCE_SIGNATURE`, `NIRI_SOCKET` and the like, or the test shell
  picks your real compositor's backend and sends it commands.
- **A config of its own.** The onboarding flag skips the welcome wizard. Pin
  anything that acts globally in the rig's config, e.g. a dark
  `appearance.theme.appColorScheme`, `background.hooks: []`, and
  `icons`/`cursor` with an empty theme and `adopted: true`.
- **Its own D-Bus session** (`dbus-run-session`) when screenshots must not show
  your media player or notifications. The lock screen and power menu rig tests
  do this.

Talk to the rig shell by PID, so a command can't reach your real shell:
`qs ipc --pid $(cat $R/qs.pid) call settings open`. Type into it with `wtype`
under the rig's `WAYLAND_DISPLAY` only; wtype's virtual keyboard is new each
call, so give the compositor a moment first (`wtype -s 500 …`), and expect the
first key of a call to be dropped at times (lead with `-k Shift_L`). Headless
sway has no pointer: Settings and other toplevels are driven by keyboard and
IPC. `grim` works inside the rig (`WAYLAND_DISPLAY=wayland-rig grim shot.png`).
The shell doesn't reload on file changes here: stop it by its PID and start it
again.

A rig is cheap: anything it shows on pixman is slower than on a real GPU, but
what it can't do is touch your session.

**anod in a rig.** A second anod on the same socket takes over (stops) your
real one, so a test anod needs the rig's own `XDG_RUNTIME_DIR`. Keep that path
short: a Wayland socket path has a length limit, and sway fails with "Unable
to open wayland socket" under a deep folder. Most rig tests don't start anod
at all and stub what they need (below).

## Nested compositors

For features specific to one compositor, run it as a window inside your
session. Use a minimal config with no autostart lines: a copy of a bundled
config would start (and its autostart lines kill) your bar and notification
daemon. Check the config first (`niri validate -c`, `umbriel config
validate`).

- **niri** runs nested as a window: `setsid niri -c minimal.kdl`. It prints its
  `wayland-N` display and socket. Start the test shell with
  `WAYLAND_DISPLAY=wayland-N NIRI_SOCKET=<socket> XDG_CURRENT_DESKTOP=niri` and
  `HYPRLAND_INSTANCE_SIGNATURE` unset; it picks the niri backend. Pass
  `WAYLAND_DISPLAY` per command (`qs ipc`, `grim`, `wl-paste`), never
  `export` it in your own shell. Don't move the nested niri to a hidden
  workspace: it stalls and needs `kill -9`.
- **Hyprland** runs nested too: `Hyprland -c minimal.conf` gets its own
  instance signature. Always target it explicitly
  (`HYPRLAND_INSTANCE_SIGNATURE=<nested> hyprctl …`) so nothing reaches your
  real Hyprland. Keys from `wtype` reach clients and layer surfaces there, but
  Hyprland's own binds don't fire from a virtual keyboard, so binds can't be
  tested nested. On a silent workspace it keeps working over IPC but stops
  painting (grim hangs).
- **Where the nested window opens.** A rig script that opens a nested
  compositor window on your Hyprland sources `scripts/dev/lib-nested-ws.sh`,
  calls `nested_ws_enter` just before launching it (while the environment is
  still your session's) and `nested_ws_leave` first in its exit trap: the
  window opens on a fresh empty workspace, shown so it paints, not tiled among
  your windows, and you're put back on your workspace after. Run one nested
  rig at a time.
- **sway, labwc, mango**: `WLR_BACKENDS=wayland <compositor> -c <config>` for a
  window, or `WLR_BACKENDS=headless` for none.
- **Umbriel**: `umbriel -c config.toml -s 'env > umbriel-env.txt'` and read
  `UMBRIEL_SOCKET` from that file. It passes `HYPRLAND_INSTANCE_SIGNATURE` on
  to its clients: unset it for the test shell.

**Session environment.** Umbriel and mango import their `WAYLAND_DISPLAY`,
`XDG_CURRENT_DESKTOP` and friends into your systemd user manager when they
start, and unset them when they exit. Your portals (file pickers) and
notification daemon then fail to start. Save the environment before and put
it back after:

```sh
systemctl --user show-environment > env-before.txt
# … the nested run …
V=(WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_SESSION_DESKTOP HYPRLAND_INSTANCE_SIGNATURE)
for v in "${V[@]}"; do grep "^$v=" env-before.txt; done | xargs -d '\n' systemctl --user set-environment
dbus-update-activation-environment --systemd "${V[@]}"
systemctl --user reset-failed
```

Then restart what failed (your portal and notification services).

**mango and session targets.** mango, even headless, starts
`mango-session.target` and stops it on exit, and that stop carries over to
`graphical-session.target`: your compositor's session target, portals,
notification daemon, gvfs and the rest are stopped. After a mango run, restore
the environment as above, start your session target again
(`systemctl --user start <your-compositor>-session.target`), start the stopped
services one by one, and check
`journalctl --user --since -5min | grep ^Stopped`. Prefer the headless sway rig
for anything that isn't mango-specific.

After any nested or headless compositor run, check
`systemctl --user --failed`; even headless sway has stopped a document portal
once.

## Screenshots and clips

**Docs screenshots** come from a headless rig at 1920×1080 with the cursor
hidden (`seat * hide_cursor 1` in its sway config) and anod running on the
rig's own runtime dir, so pages that need it have data. A small script
restarts the rig shell fresh for each shot, opens the page over IPC
(`qs ipc --pid … call settings page <n>`: 0 is Home, 1 Player, 2 General, so
indexes from before the Player page are one higher now; or `settings palette "<card>"` to
land on a card), waits for animations to settle, then `grim` and
`magick full.png -crop WxH+X+Y +repage page.png`. Committed images are
`.webp` (`cwebp -q 85`). Nothing personal may show: use the rig's stub user,
host name and wallpaper, and set `TZ=UTC` for anything that draws a place or
time derived from the time zone.

**Clips**: `wf-recorder` inside the rig, stopped with SIGINT so the file is
finished properly:

```sh
WAYLAND_DISPLAY=wayland-rig timeout -s INT 8 wf-recorder -D -f raw.mp4 &
# … drive the shell …
ffmpeg -i raw.mp4 -vf "crop=960:600:480:240,scale=640:-2" -c:v libvpx-vp9 -b:v 0 -crf 34 clip.webm
```

`-D` records every frame, not only damaged ones (headless sway reports little
damage). On a real session, `gpu-screen-recorder` keeps a steadier frame rate
than wf-recorder when you need frame-by-frame comparisons.

## Frame timing and idle cost

- **Frame timing:** run the shell with `QSG_RENDER_TIMING=1`. On the GUI
  thread, `polishAndSync` lines report the time since the previous frame;
  gaps over 20 ms in the middle of an animation are dropped frames. The
  headless rig's pixman renderer adds 10–20 ms per full-screen surface, so only
  trust jank numbers from a real session; compare medians over several runs.
- `scripts/dev/budget.sh [--window S] [--warmup S]` samples the idle CPU and
  memory of a running shell and anod.
- `scripts/dev/idle-profile.sh [SECONDS] [WARMUP]` starts a separate shell
  under the QML profiler (run it while your shell isn't running) and lists what
  keeps it awake: handlers, timers, bindings and spawned processes.

## Lock screens

Never lock the real session to test a lock screen. **Preview** shows one on
the focused screen with nothing checked:

```sh
qs ipc --pid $PID call lock preview <id>     # any password "unlocks"
qs ipc --pid $PID call lock previewDenied    # plays a wrong password (ctx.failed() only)
qs ipc --pid $PID call lock status           # JSON: preview, typed length, reward, game
qs ipc --pid $PID call lock endPreview
```

`previewDenied` exists for tests: it makes the previewed lock screen react as
to a wrong password without PAM ever seeing one, so lives and lockouts can be
checked.

`scripts/dev/test-lockscreens.sh <id>...` runs each id in its own headless rig
(own D-Bus session, stub home and avatar, user "tester", a generated
wallpaper, a stub host name, `TZ=UTC`, anod replaced by a stub). Per id it
checks: loaded within 3 s with no fallback; a played wrong password takes a
life at once and three lock out; typing reaches `ctx.typedLength`; and, if
the lock screen asks for the reward, a stubbed reward shows and a key skips
it. It saves `$RIG/<id>.png`, `-lockout.png` and `-reward.png`; with
`SHOTS=1` it also writes the package's `preview.webp` (`WAIT=<s>` lets slow
intros finish first). Timing limits scale with the host's load
(`ANOSHELL_TEST_SLACK`, by default the load average per CPU, between 1 and
4), and an id that was only too slow is run once more. `RIG=<dir>` keeps the
rig's files and logs.

`ANOSHELL_SHOT=1` hides the "Preview" note for package pictures.
`ANOSHELL_BATTERY_STUB=<percent>` stands in for a discharging battery (the rig
has none), for the "Critical!" flash on lock screens and power menus; the
shell logs `[critical] flash (N%)`.

## Power menus

Never run a real power action. `ANOSHELL_POWER_DRYRUN=1` makes every action a
log line (`[power] run <key>`) and nothing suspends, locks, logs out, reboots
or shuts down; the shell logs `[power] dry run: actions are logged, not run`
at startup. Only in dry run:

- `qs ipc … call session choose <key>` chooses an action, as a key would;
- `ANOSHELL_POWER_HIBERNATE=yes|no` stands in for logind's answer, so the
  five- and six-action layouts can both be checked on any machine;
- `ANOSHELL_POWER_WORLD=file:///…/image.png` stands in for the desktop grab,
  which the headless rig can't make.

`qs ipc … call session status` prints the menu's state as JSON in any mode.

`scripts/dev/test-powermenu.sh [id...]` refuses to go on unless the log shows
dry run first. Without ids it runs the fixture checks
(`scripts/dev/fixtures/powermenu-*`: a ceremony turned back half way, a
package that throws, one that stalls mid-ceremony, one that's slow to be
ready, one that's ready too late for the 3 s limit, one that tries to choose
by itself, confirmation off) and then every bundled package; with ids, only
those. Per package: ready within 3 s (the host's own measurement), the right
number of actions, arrows move the lit one, R starts the reboot ceremony and
Esc turns it back, H starts hibernate's (with five actions it does nothing),
and P's ceremony ends in `[power] run shutdown`. It runs every package with
six actions, then again with five. Shots go to `$RIG/<id>.png`, `-rite.png`
and `-end.png`; `SHOTS=1` writes `preview.webp`.

## The game layer

`ANOSHELL_GAME_STUB=<json file>` makes the shell's game service answer from a
file instead of anod (re-read on each use), so lock screens and power menus
can be tested with known stats and without a real progress file:

```json
{
  "profile": {
    "state": { "xp": 120, "level": 2, "rank": "ROOKIE", "nextLevelXP": 200, "streak": 1, "unlocks": 3, "trophies": [] },
    "catalog": [],
    "live": { "hp": 80, "mp": 60, "stamina": -1, "hpSource": "battery", "lives": 3, "maxLives": 3, "class": "Arch · sway", "equipment": [] },
    "user": { "name": "tester", "realName": "", "avatar": "" }
  },
  "unlockReward": { "xp": 12, "lines": [{ "label": "Unlocked", "xp": 12 }], "levelUp": false, "newTrophies": [] },
  "unlockDelayMs": 0
}
```

`scripts/dev/test-game.sh` checks the reward read-out with a fixture lock
screen (`scripts/dev/fixtures/lock-reward`): the reward shows and the preview
ends by the 3 s hold; a key ends it early; the built-in lock screen shows
none; a package dropped for the built-in one doesn't leave a hold behind; a
reply later than 0.3 s is skipped; with neither anod nor a stub, nothing
shows and the preview still closes; the "Critical!" flash shows once per lock
screen with a stubbed battery under 5 % and never without one; and clearing
the notification list sends Inbox Zero once (on a D-Bus session of its own).
With a stub, game events are logged (`[game] event <kind> (stub)`) instead of
sent. The engine itself has Go tests
(`cd anod && go test ./internal/game/ ./cmd/anod/`).

## Desktop themes

- `scripts/dev/test-desktop-themes.sh` (a headless sway output, but `SWAYSOCK` unset so the shell
  runs its generic backend; its own D-Bus session that activates
  nothing, `TZ=UTC`, no anod; the fixtures in `scripts/dev/fixtures/desktop-themes/` copied into
  the rig's `~/.config/anoshell/desktop-themes/`): a theme's values win and each part off brings
  yours back; on and off leave `config.json` byte-identical; a save with a theme on writes only
  your change; theme A to B leaves nothing of A; a standalone Settings process shows the same
  "Set by" notes and parts; each part's compositor note; the picker (`desktopTheme pick <id>`)
  turns a theme on and, picked again, off; the "Set by" chip's hook (`settings reveal
  desktopTheme`) opens Settings on Appearance; the layer on both screens, booted and then idle (no
  redraws for 5 s), its player read once from `game.profile`, never the live lease; the theme
  clock, Keep this clock, widget dressing; the bundled packages (every part, fonts, previews);
  Broadsheet (with a test anod on the rig's runtime dir for that part, wallpaper changes as its
  `wallpaper_changed` broadcasts): the layer gets the screen's wallpaper (a seeded ImageMagick
  plasma), shows anod's cached print of it with no shader loaded, and a `grim` pixel check finds the
  halftone; a 16:9 disc prints round and the last print stays while the next renders; back to the
  first wallpaper, the same cached file; plain newsprint (the paper's colour) with anod stopped and with no wallpaper; each part's switch,
  on and off byte-identical, its Pss against just before it (a 100 MB sanity ceiling only: one shell's change swings by tens of MB
  here; the 30 MB budget is the nested-rig rounds below), the front page's dateline;
  broken and missing packages logged and counted as no theme; no QML warnings from the files it
  touches.
- `scripts/dev/test-settings-book.sh`: the Style Book (`settings.style = book`): nothing loaded
  until Settings opens; keys turn the pages (→ ← PgDn Home 1–9/0, Esc closes) with never more
  than two spreads alive, even on a jump; a chapter's page shows only its cards; 0 frames open
  and still; a switch on a right page writes its key; Ctrl+K turns to the bar chapter; the
  binding follows HUD, Mainframe and Neon Noir (Broadsheet's isn't checked); reduced motion turns at once; `settings book`
  opens it once. `scripts/dev/test-book-chapters.js` checks its contents and search lookup.
- `scripts/dev/test-desktop-theme-effect.sh` and `scripts/dev/test-desktop-layer-stack.sh`
  (nested Hyprland, through `lib-nested-ws.sh`): the baked screen effect replaces your screen
  filter and gives it back; the layer stays above the wallpaper and under the shell's desktop
  surfaces whatever maps first.
- anod: `go test ./internal/display ./internal/desktoptheme ./cmd/anod` (each compositor's
  managed-file lines for a theme's `window` block, part off, palette change, unknown roles;
  `theme.print` over the socket), `./internal/press` (Broadsheet's print: the same input prints the
  same bytes, paper, black, cyan and halftone spread; the cache key; the cache and pruning, stale temp
  files; refused: videos, FIFOs, over 16384 device px a side or 70 MP),
  `./internal/atelier` (the `desktop-themes` Atelier type), `./cmd/anos` (the doctor's font rows);
  `node scripts/dev/test-desktop-theme-tone.js` (the tone transform, one test vector for Go and
  JS); `node scripts/dev/test-settings-search.js` (search finds the Desktop theme card from
  "desktop theme", "neon", "HUD", "mainframe", "cyberpunk", "terminal look").
- **Memory.** In the nested Hyprland rig: one headless 1280×800 output, the nested window's
  own output disabled, a fresh shell per case, pieces off, a static palette; 25 s after start,
  `Rss` and `Pss` from `/proc/<pid>/smaps_rollup`. No theme and the themes run in turns in
  the same session, six or seven rounds, and the paired differences are compared (one run
  alone is ±3 to 7 MB). The budget is 30 MB over no theme.
  Broadsheet (anod running in every case, a 1280×800 plasma PNG, static `ano-dark`), two sessions of six
  rounds each, Pss in MB: no theme 371.5, Neon Noir 397.8, Broadsheet 405.3, and Broadsheet as it was
  before anod printed it (the layer loading the wallpaper and keeping a still copy for the shader)
  406.5. Paired: Broadsheet − none +33.9 (+20.3 to +61.9; +28.3 without the cold first round, which
  also renders the print), Broadsheet − Neon Noir +7.6 (+3.1 without round 1), Neon Noir − none
  +26.3; the old Broadsheet − none +35.0 in the same session. The other session (the paper shader
  still loaded while the print faded in): Broadsheet − none +34.6 (+29.0), the old one +43.4 (+45.6),
  new − old −8.8. An earlier session measured the old one at +48.9 (+39.0 without round 1). anod
  itself stays at 22 MB Pss once the print is cached (31 MB just after rendering one). In the headless
  sway rig (`WLR_RENDERER=pixman`, 1280×800, fresh shells, 3 rounds, 25 s, the same wallpaper for
  both) the old Broadsheet sat 35 MB over Neon Noir (630 against 595 MB Pss), all of it anonymous
  memory; with anod's print (a test anod, the print cached) Broadsheet is 19 MB over Neon Noir (630
  against 611), the old layer 39 MB (650) in the same session. Absolute numbers in that rig include the
  software renderer's memory (textures and JIT-compiled shaders live in the process's heap),
  so only differences between themes mean anything there; the rig test's single before-and-after
  reading there swings by tens of MB either way.
- **Docs pictures and clips** of the themes come from the same nested Hyprland rig with a
  test anod for window styling. Its runtime dir needs a short path: a unix socket path holds
  at most 107 bytes, and under a long scratch path `hyprctl` can't connect (exit 4). anod reads
  its palette from `$XDG_STATE_HOME/anoshell/generated/colors.json`, which the rig fills from
  the static theme's file. Two foot windows floated by a window rule show the glow; the clip
  is `wf-recorder -D -o <output>` around `config set desktopTheme.id`.

## Launcher

- `scripts/dev/test-launcher.sh` (headless sway, its own D-Bus session, no anod; fixture plugins
  with and without a prefix and fixture apps): the core (results, home list, launch counts), the
  list's keys and first-frame typing, the stage and each style (wheel, app tree, card
  catalogue: plugin results, sums, Enter, the actions menu, Ctrl+Tab then Esc at once leaving
  nothing behind), a real right-click in all four styles (the rig sway's own seat pointer,
  `swaymsg -s <rig socket> seat - cursor set X Y` / `press button3`, never ydotool, which types
  into your session; `scripts/dev/fixtures/rig-pointer.c`, built by the test, holds a virtual pointer
  on the rig's display so its device-less seat has one; `search pointOf <id>` says where the app is shown) opening the app's menu at
  the pointer, the menu's ↑↓ Enter, broken and missing faces falling back to plain, the desktop
  theme's Launcher face part.
- `scripts/dev/test-launcher-faces.sh [id...]`: each bundled face loads with no warnings and
  draws nothing once the wheel has settled; `PREVIEWS=1` writes the faces' `preview.webp`.
- `node scripts/dev/test-launcher-rank.js`, `node scripts/dev/test-app-trie.js`,
  `node scripts/dev/test-launcher-scroll.js`: ranking, the home list, the app tree and scrolling.
- **Memory:** in a headless rig with fixture apps, `Pss` from `/proc/<pid>/smaps_rollup` with
  the launcher closed and with each style open ("ca" typed, 3 s after opening), all styles in
  turn per round, 13 rounds, medians compared (the table in [launcher](launcher.md#memory)).

## AI sidebar

- `scripts/dev/test-ai.sh` (headless sway, its own D-Bus session and HOME, `TZ=UTC`, a real anod
  built from the tree on the rig's runtime dir): the only provider is
  `scripts/dev/fixtures/fake-ai`, a small Go server on 127.0.0.1 that speaks the OpenAI style
  (`slow` streams 60 words 150 ms apart, `boom` breaks off with an error, `think` sends reasoning
  first; it logs each request's model and message count). It's a custom http provider on
  loopback, so no key; the Ollama and LM Studio presets point at a closed port. Checks: anod down
  is shown; a typed message opens a tab and streams; Stop keeps the partial reply "stopped"; an
  error keeps the partial text; a model note; the model picker; Fork from here (the provider sees
  the history up to that message); stats with "—" for what isn't reported; `/key` lands only in
  anod's secrets file; closing a working tab asks; Conversations reopens a closed chat; tabs come
  back after a shell restart; an anod restart mid-turn leaves the chat "interrupted"; an approval
  card's layout and keys (`ANOSHELL_AI_TEST=1` lets `qs ipc … call ai testApproval '<json>'` put
  one in the chat; anod refuses the answer, as nothing is pending); 0 frames with the sidebar
  closed. `qs ipc … call ai state` prints the panel's state as JSON. Shots land in
  `$RIG/shots/`.
- The rig puts a fake `pi` first on `PATH`: the pi engine's test binary (`go test -c
  ./internal/ai/pi`) run with `FAKE_PI=1`, replaying the recorded RPC fixtures in
  `anod/internal/ai/pi/testdata` (shapes in `docs/superpowers/notes/pi-rpc-shapes.md`). The
  real pi never runs in the rig; the pi step checks a pi chat's argv (`--mode rpc --no-tools`),
  reply, thinking and model picker.
- pi work mode in the rig: the fake pi also plays AnoShell's gate extension when it is given an
  `-e …/anoshell-approvals.ts` (connects to `ANOSHELL_AI_SOCK`, says hello, lists the command); a
  prompt `bash: <cmd>`, `read: <path>`, `write: <path>`, `edit: <path>` or `web: <url>` makes one
  tool call through the gate. It never runs anything: it answers "allowed" or "blocked: <reason>"
  and logs each gate answer (`{"gate": …}` in `$RIG/pi.log`). The rig checks the cards end to end
  (Esc, Enter, Ctrl+Enter remembering one exact command, sudo asking every time, a 60-line
  command whole, a read outside home), a shell reload mid-approval (the card comes back, nothing
  answered), the notification with the sidebar closed (its Open is invoked with `qs ipc … call
  notifications invoke <id> default`) and `/cd` on a started chat (the move card, then pi forks
  into the folder).
- Your own harness (ACP) in the rig: `anod/internal/ai/acp/testdata/fakeagent`, a scripted ACP v1
  agent in Go (built by the rig and by the acp tests; it never calls a model and runs nothing
  itself). It is the only `ai.harnesses` entry. A prompt picks what it does (`hi`, `perm: <cmd>`,
  `read: <path>`, `write: <path> <text>`, `term: <cmd> [args]`, `slow`, `crash`, `echo`… listed in
  its header); it logs every message it receives to `$RIG/acp.log` (`FAKE_ACP_LOG`). The rig
  checks the new-chat menu, chat mode refusing, work-mode cards for a terminal, a read and the
  agent's own permission request (never answered with allow_always), Stop → `session/cancel`, and
  no agent left with the sidebar closed. Real agents are never run; the presets found on your PATH
  only show in the menu.
- anod: `go test ./internal/ai/...` (no network, no real keys; the pi tests use the same fake pi;
  `internal/ai/approve` has the approval rules' table test).
  `AI_LIVE_PI=1 AI_LIVE_PI_SESSIONS=<scratch dir>` runs one chat turn and a fork against your
  real pi (chat mode, no tools; sessions only in that folder).
  `AI_LIVE_PI=1 AI_LIVE_PI_WORK=<scratch dir>` runs two work-mode turns on your real pi with the
  real gate: the chat folder and the rules' home are inside the scratch dir, and the test answers
  every card itself (allow once only a plain `echo` or `ls` of that folder, deny the rest).
  `AI_LIVE_PI=1 AI_LIVE_PI_WALL=<scratch dir>` runs one work chat on your real pi inside the
  security wall (chat folder and sessions in the scratch dir, your home read-only as in normal
  use, `~/.pi/agent` behind its throwaway layer): it allows only `echo hi` once, denies the
  read of `/etc/hostname` (which must raise a card) and stops the turn at any other card.
  Compare a listing of `~/.pi/agent` with mtimes before and after: it must be unchanged.
- The gate extension on the real pi with no model and no login: `node ai/pi/test-approvals.mjs
  <scratch dir>` points pi (scratch `HOME` and `PI_CODING_AGENT_DIR`, offline, no session) at a
  local fake OpenAI-style server through a scripted provider extension and plays anod on the
  socket. It checks the load check (hello + the command from our file), deny/allow, no socket →
  blocked, the gate sees an earlier extension's in-place input change (it is loaded last), and a
  socket closing mid-approval blocks. Only `echo`/`touch` inside the scratch dir ever run.

## Auto-hide (pill and bars)

`scripts/dev/test-pill-autohide.sh` (headless sway with two outputs, the shell on the sway backend
through the rig's own `SWAYSOCK`, its own D-Bus session and HOME, no anod; the rig pointer for
hover; a floating `foot` placed with `swaymsg … move absolute position`, then a mark toggled, since
sway sends no event for a floating move): off reserves the pill-bar's edge; the old `true` loads as
always and `config.json` is rewritten; a 50 ms pass over the edge doesn't reveal, resting does, the
grace holds it; `anospot reveal`, a workspace switch and a notification bring it out for about
2.5 s; over a focused fullscreen window only a critical notification does; touch gestures (sent
over IPC as the handlers would report them: no touch device in the rig); toggleHide; smart with the
window away, over the pill, on the other screen, on the bottom and the left edge; the modes
round-trip through `config.json`; then classic bars: `bar.autoHide.enable: true` migrates to
`mode: "always"`, no reserve, rest delay and delay, reveal, touch, toggleHide, and a smart left bar
beside an off top bar each deciding alone. `ONLY=bars` runs the bar part, `SHOTS=1` saves the
Settings cards and the bars. `node scripts/dev/test-anospot-logic.js` covers the decisions (modes,
resting box, overlap, touch gesture per edge, event rules, toggle).

## Interactive OSD and pill clicks

`scripts/dev/test-osd-interactive.sh` (headless sway, its own D-Bus session and HOME, the rig pointer;
no audio or backlight is touched: `osd test` shows an OSD without a device): an OSD with no pointer
on it, or appearing under a resting pointer, hides on its timeout; the pointer moved onto it keeps
it up past the timeout and it hides on the timeout after the pointer leaves; a click on its level
bar sets the level; a display OSD's click opens Settings → Displays; `powerPanel toggle` opens and
closes the power panel and a click outside closes it; the pill's level capsule (`anospot
testTransient`) follows the same hover rules and a click on its bar sets the level.
`node scripts/dev/test-anospot-logic.js` covers which surface a pill click opens (the battery, the
temperature, the time, anywhere else; each button).

## Welcome wizard

`scripts/dev/test-welcome.sh` (headless sway, its own D-Bus session and HOME, `TZ=UTC`; a stand-in
anod, `scripts/dev/fixtures/fake-anod.py`, answering `keybinds.active` with a fixed set): `anos welcome`
(built from the tree, run only once `qs list -c ano` shows just the rig's shell) opens the wizard;
an empty config opens it by itself and Skip leaves only `onboarding.seen` (beside the sidebars' own
first-start `sidebar.panels`); `welcome choose` refuses keys that aren't the wizard's and bad JSON;
every step is visited through `qs ipc … call welcome next` and `welcome choose <key> <json>`; each pick
shows live (`config get`; one HUD layer, its lock screen and power menu, after Neon Noir and Back) while
`config.json` stays untouched; later picks don't switch the theme off and on (`desktopTheme status`
counts `switches`); AI's Not now drops its key and a rerun shows your engine, pi keeping a work mode; "Where things are" shows the stand-in's chords and "no key" for an unbound one; Skip
and Esc leave `config.json` byte-identical with the theme, its lock screen and power menu gone; Enter
moves on; Finish writes the chosen keys; no QML warnings from `Welcome.qml`. `welcome state` prints the
wizard's state as JSON. `SHOT=1` also saves the screen on the Desktop theme step (the docs picture is a
crop of the card).

## Clipboard times

`scripts/dev/test-clipboard-times.sh` (headless sway, its own D-Bus session, HOME and XDG dirs, so its
own cliphist database and `clipboard-times.json`; `TZ=UTC`): entries stored before the times file
exists get no time and a copy after it is stamped; a seeded file loses an id no longer listed and
keeps the rest; then shots of the manager (`clipboard.png`, the docs picture is a 640×690 crop of
the card), the Today chip clicked (`clipboard-today.png`) and the card dragged by its grip
(`clipboard-moved.png`), with the rig pointer (`fixtures/rig-pointer.c`). No QML warnings from the
files it covers. `node scripts/dev/test-clip-times.js` checks the stamping, labels and day filters
against a fixed "now".

## Safety rules

- **Never engage a real session lock to test, and never type a wrong password
  against PAM.** Failed tries count towards faillock, and a few of them lock
  your account for ten minutes. Use previews and `previewDenied`. If a test
  must exercise a real unlock, do it on a scratch copy of the shell whose PAM
  service is a throwaway one, never by adding a test hook to the shell itself.
- **A rig shell runs in your login session.** `loginctl lock-session` from it
  (a Lock button, the corner revolver) locks your real session. Put a stub
  `loginctl` first in the rig's `PATH` before testing anything that locks.
- **Never run a real power action**: dry run only.
- **Kill only your own processes, by PID.** Never `pkill -f qs` or
  `pkill -f "qs -c ano"`: the pattern also matches your real shell, and the
  shell running the command. Keep the PIDs your scripts start and kill those.
  Quickshell crash dialogs are separate processes: check which config they
  belong to before closing them.
- **Test copies of compositor configs drop their autostart lines.**
- **Check your desktop after a session.** Note
  `gsettings get org.gnome.desktop.interface color-scheme` (and the icon theme,
  cursor theme and size, and fonts) before, and compare after; run the
  comparison outside the rig's environment (`env -u XDG_CONFIG_HOME gsettings
  get …`). Check `systemctl --user --failed` after nested or headless
  compositors.
- **Testing on your real desktop** (a test shell beside your own bar): stop
  your other bar and notification daemon for the test so they don't take the
  same notifications or layer space, and start them again after.
- **Don't edit QML with `sed -i`** in scripts: it has truncated files to zero
  bytes. Use an editor, or a script that writes a new file and checks it.

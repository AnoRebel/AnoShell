#!/usr/bin/env bash
# Rig test for the desktop theme override layer (services/DesktopThemes.qml): a headless sway with
# its own shell, XDG dirs, D-Bus session, HOME, TZ=UTC and no anod (but for Broadsheet's print). The fixture packages
# (scripts/dev/fixtures/desktop-themes/) are copied into the rig's ~/.config/anoshell/desktop-themes/.
# Checks: test-theme's values win (panels square, its lock screen, power menu and bar font, the Look
# paused); each part off brings your own value back; on -> off leaves config.json byte-identical; a
# save with the theme on (bar.layout.height over IPC) writes that key and no theme value; test-theme ->
# "" -> test-theme; a standalone Settings process shows the same override ("Set by Test Theme") and parts;
# each part's compositor note; the picker (desktopTheme pick) on and off; the "Set by" chip's reveal hook;
# the desktop layer on both screens (boot to 1, then nothing running and no redraws for 5 s, player from
# a one-shot game.profile, the game lease never taken), off with its part or the theme; broken-layer
# (a Layer.qml that doesn't compile) drops only the layer; the theme clock: placed by the theme with no
# clock piece (pieces off, nothing saved), "Keep this clock" adds clock-faces at its spot, which then
# shows the theme face; a theme naming a clock-faces face (test-theme-b: Terminal);
# widget dressing (frame, meter, art, wording and type reach the clock, media, system and lyrics pieces; none
# with the Dressing part or the theme off); the bundled packages (hud, mainframe, neon-noir and broadsheet: every part, its fonts, idle layer, preview, the auto clock fitting its card with pieces on and off, the dressed system rows and uptime; hud: a palette change recolouring the layer and clock; broadsheet: with a test anod for that part, the layer shows anod's cached halftone print of the wallpaper as a plain image, keeps it while the next renders, plain newsprint without anod and with no wallpaper (grim pixel checks), each part's switch, config unchanged, Pss under a 100 MB sanity ceiling, the front page clock's dateline); broken-theme is logged and counts as no theme; no QML warnings from the touched files.
# Run: bash scripts/dev/test-desktop-themes.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
# Its own D-Bus session that activates nothing (fixtures/rig-session-bus.conf).
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
# dbus-run-session (our parent, exec'd above) kills its bus only when it exits normally: stop that bus by
# PID from the trap, so a killed or timed-out run doesn't leave a daemon behind. Only when we really are
# its child (RIG_DBUS inherited from elsewhere leaves RIG_BUS_PID empty: nothing of ours to stop).
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then   # comm is cut at 15 characters
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
rig_bus_stop() { [[ -z "$RIG_BUS_PID" ]] || kill "$RIG_BUS_PID" 2>/dev/null || true; }
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/desktop-themes,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
for t in test-theme test-theme-b test-theme-c broken-theme broken-layer; do
    rm -rf "$RIG/cfg/anoshell/desktop-themes/$t"
    cp -r "$ROOT/scripts/dev/fixtures/desktop-themes/$t" "$RIG/cfg/anoshell/desktop-themes/$t"
done
CFG="$RIG/cfg/anoshell/config.json"
# Your own settings, which the theme must cover while on and never touch.
printf '%s\n' '{"onboarding":{"seen":true},"appearance":{"radius":{"levels":{"panels":12}}},"lock":{"screen":"zen"},"session":{"powerMenu":"zen"},"desktopTheme":{"id":"test-theme"}}' > "$CFG"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" SET="" FAKE="" ANOD=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $FAKE $ANOD $SET $QS $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $FAKE $ANOD $SET $QS $SWAY;
    rig_bus_stop
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
# A second screen: the layer is drawn on each.
swaymsg -s "$(ls "$RIG"/run/sway-ipc.*.sock | head -1)" create_output >/dev/null || fail "no second output"
# game.profile from a file instead of anod (services/Game.qml).
printf '%s\n' '{"profile":{"state":{"xp":120,"level":2,"rank":"Novice"},"catalog":[],"live":null,"user":{"name":"tester"}}}' > "$RIG/game-stub.json"

: > "$RIG/qs.log"
# /etc/hostname reads "rigbox" for the shell (a private mount namespace): Mainframe's tabs and prompt
# show it, so the test can tell the file is read (its fallback is "mainframe").
printf 'rigbox\n' > "$RIG/hostname"
ANOSHELL_GAME_STUB="$RIG/game-stub.json" setsid unshare -rm sh -c 'mount --bind "$1" /etc/hostname && exec qs -c ano' sh "$RIG/hostname" >>"$RIG/qs.log" 2>&1 &
QS=$!
dt() { qs ipc --pid "$QS" call desktopTheme "$@"; }
cfg() { local r; r=$(qs ipc --pid "$QS" call config "$@"); [[ "$r" == ok ]] || fail "config $*: $r"; }
for _ in $(seq 200); do qs ipc --pid "$QS" call config get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
qs ipc --pid "$QS" call config get bar.layout.height >/dev/null 2>&1 || fail "the shell didn't answer IPC"
dt status 2>/dev/null | jq -e . >/dev/null 2>&1 || fail "no desktopTheme IPC target (status: $(dt status 2>&1 | head -1))"

field() { dt status 2>/dev/null | jq -c ".$1" 2>/dev/null || echo "?"; }
expect() { # expect <field> <json value> <what>: waits up to 3 s
    local got
    for _ in $(seq 60); do got=$(field "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: $1 is $got, expected $2"
}
settle() { sleep 0.6; } # past Config's write delay

# On (from the saved choice): the theme's values win, the Look is paused.
expect active '"test-theme"' "theme on at start"
expect windowRounding 0 "corners part"
expect lockScreen '"simple"' "lock part"
expect powerMenu '"plain"' "power part"
expect barFont '"monospace"' "fonts part"
expect barDressing '"chamfer"' "bar part"
expect radiusScale 1 "Look paused"
echo "ok: theme on: square panels, its lock screen, power menu and bar font, Look paused"

# Off: your own values, the Look back (Liquid's radius scale).
cfg set desktopTheme.id '""'
expect active '""' "theme off"
expect windowRounding 12 "off: your panels"
expect lockScreen '"zen"' "off: your lock screen"
expect powerMenu '"zen"' "off: your power menu"
expect radiusScale 1.15 "off: Look back"
settle
H0=$(sha256sum < "$CFG")
echo "ok: theme off: your values and Look back"

# on -> off leaves config.json byte-identical.
cfg set desktopTheme.id '"test-theme"'
expect windowRounding 0 "on again"
settle
cfg set desktopTheme.id '""'
expect windowRounding 12 "off again"
settle
[[ "$(sha256sum < "$CFG")" == "$H0" ]] || fail "config.json changed across on -> off: $(cat "$CFG")"
echo "ok: on -> off leaves config.json byte-identical"

# Parts off one at a time: that part's value is yours again, the others stay the theme's.
cfg set desktopTheme.id '"test-theme"'
expect windowRounding 0 "on for parts"
cfg set desktopTheme.parts.corners false
expect windowRounding 12 "corners off"
expect lockScreen '"simple"' "corners off keeps the lock part"
cfg set desktopTheme.parts.lock false
expect lockScreen '"zen"' "lock off"
cfg set desktopTheme.parts.power false
expect powerMenu '"zen"' "power off"
cfg set desktopTheme.parts.fonts false
for _ in $(seq 60); do [[ "$(field barFont)" != '"monospace"' ]] && break; sleep 0.05; done
[[ "$(field barFont)" != '"monospace"' ]] || fail "fonts off: the bar font is still the theme's"
for p in corners lock power fonts; do cfg reset "desktopTheme.parts.$p"; done
expect windowRounding 0 "parts back on"
expect lockScreen '"simple"' "parts back on"
expect powerMenu '"plain"' "parts back on"
expect barFont '"monospace"' "parts back on"
echo "ok: each part off restores your value, on again the theme's"

# Bar dressing: the theme's (bar part), yours by hand, the theme's wins while on and the part is.
cfg set desktopTheme.parts.bar false
expect barDressing '""' "bar part off: no dressing"
cfg set bar.dressing '"neon"'
expect barDressing '"neon"' "bar part off: your dressing"
cfg reset desktopTheme.parts.bar
expect barDressing '"chamfer"' "bar part on: the theme's wins over yours"
cfg set bar.dressing '"nonsense"'
cfg set desktopTheme.id '""'
expect barDressing '""' "an unknown dressing is none"
cfg reset bar.dressing
cfg set desktopTheme.id '"test-theme"'
expect barDressing '"chamfer"' "theme back on"
echo "ok: bar dressing: the theme's, yours by hand, an unknown one is none"

# A save with the theme on writes your change and no theme value.
cfg set bar.layout.height 37
settle
[[ "$(jq -c '.bar.layout.height' "$CFG")" == 37 ]] || fail "bar.layout.height not saved: $(cat "$CFG")"
[[ "$(jq -c '[.appearance.radius.levels, .lock.screen, .session.powerMenu, .appearance.fonts.levels, .bar.dressing]' "$CFG")" == '[{"panels":12},"zen","zen",null,null]' ]] \
    || fail "a save with the theme on wrote a theme value: $(cat "$CFG")"
echo "ok: a save with the theme on persists only your change"

# The standalone Settings process resolves the same overrides (the "Set by" note's source).
setsid qs -n -p "$ROOT/settings.qml" >"$RIG/settings.log" 2>&1 &
SET=$!
for _ in $(seq 200); do qs ipc --pid "$SET" call desktopTheme status >/dev/null 2>&1 && break; sleep 0.1; done
by=""
for _ in $(seq 60); do by=$(qs ipc --pid "$SET" call desktopTheme overriddenBy appearance.radius.levels.panels 2>/dev/null || true); [[ "$by" == "Test Theme" ]] && break; sleep 0.05; done
[[ "$by" == "Test Theme" ]] || fail "Settings: panels corner not \"Set by Test Theme\" (got \"$by\")"
[[ "$(qs ipc --pid "$SET" call desktopTheme overriddenBy bar.layout.height)" == "" ]] || fail "Settings: bar.layout.height shows as set by the theme"
# The parts' state (on, and what each does on this compositor) is the same in both processes.
cfg set desktopTheme.parts.clock false
expect 'parts.clock.on' false "clock part off"
sp=""
for _ in $(seq 60); do sp=$(qs ipc --pid "$SET" call desktopTheme status 2>/dev/null | jq -c .parts); [[ "$sp" == "$(field parts)" ]] && break; sleep 0.05; done
[[ "$sp" == "$(field parts)" ]] || fail "Settings: parts $sp, the shell's $(field parts)"
cfg reset desktopTheme.parts.clock
expect 'parts.clock.on' true "clock part back on"
kill "$SET" 2>/dev/null || true; SET=""
echo "ok: Settings shows \"Set by Test Theme\" on the panels corner, not on bar.layout.height, and the same parts"

# Each part's note on this compositor (the rig unsets SWAYSOCK: the generic backend): no window
# styling, no screen effect, the rest work.
expect 'parts | map_values(.note) | with_entries(select(.value != ""))' \
    '{"windows":"not available on this compositor","effect":"not available on this compositor"}' "parts' notes (generic)"
echo "ok: parts' notes (generic backend): window styling and screen effect not available, the rest are"

# The picker (Atelier, desktopTheme pick): picking a theme turns it on, picking it again turns it off.
dt pick test-theme-b >/dev/null
expect active '"test-theme-b"' "picker: on"
dt pick test-theme-b >/dev/null
expect active '""' "picker: picked again, off"
dt pick test-theme >/dev/null
expect active '"test-theme"' "picker: back to test-theme"
echo "ok: the picker selects a theme and deselects it"

# The "Set by" chip's hook: Settings opens on the Desktop theme card's page.
qs ipc --pid "$QS" call settings reveal desktopTheme >/dev/null
for _ in $(seq 60); do [[ "$(qs ipc --pid "$QS" call settings status | jq -r .page)" == Appearance ]] && break; sleep 0.05; done
[[ "$(qs ipc --pid "$QS" call settings status | jq -r .page)" == Appearance ]] || fail "reveal: Settings is on $(qs ipc --pid "$QS" call settings status)"
qs ipc --pid "$QS" call settings close >/dev/null
echo "ok: the \"Set by\" chip's hook opens Settings on Appearance (the Desktop theme card)"

# Switching away and back.
cfg set desktopTheme.id '""'
expect windowRounding 12 "switch: off"
cfg set desktopTheme.id '"test-theme"'
expect windowRounding 0 "switch: back on"
expect lockScreen '"simple"' "switch: back on"
echo "ok: test-theme -> \"\" -> test-theme"

# A -> B directly: B's values, nothing of A left (B sets no font).
cfg set desktopTheme.id '"test-theme-b"'
expect active '"test-theme-b"' "A -> B"
expect windowRounding 4 "A -> B: B's corners"
expect lockScreen '"terminal"' "A -> B: B's lock screen"
expect powerMenu '"terminal"' "A -> B: B's power menu"
[[ "$(field barFont)" != '"monospace"' ]] || fail "A -> B: A's bar font left behind"
[[ "$(field overrides)" == '{"appearance.radius.levels.panels":4,"appearance.radius.levels.windows":3,"lock.screen":"terminal","session.powerMenu":"terminal"}' ]] \
    || fail "A -> B: overrides are $(field overrides)"
echo "ok: test-theme -> test-theme-b directly, nothing of A left"

# Tone (services/desktopThemes/tone.js): B's neon accents from the palette; the palette's own with
# its Colours part off (and with A, which has no tone).
TONED=$(node -e 'const fs=require("fs");const s=fs.readFileSync(process.argv[1],"utf8").replace(".pragma library","");
  const t=new Function(s+";return tone;")()("neon",JSON.parse(process.argv[2]));console.log(JSON.stringify([t.accent,t.accent2]))' \
  "$ROOT/services/desktopThemes/tone.js" "$(field palette)")
[[ "$(dt status | jq -c '[.accent,.accent2]')" == "$TONED" ]] || fail "tone: accents $(dt status | jq -c '[.accent,.accent2]'), expected $TONED"
[[ "$TONED" != "$(dt status | jq -c '[.palette.primary,.palette.tertiary]')" ]] || fail "tone: neon left the accents as they were"
cfg set desktopTheme.parts.colours false
expect accent "$(field palette.primary)" "colours part off: the palette's primary"
cfg set desktopTheme.parts.colours true
expect accent "$(jq -c '.[0]' <<<"$TONED")" "colours part back on"
echo "ok: neon tone accents $TONED; the palette's own with the Colours part off"

# The screen effect needs a compositor screen shader (sway has none): wanted but unavailable, nothing
# baked or applied (the applied shader itself: scripts/dev/test-desktop-theme-effect.sh, Hyprland).
cfg set desktopTheme.id '"test-theme"'
sf() { qs ipc --pid "$QS" call screenFilter status | jq -c ".$1"; }
for _ in $(seq 60); do [[ "$(sf themeEffectUnavailable)" == true ]] && break; sleep 0.05; done
[[ "$(sf themeEffectUnavailable)" == true && "$(sf themeEffectActive)" == false ]] || fail "screen effect on sway: $(qs ipc --pid "$QS" call screenFilter status)"
[[ -z "$(ls "$RIG"/cache/anoshell/desktop-theme-*.frag 2>/dev/null)" ]] || fail "screen effect on sway: a shader was baked"
echo "ok: screen effect without a compositor screen shader: unavailable, nothing applied"

# The desktop layer: test-theme's, on each screen (only once its Layer.qml compiled).
ly() { # [] while there's no layer host (no desktopLayer target)
    local r; r=$(qs ipc --pid "$QS" call desktopLayer status 2>/dev/null || true)
    jq -e 'type == "array"' <<<"$r" >/dev/null 2>&1 && echo "$r" || echo '[]'
}
lyq() { ly | jq -c "$1" 2>/dev/null || echo "?"; }
expect_ly() { # expect_ly <jq> <json value> <what> [seconds]
    local got
    for _ in $(seq $(( ${4:-3} * 20 ))); do got=$(lyq "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: desktopLayer $1 is $got, expected $2"
}
expect_ly '[.[].loaded]' '[true,true]' "layer on both screens" 8
expect_ly '[.[].boot]' '[1,1]' "boot reaches 1"
expect_ly '[.[].busy]' '[[],[]]' "nothing running once booted"
# Idle: no frame for 5 s (kept off a minute boundary: the layer shows the minute).
# The frame that ends boot can land just after busy empties (seen once: [69,67] -> [70,68]), so
# the count starts once it has held for a second.
settled_frames() { local a b; a=$(lyq '[.[].frames]'); for _ in $(seq 10); do sleep 1; b=$(lyq '[.[].frames]'); [[ "$a" == "$b" ]] && break; a=$b; done; echo "$b"; }
settled_frames >/dev/null
while (( 10#$(date +%S) > 50 )); do sleep 0.5; done
F0=$(lyq '[.[].frames]'); sleep 5; F1=$(lyq '[.[].frames]')
[[ "$(jq -c 'all(. > 0)' <<<"$F0")" == true ]] || fail "the frame probe counted nothing ($F0)"
[[ "$F0" == "$F1" ]] || fail "the idle layer redrew: frames $F0 -> $F1"
expect_ly '[.[].player]' '[{"name":"tester","level":2,"rank":"Novice","xp":120},{"name":"tester","level":2,"rank":"Novice","xp":120}]' "player from game.profile"
expect gameHolds 0 "the layer takes no game lease"
echo "ok: layer on both screens, booted, idle (frames $F1 over 5 s unchanged), player from game.profile, no game lease"
# A -> B directly: B's layer replaces A's on each screen, booted again.
cfg set desktopTheme.id '"test-theme-b"'
expect_ly '[.[].source | test("/test-theme-b/")]' '[true,true]' "A -> B: B's layer"
expect_ly '[.[].boot]' '[1,1]' "A -> B: booted"
cfg set desktopTheme.id '"test-theme"'
expect_ly '[.[].source | test("/test-theme/")]' '[true,true]' "B -> A: A's layer"
echo "ok: test-theme -> test-theme-b -> test-theme: each one's layer, nothing of the other"
cfg set desktopTheme.parts.layer false
expect_ly 'length' 0 "layer part off: no layer"
cfg reset desktopTheme.parts.layer
expect_ly '[.[].loaded]' '[true,true]' "layer part back on" 5
cfg set desktopTheme.id '""'
expect_ly 'length' 0 "theme off: no layer"
echo "ok: layer off with its part and with the theme"

# A layer that doesn't compile drops only the layer, logged once.
OFF=$(wc -l < "$RIG/qs.log")
cfg set desktopTheme.id '"broken-layer"'
expect active '"broken-layer"' "broken layer: the theme is on"
expect lockScreen '"simple"' "broken layer: its lock screen"
expect windowRounding 0 "broken layer: its corners"
for _ in $(seq 60); do tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -q '\[desktopTheme\] broken-layer: the layer' && break; sleep 0.05; done
[[ "$(tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -c '\[desktopTheme\] broken-layer: the layer')" == 1 ]] || fail "broken layer: not logged once"
sleep 1
[[ "$(lyq length)" == 0 ]] || fail "broken layer: a layer is drawn: $(ly)"
expect clock null "broken layer: a clock naming no face is none"
[[ "$(tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -c '\[desktopTheme\] broken-layer: clock needs')" == 1 ]] || fail "broken layer: bad clock not logged once"
echo "ok: broken-layer: the theme without its layer or its bad clock, each logged once"

# The theme clock. Pieces are off and no clock piece is placed: the theme places its own, unsaved.
pc() { qs ipc --pid "$QS" call pieces "$@"; }
shown() { grep -c '\[test-theme clock\] shown' "$RIG/qs.log" || true; }
cfg set desktopTheme.id '"test-theme"'
FOC=""
for _ in $(seq 100); do FOC=$(pc grid | jq -r '.focused'); [[ -n "$FOC" && "$(pc autoClock | jq -c --arg s "$FOC" '.[$s]')" == '{"x":1,"y":1,"w":4,"h":2}' ]] && break; sleep 0.05; done
[[ "$(pc autoClock | jq -c --arg s "$FOC" '.[$s]')" == '{"x":1,"y":1,"w":4,"h":2}' ]] || fail "auto clock: $(pc autoClock)"
for _ in $(seq 60); do (( $(shown) >= 2 )) && break; sleep 0.05; done
(( $(shown) >= 2 )) || fail "auto clock: the theme's face isn't shown on both screens ($(shown))"
settle
[[ "$(jq -c '.pieces' "$CFG")" == null ]] || fail "auto clock saved something: $(jq -c '.pieces' "$CFG")"
echo "ok: no clock piece: the theme's clock at its spot on $FOC, nothing saved"
# Keep this clock: a real clock-faces piece at that spot, which shows the theme face.
S0=$(shown)
[[ "$(pc keepClock)" == ok ]] || fail "keepClock: $(pc keepClock)"
settle
for _ in $(seq 60); do [[ "$(jq -c '.pieces.enable' "$CFG")" == true ]] && break; sleep 0.05; done # the save can land late under load
[[ "$(jq -c '.pieces.enable' "$CFG")" == true ]] || fail "keep: pieces not switched on: $(jq -c '.pieces' "$CFG")"
[[ "$(jq -c --arg s "$FOC" '.pieces.screens[$s].pages[0] | map([.id, .x, .y, .w, .h])' "$CFG")" == '[["clock-faces",1,1,4,2]]' ]] \
    || fail "keep: pieces.screens is $(jq -c '.pieces.screens' "$CFG")"
for _ in $(seq 60); do [[ "$(pc autoClock | jq -c --arg s "$FOC" '.[$s]')" == null ]] && break; sleep 0.05; done
[[ "$(pc autoClock | jq -c --arg s "$FOC" '.[$s]')" == null ]] || fail "keep: the auto clock is still placed: $(pc autoClock)"
for _ in $(seq 100); do (( $(shown) > S0 )) && break; sleep 0.05; done
(( $(shown) > S0 )) || fail "keep: the clock-faces piece doesn't show the theme face"
echo "ok: Keep this clock: clock-faces at 1,1 4x2 in pieces.screens, showing the theme face"
# A theme naming a clock-faces face, and no theme clock with the theme off.
cfg set desktopTheme.id '"test-theme-b"'
for _ in $(seq 60); do [[ "$(field clock.url)" == *'/pieces/clock-faces/TerminalFace.qml"' ]] && break; sleep 0.05; done
[[ "$(field clock.url)" == *'/pieces/clock-faces/TerminalFace.qml"' ]] || fail "test-theme-b: clock is $(field clock)"
cfg set desktopTheme.parts.clock false
expect clock null "clock part off"
cfg reset desktopTheme.parts.clock
cfg set desktopTheme.id '""'
expect clock null "theme off: no theme clock"
[[ "$(pc autoClock | jq -c '[.[]] | unique')" == '[null]' ]] || fail "theme off: auto clock $(pc autoClock)"
echo "ok: test-theme-b's clock is clock-faces Terminal; none with the part or the theme off"

# Widget dressing: the clock, media, system and lyrics pieces get the theme's dressing (the card's frame, meter, art
# shape, type, wording) while the theme and its Dressing part are on; none with either off.
dressed() { pc dressed | jq -c "$1" 2>/dev/null || echo "?"; }
expect_dr() { # expect_dr <jq over pieces dressed> <json value> <what>: waits up to 4 s
    local got
    for _ in $(seq 80); do got=$(dressed "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: $1 is $got, expected $2"
}
cfg set desktopTheme.id '""'
pc remove clock-faces >/dev/null
for id in clock media system lyrics; do pc place "$id" 1 1 | grep -qE '^[a-z0-9-]+$' || fail "place $id"; done
expect_dr 'map(.id)' '["clock","lyrics","media","system"]' "four pieces placed"
expect_dr 'map(.dressing)' '[null,null,null,null]' "no theme: no dressing"
expect_dr 'map(.frame)' '["","","",""]' "no theme: the cards as always"
expect_dr 'map(select(.id=="system"))[0].rows | map(.key) | map(select(. == "temp" or . == "disk" or . == "uptime"))' '[]' "no theme: the system piece's tiles as always (no temperature, disk or uptime unless set)"
cfg set desktopTheme.id '"test-theme"'
expect_dr 'map(select(.id=="media"))[0] | [.frame, .title, .dressing.bar, .dressing.art, .dressing.labelCase, .piece]' '["chamfer","Now playing","segments","chamfer","upper","monospace"]' "test-theme: media dressing"
expect_dr 'map(select(.id=="system"))[0] | [.frame, .title, .piece]' '["chamfer","System status","monospace"]' "test-theme: system dressing"
# Dressed, the system piece shows his four rows ("--" while unknown) and the uptime, from real data.
expect_dr 'map(select(.id=="system"))[0].rows | map([.key, .label])' '[["cpu","CPU"],["ram","MEM"],["temp","TEMP"],["disk","DISK"],["uptime","UP"]]' "test-theme: system rows"
SR=$(dressed 'map(select(.id=="system"))[0].rows')
jq -e 'map(select(.key=="temp"))[0].text | test("^([0-9]+°|--)$")' <<<"$SR" >/dev/null || fail "test-theme: temperature row $SR"
jq -e 'map(select(.key=="disk"))[0].text | test("^([0-9]+%|--)$")' <<<"$SR" >/dev/null || fail "test-theme: disk row $SR"
U=$(awk '{print int($1/60)}' /proc/uptime)
jq -e --argjson m "$U" 'map(select(.key=="uptime"))[0].text | capture("^((?<d>[0-9]+)d ?)?((?<h>[0-9]+)h ?)?((?<n>[0-9]+)m)?$") | (((.d // "0") | tonumber) * 1440 + ((.h // "0") | tonumber) * 60 + ((.n // "0") | tonumber)) as $got | ($m - $got) | (. >= 0 and . <= 2)' <<<"$SR" >/dev/null \
    || fail "test-theme: uptime row isn't /proc/uptime ($U min): $SR"
expect_dr 'map(select(.id=="clock" or .id=="lyrics")) | map([.frame, .piece])' '[["","monospace"],["","monospace"]]' "test-theme: clock and lyrics take type, keep their card"
echo "ok: dressing reaches the pieces: chamfer frame, segments, its wording and type; clock and lyrics keep the card"
cfg set desktopTheme.id '"test-theme-b"'
expect_dr 'map(select(.id=="media"))[0] | [.frame, .title, .dressing.bar, .dressing.art]' '["neon","Now playing // 再生中","neon","neon"]' "test-theme-b: neon"
cfg set desktopTheme.id '"test-theme-c"'
expect_dr 'map(select(.id=="media"))[0] | [.frame, .title, .dressing.bar, .dressing.art, .dressing.labelCase]' '["console","~/music $ playerctl status","ascii","square","lower"]' "test-theme-c: console"
echo "ok: neon and console dressing"
cfg set desktopTheme.id '"test-theme"'
expect_dr 'map(select(.id=="media"))[0].frame' '"chamfer"' "back on"
cfg set desktopTheme.parts.dressing false
expect_dr 'map(.dressing)' '[null,null,null,null]' "dressing part off"
expect_dr 'map(.frame)' '["","","",""]' "dressing part off: the cards as always"
expect_dr 'map(.piece)' '[null,null,null,null]' "dressing part off: pieces get none"
cfg reset desktopTheme.parts.dressing
expect_dr 'map(select(.id=="media"))[0].frame' '"chamfer"' "dressing part back on"
cfg set desktopTheme.id '""'
expect_dr 'map(.dressing)' '[null,null,null,null]' "theme off: no dressing"
echo "ok: dressing off with its part and with the theme"
# A value it doesn't know costs that field, not the theme; logged once.
OFF=$(wc -l < "$RIG/qs.log")
cp "$RIG/cfg/anoshell/desktop-themes/test-theme-c/theme.json" "$RIG/theme-c.good"
TC="$RIG/cfg/anoshell/desktop-themes/test-theme-c/theme.json"
jq '.dressing.frame = "sparkly" | .dressing.weight = "heavy" | .dressing.labelRole = "puce"' "$RIG/theme-c.good" > "$TC.new" && mv "$TC.new" "$TC" # whole, never half-written
cfg set desktopTheme.id '"test-theme-c"'
expect_dr 'map(select(.id=="media"))[0] | [.frame, .dressing.bar]' '["","ascii"]' "unknown frame left out"
for _ in $(seq 60); do tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -q 'test-theme-c: dressing .*frame "sparkly" is not understood' && break; sleep 0.05; done
[[ "$(tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -c 'test-theme-c: dressing .*frame "sparkly" is not understood')" == 1 ]] || fail "unknown frame not logged once"
for w in 'weight "heavy"' 'labelRole "puce"'; do grep -q "test-theme-c: dressing .*$w is not understood" <<<"$(tail -n +$((OFF + 1)) "$RIG/qs.log")" || fail "unknown $w not logged"; done
cp "$RIG/theme-c.good" "$TC.new" && mv "$TC.new" "$TC"
cfg set desktopTheme.id '""'
echo "ok: an unknown dressing value is left out and logged once"

# A broken package is logged (each problem) and counts as no theme.
OFF=$(wc -l < "$RIG/qs.log")
cfg set desktopTheme.id '"broken-theme"'
expect active '""' "broken theme"
expect windowRounding 12 "broken theme: your panels"
expect lockScreen '"zen"' "broken theme: your lock screen"
for _ in $(seq 40); do tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -q '\[desktopTheme\] broken-theme: .*no theme' && break; sleep 0.05; done
LOG=$(tail -n +$((OFF + 1)) "$RIG/qs.log")
grep -q '\[desktopTheme\] broken-theme: .*overrides.corners must be an object.*no theme' <<<"$LOG" || fail "broken theme: no error logged"
grep -q 'appearance.radius.scale must be a number' <<<"$LOG" || fail "broken theme: a string radius scale wasn't refused"
[[ "$(grep -c '\[desktopTheme\] broken-theme' <<<"$LOG")" == 1 ]] || fail "broken theme: logged more than once"
expect radiusScale 1.15 "broken theme: your Look"
echo "ok: broken-theme logged once (bad part, string radius scale), no theme"

# An id with no package: logged once both folders have been scanned, no theme.
OFF=$(wc -l < "$RIG/qs.log")
cfg set desktopTheme.id '"no-such-theme"'
expect active '""' "missing theme"
for _ in $(seq 100); do tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -q '\[desktopTheme\] no-such-theme: no desktop-themes package' && break; sleep 0.05; done
tail -n +$((OFF + 1)) "$RIG/qs.log" | grep -q '\[desktopTheme\] no-such-theme: no desktop-themes package' || fail "missing theme: not logged"
echo "ok: a missing package is logged, no theme"

# The bundled packages (desktop-themes/<id>): each loads with no errors, every part resolves, its fonts
# load, its layer is idle once booted, and it has a preview.
package_checks() { # package_checks <id>: switches it on
    local id=$1
    [[ "$(file -b "$ROOT/desktop-themes/$id/preview.webp" 2>/dev/null)" == *"WebP image"* ]] || fail "$id: no preview.webp"
    cfg set desktopTheme.id "\"$id\""
    expect active "\"$id\"" "$id: on"
    expect errors '[]' "$id: no errors"
    expect_ly '[.[].loaded]' '[true,true]' "$id: layer on both screens" 8
    expect_ly '[.[].boot]' '[1,1]' "$id: boot reaches 1"
    expect_ly '[.[].busy]' '[[],[]]' "$id: nothing running once booted"
    settled_frames >/dev/null
    while (( 10#$(date +%S) > 50 )); do sleep 0.5; done
    F0=$(lyq '[.[].frames]'); sleep 5; F1=$(lyq '[.[].frames]')
    [[ "$F0" == "$F1" ]] || fail "$id: the idle layer redrew: frames $F0 -> $F1"
    [[ "$(field clock.url)" == *"/desktop-themes/$id/"* || "$(field clock.url)" == *'/pieces/clock-faces/'* ]] || fail "$id: clock is $(field clock)"
    [[ "$(field 'dressing.frame')" != '""' && "$(field dressing)" != null ]] || fail "$id: no dressing: $(field dressing)"
}
# The auto clock fits its card and its window never changed size after its first frame (a resized
# one kept its first buffer stretched), with pieces on (its own window) and off (in the layer window).
fits() { # fits <what>: on both screens
    local d
    for _ in $(seq 80); do
        d=$(pc autoClockDrawn)
        [[ "$(jq -c '[.[] | select(.w <= .cardW and .h <= .cardH and .scale > 0 and .firstW == .winW and .firstH == .winH and .firstW > 0)] | length' <<<"$d")" == 2 ]] && return 0
        sleep 0.05
    done
    fail "$1: the auto clock doesn't fit its card on both screens: $d"
}
package_checks mainframe
expect windowRounding 0 "mainframe: square corners"
expect lockScreen '"terminal"' "mainframe: the Mainframe lock screen"
expect powerMenu '"terminal"' "mainframe: its power menu"
expect launcherFace '"reel"' "mainframe: its launcher face"
expect 'overrides["search.branchStyle"]' '"circuit"' "mainframe: circuit branches"
cfg set desktopTheme.parts.launcher false
expect launcherFace '""' "mainframe: Launcher face part off: yours"
cfg reset desktopTheme.parts.launcher
expect launcherFace '"reel"' "mainframe: Launcher face part back on"
expect barFont '"Iosevka"' "mainframe: Iosevka on the bar"
expect barDressing '"boxed"' "mainframe: boxed bar"
expect fonts '["Iosevka"]' "mainframe: its font loaded"
expect 'dressing | [.frame, .bar, .art, .display, .labels.musicIdle, .labels.temp]' '["console","ascii","square","Iosevka","no players found","tmp"]' "mainframe: dressing"
[[ "$(field clock.url)" == *'/pieces/clock-faces/TerminalFace.qml"' ]] || fail "mainframe: clock is $(field clock), not clock-faces' Terminal face"
expect gameHolds 0 "mainframe: no game lease"
expect_ly '[.[].info.tabs[0]]' '["tty1 · tester@rigbox","tty1 · tester@rigbox"]' "mainframe: the tabs show the user and /etc/hostname"
expect_ly '[.[].info.tabs[1]]' '["RIGBOX-OS · SECURE CONSOLE","RIGBOX-OS · SECURE CONSOLE"]' "mainframe: the OS tab"
# A module that hides itself but keeps its size gets no tag (the boxed tags would frame nothing): on the
# classic bar, whose Bluetooth and Battery modules hide in the rig (no adapter, no battery on its buses).
cfg set bar.style '"classic"'
for _ in $(seq 100); do T=$(field barTags); [[ "$(jq '[.[] | select(.shown and (.moduleVisible | not))] | length' <<<"$T")" -gt 0 ]] && break; sleep 0.1; done
[[ "$(jq '[.[] | select(.shown and (.moduleVisible | not) and .tag)] | length' <<<"$T")" == 0 ]] || fail "mainframe: a hidden module has a tag: $T"
[[ "$(jq '[.[] | select(.shown and (.moduleVisible | not))] | length' <<<"$T")" -gt 0 ]] || fail "mainframe: no hidden bar module in the rig to check the tags against: $T"
[[ "$(jq '[.[] | select(.shown and .moduleVisible and .tag)] | length' <<<"$T")" -gt 0 ]] || fail "mainframe: no tags at all: $T"
cfg reset bar.style
cfg set desktopTheme.id '""'
expect fonts '[]' "mainframe off: its font let go"
echo "ok: bundled packages (mainframe): no errors, every part, Iosevka loaded, layer idle (frames $F1), tabs from /etc/hostname, no tag on a hidden module ($(jq -c '[.[] | select(.shown and (.moduleVisible | not)) | .module] | unique' <<<"$T")), preview"
package_checks neon-noir
expect windowRounding 0 "neon-noir: square corners"
expect lockScreen '"cyberpunk"' "neon-noir: the Black ICE lock screen"
expect powerMenu '"neon"' "neon-noir: its power menu"
expect launcherFace '"neon"' "neon-noir: its launcher face"
expect barFont '"Fragile Bombers"' "neon-noir: Fragile Bombers on the bar"
expect barDressing '"neon"' "neon-noir: neon bar tags"
expect fonts '["Fragile Bombers","Rubik","Rubik","Orbitron","JetBrains Mono"]' "neon-noir: its fonts loaded"
expect 'dressing | [.frame, .bar, .art, .ui, .labels.musicIdle, .labels.cpu]' '["neon","neon","neon","Fragile Bombers","Dead air","Neural core"]' "neon-noir: dressing"
[[ "$(field clock.url)" == *'/desktop-themes/neon-noir/NeonClock.qml"' ]] || fail "neon-noir: clock is $(field clock), not its NeonClock"
# Tone neon: the accents are tone.js's neon of the palette (anod's Go port is held to the same vectors),
# and the layer draws in them.
TONED=$(node -e 'const fs=require("fs");const s=fs.readFileSync(process.argv[1],"utf8").replace(".pragma library","");
const T=new Function(s+";return {tone};")();const p=JSON.parse(process.argv[2]);const t=T.tone("neon",p);console.log(JSON.stringify([t.accent,t.accent2]))' \
    "$ROOT/services/desktopThemes/tone.js" "$(field palette)")
expect ' | [.accent, .accent2]' "$TONED" "neon-noir: accents are the neon tone of the palette"
[[ "$TONED" != "$(field ' | [.palette.primary, .palette.tertiary]')" ]] || fail "neon-noir: the neon tone left the palette as it is ($TONED)"
expect_ly '[.[].accent]' "[$(jq '.[0]' <<<"$TONED"),$(jq '.[0]' <<<"$TONED")]" "neon-noir: the layer's neon is the toned accent"
expect_ly '[.[].info.ui]' '["Fragile Bombers","Fragile Bombers"]' "neon-noir: the layer's sign type is the bundled Fragile Bombers"
expect_ly '[.[].info.lockFont]' '["Fragile Bombers","Fragile Bombers"]' "neon-noir: Fragile Bombers is the Black ICE lock's own copy (Neon.ui, shared with the Neon power menu)"
expect_ly '[.[].info.kana]' '["Noto Sans JP","Noto Sans JP"]' "neon-noir: the sign's kana is the Black ICE lock's one Noto Sans JP cut (Neon.kana, its FontLoader's family)"
expect_ly '[.[].info.cred]' '["STREET CRED 2  //  NOVICE","STREET CRED 2  //  NOVICE"]' "neon-noir: street cred from game.profile"
expect gameHolds 0 "neon-noir: no game lease"
cfg set bar.style '"classic"'
for _ in $(seq 100); do T=$(field barTags); [[ "$(jq '[.[] | select(.shown and (.moduleVisible | not))] | length' <<<"$T")" -gt 0 ]] && break; sleep 0.1; done
[[ "$(jq '[.[] | select(.shown and (.moduleVisible | not) and .tag)] | length' <<<"$T")" == 0 ]] || fail "neon-noir: a hidden module has a tag: $T"
[[ "$(jq '[.[] | select(.shown and .moduleVisible and .tag)] | length' <<<"$T")" -gt 0 ]] || fail "neon-noir: no tags at all: $T"
cfg reset bar.style
cfg set desktopTheme.id '""'
expect fonts '[]' "neon-noir off: its fonts let go"
echo "ok: bundled packages (neon-noir): no errors, every part, fonts loaded, layer idle (frames $F1), neon tone $TONED in the layer, street cred, no tag on a hidden module, preview"
# Broadsheet: the layer gets the screen's wallpaper (read-only `wallpaper`) and shows anod's print of
# it (theme.print: halftone on newsprint, rendered once and cached), a plain image, no shader; with
# none, or without anod, plain paper (its colour). A test anod on the rig's runtime dir for this part; wallpaper
# changes then come as its wallpaper_changed broadcasts (with anod the shell takes those, not the
# config). Pixel check on the first screen, right of the pieces left on by the tests above and over
# the byline: the print is dots (a high spread), the paper is even and cream.
[[ -f "$RIG/wall.png" ]] || magick -size 1280x800 -seed 7 plasma:"#2b4a6f"-"#c98a5a" -blur 0x18 "$RIG/wall.png"
cfg set background.wallpaperPath "\"$RIG/wall.png\""
(cd "$ROOT/anod" && CGO_ENABLED=0 go build -o "$RIG/anod" ./cmd/anod) || fail "anod didn't build"
mkdir -p "$RIG/run/ano"
setsid "$RIG/anod" >>"$RIG/anod.log" 2>&1 &
ANOD=$!
for _ in $(seq 100); do [[ -S "$RIG/run/ano/anod.sock" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/ano/anod.sock" ]] || fail "anod didn't start"
anod_wall() { # anod_wall <path>: anod announces a new wallpaper on every screen
    python3 -I -c 'import json,socket,sys
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])
s.sendall((json.dumps({"v":1,"id":1,"method":"event.emit","params":{"event":"wallpaper_changed","data":{"wallpaper":sys.argv[2]}}})+"\n").encode())
r=json.loads(s.makefile().readline()); sys.exit(1 if r.get("error") else 0)' "$RIG/run/ano/anod.sock" "$1" || fail "anod: no wallpaper_changed for $1"
}
# The shell connects and does what it does with anod (its own memory moves) before the baseline.
for _ in $(seq 100); do [[ "$(qs ipc --pid "$QS" call anod status 2>/dev/null | jq -r .available)" == true ]] && break; sleep 0.1; done
[[ "$(qs ipc --pid "$QS" call anod status 2>/dev/null | jq -r .available)" == true ]] || fail "the shell didn't connect to anod"
sleep 3
settle
H0=$(sha256sum < "$CFG")
cfg set desktopTheme.id '"broadsheet"'
expect active '"broadsheet"' "broadsheet: on"
cfg set desktopTheme.id '""'
expect active '""' "broadsheet: off"
settle
[[ "$(sha256sum < "$CFG")" == "$H0" ]] || fail "broadsheet: config.json changed across on -> off: $(cat "$CFG")"
echo "ok: broadsheet on -> off leaves config.json byte-identical"
sleep 5 # the first switch-on's own growth (fonts, the lock and power packages) settles before the baseline
P0=$(awk '/^Pss:/ {print $2}' "/proc/$QS/smaps_rollup")
package_checks broadsheet
expect windowRounding 0 "broadsheet: square corners"
expect lockScreen '"newspaper"' "broadsheet: the Extra! Extra! lock screen"
expect powerMenu '"broadsheet"' "broadsheet: its power menu"
[[ -f "$ROOT/lockscreens/newspaper/lockscreen.json" && -f "$ROOT/powermenus/broadsheet/powermenu.json" ]] || fail "broadsheet: its lock screen or power menu package is missing"
expect barFont '"Old Standard TT"' "broadsheet: Old Standard on the bar"
expect barDressing '"print"' "broadsheet: ruled bar tags"
expect fonts '["Old Standard TT","Old Standard TT","Old Standard TT","Playfair Display"]' "broadsheet: its fonts loaded (the newspaper lock's copies)"
expect 'dressing | [.frame, .art, .labelCase, .display, .labels.musicIdle, .labels.cpu]' '["clipping","square","small","Playfair Display","Nothing on the wire","Press"]' "broadsheet: dressing"
[[ "$(field clock.url)" == *'/desktop-themes/broadsheet/Clock.qml"' ]] || fail "broadsheet: clock is $(field clock), not its front page"
TONED=$(node -e 'const fs=require("fs");const s=fs.readFileSync(process.argv[1],"utf8").replace(".pragma library","");
const T=new Function(s+";return {tone};")();const t=T.tone("print",JSON.parse(process.argv[2]));console.log(JSON.stringify([t.accent,t.accent2]))' \
    "$ROOT/services/desktopThemes/tone.js" "$(field palette)")
expect ' | [.accent, .accent2]' "$TONED" "broadsheet: accents are the print tone of the palette"
expect_ly '[.[].wallpaper]' "[\"$RIG/wall.png\",\"$RIG/wall.png\"]" "broadsheet: the layer gets the screen's wallpaper"
expect_ly '[.[].info.printed]' '[true,true]' "broadsheet: the wallpaper is printed" 10
expect_ly '[.[].info.print | startswith("'"$RIG"'/cache/anoshell/prints/")]' '[true,true]' "broadsheet: anod's cached print"
expect_ly '[.[].info.byline]' '["By tester, Copy Runner  —  circulation 120","By tester, Copy Runner  —  circulation 120"]' "broadsheet: byline from game.profile"
expect gameHolds 0 "broadsheet: no game lease"
inspect() { # inspect <png>: mean and spread of a patch clear of the pieces and the byline
    magick "$1" -crop 240x200+980+120 -colorspace sRGB -format '%[fx:mean] %[fx:standard_deviation] %[fx:mean.r] %[fx:mean.b]' info:
}
expect_ly '[.[].info.printLoaded]' '[true,true]' "broadsheet: the print loaded" 5
sleep 0.5
WAYLAND_DISPLAY=wayland-rig grim -o HEADLESS-1 "$RIG/broadsheet-print.png" || fail "broadsheet: grim failed"
read -r M SD R B <<<"$(inspect "$RIG/broadsheet-print.png")"
awk -v sd="$SD" 'BEGIN { exit !(sd > 0.06) }' || fail "broadsheet: no halftone print over the wallpaper (spread $SD, mean $M)"
echo "ok: broadsheet prints the wallpaper in halftone (patch mean $M, spread $SD)"
# Memory: a sanity ceiling only. One shell's reading here swings by tens of MB either way (pixman
# keeps textures and JIT-compiled shaders in the heap); the 30 MB budget is checked by the nested
# rig's paired rounds (docs/testing.md, Memory).
P1=$(awk '/^Pss:/ {print $2}' "/proc/$QS/smaps_rollup")
(( P1 - P0 < 102400 )) || fail "broadsheet: Pss grew $(( (P1 - P0) / 1024 )) MB with the theme on (sanity ceiling 100)"
echo "ok: broadsheet Pss change $(( (P1 - P0) / 1024 )) MB (sanity ceiling +100; budget checked in the nested rig)"
# Cropped to the screen's shape, not stretched: a 16:9 wallpaper with a black disc in the middle,
# on the 16:10 rig, prints the disc round. The print stays while the next renders and loads (no paper in between).
[[ -f "$RIG/disc.png" ]] || magick -size 1600x900 xc:white -fill black -draw "circle 800,450 800,150" "$RIG/disc.png"
PE=$(qs ipc --pid "$QS" call config get pieces.enable)
cfg set pieces.enable false
WALLPRINT=$(lyq '.[0].info.print')
anod_wall "$RIG/disc.png"
for _ in $(seq 20); do [[ "$(lyq '[.[].info.printed]')" == '[true,true]' ]] || fail "broadsheet: blank paper while the next wallpaper printed"; sleep 0.02; done
for _ in $(seq 100); do [[ "$(lyq '.[0].info.print')" != "$WALLPRINT" ]] && break; sleep 0.1; done
[[ "$(lyq '.[0].info.print')" != "$WALLPRINT" ]] || fail "broadsheet: no new print for the disc"
sleep 1.5
WAYLAND_DISPLAY=wayland-rig grim -o HEADLESS-1 "$RIG/broadsheet-disc.png" || fail "broadsheet: grim failed"
# Its width across the middle rows, its height down the middle columns (clear of the clock clipping).
disc() { magick "$RIG/broadsheet-disc.png" -crop "$1" +repage -colorspace gray -blur 0x8 -threshold 40% -negate -format '%@' info:; }
DW=$(disc 760x200+260+300 | sed -E 's/x.*//'); DH=$(disc 200x660+540+70 | sed -E 's/^[0-9]+x([0-9]+).*/\1/'); BOX="${DW}x${DH}"
awk -v w="$DW" -v h="$DH" 'BEGIN { r = w / h; exit !(r > 0.96 && r < 1.04 && h > 480 && h < 590) }' || fail "broadsheet: the disc prints $BOX, not round (stretched?)"
echo "ok: broadsheet crops a 16:9 wallpaper to the 16:10 screen (disc $BOX), and keeps the print while the next renders"
# Back to the first: the same print from anod's cache.
anod_wall "$RIG/wall.png"
cfg set pieces.enable "$PE"
expect_ly '.[0].info.print' "$WALLPRINT" "broadsheet: the first print again, from the cache" 5
expect_ly '[.[].info.printed]' '[true,true]' "broadsheet: the fixture printed again" 5
# Each part's switch: that part is yours again, the theme's when back on.
part() { # part <part> <field> <theme's value>
    cfg set "desktopTheme.parts.$1" false
    for _ in $(seq 60); do [[ "$(field "$2")" != "$3" ]] && break; sleep 0.05; done
    [[ "$(field "$2")" != "$3" ]] || fail "broadsheet: $1 part off, $2 still $3"
    cfg reset "desktopTheme.parts.$1"
    expect "$2" "$3" "broadsheet: $1 part back on"
}
part corners windowRounding 0
part lock lockScreen '"newspaper"'
part power powerMenu '"broadsheet"'
part fonts barFont '"Old Standard TT"'
part bar barDressing '"print"'
part colours accent2 "$(jq '.[1]' <<<"$TONED")"
part dressing 'dressing.frame' '"clipping"'
part clock clock.url "$(field clock.url)"
cfg set desktopTheme.parts.layer false
expect_ly 'length' '0' "broadsheet: layer part off"
cfg reset desktopTheme.parts.layer
expect_ly '[.[].loaded]' '[true,true]' "broadsheet: layer part back on" 8
expect_ly '[.[].info.printed]' '[true,true]' "broadsheet: printed again with the layer back" 5
# Without anod: plain newsprint, whatever the wallpaper (no print, nothing of the wallpaper loaded).
kill "$ANOD"; reap_pids "$ANOD"; ANOD=""
expect_ly '[.[].info.printed]' '[false,false]' "broadsheet: no anod, no print" 5
expect_ly '[.[].info.printLoaded]' '[false,false]' "broadsheet: no anod, the print let go"
sleep 0.5
WAYLAND_DISPLAY=wayland-rig grim -o HEADLESS-1 "$RIG/broadsheet-noanod.png" || fail "broadsheet: grim failed"
read -r M SD R B <<<"$(inspect "$RIG/broadsheet-noanod.png")"
awk -v sd="$SD" -v r="$R" -v b="$B" 'BEGIN { exit !(sd < 0.03 && r > 0.82 && r > b) }' || fail "broadsheet: no plain newsprint without anod (spread $SD, red $R, blue $B)"
echo "ok: broadsheet without anod: plain newsprint (patch mean $M, spread $SD)"
# No wallpaper (a solid colour): plain paper, no print.
cfg set background.wallpaperPath '""'
expect_ly '[.[].wallpaper]' '["",""]' "broadsheet: no wallpaper"
expect_ly '[.[].info.printed]' '[false,false]' "broadsheet: nothing to print"
sleep 0.5
WAYLAND_DISPLAY=wayland-rig grim -o HEADLESS-1 "$RIG/broadsheet-paper.png" || fail "broadsheet: grim failed"
read -r M SD R B <<<"$(inspect "$RIG/broadsheet-paper.png")"
awk -v sd="$SD" -v r="$R" -v b="$B" 'BEGIN { exit !(sd < 0.03 && r > 0.82 && r > b) }' || fail "broadsheet: no plain newsprint without a wallpaper (spread $SD, red $R, blue $B)"
echo "ok: broadsheet without a wallpaper: plain newsprint (patch mean $M, spread $SD)"
cfg set background.wallpaperPath "\"$RIG/wall.png\""
cfg set desktopTheme.id '""'
expect fonts '[]' "broadsheet off: its fonts let go"
echo "ok: bundled packages (broadsheet): no errors, every part and its switch, fonts loaded, layer idle (frames $F1), print tone $TONED, newspaper lock and broadsheet power menu, preview"
# Each package's idle check before any pieces on/off: after those, the next layer switched on draws one
# more frame on the first screen some seconds in (seen with hud and mainframe alike).
package_checks hud
expect windowRounding 0 "hud: square corners"
expect lockScreen '"arcade"' "hud: the Pause Menu lock screen"
expect powerMenu '"hud"' "hud: its power menu"
expect launcherFace '"hud"' "hud: its launcher face"
expect barFont '"JetBrains Mono"' "hud: JetBrains Mono on the bar"
expect barDressing '"chamfer"' "hud: chamfered bar"
expect fonts '["Orbitron","JetBrains Mono","JetBrains Mono"]' "hud: its fonts loaded"
expect 'dressing | [.frame, .bar, .display, .labels.musicIdle]' '["chamfer","segments","Orbitron","No signal"]' "hud: dressing"
expect_ly '[.[].player.level]' '[2,2]' "hud: player readout from game.profile"
expect gameHolds 0 "hud: no game lease"
pc remove clock >/dev/null || true
cfg set pieces.enable true
fits "hud, pieces on"
expect_dr 'map(select(.id=="system"))[0].rows | map(.label)' '["CPU","MEM","TEMP","DISK","UPTIME"]' "hud: system rows and uptime"
cfg set pieces.enable false
fits "hud, pieces off"
# A new palette with the theme on: the layer and the clock take the new accent, no theme switch.
A0=$(field accent)
cfg set appearance.theme.source '"static"'
cfg set appearance.theme.name '"material-ocean-dark"'
for _ in $(seq 80); do [[ "$(field accent)" != "$A0" ]] && break; sleep 0.05; done
A1=$(field accent)
[[ "$A1" != "$A0" ]] || fail "palette change: the accent stayed $A0"
expect_ly '[.[].accent]' "[$A1,$A1]" "palette change: the layer recoloured"
for _ in $(seq 80); do [[ "$(pc autoClockDrawn | jq -c '[.[].accent] | unique')" == "[$A1]" ]] && break; sleep 0.05; done
[[ "$(pc autoClockDrawn | jq -c '[.[].accent] | unique')" == "[$A1]" ]] || fail "palette change: the clock is $(pc autoClockDrawn | jq -c '[.[].accent]'), expected $A1"
cfg reset appearance.theme.source
cfg reset appearance.theme.name
echo "ok: hud's auto clock fits its card (pieces on and off); a new palette recolours the layer and clock ($A0 -> $A1)"
cfg set desktopTheme.id '""'
expect fonts '[]' "theme off: its fonts let go"
echo "ok: bundled packages (hud): no errors, every part, fonts loaded, layer idle (frames $F1), preview"
cfg set desktopTheme.id '"mainframe"'
expect active '"mainframe"' "mainframe: on again"
pc remove clock >/dev/null || true
cfg set pieces.enable true
fits "mainframe, pieces on"
expect_dr 'map(select(.id=="system"))[0].rows | map(.label)' '["cpu","mem","tmp","dsk","up"]' "mainframe: system rows and uptime"
[[ "$(pc autoClockDrawn | jq -c '[.[].mono] | unique')" == '["Iosevka"]' ]] || fail "mainframe: the clock isn't in Iosevka: $(pc autoClockDrawn)"
[[ "$(pc autoClockDrawn | jq -c '[.[].info.prompt] | unique')" == '["tester@rigbox:~$"]' ]] || fail "mainframe: the clock's prompt isn't user@/etc/hostname: $(pc autoClockDrawn)"
cfg set pieces.enable false
fits "mainframe, pieces off"
cfg set desktopTheme.id '""'
echo "ok: mainframe's Terminal face clock fits its card (pieces on and off), in Iosevka, prompt from /etc/hostname"
cfg set desktopTheme.id '"neon-noir"'
expect active '"neon-noir"' "neon-noir: on again"
pc remove clock >/dev/null || true
cfg set pieces.enable true
fits "neon-noir, pieces on"
expect_dr 'map(select(.id=="system"))[0].rows | map(.label)' '["NEURAL CORE","RAM","HEAT","SHARDS","JACKED IN"]' "neon-noir: CYBERDECK rows and uptime"
NM=$(pc autoClockDrawn | jq -c '[.[].mono] | unique')
[[ "$NM" == '["Orbitron"]' || "$NM" == '["KogniGear"]' ]] || fail "neon-noir: the clock's digits aren't KogniGear or Orbitron: $(pc autoClockDrawn)"
cfg set pieces.enable false
fits "neon-noir, pieces off"
cfg set desktopTheme.id '""'
echo "ok: neon-noir's clock fits its card (pieces on and off), digits in $NM"
cfg set desktopTheme.id '"broadsheet"'
expect active '"broadsheet"' "broadsheet: on again"
pc remove clock >/dev/null || true
cfg set pieces.enable true
fits "broadsheet, pieces on"
expect_dr 'map(select(.id=="system"))[0].rows | map(.label)' '["Press","Memory","Temperature","Archive","In print for"]' "broadsheet: the machine's rows and uptime"
expect_dr 'map(select(.id=="media"))[0] | [.frame, .title]' '["clipping","Now playing"]' "broadsheet: the media piece is a clipping"
DL=$(date -u +'%A, %B %-d, %Y' | tr '[:lower:]' '[:upper:]')
[[ "$(pc autoClockDrawn | jq -c '[.[].info.dateline] | unique')" == "[\"$DL\"]" ]] || fail "broadsheet: the clock's dateline isn't $DL: $(pc autoClockDrawn)"
[[ "$(pc autoClockDrawn | jq -c '[.[].mono] | unique')" == '["Playfair Display"]' ]] || fail "broadsheet: the clock's headline isn't Playfair Display: $(pc autoClockDrawn)"
cfg set pieces.enable false
fits "broadsheet, pieces off"
cfg set desktopTheme.id '""'
echo "ok: broadsheet's front-page clock fits its card (pieces on and off), dateline $DL"

# anod arriving after the layer (as at login): the player readout is fetched when it connects,
# one-shot (game.profile), never the live lease (game.watch).
kill "$QS"; wait "$QS" 2>/dev/null || true
jq '.desktopTheme.id = "test-theme"' "$CFG" > "$CFG.new" && mv "$CFG.new" "$CFG"
setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
QS=$!
for _ in $(seq 200); do qs ipc --pid "$QS" call config get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
expect_ly '[.[].loaded]' '[true,true]' "restart: layer on both screens" 8
expect_ly '[.[].player]' '[null,null]' "no anod: no player"
jq '.profile' "$RIG/game-stub.json" > "$RIG/fake-profile.json"
: > "$RIG/fake-anod.log"
python3 -I "$ROOT/scripts/dev/fixtures/fake-anod.py" "$RIG/run/ano/anod.sock" "$RIG/fake-profile.json" "$RIG/fake-anod.log" &
FAKE=$!
expect_ly '[.[].player.level]' '[2,2]' "anod connects: player fetched" 8
grep -qx 'game.profile' "$RIG/fake-anod.log" || fail "late anod: no game.profile"
! grep -qx 'game.watch' "$RIG/fake-anod.log" || fail "late anod: the layer took the live lease (game.watch)"
expect gameHolds 0 "late anod: no lease"
echo "ok: anod after the layer: player fetched when it connects ($(grep -cx 'game.profile' "$RIG/fake-anod.log") game.profile, no game.watch)"
kill "$FAKE"; FAKE=""

if grep -E "ShellBackground\.qml|ThemeClockFace\.qml|ThemeAutoClock\.qml|PieceLayer\.qml|Pieces\.qml|Clock\.qml|ClockFaces\.qml|Game\.qml|DesktopThemes\.qml|Appearance\.qml|Looks\.qml|LockScreens\.qml|PowerMenus\.qml|LauncherFaces\.qml|ThemeOverrideChip\.qml|AppearanceConfig\.qml|SettingsCommandPalette\.qml|SettingsOverlay\.qml|desktop-themes/(test-theme|hud|mainframe|neon-noir|broadsheet)|powermenus/(hud|terminal|neon|broadsheet)|lockscreens/(cyberpunk|newspaper)|DressedTag\.qml|PieceHost\.qml|TerminalFace\.qml|JetBrainsMono\.qml" "$RIG/qs.log" "$RIG/settings.log" \
    | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo PASS

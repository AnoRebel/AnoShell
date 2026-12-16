#!/usr/bin/env bash
# Rig test for the pill's auto-hide (anoSpot.autoHide, revealDelay, revealOn): a headless sway with
# two outputs, the shell on the sway backend (SWAYSOCK is the rig's own sway, so windows have
# geometry), its own XDG dirs, D-Bus session and HOME, no anod; a real pointer on the rig's seat
# (scripts/dev/fixtures/rig-pointer.c, never ydotool) and a floating foot window placed by swaymsg.
# Checks: off shows it and the pill-bar reserves its edge; the old `autoHide: true` loads as
# "always" and config.json is rewritten so; always tucks it, drops the reserve and shows the edge
# strip; a quick pass over the edge doesn't bring it out, resting on it does (revealDelay), and it
# goes back after the grace; `anospot reveal`, a workspace switch and a notification bring it out
# for about 2.5 s; over a focused fullscreen window a notification doesn't, a critical one does;
# touch tap/in/out (the gesture as the handlers report it: no touch device in the rig); toggleHide
# flips it and goes back to automatic; smart: shown with the window away, tucked with it over the
# pill, shown again when it leaves, only on the screen the window is on, on the bottom and the left
# edge; each mode set over IPC round-trips through config.json; no QML warnings from the pill.
# Run: bash scripts/dev/test-pill-autohide.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
cat > "$RIG/sway.conf" <<'EOF'
output HEADLESS-1 resolution 1280x800 position 0,0
output HEADLESS-2 resolution 1280x800 position 1280,0
default_border none
for_window [app_id="rigwin"] floating enable
workspace 1 output HEADLESS-1
workspace 7 output HEADLESS-1
workspace 2 output HEADLESS-2
EOF

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 ANOSHELL_DEMO=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR="" WIN=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $WIN $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $WIN $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- status: $(st 2>/dev/null || true) $(q bar autoHide 2>/dev/null || true)"; echo "--- windows: $(q compositor windows 2>/dev/null; q compositor status 2>/dev/null | head -c 600)"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=2 WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
SOCK=""; for _ in $(seq 50); do SOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$SOCK" ]] && break; sleep 0.1; done
[[ -n "$SOCK" ]] || fail "no rig sway IPC socket"
sw() { swaymsg -s "$SOCK" "$@" >/dev/null; }
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true); echo "move $1 $2 2560 800" >&7
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take 'move $*'"; }
pm 640 300

start_shell() { # start_shell <config json> [bars]
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    SWAYSOCK="$SOCK" XDG_CURRENT_DESKTOP=sway setsid qs -c ano > "$RIG/qs.log" 2>&1 &
    QS=$!
    if [[ "${2:-2}" == bars ]]; then
        for _ in $(seq 200); do [[ "$(q bar autoHide 2>/dev/null | jq 'length' 2>/dev/null)" == 4 ]] && break; sleep 0.1; done
        [[ "$(q bar autoHide | jq 'length')" == 4 ]] || fail "the shell didn't show two bars on each screen"
    else
        for _ in $(seq 200); do [[ "$(st 2>/dev/null | jq 'length' 2>/dev/null)" == 2 ]] && break; sleep 0.1; done
        [[ "$(st | jq 'length')" == 2 ]] || fail "the shell didn't show a pill on each screen"
    fi
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
    grep -q "sway backend" "$RIG/qs.log" || fail "the shell isn't on the sway backend"
    sleep 3   # revealed, the event sources armed
}
stop_shell() {
    if grep -aE "modules/anoSpot/|modules/bar/|modules/anoScreen/|EdgeAutoHide|services/PillTransient|services/anoSpotLogic|modules/settings/(AnoSpot|Bar)Config" "$RIG/qs.log" \
        | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then fail "QML warnings above"; fi
    kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
st() { q anospot status; }
# pill <screen> <jq>: true for that screen's pill.
pill() { jq -e --arg s "$1" ".[] | select(.screen == \$s) | $2" <<<"$(st)" >/dev/null; }
until_ok() { local what=$1; shift; for _ in $(seq 120); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; fail "$what"; }
shown() { until_ok "$2: ${1} shown" pill "$1" '.tucked == false and .tuck < 0.05'; }
tucked() { until_ok "$2: ${1} tucked" pill "$1" '.tucked == true and .tuck > 0.95'; }
setc() { q config set "$1" "$2" >/dev/null; sleep 0.4; }
# edge <screen>: a point on the edge strip (on the screen's edge, across from the pill's resting box), in layout px.
edge() { jq -r --arg s "$1" '.[] | select(.screen == $s) | .rect as $r | (($r.x / 1280) | floor) * 1280 as $sx
    | if $r.w > $r.h then "\(($r.x + $r.w / 2) | floor) \(if $r.y < 400 then 0 else 799 end)"
      else "\(if $r.x - $sx < 640 then $sx else $sx + 1279 end) \(($r.y + $r.h / 2) | floor)" end' <<<"$(st)"; }
H1=HEADLESS-1 H2=HEADLESS-2
base='{onboarding: {seen: true}, background: {hooks: []}, appearance: {theme: {appColorScheme: "dark"}}, bar: {style: "pill"}}'

if [[ "${ONLY:-}" != bars ]]; then
echo "== off"
start_shell "$(jq -nc "$base + {anoSpot: {autoHide: false}}")"
shown $H1 off; shown $H2 off
pill $H1 '.mode == "off" and .strip == false and .reserve > 0' || fail "off: the pill-bar reserves its edge, no strip"

stop_shell

echo "== the old switch (true) is always"
start_shell "$(jq -nc "$base + {anoSpot: {autoHide: true}}")"
until_ok "old true read as always" pill $H1 '.mode == "always"'
until_ok "config.json rewritten to \"always\"" jq -e '.anoSpot.autoHide == "always"' "$CFG"
tucked $H1 always; tucked $H2 always
pill $H1 '.strip == true and .reserve == 0' || fail "always: no reserve, the edge strip shows"

echo "== rest delay"
read -r EX EY < <(edge $H1); echo "  (strip at $EX,$EY)"
pm "$EX" "$EY"; sleep 0.05; pm 640 300; sleep 0.5
pill $H1 '.tucked == true' || fail "a quick pass over the edge brought it out"
pm "$EX" "$EY"; shown $H1 "resting on the edge"
pill $H2 '.tucked == true' || fail "the other screen's pill came out too"
pm 640 300; sleep 0.5
pill $H1 '.tucked == false' || fail "gone before the grace"
tucked $H1 "after the grace"

echo "== events"
q anospot reveal; shown $H1 "anospot reveal"; sleep 1.5
pill $H1 '.tucked == false' || fail "reveal: gone before 2.5 s"
tucked $H1 "reveal: back after 2.5 s"
sw workspace 7; shown $H1 "workspace switch"; tucked $H1 "workspace switch: back"
sw workspace 1; tucked $H1 "workspace 1"; sleep 2.6
notify-send -a rig "Rig notification" "body" || fail "notify-send"; sleep 0.3; echo "  $(q notifications list 2>&1 | head -c 300)"; shown $H1 "a notification"; tucked $H1 "notification: back"

echo "== fullscreen"
foot --app-id=rigwin sh -c 'sleep 1000' >/dev/null 2>&1 &
WIN=$!
until_ok "the rig window" bash -c "swaymsg -s '$SOCK' -t get_tree | grep -q '\"app_id\": \"rigwin\"'"
sw '[app_id="rigwin"] fullscreen enable'; sleep 1
tucked $H1 fullscreen
notify-send -a rig "Normal" "over fullscreen"; sleep 0.8
pill $H1 '.tucked == true' || fail "a notification brought it out over a focused fullscreen window"
notify-send -u critical -a rig "Critical" "over fullscreen"; shown $H1 "a critical notification over fullscreen"
sw '[app_id="rigwin"] fullscreen disable'; tucked $H1 "fullscreen off"

echo "== touch (the gestures as the handlers report them)"
q anospot touch in; shown $H1 "swipe in"; sleep 1.5
pill $H1 '.tucked == false and .touch == true' || fail "a touch-revealed pill didn't stay"
q anospot touch out; sleep 0.5
pill $H1 '.tucked == false' || fail "swipe out: gone before the grace"
tucked $H1 "swipe out: after the grace"
q anospot touch tap; shown $H1 tap; q anospot touch out; tucked $H1 "tap, then out"

echo "== toggleHide"
q anospot toggleHide; shown $H1 "toggleHide out"; shown $H2 "toggleHide out (every screen)"
pill $H1 '.override == "shown"' || fail "toggleHide: no override"
sleep 3; pill $H1 '.tucked == false' || fail "toggleHide: it went back by itself"
q anospot toggleHide; tucked $H1 "toggleHide back"; pill $H1 '.override == ""' || fail "toggleHide: not back to automatic"
stop_shell

echo "== smart"
start_shell "$(jq -nc "$base + {anoSpot: {autoHide: \"smart\"}}")"
until_ok "config.json keeps smart" jq -e '.anoSpot.autoHide == "smart"' "$CFG"
pill $H1 '.mode == "smart"' || fail "smart on sway (window geometry) isn't smart"
# Sway sends no event for a floating window's move: a mark change makes it send one (the shell re-reads the tree).
place() { sw "[app_id=\"rigwin\"] resize set 400 300, move absolute position $1 $2"; sw '[app_id="rigwin"] mark --toggle rigmove'; }
place 40 40; sleep 0.8
shown $H1 "smart, the window away"; shown $H2 "smart, other screen"
pill $H1 '.strip == false and .reserve == 0' || fail "smart: no strip while shown, never a reserve"
place 440 600; tucked $H1 "smart, the window over the pill"
pill $H1 '.covered == true and .strip == true' || fail "smart: covered, strip"
pill $H2 '.tucked == false' || fail "smart: the other screen's pill tucked too"
read -r EX EY < <(edge $H1); pm "$EX" "$EY"; shown $H1 "smart: resting on the edge brings it out"; pm 640 300
tucked $H1 "smart: back after the grace"
place 1720 600; shown $H1 "smart, the window gone to the other screen"; tucked $H2 "smart, the window on screen 2"
place 40 40; shown $H2 "smart, away again"

echo "== smart on the left edge"
setc anoSpot.position '"left"'
until_ok "config.json round-trips the edge" jq -e '.anoSpot.position == "left" and .anoSpot.autoHide == "smart"' "$CFG"
sleep 1; place 600 40; sleep 0.8; shown $H1 "left, the window away"
place 0 250; tucked $H1 "left, the window over the pill"
read -r EX EY < <(edge $H1); echo "  (strip at $EX,$EY)"; pm "$EX" "$EY"; shown $H1 "left: resting on the edge"; pm 640 300
place 600 40; shown $H1 "left, away again"

echo "== always and off round-trip"
setc anoSpot.autoHide '"always"'; until_ok "config.json always" jq -e '.anoSpot.autoHide == "always"' "$CFG"; tucked $H1 "always again"
setc anoSpot.autoHide '"off"'; until_ok "config.json off" jq -e '.anoSpot.autoHide == "off"' "$CFG"; shown $H1 "off again"

echo "== Settings → AnoSpot → Auto-hide"
setc anoSpot.autoHide '"smart"'
q settings reveal anoSpot.autoHide >/dev/null; sleep 3
[[ -z "${SHOTS:-}" ]] || grim -o HEADLESS-1 "$RIG/settings-autohide.png"
stop_shell
fi
[[ -n "$WIN" ]] || { foot --app-id=rigwin sh -c 'sleep 1000' >/dev/null 2>&1 & WIN=$!; until_ok "the rig window" bash -c "swaymsg -s '$SOCK' -t get_tree | grep -q '\"app_id\": \"rigwin\"'"; }
place() { sw "[app_id=\"rigwin\"] resize set 400 300, move absolute position $1 $2"; sw '[app_id="rigwin"] mark --toggle rigmove'; }
echo "== bars: the old bar.autoHide.enable is always; a top and a left bar decide alone"
# bs <index> <jq>: true for that bar on HEADLESS-1.
bs() { jq -e --argjson i "$1" ".[] | select(.screen == \"$H1\" and .index == \$i) | $2" <<<"$(q bar autoHide)" >/dev/null; }
bshown() { until_ok "$3: bar $1 shown" bs "$1" '.hidden == false'; }
bhidden() { until_ok "$3: bar $1 hidden" bs "$1" '.hidden == true'; }
grp='[{id: "c", zone: "center", modules: ["clock"], attached: true}]'
start_shell "$(jq -nc "$base + {bar: {style: \"classic\", autoHide: {enable: true}}, anoSpot: {enable: false},
    bars: [{id: \"t\", edge: \"top\", groups: $grp}, {id: \"l\", edge: \"left\", autoHide: \"smart\", groups: $grp}]}")" bars
sleep 1
until_ok "config.json: enable moved to mode" jq -e '.bar.autoHide.mode == "always" and (.bar.autoHide | has("enable") | not)' "$CFG"
bhidden 0 "always" x; bs 0 '.mode == "always" and .zone == 0' || fail "an always bar reserves no space"
pm 640 0; sleep 0.05; pm 640 400; sleep 0.5; bs 0 '.hidden == true' || fail "a quick pass brought the bar out"
pm 640 0; bshown 0 "resting on the top edge" x; pm 640 400; sleep 0.3
bs 0 '.hidden == false' || fail "bar gone before its delay"; bhidden 0 "after bar.autoHide.delay" x
q bar reveal; bshown 0 "bar reveal" x; bhidden 0 "bar reveal: back" x
q bar touch in; bshown 0 "bar: swipe in" x; q bar touch out; bhidden 0 "bar: swipe out" x
q bar toggleHide; bshown 0 "bar toggleHide" x; sleep 2; bs 0 '.hidden == false' || fail "bar toggleHide went back by itself"
q bar toggleHide; bhidden 0 "bar toggleHide back" x
# The left bar: smart (its own bars[].autoHide), the top one off.
setc bar.autoHide.mode '"off"'
bshown 0 "top bar off" x; bs 0 '.zone > 0' || fail "an off bar reserves its edge"
bs 1 '.mode == "smart" and .zone == 0' || fail "the left bar is smart and reserves nothing"
place 600 400; bshown 1 "left smart, the window away" x
place 0 250; bhidden 1 "left smart, the window over it" x
[[ -z "${SHOTS:-}" ]] || { sleep 1; grim -o HEADLESS-1 "$RIG/bars-left-tucked.png"; }
bs 0 '.hidden == false' || fail "the top bar hid with the left one"
place 600 400; bshown 1 "left smart, away again" x
[[ -z "${SHOTS:-}" ]] || { sleep 1; grim -o HEADLESS-1 "$RIG/bars-shown.png"; q settings reveal bar.autoHide.mode >/dev/null; sleep 3; grim -o HEADLESS-1 "$RIG/settings-bar-autohide.png"; }
stop_shell
echo "pill auto-hide: ok"

#!/usr/bin/env bash
# Rig test for the interactive OSD (modules/osd/OSD.qml) and the power panel (modules/power): a headless
# sway with its own shell, XDG dirs, D-Bus session and HOME, no anod; no audio or backlight is touched
# (the OSD is shown with `osd test`, which reads no device). Checks:
#   - an OSD with no pointer on it hides on its timeout, and so does one appearing under a resting pointer;
#   - the pointer moved onto it keeps it up past the timeout, and it hides on the timeout after it leaves;
#   - a click on the level bar (a slider now) sets the level;
#   - a display connected/disconnected OSD opens Settings → Displays on a click;
#   - powerPanel toggle opens and closes the power panel; a click outside it closes it;
#   - the pill's level capsule (anospot testTransient): a resting pointer doesn't hold it, the pointer
#     moved onto it does (past the timeout), it hides after the pointer leaves, and a click on its
#     bar sets the level.
# Run: bash scripts/dev/test-osd-interactive.sh   (RIG=<dir> keeps the rig's files and logs there)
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
# The OSD on its own (the pill doesn't take the levels), at the bottom, 1.5 s.
printf '%s\n' '{"onboarding":{"seen":true},"background":{"hooks":[]},"osd":{"timeout":1500,"position":"bottom"},"anoSpot":{"transients":{"volume":false,"brightness":false,"device":false}}}' > "$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
for _ in $(seq 50); do RIG_SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$RIG_SWAYSOCK" ]] && break; sleep 0.1; done
[[ -n "$RIG_SWAYSOCK" ]] || fail "no rig sway IPC socket"
# A pointer for the rig's seat (it has no input devices): scripts/dev/fixtures/rig-pointer.c.
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
"$RIG/rig-pointer" > "$RIG/pointer.log" 2>&1 &
PTR=$!
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"

: > "$RIG/qs.log"
setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
QS=$!
q() { qs ipc --pid "$QS" call "$@"; }
for _ in $(seq 200); do q osd status >/dev/null 2>&1 && break; sleep 0.1; done
q osd status >/dev/null 2>&1 || fail "the shell didn't answer IPC"
grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
sleep 3 # the shell settles (the OSD ignores the first 2 s; the test call doesn't, but the windows map late)

cur() { swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor set "$1" "$2"; }
click() { cur "$1" "$2"; sleep 0.2; swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor press button1; sleep 0.05; swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor release button1; }
st() { q osd status; }
field() { st | jq -r ".$1"; }
# The OSD card: 280 px wide, centred, its bottom 40 px up (0 in connected mode): y 752 is on it either way.
OX=640 OY=752

# 1. No pointer: it hides on its 1.5 s timeout.
cur 640 200
q osd test volume 0.4 "" >/dev/null
[[ "$(field indicator)" == volume ]] || fail "osd test didn't show: $(st)"
sleep 2.3
[[ "$(field indicator)" == "" ]] || fail "it didn't hide on its timeout: $(st)"
echo "ok: hides on its timeout with no pointer on it"
cur "$OX" "$OY"; sleep 0.3
q osd test volume 0.4 "" >/dev/null
sleep 2.3
[[ "$(field indicator)" == "" ]] || fail "a pointer resting where it appeared kept it up: $(st)"
cur 640 200
echo "ok: a pointer resting where it appears doesn't keep it up"

# 2. The pointer on it keeps it up; it hides on the timeout after the pointer leaves.
q osd test volume 0.4 "" >/dev/null
sleep 0.6 # mapped and grown
cur 600 "$OY"; sleep 0.1; cur "$OX" "$OY"
sleep 2.5 # past its 1.5 s
[[ "$(field indicator)" == volume && "$(field hovered)" == true ]] || fail "the pointer on it didn't keep it up: $(st)"
cur 640 200
sleep 0.5
[[ "$(field indicator)" == volume ]] || fail "it hid at once when the pointer left (the timeout restarts): $(st)"
sleep 1.6
[[ "$(field indicator)" == "" ]] || fail "it didn't hide after the pointer left: $(st)"
echo "ok: the pointer keeps it up, the timeout runs after it leaves"

# 3. The level bar is a slider: a click near its right end sets a high level (no device in the rig: the
#    OSD's own level is what's checked). The slider spans about x 552..702.
q osd test brightness 0.2 "" >/dev/null
sleep 0.6
click 690 "$OY"
sleep 0.3
awk -v v="$(field value)" 'BEGIN { exit !(v > 0.7) }' || fail "a click on the slider didn't set the level: $(st)"
cur 640 200
echo "ok: the level bar takes a click ($(field value))"

# 4. A display connected OSD: a click opens Settings → Displays.
sleep 2
q osd test device 0 desktop_windows >/dev/null
sleep 0.6
click "$OX" "$OY"
for _ in $(seq 60); do q settings status | jq -e '.open and .page == "Displays"' >/dev/null 2>&1 && break; sleep 0.1; done
q settings status | jq -e '.open and .page == "Displays"' >/dev/null || fail "the display OSD click didn't open Settings → Displays: $(q settings status)"
[[ "$(field indicator)" == "" ]] || fail "the display OSD stayed after the click: $(st)"
q settings close >/dev/null
cur 640 200
echo "ok: the display OSD opens Settings → Displays"

# 5. The power panel (the battery's click, off the pill's grow) opens and closes.
q powerPanel toggle >/dev/null
q powerPanel status | jq -e '.open' >/dev/null || fail "powerPanel toggle didn't open it"
q powerPanel toggle >/dev/null
q powerPanel status | jq -e '.open | not' >/dev/null || fail "powerPanel toggle didn't close it"
sleep 0.5
q powerPanel open >/dev/null
sleep 0.8
click 60 60
for _ in $(seq 30); do q powerPanel status | jq -e '.open | not' >/dev/null && break; sleep 0.1; done
q powerPanel status | jq -e '.open | not' >/dev/null || fail "a click outside the power panel didn't close it"
echo "ok: powerPanel toggles; a click outside closes it"

# 6. The pill's level capsule. The pill on (top), taking volume.
q config set anoSpot.enable true >/dev/null
q config set anoSpot.transients.volume true >/dev/null
q config set anoSpot.transients.brightness true >/dev/null
for _ in $(seq 60); do q anospot status 2>/dev/null | jq -e '.[0].opacity == 1' >/dev/null 2>&1 && break; sleep 0.1; done
PY=$(q anospot status | jq '.[0].rect | (.y + .h / 2) | floor')
pt() { q anospot transient; }
pfield() { pt | jq -r ".$1"; }
sleep 1
cur 640 "$PY"; sleep 0.3
[[ "$(q anospot testTransient volume 0.3)" == true ]] || fail "the pill didn't take the transient: $(q anospot status)"
sleep 2.3
[[ "$(pfield kind)" == "" ]] || fail "a pointer resting on the pill held the level capsule: $(pt)"
cur 640 400
q anospot testTransient volume 0.3 >/dev/null
sleep 0.6
cur 600 "$PY"; sleep 0.1; cur 610 "$PY"
sleep 2.3
[[ "$(pfield kind)" == volume && "$(pfield held)" == true ]] || fail "the pointer on the capsule didn't hold it: $(pt)"
cur 640 400
sleep 2.1
[[ "$(pfield kind)" == "" ]] || fail "the capsule didn't hide after the pointer left: $(pt)"
echo "ok: the pill's level capsule: resting pointer no, moved pointer holds, hides after"
# The capsule: icon, 120 px bar, number, centred: the bar is about x 576..696.
q anospot testTransient brightness 0.2 >/dev/null
sleep 0.6
click 690 "$PY"
sleep 0.3
awk -v v="$(pfield value)" 'BEGIN { exit !(v > 0.7) }' || fail "a click on the pill's level bar didn't set it: $(pt)"
cur 640 400
echo "ok: the pill's level bar takes a click ($(pfield value))"

if grep -E 'OSD\.qml|modules/power/|StyledSlider\.qml' "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo "PASS"

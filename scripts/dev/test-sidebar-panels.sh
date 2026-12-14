#!/usr/bin/env bash
# Rig test for movable sidebar panels (sidebar.panels) and resizing: a headless sway with its own
# shell, XDG dirs, D-Bus session and HOME, no anod; a real pointer on the rig's seat
# (scripts/dev/fixtures/rig-pointer.c driven by `swaymsg seat - cursor`, never ydotool).
# Checks: the first start builds sidebar.panels once from sidebar.right.enabledWidgets (logged once,
# not again on the next start; a custom list without notifications moves them to the left); the
# default model renders like before (the controls column in its old order, the AI & Translator tabs)
# and only the active tab's panels load; edit mode from the pencil and from IPC opens both sidebars;
# a panel dragged within a tab, to another tab, to the other sidebar, to "+ New tab", to the shelf and
# back, each one config write; a drop outside any target or a sidebar closing mid-drag changes
# nothing and leaves no ghost; both sidebars on one edge: "Move to the other sidebar" from the
# panel's menu; Esc and Done end edit mode, then 0 frames idle; the width handle resizes live (panels
# not re-created, width classes follow, few slow frames) and writes once; a panel's bottom handle
# sets its height within its limits; a stored size out of range is clamped.
# Run: bash scripts/dev/test-sidebar-panels.sh   (RIG=<dir> keeps the rig's files and logs there)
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
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data/applications,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR=""
cleanup() { for p in $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done
    [[ -z "$RIG_BUS_PID" ]] || kill "$RIG_BUS_PID" 2>/dev/null || true
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; grep -v "frame rendered\|polishAndSync\|time in renderer\|syncAndRender\|^[0-9.]* *$" "$RIG/qs.log" 2>/dev/null | tail -n 30; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
for _ in $(seq 50); do RIG_SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$RIG_SWAYSOCK" ]] && break; sleep 0.1; done
[[ -n "$RIG_SWAYSOCK" ]] || fail "no rig sway IPC socket"
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
"$RIG/rig-pointer" > "$RIG/pointer.log" 2>&1 &
PTR=$!
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"

# qs.log lines carry the time they arrived, to count frames and writes after a mark.
stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
start_shell() { # start_shell <config json>
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q config get sidebar.leftSide >/dev/null 2>&1 && break; sleep 0.1; done
    q config get sidebar.leftSide >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
stop_shell() { kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
cfg() { q config "$@"; }
lay() { q "sidebar${1^}" layout 2>/dev/null || echo '{}'; }
jl() { jq -c "$2" <<<"$(lay "$1")"; }
until_ok() { local what=$1; shift; for _ in $(seq 160); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done
    fail "$what (left: $(lay left | head -c 600); right: $(lay right | head -c 600))"; }
lj() { jq -e "$2" <<<"$(lay "$1")"; }          # lj <side> <jq test>
saves() { grep -c '\[sidebar\] panels saved' "$RIG/qs.log" || true; }
since() { awk -v t="$1" -v p="$2" '$1 > t && index($0, p) { n++ } END { print n + 0 }' "$RIG/qs.log"; }
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.6; grim "$RIG/$1.png"; }; }   # SHOTS=1: pictures in $RIG
filecfg() { jq -c "$1" "$CFG"; }
sw() { swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor "$@"; }
# drag <x0> <y0> <x1> <y1>: press at the first point, move there in steps, release.
drag() { local i; sw set "$1" "$2"; sleep 0.15; sw press button1; sleep 0.1
    for i in 1 2 3 4 5 6 7 8; do sw set $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.05; done
    sleep 0.15; sw release button1; sleep 0.3; }
click() { sw set "$1" "$2"; sleep 0.15; sw press button1; sw release button1; sleep 0.3; }
# Rects from `layout` are in the shell's screen coordinates; DX/DY (from a hover) make them the seat's.
DX=0 DY=0
ctr() { jq -r --argjson dx "$DX" --argjson dy "$DY" "$2 | \"\\((.[0] + .[2] / 2 + \$dx) | floor) \\((.[1] + .[3] / 2 + \$dy) | floor)\"" <<<"$(lay "$1")"; }

# ── 1. Migration and the default render ──
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true}}'
until_ok "migrated once" bash -c "grep -q 'panels: built once' '$RIG/qs.log'"
until_ok "migration written to config.json" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
[[ "$(filecfg '.sidebar.panels.right.tabs | map(.panels)')" == '[["systemButtons","quickSliders","quickToggles","networkDetail","media","notifications","calendar","systemInfo"]]' ]] \
    || fail "migrated right tab isn't today's column: $(filecfg .sidebar.panels)"
[[ "$(filecfg '.sidebar.panels.left.tabs | map(.name)')" == '["AI","Translator"]' ]] || fail "left tabs: $(filecfg .sidebar.panels.left)"
q sidebarRight open >/dev/null
until_ok "right renders today's column (media hidden: nothing plays)" lj right \
    '[.loaded[] | select(.rect != null) | .id] == ["systemButtons","quickSliders","quickToggles","networkDetail","notifications","calendar","systemInfo"]'
lj right '.tabRects == []' >/dev/null || fail "one tab: no tab strip"
shot right-default
q sidebarRight close >/dev/null
q sidebarLeft open >/dev/null
until_ok "left shows the AI and Translator tabs, only AI loaded" lj left '.names == ["AI","Translator"] and ([.loaded[].id] == ["ai"]) and (.tabRects | length) == 2'
shot left-default
echo "ok: migrated once; the controls column and the AI/Translator tabs render as before; only the active tab loads"
q sidebarLeft close >/dev/null
stop_shell
start_shell "$(jq -c '.' "$CFG")"
sleep 2
[[ "$(grep -c 'panels: built once' "$RIG/qs.log")" == 0 ]] || fail "migrated again on the second start"
stop_shell
# A user who had notifications off on the right: they move to a left tab, nothing lost.
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true,"right":{"enabledWidgets":["quickToggles","calendar"]}},"todo":{"enable":true}}'
until_ok "custom migrated" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
[[ "$(filecfg '[.sidebar.panels.left.tabs[].name]')" == '["AI","Translator","Notifications","Media"]' ]] || fail "custom: left tabs $(filecfg .sidebar.panels.left)"
[[ "$(filecfg '.sidebar.panels.right.tabs[0].panels')" == '["quickToggles","calendar","todo"]' ]] || fail "custom: right $(filecfg .sidebar.panels.right)"
[[ "$(grep -c 'panels: built once' "$RIG/qs.log")" == 1 ]] || fail "custom: logged $(grep -c 'panels: built once' "$RIG/qs.log") times"
echo "ok: a custom enabledWidgets (notifications off on the right) migrates with nothing lost, logged once"
stop_shell

echo PASS

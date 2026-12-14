#!/usr/bin/env bash
# Rig test for the sidebar side (sidebar.leftSide / sidebar.rightSide): a headless sway with its own shell,
# XDG dirs, D-Bus session and HOME, no anod. Floating, then with the connected frame on, for each pairing
# of edges (left/right, right/left, both left, both right): each sidebar opens flush to its chosen edge
# and, when closed, rests past that same edge (it slides from its own edge); in connected mode the
# frame's surface for it joins on that edge; two sidebars on one edge never stay open together;
# changing the side while one is open closes it and reopens it on the new edge; toggle/open/close
# (IPC) are unchanged. No pointer input is needed: nothing here depends on where a click lands.
# Run: bash scripts/dev/test-sidebars.sh   (RIG=<dir> keeps the rig's files and logs there)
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
printf '%s\n' '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true}}' > "$CFG"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS=""
cleanup() { for p in $QS $SWAY; do kill "$p" 2>/dev/null || true; done
    [[ -z "$RIG_BUS_PID" ]] || kill "$RIG_BUS_PID" 2>/dev/null || true
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

: > "$RIG/qs.log"
setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
QS=$!
q() { qs ipc --pid "$QS" call "$@"; }
cfg() { q config "$@"; }
for _ in $(seq 200); do cfg get sidebar.leftSide >/dev/null 2>&1 && break; sleep 0.1; done
cfg get sidebar.leftSide >/dev/null 2>&1 || fail "the shell didn't answer IPC"
grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"

# st <left|right>: that sidebar's status JSON
st() { q "sidebar${1^}" status 2>/dev/null || echo '{}'; }
# until <what> <cmd...>: waits up to 6 s for the command to succeed
until_ok() { local what=$1; shift; for _ in $(seq 120); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; fail "$what (left: $(st left); right: $(st right))"; }
# flush <name> <side>: open and flush to <side> (the body's outer edge within 40 px of the screen edge)
flush() { jq -e --arg s "$2" '.open and .shown and .side == $s and (if $s == "left" then .x < 40 else .x + .w > 1240 end)' <<<"$(st "$1")"; }
# away <name> <side>: closed, parked, and resting past <side>'s edge of its window (x is in window coordinates)
away() { jq -e --arg s "$2" '(.open | not) and .parked and (if $s == "left" then .x + .w <= 0 else .x >= .ww end)' <<<"$(st "$1")"; }
setside() { cfg set sidebar.leftSide "\"$1\"" >/dev/null; cfg set sidebar.rightSide "\"$2\"" >/dev/null; }
frame_edge() { # frame_edge <name> -> the edge the connected frame joins it on
    q frame dump | jq -r --arg k "sidebar${1^}:HEADLESS-1" '.surfaces[] | select(.key == $k) | .edge'
}

run_phase() { # run_phase <floating|connected>
    local mode=$1 l r
    for pair in "left right" "right left" "left left" "right right"; do
        set -- $pair; l=$1; r=$2
        setside "$l" "$r"
        for who in left right; do
            local side=$l; [[ $who == right ]] && side=$r
            q "sidebar${who^}" close >/dev/null
            [[ $who == left ]] && q sidebarRight close >/dev/null || q sidebarLeft close >/dev/null
            until_ok "$mode $l/$r: $who closed away past the $side edge" away "$who" "$side"
            q "sidebar${who^}" open >/dev/null
            until_ok "$mode $l/$r: $who open flush to the $side edge" flush "$who" "$side"
            if [[ $mode == connected ]]; then
                until_ok "$mode $l/$r: $who joins the frame on $side" test "$(frame_edge "$who")" = "$side"
            fi
            q "sidebar${who^}" close >/dev/null
            until_ok "$mode $l/$r: $who retracts to the $side edge" away "$who" "$side"
        done
        if [[ $l == "$r" ]]; then
            q sidebarLeft open >/dev/null
            until_ok "$mode $l/$r: left open" flush left "$l"
            q sidebarRight open >/dev/null
            until_ok "$mode $l/$r: opening right closed left (same edge)" bash -c "[[ \$(qs ipc --pid $QS call sidebarLeft status | jq .open) == false ]]"
            until_ok "$mode $l/$r: right open" flush right "$r"
            q sidebarLeft open >/dev/null
            until_ok "$mode $l/$r: opening left closed right (same edge)" bash -c "[[ \$(qs ipc --pid $QS call sidebarRight status | jq .open) == false ]]"
            q sidebarLeft close >/dev/null
        else
            q sidebarLeft open >/dev/null; q sidebarRight open >/dev/null
            until_ok "$mode $l/$r: both open on different edges" bash -c "[[ \$(qs ipc --pid $QS call sidebarLeft status | jq .open) == true && \$(qs ipc --pid $QS call sidebarRight status | jq .open) == true ]]"
            q sidebarLeft close >/dev/null; q sidebarRight close >/dev/null
        fi
        until_ok "$mode $l/$r: all closed" away left "$l"
        echo "ok: $mode, AI sidebar from $l and controls sidebar from $r: opens flush, rests and joins on its own edge, same edge never overlaps"
    done
    # Changing the side while open: it closes and reopens on the new edge.
    setside left right
    q sidebarLeft open >/dev/null
    until_ok "$mode: left open on the left" flush left left
    cfg set sidebar.leftSide '"right"' >/dev/null
    until_ok "$mode: changing the side while open reopens it on the right" flush left right
    [[ $mode != connected ]] || until_ok "$mode: reopened joined to the right" test "$(frame_edge left)" = right
    q sidebarLeft close >/dev/null
    # IPC toggle unchanged
    q sidebarRight toggle >/dev/null
    until_ok "$mode: toggle opens" flush right right
    q sidebarRight toggle >/dev/null
    until_ok "$mode: toggle closes" away right right
    echo "ok: $mode: changing a side while open reopens on the new edge; toggle opens and closes"
}

until_ok "the sidebars answer status" bash -c "[[ \$(qs ipc --pid $QS call sidebarLeft status | jq .side) == '\"left\"' ]]"
run_phase floating
cfg set appearance.connectedCorners.enable true >/dev/null
sleep 1
run_phase connected

if grep -E "SidebarLeft\.qml|SidebarRight\.qml|SidebarEdge\.js" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo PASS

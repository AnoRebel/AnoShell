#!/usr/bin/env bash
# Rig test for the workspace disc (workspaceDisc.*): a headless sway with its own shell, XDG dirs,
# D-Bus session and HOME, no anod; a real pointer on the rig's seat (scripts/dev/fixtures/
# rig-pointer.c given moves and presses on a FIFO, never ydotool).
# Checks: off by default, nothing created (no IPC target, no window); on, a sliver peeks from its
# corner; the pointer over the window but off the disc reaches nothing (input mask only over the
# disc); hovering opens it; the ring turns so the active workspace faces the corner; a click on a
# chamber switches (the rig's sway); hovering an occupied chamber lists its windows; dragging it to
# another corner saves `corner` once; a corner held by the Revolver or a hot corner is refused (the
# drag changes nothing, and a disc whose corner gets taken steps aside and says why); the rim drag in
# arrange mode resizes discRadius within 36–96 and writes once; auto-hide tucks it away, a switch and
# the corner bring it back; 0 frames idle, open-and-still and tucked.
# Run: bash scripts/dev/test-workspace-disc.sh   (RIG=<dir> keeps the rig's files and logs there; SHOTS=1 pictures)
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
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 ANOSHELL_DEMO=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR="" WIN=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $WIN $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $WIN $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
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
sw() { swaymsg -s "$RIG_SWAYSOCK" "$@" >/dev/null; }
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"
# A window on workspace 1, so its chamber is occupied.
foot -T "Rig disc window" sh -c 'sleep 1000' >/dev/null 2>&1 &
WIN=$!

stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
start_shell() { # start_shell <config json>
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    # The sway backend (the rig's own sway only): window lists and the reserved area come from it.
    SWAYSOCK="$RIG_SWAYSOCK" XDG_CURRENT_DESKTOP=sway setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q config get workspaceDisc.enable >/dev/null 2>&1 && break; sleep 0.1; done
    q config get workspaceDisc.enable >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
    [[ "$(q compositor status | jq -r .backend)" == sway ]] || fail "the rig shell isn't on the sway backend"
}
stop_shell() {
    if grep -E "workspaceDisc|WorkspaceDisc" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined' | grep -v 'Cannot open: file'; then fail "QML warnings above"; fi
    kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
cfg() { q config "$@"; }
lay() { q workspaceDisc layout 2>/dev/null || echo '{}'; }
lj() { jq -e "$1" <<<"$(lay)"; }
d() { jq -c ".screens[0] // {} | $1" <<<"$(lay)"; }
until_ok() { local what=$1; shift; for _ in $(seq 160); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done
    fail "$what (layout: $(lay | head -c 900))"; }
saves() { grep -c "\[workspaceDisc\] $1 saved" "$RIG/qs.log" || true; }
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.6; grim "$RIG/$1.png"; }; }
activeWs() { q compositor status | jq -r .activeWorkspace; }
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1280 800" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
drag() { local i; pm move "$1" "$2"; sleep 0.2; pm down; sleep 0.1
    for i in 1 2 3 4 5 6 7 8; do pm move $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.04; done
    sleep 0.15; pm up; sleep 0.4; }
click() { pm move "$1" "$2"; sleep 0.2; pm down; pm up; sleep 0.3; }
away() { pm move 640 400; sleep 0.2; }
# xy <jq of a screen point [x, y]>: "x y" as integers
xy() { jq -r ".screens[0] | $1 | \"\\(.[0] | floor) \\(.[1] | floor)\"" <<<"$(lay)"; }
idle_frames() { local t0 n=-1; sleep 1.5; for _ in 1 2; do t0=$EPOCHREALTIME; sleep 3; n=$(frames_since "$t0"); (( n <= 2 )) && break; done; echo "$n"; }

BASE='"onboarding":{"seen":true},"background":{"hooks":[]}'

# ── 1. Off by default: nothing is created ──
start_shell "{$BASE}"
sleep 1.5
[[ "$(q config get workspaceDisc.enable)" == false ]] || fail "workspaceDisc.enable isn't false by default"
qs ipc --pid "$QS" show | grep -q 'target workspaceDisc' && fail "the disc's IPC target exists while it's off"
grep -q "WorkspaceDisc" "$RIG/qs.log" && fail "the disc's files were loaded while it's off"
echo "ok: off by default; nothing created"
stop_shell

# ── 2. On: the sliver, the mask, hover, the ring, a click ──
start_shell "{$BASE,\"workspaceDisc\":{\"enable\":true,\"corner\":\"bottomRight\",\"expressive\":false,\"workSpaceAmount\":5}}"
until_ok "a disc on the screen" lj '.screens | length == 1'
until_ok "laid out" lj '.screens[0].center != null'
# (The sway backend reads what the bar reserves from its tree, refreshed on events: give it one.)
sleep 1; sw workspace number 2; sw workspace number 1
until_ok "back on 1" lj '.screens[0].active == 1 and .screens[0].settled and .screens[0].window[1] < 640'
lj '.screens[0].expanded | not' >/dev/null || fail "open before any hover"
read -r cx cy < <(xy .center)
read -r wx wy < <(xy '.window')
read -r ww wh < <(jq -r '.screens[0].window | "\(.[2]) \(.[3])"' <<<"$(lay)")
CX=$((wx + ww)) CY=$((wy + wh))   # the corner it hangs from (above the rig's bottom bar)
# peekOffset (20 by default) px of it show out of the corner along the diagonal.
r=$(d .radius); depth=$(jq -n "$r - ((($cx - $CX) | . * .) + (($cy - $CY) | . * .) | sqrt) | round")
(( cx >= CX && cy >= CY && CX == 1280 && depth >= 18 && depth <= 22 )) || fail "the closed disc isn't a sliver in the bottom-right corner: centre $cx,$cy, corner $CX,$CY, showing $depth px"
echo "ok: a sliver peeks from the bottom-right corner ($depth px out of the corner at $CX,$CY)"
shot rest
# Over the window, off the disc: nothing.
pm move $((wx + 3)) $((wy + 3)); sleep 0.6; pm move $((wx + 5)) $((wy + 4)); sleep 0.6
lj '(.screens[0].expanded | not) and .screens[0].hover == null' >/dev/null || fail "the window's corner off the disc took the pointer: $(d '[.expanded, .hover]')"
echo "ok: input only over the disc (the window's far corner lets the pointer through)"
# Hover opens it.
pm move $((CX - 8)) $((CY - 8)); sleep 0.2; pm move $((CX - 7)) $((CY - 8))
until_ok "hover opens it" lj '.screens[0].expanded'
until_ok "fully out" lj '.screens[0].settled'
read -r hx hy < <(xy .hover)
DX=$((CX - 7 - hx)) DY=$((CY - 8 - hy))
echo "ok: hover opens it (pointer offset $DX,$DY)"
shot open
# The ring: the active workspace's chamber faces the corner.
[[ "$(d .active)" == 1 && "$(d .faceAngle)" == "$(d .cornerAngle)" ]] || fail "workspace 1 doesn't face the corner: $(d '[.active, .faceAngle, .cornerAngle]')"
sw workspace number 2
until_ok "turned to workspace 2" lj '.screens[0].active == 2 and .screens[0].faceAngle == .screens[0].cornerAngle and .screens[0].activeIndex == 1'
echo "ok: the ring turns so the active workspace faces the corner"
# A click on chamber 3 switches there.
until_ok "settled" lj '.screens[0].settled'
read -r kx ky < <(xy '.chambers[2]')
click $((kx + DX)) $((ky + DY))
until_ok "the click went to workspace 3" bash -c "[[ \$(qs ipc --pid $QS call compositor status | jq -r .activeWorkspace) == 3 ]]"
until_ok "and the ring with it" lj '.screens[0].active == 3'
echo "ok: a click on a chamber switches workspace"
# Hovering occupied chamber 1 lists its windows; empty chamber 4 shows nothing.
until_ok "settled again" lj '.screens[0].settled'
lj '.screens[0].occupied[0] == true' >/dev/null || fail "workspace 1 (the foot window) isn't occupied: $(d .occupied)"
read -r kx ky < <(xy '.chambers[3]')
pm move $((kx + DX)) $((ky + DY)); sleep 0.6
lj '.screens[0].hovered == 3 and (.screens[0].popup == null or (.screens[0].popup.shown | not))' >/dev/null || fail "an empty chamber shows a popup: $(d '[.hovered, .popup, .hover, .chambers, .active, .settled]') (moved to $((kx + DX)) $((ky + DY)))"
read -r kx ky < <(xy '.chambers[0]')
pm move $((kx + DX)) $((ky + DY)); sleep 0.1; pm move $((kx + DX + 1)) $((ky + DY))
until_ok "occupied chamber lists its windows" lj '.screens[0].popup.shown and (.screens[0].popup.titles | index("Rig disc window")) != null'
shot windows
echo "ok: hovering an occupied chamber lists its windows ($(d .popup.titles))"
# Open and still: no frames.
pm move $((kx + DX - 6)) $((ky + DY - 6)); sleep 0.3
read -r kx ky < <(xy '.center'); pm move $((kx + DX)) $((ky + DY))
until_ok "popup gone" lj '.screens[0].popup == null or (.screens[0].popup.shown | not)'
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s with the disc open and still"
echo "ok: open and still, $n frames in 3 s"
away
until_ok "closes after the pointer leaves" lj '.screens[0].expanded | not'

# ── 3. Moving it: drag to another corner; a taken corner is refused ──
cfg set revolver.enable true >/dev/null; cfg set revolver.corner '"topLeft"' >/dev/null
sleep 0.5
pm move $((CX - 8)) $((CY - 8)); sleep 0.2; pm move $((CX - 7)) $((CY - 8))
until_ok "open for the drag" lj '.screens[0].settled and .screens[0].expanded'
read -r cx cy < <(xy .center)
n0=$(saves corner)
drag $((cx + DX)) $((cy + DY)) 180 140
sleep 0.5
[[ "$(saves corner)" == "$n0" && "$(jq -r .workspaceDisc.corner "$CFG")" == bottomRight ]] || fail "a drop on the Revolver's corner was taken: $(jq -c .workspaceDisc "$CFG")"
lj '.screens[0].corner == "bottomRight" and .screens[0].dragging == false' >/dev/null || fail "after a refused drop: $(d '[.corner, .dragging]')"
echo "ok: a drop on the Revolver's corner is refused (no write)"
pm move $((CX - 8)) $((CY - 8)); sleep 0.2; pm move $((CX - 7)) $((CY - 8))
until_ok "open for the drag" lj '.screens[0].settled and .screens[0].expanded'
read -r cx cy < <(xy .center)
drag $((cx + DX)) $((cy + DY)) 150 700
until_ok "corner saved" bash -c "[[ \$(jq -r .workspaceDisc.corner '$CFG') == bottomLeft ]]"
sleep 0.6
[[ "$(saves corner)" == $((n0 + 1)) ]] || fail "$(( $(saves corner) - n0 )) writes for one drop"
until_ok "the disc sits bottom-left" lj '.screens[0].corner == "bottomLeft" and .screens[0].dragging == false'
read -r cx cy < <(xy .center)
(( cx < 60 && cy > CY - 60 )) || fail "the disc isn't in the bottom-left corner: centre $cx,$cy"
echo "ok: dragged to the bottom-left corner, saved once"
away
# A corner taken later: the disc steps aside and says why; freed, it comes back.
q workspaceDisc arrange >/dev/null
until_ok "arranging" lj '.arranging'
cfg set revolver.corner '"bottomLeft"' >/dev/null
until_ok "refused under the Revolver" lj '(.screens | length) == 0 and (.blocked | test("pick a free corner")) and (.arranging | not)'
q workspaceDisc arrange >/dev/null; sleep 0.4
lj '.arranging | not' >/dev/null || fail "arrange turned on while the disc was blocked"
cfg set revolver.enable false >/dev/null
until_ok "back once the Revolver leaves" lj '(.screens | length) == 1 and .blocked == ""'
cfg set screenCorners.enable true >/dev/null
# The default actions fill all four corners: the note says how to free one, not "pick a free corner".
until_ok "refused under a hot corner, none free" lj '(.screens | length) == 0 and (.blocked | test("Hot Corners card"))'
cfg set screenCorners.actions.bottomLeft '""' >/dev/null
until_ok "back once the hot corner has no action" lj '(.screens | length) == 1 and .blocked == ""'
cfg set screenCorners.enable false >/dev/null
echo "ok: a corner used by the Revolver or a hot corner is refused with a reason (arrange mode ends; with no corner free the note says how to free one)"

# ── 4. Resizing: the rim in arrange mode ──
until_ok "laid out" lj '.screens[0].center != null'
r0=$(jq -r '.workspaceDisc.discRadius // 55' "$CFG")
q workspaceDisc arrange >/dev/null
until_ok "arrange mode opens it" lj '.screens[0].arranging and .screens[0].expanded and .screens[0].settled'
shot arrange
read -r rx ry < <(xy .rimHandle)
n0=$(saves radius)
drag $((rx + DX)) $((ry + DY)) $((rx + DX + 45)) $((ry + DY - 45))
until_ok "bigger radius saved" bash -c "(( \$(jq -r .workspaceDisc.discRadius '$CFG') > $r0 ))"
sleep 0.5
[[ "$(saves radius)" == $((n0 + 1)) ]] || fail "$(( $(saves radius) - n0 )) writes for one resize"
r1=$(jq -r .workspaceDisc.discRadius "$CFG")
until_ok "the disc follows" lj ".screens[0].radius == $r1"
read -r rx ry < <(xy .rimHandle)
drag $((rx + DX)) $((ry + DY)) $((rx + DX + 300)) $((ry + DY - 300))
until_ok "clamped at 96" bash -c "[[ \$(jq -r .workspaceDisc.discRadius '$CFG') == 96 ]]"
read -r rx ry < <(xy .rimHandle)
drag $((rx + DX)) $((ry + DY)) 5 $((CY - 5))
until_ok "clamped at 36" bash -c "[[ \$(jq -r .workspaceDisc.discRadius '$CFG') == 36 ]]"
echo "ok: the rim resizes discRadius ($r0 → $r1, then 96 and 36 at the limits), one write each"
cfg set workspaceDisc.discRadius 120 >/dev/null 2>&1 || true
until_ok "an out-of-range radius is clamped" lj '.screens[0].radius == 96'
q workspaceDisc arrange >/dev/null
until_ok "arrange mode off" lj '.screens[0].arranging | not'
away

# ── 4b. (the disc is on the left by now) A sidebar open on the disc's edge: the disc steps aside, its input with it ──
q sidebarLeft open >/dev/null
until_ok "tucked under the open sidebar, no input" lj '.screens[0].tucked and .screens[0].underSidebar and .screens[0].mask[2] == 0 and .screens[0].mask[3] == 0'
q sidebarLeft close >/dev/null
until_ok "back when the sidebar closes" lj '(.screens[0].tucked | not) and (.screens[0].underSidebar | not) and .screens[0].mask[2] > 40'
cfg set sidebar.leftSide '"right"' >/dev/null; sleep 0.5; q sidebarLeft open >/dev/null; sleep 1.5
lj '.screens[0].tucked | not' >/dev/null || fail "a sidebar on the other edge tucked the disc"
q sidebarLeft close >/dev/null; cfg set sidebar.leftSide '"left"' >/dev/null
echo "ok: a sidebar open on the disc's edge tucks it and drops its input; one on the other edge doesn't"

# ── 5. Auto-hide ──
cfg set workspaceDisc.visibility '"auto"' >/dev/null; cfg set workspaceDisc.hideAfter 1 >/dev/null
until_ok "tucked away" lj '.screens[0].tucked'
read -r mw mh < <(jq -r '.screens[0].mask | "\(.[2]) \(.[3])"' <<<"$(lay)")
(( mw <= 40 && mh <= 40 )) || fail "tucked away, the mask isn't just the corner: $(d .mask)"
shot tucked
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s tucked away"
echo "ok: tucked away after hideAfter, mask only the corner, $n frames in 3 s"
sw workspace number 2
until_ok "a switch reveals it" lj '.screens[0].tucked | not'
until_ok "tucked again" lj '.screens[0].tucked'
pm move 2 $((CY - 3)); sleep 0.2; pm move 1 $((CY - 2))
until_ok "the corner reveals it" lj '.screens[0].tucked | not'
echo "ok: a switch and the corner bring it back"
cfg set workspaceDisc.revealOnHover false >/dev/null; cfg set workspaceDisc.revealOnSwitch false >/dev/null
away; until_ok "tucked" lj '.screens[0].tucked'
read -r mw mh < <(jq -r '.screens[0].mask | "\(.[2]) \(.[3])"' <<<"$(lay)")
(( mw > 0 && mh > 0 )) || fail "both reveals off left the tucked disc unreachable"
echo "ok: with both reveals off the corner still brings it back"
away
stop_shell
echo "PASS: workspace disc"

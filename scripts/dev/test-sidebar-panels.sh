#!/usr/bin/env bash
# Rig test for movable sidebar panels (sidebar.panels) and resizing: a headless sway with its own
# shell, XDG dirs, D-Bus session and HOME, no anod; a real pointer on the rig's seat
# (scripts/dev/fixtures/rig-pointer.c given moves and presses on a FIFO, never ydotool).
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
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 ANOSHELL_DEMO=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR=""
REC=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $REC $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $REC $QS $PTR $SWAY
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
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
# It takes commands on a FIFO (move/down/up): sway's `seat - cursor` sends no motion under a held button.
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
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
stop_shell() {
    if grep -E "modules/sidebars/|SidebarLeft|SidebarRight|SidebarsConfig|CompactMediaPlayer|QuickToggles|SystemInfoPanel|NotificationCenter|NetworkDetailPanel" "$RIG/qs.log" \
        | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined' | grep -v 'Cannot open: file'; then fail "QML warnings above"; fi
    kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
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
# CLIP=1: clip_start <name> / clip_stop record the rig screen to $RIG/<name>.mp4 (wf-recorder, SIGINT to finish it).
clip_start() { [[ -z "${CLIP:-}" ]] || { WAYLAND_DISPLAY=wayland-rig setsid wf-recorder -D -f "$RIG/$1.mp4" >"$RIG/rec.log" 2>&1 & REC=$!; sleep 1; }; }
clip_stop() { [[ -z "${CLIP:-}" || -z "$REC" ]] || { kill -INT "$REC"; for _ in $(seq 50); do kill -0 "$REC" 2>/dev/null || break; sleep 0.1; done; REC=""; }; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.6; grim "$RIG/$1.png"; }; }   # SHOTS=1: pictures in $RIG
filecfg() { jq -c "$1" "$CFG"; }
# pm <move X Y|down|up>: one pointer event through the rig pointer, waited for.
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1280 800" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
# drag <x0> <y0> <x1> <y1>: press at the first point, move there in steps, release.
drag() { local i; pm move "$1" "$2"; sleep 0.15; pm down; sleep 0.1
    for i in 1 2 3 4 5 6 7 8; do pm move $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.04; done
    sleep 0.15; echo "drag $*: $(lay right | jq -c '[.dragging, .target]')" >> "$RIG/drag.log"; pm up; sleep 0.3; }
click() { pm move "$1" "$2"; sleep 0.15; pm down; pm up; sleep 0.3; }
# Rects from `layout` are in the shell's screen coordinates; DX/DY (from a hover) make them the seat's.
DX=0 DY=0
ctr() { until_ok "$1 has $2" lj "$1" "$2 != null"; jq -r --argjson dx "$DX" --argjson dy "$DY" "$2 | \"\\((.[0] + .[2] / 2 + \$dx) | floor) \\((.[1] + .[3] / 2 + \$dy) | floor)\"" <<<"$(lay "$1")"; }

# calibrate: where the seat's pointer lands in the shell's screen coordinates (the right sidebar open).
calibrate() { local cx cy hx hy; DX=0 DY=0
    read -r cx cy < <(ctr right '.loaded[0].rect')
    pm move "$cx" "$cy"; sleep 0.3; pm move $((cx + 1)) "$cy"; sleep 0.3
    until_ok "hover seen" lj right '.hover != null'
    read -r hx hy < <(jq -r '.hover | "\(.[0]) \(.[1])"' <<<"$(lay right)")
    DX=$(( cx + 1 - hx )); DY=$(( cy - hy ))
    echo "  (pointer offset $DX,$DY)"
}

# ── 1. Migration and the default render ──
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true}}'
until_ok "migrated once" bash -c "grep -q 'panels: built once' '$RIG/qs.log'"
until_ok "migration written to config.json" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
[[ "$(filecfg '.sidebar.panels.right.tabs | map(.panels)')" == '[["systemButtons","quickSliders","quickToggles","networkDetail","media","notifications","calendar","systemInfo","screenTime","pomodoro","todo","notepad"]]' ]] \
    || fail "migrated right tab isn't today's column: $(filecfg .sidebar.panels)"
[[ "$(filecfg '.sidebar.panels.left.tabs | map(.name)')" == '["AI","Translator"]' ]] || fail "left tabs: $(filecfg .sidebar.panels.left)"
q sidebarRight open >/dev/null
until_ok "right renders today's column (media hidden: nothing plays)" lj right \
    '[.loaded[] | select(.rect != null) | .id] == ["systemButtons","quickSliders","quickToggles","networkDetail","notifications","calendar","systemInfo"]'
lj right '.tabRects == []' >/dev/null || fail "one tab: no tab strip"
lj right '(.editing | not) and .shelfRect == null and .widthHandle == null and .newTab == null and (.dragging // "") == "" and ([.loaded[] | select(.grip != null or .size != null or .menu != null or .inset != 0)] | length) == 0' >/dev/null || fail "edit handles, shelf or inset present outside edit mode: $(lay right | jq -c "[.editing,.shelfRect,.widthHandle,.newTab,.dragging]")"
echo "ok: outside edit mode no grip, size handle, menu, shelf, width handle, new-tab button or content inset is shown"
shot right-default
# A feature panel is in the controls tab from the start (hidden while its feature is off): turning Pomodoro on shows it.
[[ "$(filecfg '.sidebar.panels.right.tabs[0].panels | index("pomodoro") != null')" == true ]] || fail "pomodoro isn't in the migrated controls tab: $(filecfg .sidebar.panels)"
cfg set pomodoro.enable true >/dev/null
until_ok "pomodoro on shows its panel in the controls sidebar" lj right '[.loaded[] | select(.rect != null) | .id] | index("pomodoro") != null'
cfg set pomodoro.enable false >/dev/null
until_ok "pomodoro off hides it again" lj right '[.loaded[] | select(.rect != null) | .id] | index("pomodoro") == null'
# A layout from an earlier build has it on the shelf: turning the feature on brings it out (once; one write).
cfg set sidebar.panels "$(jq -c '.sidebar.panels | .right.tabs |= map(.panels -= ["pomodoro"]) | .shelf += ["pomodoro"]' "$CFG")" >/dev/null
sleep 0.5; n0=$(saves)
cfg set pomodoro.enable true >/dev/null
until_ok "pomodoro on takes it off the shelf" bash -c "jq -e '(.sidebar.panels.shelf | index(\"pomodoro\")) == null and (.sidebar.panels.right.tabs[0].panels | index(\"pomodoro\")) != null' '$CFG'"
sleep 0.6; [[ "$(saves)" == $((n0 + 1)) ]] || fail "feature on: $(( $(saves) - n0 )) writes"
until_ok "and it shows" lj right '[.loaded[] | select(.rect != null) | .id] | index("pomodoro") != null'
cfg set pomodoro.enable false >/dev/null
echo "ok: a feature panel shows when its feature is turned on, from the migrated tab or (older layouts) the shelf"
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
[[ "$(filecfg '.sidebar.panels.right.tabs[0].panels')" == '["quickToggles","calendar","screenTime","pomodoro","todo","notepad"]' ]] || fail "custom: right $(filecfg .sidebar.panels.right)"
[[ "$(grep -c 'panels: built once' "$RIG/qs.log")" == 1 ]] || fail "custom: logged $(grep -c 'panels: built once' "$RIG/qs.log") times"
echo "ok: a custom enabledWidgets (notifications off on the right) migrates with nothing lost, logged once"
stop_shell

# ── 2. Edit mode and dragging (the rig seat's pointer) ──
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true}}'
until_ok "migrated" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
q sidebarRight open >/dev/null
until_ok "right open" lj right '.loaded | length > 3'
calibrate
# The pencil: edit mode, and the other sidebar opens.
click $(ctr right '.pencil')
until_ok "pencil turns edit mode on in both" bash -c "qs ipc --pid $QS call sidebarRight layout | jq -e .editing && qs ipc --pid $QS call sidebarLeft status | jq -e .open"
until_ok "left in edit mode" lj left '.editing and .shelfRect != null'
# Content sits below each panel's grip bar, never under it.
for side in left right; do
    until_ok "$side: content below the grip bar" lj "$side" '([.loaded[] | select(.rect != null and .content != null) | select(.content[1] < .rect[1] + .barBottom - 1)] | length) == 0 and ([.loaded[] | select(.rect != null and .content != null)] | length) > 0'
done
echo "ok: in edit mode every panel's content starts below its grip bar"
if [[ -n "${SHOTS:-}" ]]; then   # the docs picture: the feature panels on, near the top
    saved=$(jq -c .sidebar.panels "$CFG"); cfg set todo.enable true >/dev/null; cfg set pomodoro.enable true >/dev/null
    cfg set sidebar.panels "$(jq -c '.sidebar.panels | .right.tabs[0].panels = ["systemButtons","pomodoro","todo","quickSliders","quickToggles","networkDetail","media","notifications","calendar","systemInfo","screenTime","notepad"]' "$CFG")" >/dev/null
    sleep 1.5
fi
shot arrange-both
if [[ -n "${SHOTS:-}" ]]; then cfg set sidebar.panels "$saved" >/dev/null; cfg set todo.enable false >/dev/null; cfg set pomodoro.enable false >/dev/null; sleep 1; fi
# Edit mode open and still (informational: the controls sidebar's System info gauges animate while it is open, as before).
sleep 1.5; t0=$EPOCHREALTIME; sleep 3; echo "info: edit mode open and still, $(frames_since "$t0") frames in 3 s (both sidebars open)"
click $(ctr right '.pencil')
until_ok "Done ends edit mode" lj right '.editing | not'
until_ok "after Done: no edit chrome, inset back to 0" lj right '(.editing | not) and .shelfRect == null and .widthHandle == null and .newTab == null and (.dragging // "") == "" and ([.loaded[] | select(.grip != null or .size != null or .menu != null or .inset != 0)] | length) == 0'
q sidebarLeft close >/dev/null
q sidebarRight arrange >/dev/null
until_ok "arrange (IPC) opens both in edit mode" bash -c "qs ipc --pid $QS call sidebarLeft layout | jq -e .editing && qs ipc --pid $QS call sidebarLeft status | jq -e .open"
until_ok "both shown" lj left '.loaded | length > 0'
echo "ok: edit mode from the pencil and from IPC opens both sidebars; Done ends it"

# expect_drop <what> <jq test on the file's sidebar.panels> <from x y> <to x y>: one write, the change
expect_drop() { local what=$1 test=$2; shift 2; local n0; n0=$(saves)
    drag "$@"
    until_ok "$what: saved" bash -c "[[ \$(grep -c '\[sidebar\] panels saved' '$RIG/qs.log') -gt $n0 ]]"
    sleep 0.6
    [[ "$(saves)" == $((n0 + 1)) ]] || fail "$what: $(( $(saves) - n0 )) writes for one drop"
    until_ok "$what: $test" bash -c "jq -e '.sidebar.panels | $test' '$CFG'"
    until_ok "$what: no drag left behind" lj right '.dragging == ""'
    synced "$what"
}
# synced <what>: both sidebars show what the file says (and have laid it out)
synced() { local s
    for s in left right; do
        until_ok "$1: $s shows the saved layout" bash -c "[[ \"\$(jq -c '.sidebar.panels.$s.tabs | map(.panels)' '$CFG')\" == \"\$(qs ipc --pid $QS call sidebar${s^} layout | jq -c .tabs)\" ]]"
    done
    sleep 0.5
}
R0() { jq -c '.sidebar.panels.right.tabs[0].panels' "$CFG"; }
# Within a tab: quickToggles above systemButtons.
read -r gx gy < <(ctr right '.loaded[] | select(.id == "quickToggles") | .grip')
read -r tx ty < <(jq -r --argjson dy "$DY" --argjson dx "$DX" '.loaded[] | select(.id == "systemButtons") | .rect | "\((.[0] + .[2] / 2 + $dx) | floor) \((.[1] + 4 + $dy) | floor)"' <<<"$(lay right)")
expect_drop "within a tab" '.right.tabs[0].panels[0:3] == ["quickToggles","systemButtons","quickSliders"]' "$gx" "$gy" "$tx" "$ty"
echo "ok: dragged within a tab: $(R0)"
# To another tab of the other sidebar: quickSliders onto the left's Translator tab.
read -r gx gy < <(ctr right '.loaded[] | select(.id == "quickSliders") | .grip')
read -r tx ty < <(ctr left '.tabRects[1]')
expect_drop "to the other sidebar's tab" '.left.tabs[1].panels == ["translator","quickSliders"] and (.right.tabs[0].panels | index("quickSliders") == null)' "$gx" "$gy" "$tx" "$ty"
until_ok "left shows the Translator tab with quickSliders" lj left '.active == 1 and ([.loaded[].id] == ["translator","quickSliders"])'
echo "ok: dragged to another tab of the other sidebar"
# To the other sidebar's column: systemButtons into the left's column, at the top.
read -r gx gy < <(ctr right '.loaded[] | select(.id == "systemButtons") | .grip')
until_ok "left column laid out" lj left '.loaded[0].rect != null'
read -r tx ty < <(jq -r --argjson dy "$DY" --argjson dx "$DX" '.loaded[0].rect | "\((.[0] + .[2] / 2 + $dx) | floor) \((.[1] + 10 + $dy) | floor)"' <<<"$(lay left)")
expect_drop "to the other sidebar's column" '.left.tabs[1].panels == ["systemButtons","translator","quickSliders"]' "$gx" "$gy" "$tx" "$ty"
echo "ok: dragged into the other sidebar's column"
# To "+ New tab": networkDetail gets a tab of its own on the right.
read -r gx gy < <(ctr right '.loaded[] | select(.id == "networkDetail") | .grip')
read -r tx ty < <(ctr right '.newTab')
expect_drop "to a new tab" '(.right.tabs | length) == 2 and .right.tabs[1].panels == ["networkDetail"] and .right.active == 1' "$gx" "$gy" "$tx" "$ty"
echo "ok: dragged onto + New tab"
# To the shelf and back.
read -r gx gy < <(ctr right '.loaded[] | select(.id == "networkDetail") | .grip')
read -r tx ty < <(ctr right '.shelfRect')
expect_drop "to the shelf" '(.shelf | index("networkDetail")) != null and (.right.tabs | length) == 1' "$gx" "$gy" "$tx" "$ty"
until_ok "chip on the shelf" lj right '.shelfChips.networkDetail != null'
read -r gx gy < <(ctr right '.shelfChips.networkDetail')
read -r tx ty < <(jq -r --argjson dy "$DY" --argjson dx "$DX" '.loaded[0].rect | "\((.[0] + .[2] / 2 + $dx) | floor) \((.[1] + .[3] - 4 + $dy) | floor)"' <<<"$(lay right)")
expect_drop "back from the shelf" '(.shelf | index("networkDetail")) == null and .right.tabs[0].panels[1] == "networkDetail"' "$gx" "$gy" "$tx" "$ty"
echo "ok: dragged to the shelf and back"
shot arrange-after-drops
# A drop outside any target: nothing moves, nothing is written, no ghost.
before=$(jq -c .sidebar.panels "$CFG"); n0=$(saves)
read -r gx gy < <(ctr right '.loaded[2].grip')   # (a panel that is in view: the column is longer now)
drag "$gx" "$gy" 640 420
sleep 0.8
[[ "$(saves)" == "$n0" && "$(jq -c .sidebar.panels "$CFG")" == "$before" ]] || fail "a drop outside changed the layout"
lj right '.dragging == "" and .target == null' >/dev/null || fail "a drag outlived its drop outside"
# The sidebar closing mid-drag: nothing moves.
read -r gx gy < <(ctr right '.loaded[1].grip')
pm move "$gx" "$gy"; sleep 0.15; pm down; sleep 0.1; pm move "$gx" $((gy + 40)); sleep 0.1; pm move "$gx" $((gy + 80)); sleep 0.2
lj right '.dragging != ""' >/dev/null || fail "the drag didn't start"
q sidebarRight close >/dev/null; sleep 0.3
pm move 600 400; sleep 0.1; pm up; sleep 0.8
[[ "$(saves)" == "$n0" && "$(jq -c .sidebar.panels "$CFG")" == "$before" ]] || fail "a drag cut short by closing changed the layout"
q sidebarRight open >/dev/null
until_ok "no drag after the close" lj right '.dragging == ""'
echo "ok: a drop outside any target, or a sidebar closing mid-drag, changes nothing and leaves no drag"
# Esc ends edit mode, then nothing redraws.
until_ok "still editing" lj right '.editing'
WAYLAND_DISPLAY=wayland-rig wtype -s 400 -k Shift_L -k Escape
until_ok "Esc ends edit mode" lj right '.editing | not'
# (The controls sidebar redraws while open even before this work, so idle is measured closed. The
# base shell already draws an odd frame every ~2 s once closed (seen on 36fc53c too); a leaked
# animation is ~60/s, so up to 2 in 3 s counts as idle.)
q sidebarLeft close >/dev/null; q sidebarRight close >/dev/null
sleep 2
idle=-1; for _ in 1 2; do t0=$EPOCHREALTIME; sleep 3; idle=$(frames_since "$t0"); (( idle <= 2 )) && break; done
(( idle >= 0 && idle <= 2 )) || fail "$idle frames in 3 s idle after edit mode"
echo "ok: Esc ends edit mode; idle after ($idle frames in 3 s, sidebars closed)"

# ── 3. Both sidebars on one edge: the menu moves a panel across ──
q sidebarLeft close >/dev/null; q sidebarRight close >/dev/null
cfg set sidebar.leftSide '"right"' >/dev/null
sleep 0.5
# Informational: the controls sidebar open, then in edit mode, each still for 3 s (its System info gauges animate either way).
q sidebarRight open >/dev/null; sleep 2; t0=$EPOCHREALTIME; sleep 3; fo=$(frames_since "$t0"); q sidebarRight close >/dev/null; sleep 1
q sidebarRight arrange >/dev/null
until_ok "same edge: only the controls sidebar opens" bash -c "qs ipc --pid $QS call sidebarRight layout | jq -e .editing && qs ipc --pid $QS call sidebarLeft status | jq -e '.open | not'"
until_ok "right shown" lj right '.loaded | length > 0'
sleep 1.5; t0=$EPOCHREALTIME; sleep 3; echo "info: the controls sidebar still for 3 s: $fo frames open, $(frames_since "$t0") frames in edit mode"
moved=$(jl right '.loaded[0].id')
read -r mx my < <(ctr right '.loaded[0].menu')
click "$mx" "$my"
until_ok "the panel menu opens" lj right '.menu != null'
read -r ix iy < <(jq -r --argjson dy "$DY" --argjson dx "$DX" '.menu[] | select(.label == "Move to the other sidebar") | .rect | "\((.[0] + .[2] / 2 + $dx) | floor) \((.[1] + .[3] / 2 + $dy) | floor)"' <<<"$(lay right)")
n0=$(saves)
click "$ix" "$iy"
until_ok "Move to the other sidebar" bash -c "jq -e '[.sidebar.panels.left.tabs[].panels[]] | index($moved) != null' '$CFG'"
sleep 0.6; [[ "$(saves)" == $((n0 + 1)) ]] || fail "menu move: $(( $(saves) - n0 )) writes"
echo "ok: both on one edge, \"Move to the other sidebar\" moves $moved without dragging"
q sidebarRight close >/dev/null
cfg set sidebar.leftSide '"left"' >/dev/null
stop_shell

# ── 4. Resizing ──
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true}}'
until_ok "migrated" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
q sidebarRight arrange >/dev/null
until_ok "arranging" lj right '.editing and .widthHandle != null and (.loaded | length) > 3'
sleep 1
serials() { jl right '[.loaded[] | [.id, .serial]]'; }
s0=$(serials)
# slow_frames <t0> <t1>: frames that took over 50 ms between the two marks, and the slowest
slow_frames() { awk -v a="$1" -v b="$2" '$1 > a && $1 < b && /frame rendered in/ { match($0, /frame rendered in [0-9]+/); v = substr($0, RSTART + 18, RLENGTH - 18) + 0; n++; if (v > 50) s++; if (v > m) m = v } END { printf "%d %d %d\n", s + 0, n + 0, m + 0 }' "$RIG/qs.log"; }
# The width handle on the controls sidebar's inner (left) edge: 460 -> 580, live while held.
clip_start panel-resize
read -r wx wy < <(ctr right '.widthHandle')
n0=$(grep -c 'sidebar.rightWidth\|\[sidebar\]' "$RIG/qs.log" || true)
t0=$EPOCHREALTIME
pm move "$wx" "$wy"; sleep 0.15; pm down
for i in $(seq 1 24); do pm move $((wx - i * 5)) "$wy"; sleep 0.03; done
lj right '.width > 540 and .widthClass == "wide"' >/dev/null || fail "the width doesn't follow the handle while held ($(jl right '[.width, .widthClass]'))"
[[ "$(jq -r '.sidebar.rightWidth // 460' "$CFG")" == 460 ]] || fail "the width was written before the release"
pm up; t1=$EPOCHREALTIME; sleep 0.8
until_ok "rightWidth written" bash -c "jq -e '.sidebar.rightWidth >= 570 and .sidebar.rightWidth <= 590' '$CFG'"
[[ "$(serials)" == "$s0" ]] || fail "resizing re-created panels: $s0 -> $(serials)"
read -r slow nfr worst < <(slow_frames "$t0" "$t1")
(( nfr > 5 )) || fail "too few frames while resizing ($nfr): not live?"
(( slow <= 2 )) || [[ -n "${CLIP:-}" ]] || fail "$slow of $nfr frames over 50 ms while resizing (slowest $worst ms)"
echo "ok: the width handle resizes live ($nfr frames, $slow over 50 ms, slowest $worst ms), wide class, panels kept, written on release"
shot resize-wide
# Narrow, past the minimum: clamped to 320, compact.
read -r wx wy < <(ctr right '.widthHandle')
drag "$wx" "$wy" $((wx + 400)) "$wy"
until_ok "clamped to 320" bash -c "jq -e '.sidebar.rightWidth == 320' '$CFG'"
until_ok "compact class" lj right '.width < 380 and .widthClass == "compact"'
[[ "$(serials)" == "$s0" ]] || fail "narrowing re-created panels"
echo "ok: narrowing clamps at 320 and switches to the compact layouts"
clip_stop
shot resize-compact
read -r wx wy < <(ctr right '.widthHandle')
drag "$wx" "$wy" $((wx - 140)) "$wy"
until_ok "back to regular" lj right '.widthClass == "regular"'
pan0=$(jq -c .sidebar.panels "$CFG")
# A panel's bottom handle: quick toggles taller, then past its minimum.
read -r hx hy < <(ctr right '.loaded[] | select(.id == "quickToggles") | .size')
h0=$(jl right '.loaded[] | select(.id == "quickToggles") | .rect[3] - .inset')  # the panel's own height: the slot is taller by the grip-bar inset
drag "$hx" "$hy" "$hx" $((hy + 60))
until_ok "quickToggles height written" bash -c "jq -e '.sidebar.panelSizes.quickToggles >= $((h0 + 50)) and .sidebar.panelSizes.quickToggles <= $((h0 + 70))' '$CFG'"
until_ok "quickToggles shown at its new height" lj right ".loaded[] | select(.id == \"quickToggles\") | .rect[3] - .inset >= $((h0 + 50))"
read -r hx hy < <(ctr right '.loaded[] | select(.id == "quickToggles") | .size')
drag "$hx" "$hy" "$hx" $((hy - 400))
until_ok "quickToggles clamped to 60" bash -c "jq -e '.sidebar.panelSizes.quickToggles == 60' '$CFG'"
[[ "$(jq -c .sidebar.panels "$CFG")" == "$pan0" ]] || fail "resizing a panel changed the layout"
[[ "$(serials)" == "$s0" ]] || fail "a panel resize re-created panels"
# A stored size out of range is clamped when shown.
cfg set sidebar.panelSizes '{"quickToggles":60,"calendar":5000}' >/dev/null
until_ok "calendar clamped to 420" lj right '.loaded[] | select(.id == "calendar") | .rect[3] - .inset == 420'
echo "ok: a panel's bottom handle sets its height within its limits; a stored size out of range is clamped"
q sidebarRight close >/dev/null; q sidebarLeft close >/dev/null
# Settings -> Sidebars: the same model as a list.
q settings reveal sidebar.panels >/dev/null
until_ok "Settings opens on Sidebars" bash -c "qs ipc --pid $QS call settings status | jq -e '.open and .page == \"Sidebars\"'"
sleep 2.5
shot settings-panels
q settings close >/dev/null 2>&1 || true
stop_shell

# ── 5. Review round 1: a drop whose target closed, popouts, clicks, a destroyed source, widths ──
start_shell '{"onboarding":{"seen":true},"background":{"hooks":[]},"sidebar":{"instantOpen":true},"bar":{"style":"classic"}}'
until_ok "migrated" bash -c "jq -e '.sidebar.panels.known | length > 0' '$CFG'"
sleep 5   # the classic bar loads after the shell answers; its zone moves the sidebars' windows
q sidebarRight open >/dev/null; until_ok "right built" lj right '.loaded | length > 3'
sleep 1
calibrate
q sidebarRight close >/dev/null; sleep 0.5
# A bar popout open when arranging starts closes.
pm move 1065 20; until_ok "the battery popout opens on hover" lj right '.popouts == 1'
q sidebarRight arrange >/dev/null
until_ok "arranging closes the popout" lj right '.editing and .popouts == 0'
until_ok "left shown" lj left '.loaded | length > 0'
sleep 0.5
# ... and one opened while arranging closes when a drag starts.
pm move 600 300; sleep 0.4; pm move 1065 20
until_ok "the popout opens over the controls sidebar" lj right '.popouts == 1'
read -r gx gy < <(ctr left '.loaded[0].grip')
pm move "$gx" "$gy"; sleep 0.1; pm down; pm move $((gx + 20)) "$gy"; pm move $((gx + 60)) "$gy"; sleep 0.3
lj right '.dragging == "ai" and .popouts == 0' >/dev/null || fail "a drag didn't close the popout ($(jl right '[.dragging, .popouts]'))"
pm move 640 500; pm up; sleep 0.5
echo "ok: bar popouts close when arranging starts and when a drag starts"
# The target sidebar closes while the pointer rests over it: releasing writes nothing.
before=$(jq -c .sidebar.panels "$CFG"); n0=$(saves)
read -r gx gy < <(ctr right '.loaded[0].grip')
read -r tx ty < <(ctr left '.loaded[0].rect')
pm move "$gx" "$gy"; sleep 0.1; pm down
for i in 1 2 3 4 5 6 7 8; do pm move $(( gx + (tx - gx) * i / 8 )) $(( gy + (ty - gy) * i / 8 )); sleep 0.04; done
sleep 0.2
lj right '.target.side == "left"' >/dev/null || fail "no target over the left sidebar ($(jl right .target))"
q sidebarLeft close >/dev/null; sleep 0.4
pm up; sleep 0.8
[[ "$(saves)" == "$n0" && "$(jq -c .sidebar.panels "$CFG")" == "$before" ]] || fail "a drop into a sidebar that had closed moved the panel"
lj right '.dragging == ""' >/dev/null || fail "drag left behind after the target closed"
echo "ok: the target sidebar closing before the release: nothing moves, nothing is written"
# A click on a size handle (no drag) sets no height.
s0=$(jq -c '.sidebar.panelSizes // {}' "$CFG")
read -r hx hy < <(ctr right '.loaded[] | select(.id == "quickToggles") | .size')
click "$hx" "$hy"; sleep 0.6
[[ "$(jq -c '.sidebar.panelSizes // {}' "$CFG")" == "$s0" ]] || fail "a click on a size handle wrote a height"
# The source panel destroyed mid-drag (its place changed under it): no drag left behind.
read -r gx gy < <(ctr right '.loaded[1].grip')
pm move "$gx" "$gy"; sleep 0.1; pm down; pm move "$gx" $((gy + 20)); pm move "$gx" $((gy + 50)); sleep 0.2
lj right '.dragging != ""' >/dev/null || fail "the drag didn't start"
id=$(jl right '.dragging' | tr -d '"')
cfg set sidebar.panels "$(jq -c --arg id "$id" '.sidebar.panels | .right.tabs |= map(.panels -= [$id]) | .shelf += [$id]' "$CFG")" >/dev/null
until_ok "a destroyed source ends the drag" lj right '.dragging == ""'
pm up; sleep 0.3
echo "ok: a click on a size handle sets nothing; a panel destroyed mid-drag leaves no drag"
# Opposite edges, both open: widths capped at half the screen, the two never overlap; the saved
# widths stay as they are, also with Settings open on that card; one sidebar alone uses its own.
cfg set sidebar.leftWidth 640 >/dev/null; cfg set sidebar.rightWidth 640 >/dev/null
q sidebarLeft open >/dev/null; q sidebarRight open >/dev/null
until_ok "capped widths" bash -c "l=\$(qs ipc --pid $QS call sidebarLeft status); r=\$(qs ipc --pid $QS call sidebarRight status); jq -en --argjson l \"\$l\" --argjson r \"\$r\" '\$l.open and \$r.open and \$l.x >= 0 and \$l.w < 640 and (\$l.x + \$l.w) <= \$r.x'"
echo "ok: on opposite edges both at 640 are capped and don't overlap ($(q sidebarLeft status | jq -c '[.x,.w]') / $(q sidebarRight status | jq -c '[.x,.w]'))"
q settings reveal sidebar.panels >/dev/null
until_ok "Settings on Sidebars" bash -c "qs ipc --pid $QS call settings status | jq -e '.open and .page == \"Sidebars\"'"
sleep 2.5
[[ "$(jq -c '[.sidebar.leftWidth, .sidebar.rightWidth]' "$CFG")" == "[640,640]" ]] || fail "Settings wrote the capped width: $(jq -c '[.sidebar.leftWidth, .sidebar.rightWidth]' "$CFG")"
q settings close >/dev/null
q sidebarRight close >/dev/null
until_ok "a lone sidebar uses its saved 640" lj left '.width == 640'
until_ok "and its body is 640 wide" bash -c "qs ipc --pid $QS call sidebarLeft status | jq -e '.open and .w == 640'"
[[ "$(jq -c '[.sidebar.leftWidth, .sidebar.rightWidth]' "$CFG")" == "[640,640]" ]] || fail "saved widths changed: $(jq -c '[.sidebar.leftWidth, .sidebar.rightWidth]' "$CFG")"
echo "ok: the cap is only while both are open; Settings leaves the saved widths alone; a lone sidebar is 640"
q sidebarRight close >/dev/null; q sidebarLeft close >/dev/null
stop_shell

echo PASS

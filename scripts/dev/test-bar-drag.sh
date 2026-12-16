#!/usr/bin/env bash
# Rig test for dragging bar content in place (BarDrag): a headless sway with its own shell, XDG
# dirs, D-Bus session and HOME, no anod; a real pointer on the rig's seat (scripts/dev/fixtures/
# rig-pointer.c given moves and presses on a FIFO, never ydotool).
# Checks, on the full form, the islands (pill) form and a vertical bar: a plain click still reaches
# the module; a module dragged into another group lands at the caret; into a gap, a new group
# there; a group dragged by the space between its modules moves whole; a drop off the bar, or with
# a popout open, writes nothing and leaves no drag; a drag closes the bar's popouts; one write per
# drop; edit mode shows a width handle on the window title that resizes it live within its limits
# and writes once on release (a click on it writes nothing); a handle on every group sets its
# length (live, once on release, clamped to 60 % of the bar, content centred, double-click resets);
# on a vertical bar both set heights.
# Run: bash scripts/dev/test-bar-drag.sh   (RIG=<dir> keeps the rig's files and logs there)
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
REC=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $REC $QS $WIN $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $REC $QS $WIN $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; grep -v "frame rendered\|polishAndSync\|time in renderer\|syncAndRender\|^[0-9.]* *$" "$RIG/qs.log" 2>/dev/null | tail -n 30; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"
# A window with a long title, so the window title module shows (and its width cap matters).
TITLE="Rig window $(printf 'with a very long title %.0s' $(seq 40))"
foot -T "$TITLE" sh -c 'sleep 1000' >/dev/null 2>&1 &
WIN=$!

stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
start_shell() { # start_shell <config json>
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q bar layout >/dev/null 2>&1 && break; sleep 0.1; done
    q bar layout >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
stop_shell() {
    if grep -E "modules/bar/" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined' | grep -v 'Cannot open: file'; then fail "QML warnings above"; fi
    kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
lay() { local l; l=$(q bar layout 2>/dev/null) || l='[]'; jq -c '.[0] // {}' <<<"$l" 2>/dev/null || echo '{}'; }
lj() { jq -e "$1" <<<"$(lay)"; }
until_ok() { local what=$1; shift; for _ in $(seq 160); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done
    fail "$what (layout: $(lay | head -c 900))"; }
saves() { grep -c '\[bar\] groups saved' "$RIG/qs.log" || true; }
wsaves() { grep -c '\[bar\] width saved' "$RIG/qs.log" || true; }
groups() { jq -c '.bars[0].groups | map({(.id): [.zone, .modules]}) | add' "$CFG"; }
# CLIP=1: clip_start <name> / clip_stop record the rig screen to $RIG/<name>.mp4 (wf-recorder, SIGINT to finish it).
clip_start() { [[ -z "${CLIP:-}" ]] || { WAYLAND_DISPLAY=wayland-rig setsid wf-recorder -D -f "$RIG/$1.mp4" >"$RIG/rec.log" 2>&1 & REC=$!; sleep 1; }; }
clip_stop() { [[ -z "${CLIP:-}" || -z "$REC" ]] || { kill -INT "$REC"; for _ in $(seq 50); do kill -0 "$REC" 2>/dev/null || break; sleep 0.1; done; REC=""; }; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.6; grim "$RIG/$1.png"; }; }
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1280 800" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
# drag <x0> <y0> <x1> <y1>: press, move there in steps, release.
drag() { local i; pm move "$1" "$2"; sleep 0.15; pm down; sleep 0.1
    for i in 1 2 3 4 5 6 7 8; do pm move $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.04; done
    sleep 0.15; echo "drag $*: $(lay | jq -c '[.dragging, .target, .ghost]')" >> "$RIG/drag.log"
    [[ -z "${SHOTS:-}" ]] || grim "$RIG/drag-$(wc -l < "$RIG/drag.log").png"
    pm up; sleep 0.4; }
click() { pm move "$1" "$2"; sleep 0.15; pm down; pm up; sleep 0.3; }
# Rects are in the bar window's coordinates; DX/DY (from a hover) make them the seat's.
DX=0 DY=0
pt() { # pt <jq giving [x,y,w,h]> [fx] [fy]: a point inside it (fractions, default the centre)
    until_ok "has $1" lj "$1 != null"
    jq -r --argjson dx "$DX" --argjson dy "$DY" --argjson fx "${2:-0.5}" --argjson fy "${3:-0.5}" \
        "$1 | \"\\((.[0] + .[2] * \$fx + \$dx) | floor) \\((.[1] + .[3] * \$fy + \$dy) | floor)\"" <<<"$(lay)"; }
mod() { echo ".groups[].modules[] | select(.id == \"$1\") | .rect"; }
grp() { echo ".groups[] | select(.id == \"$1\") | .rect"; }
calibrate() { local cx cy hx hy; DX=0 DY=0
    read -r cx cy < <(pt "$(mod clock)")
    pm move "$cx" "$cy"; sleep 0.3; pm move $((cx + 1)) "$cy"; sleep 0.3
    until_ok "hover seen" lj '.hover != null'
    read -r hx hy < <(jq -r '.hover | "\(.[0]) \(.[1])"' <<<"$(lay)")
    DX=$(( cx + 1 - hx )); DY=$(( cy - hy ))
    pm move 640 600; sleep 0.2
    echo "  (pointer offset $DX,$DY)"
}
# expect_drop <what> <jq test on the file's groups> <drag args…>: one write, the change, no drag left.
expect_drop() { local what=$1 test=$2; shift 2; local n0; n0=$(saves)
    drag "$@"
    until_ok "$what: saved" bash -c "[[ \$(grep -c '\[bar\] groups saved' '$RIG/qs.log') -gt $n0 ]]"
    sleep 0.6
    [[ "$(saves)" == $((n0 + 1)) ]] || fail "$what: $(( $(saves) - n0 )) writes for one drop"
    jq -e ".bars[0].groups | $test" "$CFG" >/dev/null || fail "$what: groups are $(groups)"
    until_ok "$what: no drag left behind" lj '.dragging == ""'
    until_ok "$what: the bar shows it" bash -c "[[ \"\$(jq -c '[.bars[0].groups[] | select(.modules | length > 0) | .id] | sort' '$CFG')\" == \"\$(qs ipc --pid $QS call bar layout | jq -c '[.[0].groups[].id] | sort')\" ]]"
    sleep 0.8   # the springs settle
}
# expect_none <what> <drag args…>: nothing written, nothing moved, no drag left.
expect_none() { local what=$1; shift; local n0 g0; n0=$(saves); g0=$(groups)
    drag "$@"; sleep 0.6
    [[ "$(saves)" == "$n0" && "$(groups)" == "$g0" ]] || fail "$what changed the groups: $(groups)"
    lj '.dragging == "" and .target == null' >/dev/null || fail "$what left a drag behind"
}

conf() { # conf <form> <edge>
    jq -nc --arg form "$1" --arg edge "$2" '{onboarding: {seen: true}, background: {hooks: []}, bar: {style: "classic"},
        bars: [{edge: $edge, form: $form, groups: [
            {id: "s", zone: "start", modules: ["sidebarButton", "activeWindow"], attached: true},
            {id: "c", zone: "center", modules: ["workspaces"], attached: true},
            {id: "e", zone: "end", modules: ["clock", "network", "bluetooth"], attached: true}]}]}'; }
ready() { until_ok "bar laid out" lj '.ready and (.groups | length) == 3 and ([.groups[].modules[].id] | index("activeWindow")) != null'; sleep 1; }

# ── 1. Full form ──
start_shell "$(conf full top)"
ready
calibrate
shot full-before
# A plain click still reaches the module (the sidebar button opens its sidebar).
click $(pt "$(mod sidebarButton)")
until_ok "a click on the sidebar button opens the left sidebar" bash -c "qs ipc --pid $QS call sidebarLeft status | jq -e .open"
q sidebarLeft close >/dev/null; sleep 0.5
[[ "$(saves)" == 0 ]] || fail "a click wrote the groups"
echo "ok: a plain click still reaches the module, nothing written"
clip_start bar-drag
# A module into another group at the caret: the clock between the sidebar button and the title.
read -r fx fy < <(pt "$(mod clock)")
read -r tx ty < <(pt "$(mod activeWindow)" 0.05)
expect_drop "clock into the start group" '(.[] | select(.id == "s") | .modules) == ["sidebarButton","clock","activeWindow"] and (.[] | select(.id == "e") | .modules) == ["network","bluetooth"]' "$fx" "$fy" "$tx" "$ty"
tail -1 "$RIG/drag.log" | grep -q '"clock",{"kind":"merge".*},true\]' || fail "no ghost picture while dragging: $(tail -1 "$RIG/drag.log")"
echo "ok: a module dragged into another group lands at the caret: $(groups)"
# Into a gap: the network module between the start and centre groups → a new start group there.
read -r fx fy < <(pt "$(mod network)")
read -r sx sy < <(pt "$(grp s)" 1)
expect_drop "network into a gap" 'length == 4 and (map(.id) | index("group1")) == 1 and (.[1].zone == "start") and .[1].modules == ["network"]' "$fx" "$fy" $((sx + 30)) "$sy"
echo "ok: a module dropped in a gap makes a new group there: $(groups)"
# A whole group, pressed between its modules: the start group to the bar's end.
read -r ax ay < <(pt "$(mod sidebarButton)" 1)
read -r bx by < <(pt "$(mod clock)" 0)
gx=$(( (ax + bx) / 2 ))
until_ok "space between modules" test $(( bx - ax )) -ge 2
expect_drop "the start group to the end" '(.[-1].id == "s") and (.[-1].zone == "end") and (.[-1].modules == ["sidebarButton","clock","activeWindow"])' "$gx" "$ay" 1270 "$ay"
echo "ok: a group dragged by the space between its modules moves whole: $(groups)"
clip_stop
shot full-after
# Off the bar: nothing.
read -r fx fy < <(pt "$(mod bluetooth)")
expect_none "a drop off the bar" "$fx" "$fy" 640 400
echo "ok: a drop off the bar writes nothing and leaves no drag"
# A popout open when a drag starts closes; one open at the release means nothing is written.
read -r cx cy < <(pt "$(mod clock)")
pm move "$cx" "$cy"; sleep 0.2; pm move $((cx + 1)) "$cy"
until_ok "the clock's popout opens on hover" lj '.popouts > 0'
read -r fx fy < <(pt "$(mod bluetooth)")
read -r nx ny < <(pt "$(mod network)")
n0=$(saves); g0=$(groups)
pm move "$fx" "$fy"; sleep 0.2; pm down; pm move $((fx - 20)) "$fy"; pm move $((fx - 40)) "$fy"; sleep 0.3
lj '.dragging == "bluetooth" and .popouts == 0' >/dev/null || fail "a drag didn't close the popout ($(lay | jq -c '[.dragging, .popouts]'))"
pm move "$nx" "$ny"; sleep 0.3
lj '.target.kind == "merge"' >/dev/null || fail "no target over the network group ($(lay | jq -c .target))"
# Resting over the clock: its popout doesn't open under the drag, and the drop is written once.
pm move "$cx" "$cy"; sleep 1
lj '.popouts == 0' >/dev/null || fail "a popout opened under the drag ($(lay | jq .popouts))"
pm up; sleep 0.6
lj '.dragging == ""' >/dev/null || fail "drag left behind"
[[ "$(saves)" == $((n0 + 1)) ]] || fail "the drop wrote $(( $(saves) - n0 )) times"
pm move 640 600; sleep 0.4
read -r cx cy < <(pt "$(mod clock)")
pm move "$cx" "$cy"; sleep 0.2; pm move $((cx + 1)) "$cy"
until_ok "popouts open on hover again after the drag" lj '.popouts > 0'
pm move 640 600
echo "ok: a drag closes the bar's popouts and none opens under it; the drop writes once"
stop_shell

# ── 2. Edit mode: the window title's width handle ──
start_shell "$(conf full top)"
ready
calibrate
lj '[.groups[].modules[] | .handle] | all(. == null)' >/dev/null || fail "width handles shown outside edit mode"
q bar edit >/dev/null
until_ok "edit mode shows the title's handle" lj "$(mod activeWindow | sed 's/.rect$/.handle/') != null"
lj '[.groups[].modules[] | select(.id != "activeWindow") | .handle] | all(. == null)' >/dev/null || fail "a module without a width option has a handle"
w0=$(lay | jq '.groups[].modules[] | select(.id == "activeWindow") | .rect[2]')
read -r hx hy < <(pt '.groups[].modules[] | select(.id == "activeWindow") | .handle')
click "$hx" "$hy"; sleep 0.5
[[ "$(wsaves)" == 0 ]] || fail "a click on the handle wrote a width"
# On and idle (handles shown): no frames.
sleep 1.5; t0=$EPOCHREALTIME; sleep 3; n=$(awk -v t="$t0" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log")
(( n <= 2 )) || fail "$n frames in 3 s in edit mode, idle"
echo "ok: edit mode on and idle, $n frames in 3 s"
# Narrower by 100 px, live while held, written once on release.
pm move "$hx" "$hy"; sleep 0.15; pm down
for i in $(seq 1 10); do pm move $((hx - i * 10)) "$hy"; sleep 0.04; done
sleep 0.3
w1=$(lay | jq '.groups[].modules[] | select(.id == "activeWindow") | .rect[2]')
(( w1 <= w0 - 80 )) || fail "the title doesn't follow the handle while held ($w0 -> $w1)"
[[ "$(jq '.bars[0].moduleWidths // {} | length' "$CFG")" == 0 ]] || fail "a width was written before the release"
pm up; sleep 0.6
until_ok "width written once" bash -c "jq -e '.bars[0].moduleWidths.activeWindow >= 190 and .bars[0].moduleWidths.activeWindow <= 210' '$CFG'"
[[ "$(wsaves)" == 1 ]] || fail "$(wsaves) width writes for one resize"
echo "ok: the title's handle resizes it live ($w0 -> $w1 px) and writes once on release"
# Past its limits: clamped.
read -r hx hy < <(pt '.groups[].modules[] | select(.id == "activeWindow") | .handle')
drag "$hx" "$hy" 5 "$hy"
until_ok "clamped to its minimum" bash -c "jq -e '.bars[0].moduleWidths.activeWindow == 80' '$CFG'"
read -r hx hy < <(pt '.groups[].modules[] | select(.id == "activeWindow") | .handle')
drag "$hx" "$hy" $((hx + 700)) "$hy"
until_ok "clamped to its maximum" bash -c "jq -e '.bars[0].moduleWidths.activeWindow == 600' '$CFG'"
# At its maximum the title would run under the centre group: it gives way, a spacing short of it.
until_ok "the title stops short of the centre group" lj '(.groups[] | select(.id == "c") | .rect[0]) as $c | (.groups[].modules[] | select(.id == "activeWindow") | .rect[0] + .rect[2]) <= $c - 8 and (.groups[].modules[] | select(.id == "activeWindow") | .rect[2]) > 450'
[[ "$(saves)" == 0 ]] || fail "resizing moved groups"
q bar done >/dev/null
until_ok "done hides the handles" lj '[.groups[].modules[] | .handle] | all(. == null)'
echo "ok: the width clamps to its limits (80-600); done hides the handles"
stop_shell

# ── 2b. Edit mode: group lengths (horizontal) ──
ghandle() { echo ".groups[] | select(.id == \"$1\") | .handle"; }
gfield() { lay | jq ".groups[] | select(.id == \"$1\") | .$2"; }
lsaves() { grep -c '\[bar\] length saved' "$RIG/qs.log" || true; }
start_shell "$(conf full top)"
ready
calibrate
lj '[.groups[].handle] | all(. == null)' >/dev/null || fail "group handles shown outside edit mode"
q bar edit >/dev/null
until_ok "edit mode shows a handle on every group" lj '[.groups[].handle] | all(. != null)'
n0=$(gfield e natural)
read -r hx hy < <(pt "$(ghandle e)")
# The end group grows towards the centre: its handle is on its start side.
(( hx < $(lay | jq '.groups[] | select(.id == "e") | .rect[0]') )) || fail "the end group's handle isn't on its inner edge"
pm move "$hx" "$hy"; sleep 0.15; pm down
for i in $(seq 1 10); do pm move $((hx - i * 12)) "$hy"; sleep 0.04; done
sleep 0.3
l1=$(gfield e len)
(( l1 >= n0 + 100 )) || fail "the end group doesn't follow its handle while held ($n0 -> $l1)"
[[ "$(lsaves)" == 0 ]] || fail "a length was written before the release"
pm up; sleep 0.6
until_ok "length written once" bash -c "jq -e '(.bars[0].groups[] | select(.id == \"e\") | .length) >= $n0 + 110' '$CFG'"
[[ "$(lsaves)" == 1 ]] || fail "$(lsaves) length writes for one resize"
# Its modules stay centred in it, its body follows.
until_ok "modules centred in the longer group" lj '(.groups[] | select(.id == "e")) as $g | ([$g.modules[].rect | .[0]] | min) as $a | ([$g.modules[].rect | .[0] + .[2]] | max) as $b | (($a + $b) / 2 - ($g.rect[0] + $g.rect[2] / 2) | fabs) <= 3'
echo "ok: the end group's handle lengthens it live ($n0 -> $l1 px), writes once, content centred"
shot group-length-h
# Past 60 % of the bar: clamped.
read -r hx hy < <(pt "$(ghandle s)")
drag "$hx" "$hy" 1270 "$hy"
until_ok "clamped to 60 % of the bar" bash -c "jq -e '(.bars[0].groups[] | select(.id == \"s\") | .length) == 768' '$CFG'"
until_ok "the long start group stops short of the centre" lj '(.groups[] | select(.id == "c") | .rect[0]) as $c | (.groups[] | select(.id == "s") | .rect[0] + .rect[2]) <= $c'
echo "ok: a group's length clamps to 60 % of the bar and still gives way to the centre"
# A double-click on the handle drops the length.
read -r hx hy < <(pt "$(ghandle e)")
pm move "$hx" "$hy"; sleep 0.15; pm down; pm up; pm down; pm up; sleep 0.6
until_ok "double-click resets" bash -c "jq -e '(.bars[0].groups[] | select(.id == \"e\") | has(\"length\")) | not' '$CFG'"
until_ok "back to its content" lj "(.groups[] | select(.id == \"e\") | .len) <= $n0 + 1"
[[ "$(saves)" == 0 ]] || fail "resizing moved groups"
echo "ok: a double-click on a group's handle resets its length"
q bar done >/dev/null
until_ok "done hides the group handles" lj '[.groups[].handle] | all(. == null)'
stop_shell

# ── 2c. Edit mode on a vertical bar: the title's height and a group's ──
start_shell "$(conf full left)"
until_ok "vertical bar laid out" lj '.ready and .edge == "left" and (.groups | length) == 3'
sleep 1
calibrate
q bar edit >/dev/null
until_ok "vertical: the title's handle" lj "$(mod activeWindow | sed 's/.rect$/.handle/') != null"
h0=$(lay | jq '.groups[].modules[] | select(.id == "activeWindow") | .rect[3]')
(( h0 >= 155 && h0 <= 165 )) || fail "vertical title isn't its default 160 px long in edit mode ($h0)"
read -r hx hy < <(pt '.groups[].modules[] | select(.id == "activeWindow") | .handle')
drag "$hx" "$hy" "$hx" $((hy + 80))
until_ok "vertical: height written" bash -c "jq -e '.bars[0].moduleWidths.activeWindow >= 230 and .bars[0].moduleWidths.activeWindow <= 250' '$CFG'"
until_ok "vertical: the title is taller" lj '(.groups[].modules[] | select(.id == "activeWindow") | .rect[3]) >= 225'
echo "ok: vertical: the title's handle sets its height ($h0 -> $(jq '.bars[0].moduleWidths.activeWindow' "$CFG") px)"
n0=$(gfield e natural)
read -r hx hy < <(pt "$(ghandle e)")
drag "$hx" "$hy" "$hx" $((hy - 100))
until_ok "vertical: group length written" bash -c "jq -e '(.bars[0].groups[] | select(.id == \"e\") | .length) >= $n0 + 90' '$CFG'"
until_ok "vertical: the end group is taller" lj "(.groups[] | select(.id == \"e\") | .rect[3]) >= $n0 + 90"
echo "ok: vertical: a group's handle sets its height ($n0 -> $(gfield e len) px)"
shot group-length-v
[[ "$(saves)" == 0 ]] || fail "resizing moved groups"
stop_shell

# ── 3. Islands (the pill form) ──
start_shell "$(conf islands top)"
ready
calibrate
read -r fx fy < <(pt "$(mod network)")
read -r tx ty < <(pt "$(mod sidebarButton)" 0.1)
expect_drop "islands: network into the start island" '(.[] | select(.id == "s") | .modules) == ["network","sidebarButton","activeWindow"]' "$fx" "$fy" "$tx" "$ty"
read -r fx fy < <(pt "$(mod clock)")
read -r cx cy < <(pt "$(grp c)" 0)
expect_drop "islands: clock into the gap before the centre" 'length == 4 and (.[] | select(.id == "group1") | .zone) == "center" and (map(.id) | index("group1")) < (map(.id) | index("c"))' "$fx" "$fy" $((cx - 25)) "$cy"
read -r fx fy < <(pt "$(mod bluetooth)")
expect_none "islands: a drop below the bar" "$fx" "$fy" "$fx" 300
echo "ok: islands: a module into another island, a new island at a gap, nothing off the bar: $(groups)"
shot islands-after
stop_shell

# ── 4. A vertical bar (left edge) ──
start_shell "$(conf full left)"
until_ok "vertical bar laid out" lj '.ready and .edge == "left" and (.groups | length) == 3'
sleep 1
calibrate
read -r fx fy < <(pt "$(mod clock)")
read -r tx ty < <(pt "$(mod sidebarButton)" 0.5 0.1)
expect_drop "vertical: clock into the start group" '(.[] | select(.id == "s") | .modules) == ["clock","sidebarButton","activeWindow"]' "$fx" "$fy" "$tx" "$ty"
read -r fx fy < <(pt "$(mod network)")
read -r sx sy < <(pt "$(grp s)" 0.5 1)
expect_drop "vertical: network into a gap" 'length == 4 and .[1].id == "group1" and .[1].zone == "start" and .[1].modules == ["network"]' "$fx" "$fy" "$sx" $((sy + 30))
read -r fx fy < <(pt "$(mod bluetooth)")
expect_none "vertical: a drop off the bar" "$fx" "$fy" 600 "$fy"
echo "ok: vertical bar: into a group, into a gap, nothing off the bar: $(groups)"
shot vertical-after
stop_shell

echo PASS

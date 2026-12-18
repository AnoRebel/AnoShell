#!/usr/bin/env bash
# Rig test for clipboard copy times (services/Cliphist.qml, services/clipTimes.js,
# modules/clipboard/ClipboardManager.qml). A headless sway with its own shell, XDG dirs (so its own
# cliphist database and clipboard-times.json), HOME and D-Bus session; nothing of yours is read.
#   1. Entries stored before the times file exists get no time (0); one copied after is stamped.
#   2. A seeded times file (yesterday, three days ago, last month, an id no longer listed): the
#      gone id is pruned, the rest keep their times.
#   3. Shots: $RIG/clipboard.png (All), $RIG/clipboard-today.png (the Today chip clicked),
#      $RIG/clipboard-moved.png (the card dragged by its grip, 360 px left and 160 down).
# Run: bash scripts/dev/test-clipboard-times.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session -- bash "$0" "$@"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
[[ -f "$RIG/wall.png" ]] || magick -size 1920x1080 -seed 7 plasma:"#2b4a6f"-"#c98a5a" -blur 0x18 "$RIG/wall.png"
printf '{"onboarding":{"seen":true},"background":{"wallpaperPath":"%s"}}\n' "$RIG/wall.png" > "$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\nseat seat0 fallback true\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK
TIMES="$RIG/state/anoshell/clipboard-times.json"
DB="$RIG/cache/cliphist/db"
clip() { cliphist -db-path "$DB" "$@"; }
rm -f "$DB" "$TIMES"

SWAY="" QS=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS ${PTR:-} $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS ${PTR:-} $SWAY; }
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
export SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1)
[[ -S "$SWAYSOCK" ]] || fail "no sway ipc socket"

start_shell() {
    : > "$RIG/qs.log"
    setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
    QS=$!
    for _ in $(seq 200); do qs ipc --pid "$QS" call clipboard close >/dev/null 2>&1 && return 0; sleep 0.1; done
    fail "the shell didn't answer IPC"
}
stop_shell() { kill "$QS" 2>/dev/null || true; reap_pids "$QS"; QS=""; }
ipc() { qs ipc --pid "$QS" call "$@"; }
wait_times() { # wait_times <jq test>
    for _ in $(seq 60); do [[ -f "$TIMES" ]] && jq -e "$1" "$TIMES" >/dev/null 2>&1 && return 0; sleep 0.1; done
    echo "times: $(cat "$TIMES" 2>/dev/null)"; return 1
}
id_of() { clip list | awk -F'\t' -v t="$1" '$2 == t { print $1; exit }'; }

# 1. Before the times file: no time. After: stamped.
printf 'An old note from before\n' | clip store
printf 'https://example.org/older-link\n' | clip store
start_shell
ipc cliphistService update >/dev/null
OLD=$(id_of 'An old note from before')
wait_times "has(\"$OLD\") and .\"$OLD\" == 0" || fail "an entry listed when the file was made should get 0"
T0=$(date +%s%3N)
printf '%s\n' 'Release notes draft, copied once the times were kept' | clip store
ipc cliphistService update >/dev/null
NEW=$(id_of 'Release notes draft, copied once the times were kept')
wait_times ".\"$NEW\" >= $T0" || fail "a new copy wasn't stamped"
echo "ok: pre-existing entries get no time, a new copy is stamped"
stop_shell

# 2. A seeded file: varied times, and an id no longer listed (pruned).
# Stored oldest first, so the list (newest id first) reads newest to oldest as the times do.
for t in 'Three days ago: the release checklist' 'Yesterday afternoon snippet' 'ssh deploy@build-01' '#7aa2f7' 'Meeting notes: ship the clipboard dates'; do
    printf '%s\n' "$t" | clip store
done
NOW=$(date +%s%3N)
H=3600000 D=86400000
jq -n --argjson now "$NOW" --argjson h $H --argjson d $D \
    --arg a "$(id_of 'Meeting notes: ship the clipboard dates')" --arg b "$(id_of '#7aa2f7')" --arg c "$(id_of 'ssh deploy@build-01')" \
    --arg y "$(id_of 'Yesterday afternoon snippet')" --arg t "$(id_of 'Three days ago: the release checklist')" \
    --arg n "$NEW" --arg o "$OLD" --arg o2 "$(id_of 'https://example.org/older-link')" \
    '{($a): ($now - 120000), ($b): ($now - 1500000), ($c): ($now - 2*$h), ($y): ($now - $d - 3*$h), ($t): ($now - 3*$d),
      ($n): ($now - 40*$d), ($o): 0, ($o2): 0, "99999": $now}' > "$TIMES"
start_shell
ipc clipboard open >/dev/null
wait_times '(has("99999") | not) and length == 8' || fail "the gone id wasn't pruned (or others were)"
echo "ok: ids no longer listed are pruned, the rest keep their times"
sleep 2.5
grim "$RIG/clipboard.png"

# 3. The Today chip, then the grip: a real pointer on the rig's seat (fixtures/rig-pointer.c; sway's
#    own `seat - cursor` sends nothing to the surface).
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1920 1080" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
# The card is centred (600x650 at 660,215): the Today chip under the search box, the grip on top.
pm move 754 349; sleep 0.3; pm down; pm up
sleep 1.2
grim "$RIG/clipboard-today.png"
pm move 960 225; sleep 0.3; pm down; sleep 0.1
for i in 1 2 3 4 5 6 7 8; do pm move $(( 960 - 45 * i )) $(( 225 + 20 * i )); sleep 0.05; done
pm up
sleep 1
grim "$RIG/clipboard-moved.png"
ipc clipboard close >/dev/null

if grep -E 'Cliphist\.qml|ClipboardManager\.qml|clipTimes\.js|AnoSpotStashPopout\.qml' "$RIG/qs.log" \
    | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo "PASS (shots in $RIG)"

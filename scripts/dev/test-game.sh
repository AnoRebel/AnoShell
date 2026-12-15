#!/usr/bin/env bash
# Rig test for the lock's game layer (services/Game.qml, ctx.game, the unlock reward read-out).
# A headless sway with its own shell and XDG dirs; only lock previews (nothing goes to PAM, nothing
# really locks), anod replaced by ANOSHELL_GAME_STUB. Keys go to the rig's compositor only.
# Run: bash scripts/dev/test-game.sh   (RIG=<dir> keeps the rig's files and logs there; default a temp dir)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/lockscreens,state,data,cache,run}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
[[ -f "$RIG/cfg/anoshell/config.json" ]] || echo '{"onboarding":{"seen":true}}' > "$RIG/cfg/anoshell/config.json"
rm -rf "$RIG/cfg/anoshell/lockscreens/rewardtest"
cp -r "$ROOT/scripts/dev/fixtures/lock-reward" "$RIG/cfg/anoshell/lockscreens/rewardtest"
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK ANOSHELL_GAME_STUB

SWAY="" QS=""
DBUSPID=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $SWAY $DBUSPID; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $SWAY $DBUSPID; }
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

: > "$RIG/qs.log"
STUB="$RIG/game-stub.json"
stub() { # stub <unlockDelayMs>
    cat > "$STUB" <<EOF
{"profile":{"state":{"xp":120,"level":2,"rank":"Novice","nextLevelXP":200,"streak":1,"unlocks":3,"trophies":[]},
  "catalog":[],
  "live":{"hp":80,"mp":60,"stamina":-1,"hpSource":"battery","lives":3,"maxLives":3,"class":"Arch · sway","equipment":[]},
  "user":{"name":"tester","realName":"","avatar":""}},
 "unlockReward":{"xp":12,"lines":[{"label":"Unlocked","xp":12}],"levelUp":false,"newTrophies":[]},
 "unlockDelayMs":$1}
EOF
}
start_qs() { # start_qs [stub file]
    if [[ -n "${1:-}" ]]; then ANOSHELL_GAME_STUB="$1" setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
    else setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
    fi
    QS=$!
    for _ in $(seq 200); do qs ipc --pid "$QS" call lock status >/dev/null 2>&1 && break; sleep 0.1; done
    qs ipc --pid "$QS" call lock status >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    sleep 4 # lock screen packages are compile-checked before they count as usable
}
stop_qs() { kill "$QS" 2>/dev/null || true; wait "$QS" 2>/dev/null || true; QS=""; }
ipc() { qs ipc --pid "$QS" call lock "$@"; }
OFF=0
mark() { OFF=$(wc -l < "$RIG/qs.log"); }
since() { tail -n +$((OFF + 1)) "$RIG/qs.log"; }
wait_log() { # wait_log <pattern> <seconds>
    local n=$(( $2 * 20 ))
    for _ in $(seq "$n"); do since | grep -q -- "$1" && return 0; sleep 0.05; done
    return 1
}
# Opens a preview, types a password and Enter on the rig's compositor.
open_preview() { mark; ipc preview "$1" >/dev/null; sleep 2; }
# wtype's keyboard is new each run: -s 500 lets the compositor focus it before the keys.
type_password() { wtype -s 500 hunter2 -k Return; }
preview_submit() { open_preview "$1"; type_password; }
released_ms() { since | grep -o '\[lock\] released after [0-9]* ms' | tail -1 | grep -o '[0-9]* ms' | grep -o '[0-9]*'; }

# 1. A stub that answers at once: the read-out shows, then the preview goes by the hold's end (3 s).
stub 0
start_qs "$STUB"
open_preview rewardtest
ipc status | grep -q '"game":true' || fail "status: Game.profile from the stub"
ipc status | grep -q '"gameHeld":true' || fail "status: no game lease for a lock screen that asked (wantStats)"
type_password
since | grep -q '\[rewardtest\].*game: level 2' || fail "ctx.game from the stub"
wait_log '\[lock\] reward shown' 2 || fail "no reward shown"
wait_log '\[lock\] released' 4 || fail "not released after the read-out"
ms=$(released_ms); [[ -n "$ms" && "$ms" -le 3100 && "$ms" -ge 2500 ]] || fail "hold took ${ms:-?} ms (want 2500..3100)"
ipc status | grep -q '"preview":""' || fail "preview still open"
echo "ok: reward shown, released after $ms ms"

# 2. Any key during the read-out releases at once.
preview_submit rewardtest
wait_log '\[lock\] reward shown' 2 || fail "no reward shown (skip run)"
wtype -s 500 -k space
wait_log '\[lock\] released' 2 || fail "not released on a key"
ms=$(released_ms); [[ -n "$ms" && "$ms" -lt 2000 ]] || fail "a key didn't release early (${ms:-?} ms)"
echo "ok: a key skips the read-out ($ms ms)"

# 3. A lock screen that never asked (the built-in one): no hold, no read-out, and no game lease
#    (it shows no stats, so nothing is sampled behind it).
open_preview default
ipc status | grep -q '"gameHeld":false' || fail "built-in: holds the game lease though it shows no stats"
type_password
wait_log '\[lock\] released' 2 || fail "built-in: not released"
since | grep -q '\[lock\] reward ' && fail "built-in: a reward line though it never asked"
echo "ok: built-in lock screen, no read-out"

# 3b. A package that asked for the read-out, then dropped for the built-in one (Ctrl+Shift+Escape,
#     like a failed ready check): its request goes with it, so no invisible hold.
open_preview rewardtest
wtype -s 500 -M ctrl -M shift -k Escape -m shift -m ctrl
wait_log 'using the built-in lock screen' 2 || fail "fallback: the package wasn't dropped"
type_password
wait_log '\[lock\] released' 2 || fail "fallback: not released"
since | grep -q '\[lock\] reward ' && fail "fallback: the dropped package's reward request still applied"
ms=$(released_ms); [[ -n "$ms" && "$ms" -lt 200 ]] || fail "fallback: held ${ms:-?} ms"
echo "ok: a dropped package's request doesn't hold the built-in one ($ms ms)"

# 4. A stub slower than 300 ms: the read-out is skipped.
stub 400
preview_submit rewardtest
wait_log '\[lock\] reward skipped' 2 || fail "slow stub: not skipped"
wait_log '\[lock\] released' 2 || fail "slow stub: not released"
since | grep -q '\[lock\] reward shown' && fail "slow stub: shown anyway"
echo "ok: late reply skips the read-out"
stop_qs

# 5. No anod and no stub: ctx.game is null, no read-out, the lock screen still works.
start_qs
open_preview rewardtest
ipc status | grep -q '"game":false' || fail "status: game without anod"
type_password
since | grep -q '\[rewardtest\] loaded, game: none' && ! since | grep -q '\[rewardtest\].*game: level' || fail "ctx.game not null without anod"
wait_log '\[lock\] released' 2 || fail "no anod: not released"
since | grep -q '\[lock\] reward shown' && fail "no anod: shown anyway"
echo "ok: without anod"

# 6. "Critical!" flash: not with no battery (the rig has none: scenarios 1-5), once per lock screen
#    shown with a battery under 5 % (ANOSHELL_BATTERY_STUB stands in for it).
grep -q '\[critical\]' "$RIG/qs.log" && fail "critical: a flash without a battery"
stop_qs
export ANOSHELL_BATTERY_STUB=3
start_qs "$STUB"
unset ANOSHELL_BATTERY_STUB
open_preview default
wait_log '\[critical\] flash (3%)' 2 || fail "critical: no flash at 3 %"
sleep 3
[[ $(since | grep -c '\[critical\] flash') == 1 ]] || fail "critical: more than one flash in one lock screen"
ipc endPreview >/dev/null
open_preview default
wait_log '\[critical\] flash (3%)' 2 || fail "critical: no flash on the next lock screen"
ipc endPreview >/dev/null
echo "ok: critical flash once per lock screen, none without a battery"
stop_qs

# 7. Inbox Zero: the notification list going from some to none sends inbox_zero once (then not
#    again within the hour). Its own D-Bus session, so the notifications stay in the rig.
BUS=$(dbus-daemon --session --fork --print-address=1 --print-pid=1)
BUSADDR=$(sed -n 1p <<<"$BUS"); DBUSPID=$(sed -n 2p <<<"$BUS")
[[ -n "$BUSADDR" && -n "$DBUSPID" ]] || fail "inbox zero: no D-Bus session"
export DBUS_SESSION_BUS_ADDRESS="$BUSADDR"
start_qs "$STUB"
mark
notify-send -a rigtest "one" "for the inbox"
sleep 1
qs ipc --pid "$QS" call notifications clearAll >/dev/null
wait_log '\[game\] event inbox_zero' 3 || fail "inbox zero: not sent after clearing"
notify-send -a rigtest "two" "again"
sleep 1
qs ipc --pid "$QS" call notifications clearAll >/dev/null
sleep 1
[[ $(since | grep -c '\[game\] event inbox_zero') == 1 ]] || fail "inbox zero: sent again within the hour"
echo "ok: inbox zero sent once"

# No QML errors from the files this touches.
if grep -E 'Game\.qml|LockScreen\.qml|LockContext\.qml|LockSurfaceHost\.qml|CriticalFlash\.qml|Notifications\.qml|ScreenTime\.qml|rewardtest' "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError' | grep -v '\[lock\]' | grep -v 'notifications.json failed: File does not exist'; then
    fail "QML warnings above"
fi
stop_qs
echo "PASS"

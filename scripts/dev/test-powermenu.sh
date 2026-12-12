#!/usr/bin/env bash
# Rig test for power menu packages (services/PowerMenus.qml, modules/session/PowerMenuHost.qml).
# A headless sway with its own shell and XDG dirs. ANOSHELL_POWER_DRYRUN=1 makes every action a log
# line ("[power] run <key>"): nothing suspends, locks, logs out, reboots or shuts down. The script
# refuses to go on unless the shell confirms dry-run first. Keys go to the rig's compositor only.
# Run: bash scripts/dev/test-powermenu.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/powermenus,state,data,cache,run}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
echo '{"onboarding":{"seen":true},"session":{"powerMenu":"stub"}}' > "$RIG/cfg/anoshell/config.json"
for f in stub throw stall slow eager; do
    rm -rf "$RIG/cfg/anoshell/powermenus/$f"
    cp -r "$ROOT/scripts/dev/fixtures/powermenu-$f" "$RIG/cfg/anoshell/powermenus/$f"
done
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
export ANOSHELL_POWER_DRYRUN=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK ANOSHELL_GAME_STUB

SWAY="" QS=""
cleanup() { for p in $QS $SWAY; do kill "$p" 2>/dev/null || true; done; }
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
ipc() { qs ipc --pid "$QS" call "$@"; }
for _ in $(seq 200); do ipc session status >/dev/null 2>&1 && break; sleep 0.1; done
ipc session status >/dev/null 2>&1 || fail "the shell didn't answer IPC"
# Safety first: no choose or key press unless the shell says it only logs actions.
grep -q '\[power\] dry run' "$RIG/qs.log" || { echo "ABORT: dry run not confirmed in the log"; exit 2; }
sleep 4 # packages are compile-checked before they count as usable

OFF=0
mark() { OFF=$(wc -l < "$RIG/qs.log"); }
since() { tail -n +$((OFF + 1)) "$RIG/qs.log"; }
wait_log() { # wait_log <pattern> <seconds>
    local n=$(( $2 * 20 ))
    for _ in $(seq "$n"); do since | grep -q -- "$1" && return 0; sleep 0.05; done
    return 1
}
status() { ipc session status; }
open_menu() { mark; ipc session open >/dev/null; }
# wtype's keyboard is new each run: -s 500 lets the compositor focus it before the keys.
key() { wtype -s 500 -k "$1"; }
closed() { for _ in $(seq 40); do status | grep -q '"open":false' && return 0; sleep 0.05; done; return 1; }

# 1. The stub package loads with ctx; reboot's ceremony (asked 9999 ms, capped at 2500); Esc at
#    about half way turns it back and nothing runs.
open_menu
wait_log '\[powertest\] loaded' 3 || fail "stub: not loaded"
since | grep -q '\[powertest\] loaded, actions: lock,logout,sleep,.*reboot,shutdown' || fail "stub: ctx.actions"
status | grep -q '"menu":"stub"' || fail "stub: status $(status)"
status | grep -q '"fallback":false' || fail "stub: fell back"
ipc session choose reboot >/dev/null
wait_log '\[power\] ceremony reboot 2500 ms' 1 || fail "no ceremony (or riteMs not capped)"
ipc session choose reboot >/dev/null # a bounced second press: ignored, not a cancel
status | grep -q '"chosen":"reboot"' || fail "a bounced press cancelled: $(status)"
sleep 0.6 # wtype's own 0.5 s settle puts the Esc at about half the ceremony
key Escape
wait_log '\[power\] cancelled reboot' 2 || fail "Esc didn't cancel the ceremony"
since | grep -q '\[power\] cancelled reboot at [3-7][0-9]%' || fail "cancel not near half way: $(since | grep cancelled)"
sleep 3
since | grep -q '\[power\] run' && fail "an action ran after cancel"
status | grep -q '"open":true' || fail "cancel closed the menu (Esc cancels first)"
key Escape
closed || fail "the second Esc didn't close"
echo "ok: reboot ceremony cancelled at half way, nothing ran"

# 2. Lock acts after its short beat (key L on the host's keys).
open_menu
wait_log '\[powertest\] loaded' 3 || fail "stub: not loaded (lock)"
key l
wait_log '\[power\] run lock' 2 || fail "L didn't lock"
closed || fail "the menu stayed open after lock"
echo "ok: L → [power] run lock"

# 3. A package that throws while loading: never ready, so the ring opens instead.
ipc config set session.powerMenu '"throw"' >/dev/null
sleep 0.5
open_menu
wait_log '\[power\] fallback' 4 || fail "throw: no fallback"
status | grep -q '"fallback":true' || fail "throw: status $(status)"
status | grep -q '"ring":true' || fail "throw: the ring isn't showing"
key 1 # the ring has the keys: its first action, lock, runs at once
wait_log '\[power\] run lock' 2 || fail "throw: the ring didn't take the keys"
closed || fail "throw: the ring stayed open after lock"
open_menu
wait_log '\[power\] fallback' 4 || fail "throw: no fallback (2nd open)"
key Escape
closed || fail "throw: Esc didn't close the ring"
echo "ok: a throwing package falls back to the ring (keys work, Esc closes)"

# 4. A package that throws once chosen and never animates: the shell's timer still runs the action…
ipc config set session.powerMenu '"stall"' >/dev/null
sleep 0.5
open_menu
for _ in $(seq 40); do status | grep -q '"ready":true' && break; sleep 0.05; done
status | grep -q '"menu":"stall".*"ready":true' || fail "stall: not ready $(status)"
ipc session choose reboot >/dev/null
wait_log '\[power\] run reboot' 3 || fail "stall: the host's timer didn't run reboot"
since | grep -q '\[power\] fallback' && fail "stall: fell back mid-ceremony"
closed || fail "stall: menu stayed open"
echo "ok: a stalled package's ceremony still ends in the action"
# …and Esc still cancels it.
open_menu
for _ in $(seq 40); do status | grep -q '"ready":true' && break; sleep 0.05; done
ipc session choose shutdown >/dev/null
key Escape
wait_log '\[power\] cancelled shutdown' 2 || fail "stall: Esc didn't cancel"
sleep 2.5
since | grep -q '\[power\] run' && fail "stall: an action ran after cancel"
key Escape
closed || fail "stall: Esc didn't close"
echo "ok: a stalled package's ceremony is cancelled by Esc"

# 5. Confirmation off: the ceremony plays, Esc can't stop it, the action runs.
ipc config set session.powerMenu '"stub"' >/dev/null
ipc config set session.confirmLogout false >/dev/null
sleep 0.5
open_menu
wait_log '\[powertest\] loaded' 3 || fail "stub: not loaded (confirm off)"
ipc session choose logout >/dev/null
key Escape
wait_log '\[power\] run logout' 4 || fail "confirm off: logout didn't run"
since | grep -q '\[power\] cancelled' && fail "confirm off: cancelled anyway"
echo "ok: confirmation off runs after the ceremony"
ipc config set session.confirmLogout true >/dev/null

# 6. Before the package is ready (hidden, the ring isn't up either) keys do nothing.
ipc config set session.powerMenu '"slow"' >/dev/null
sleep 0.5
open_menu
wtype -s 500 -k Return -k o -k 2 # lands well before its 2 s
sleep 0.3
status | grep -q '"ready":false' || fail "slow: ready already ($(status)); the keys didn't land before it"
for _ in $(seq 40); do status | grep -q '"ready":true' && break; sleep 0.05; done
status | grep -q '"ready":true' || fail "slow: never ready"
since | grep -qE '\[power\] (run|ceremony|beat)' && fail "slow: a key before ready acted: $(since | grep '\[power\]')"
key Escape
closed || fail "slow: Esc didn't close"
echo "ok: keys before the package is ready do nothing"

# 7. A package can't choose on its own; after a real key it can.
ipc config set session.powerMenu '"eager"' >/dev/null
sleep 0.5
open_menu
sleep 1.6 # past its own 1 s try
since | grep -qE '\[power\] (run|ceremony|beat)' && fail "eager: a package chose with no input: $(since | grep '\[power\]')"
status | grep -q '"chosen":""' || fail "eager: $(status)"
key Right # input; the package answers with choose("lock")
wait_log '\[power\] run lock' 2 || fail "eager: its choose after a key was ignored"
since | grep -q '\[power\] ceremony shutdown' && fail "eager: shutdown started"
closed || fail "eager: menu stayed open"
echo "ok: a package's own choose needs your input first"

# No QML warnings from the files this touches (the fixtures' own throws are on purpose).
if grep -E 'SessionScreen\.qml|PowerMenu(Host|Context|s)\.qml|powertest' "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError' | grep -v 'on purpose'; then
    fail "QML warnings above"
fi
echo "PASS"

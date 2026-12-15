#!/usr/bin/env bash
# Rig test for power menu packages (services/PowerMenus.qml, modules/session/PowerMenuHost.qml).
# A headless sway with its own shell, XDG dirs, D-Bus session (no media from yours), HOME (a stub
# avatar), USER "tester", a generated wallpaper, /etc/hostname "mainframe", TZ=UTC and anod replaced
# by ANOSHELL_GAME_STUB. ANOSHELL_POWER_DRYRUN=1 makes every action a log line ("[power] run <key>"):
# nothing suspends, locks, logs out, reboots or shuts down. The script refuses to go on unless the
# shell confirms dry-run first. Keys go to the rig's compositor only.
# Run: bash scripts/dev/test-powermenu.sh [id...]   (RIG=<dir> keeps the rig's files and logs there)
#   no ids: the fixture checks (scripts/dev/fixtures/powermenu-*), then every bundled package;
#   ids: only those packages. "ready in N ms" is the host's own time from creating the package to
#   its ctx.ready() ("[power] ready <id> <ms> ms" in the log), checked against the host's 3 s.
#   Both layouts: the packages run with 6 actions (hibernate), then
#   again in a fresh rig with 5 ($RIG/five); ANOSHELL_POWER_HIBERNATE=yes|no runs only that one.
#   Per package: it's ready within the host's 3 s, has 6 actions
#   (ANOSHELL_POWER_HIBERNATE=no: 5), the arrows move the lit action, R starts the reboot ceremony
#   and Esc turns it back (nothing runs), H starts hibernate's (with 5 actions H does nothing),
#   and P's ceremony ends in a logged "[power] run shutdown". Shots: $RIG/<id>.png (open, the second
#   action lit), $RIG/<id>-rite.png (shut down's ceremony at ~85%), $RIG/<id>-end.png (after it ran);
#   SHOTS=1 also writes powermenus/<id>/preview.webp (WAIT=<s> before the shot, default 3).
#   QSG_RENDER_TIMING=1 logs frame times; each package's part of qs.log starts "[powertest] package <id>".
set -euo pipefail
# Its own D-Bus session, so no player from yours shows in a shot.
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session -- bash "$0" "$@"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# Both layouts unless the caller picks one (the second pass is this script again, with ids).
BOTH=0; [[ -z "${ANOSHELL_POWER_HIBERNATE:-}" ]] && BOTH=1
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/powermenus,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
[[ -f "$RIG/wall.png" ]] || magick -size 1920x1080 -seed 7 plasma:"#2b4a6f"-"#c98a5a" -blur 0x18 "$RIG/wall.png"
[[ -f "$RIG/home/.face" ]] || magick -size 256x256 xc:"#5b7fa8" -gravity center -fill white -pointsize 150 -annotate 0 T "png:$RIG/home/.face"
FIRST=stub; [[ $# -gt 0 ]] && FIRST=$1
printf '{"onboarding":{"seen":true},"session":{"powerMenu":"%s"},"background":{"wallpaperPath":"%s"}}\n' "$FIRST" "$RIG/wall.png" > "$RIG/cfg/anoshell/config.json"
echo mainframe > "$RIG/hostname"
for f in stub throw stall slow eager late; do
    rm -rf "$RIG/cfg/anoshell/powermenus/$f"
    cp -r "$ROOT/scripts/dev/fixtures/powermenu-$f" "$RIG/cfg/anoshell/powermenus/$f"
done
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
export ANOSHELL_POWER_DRYRUN=1 ANOSHELL_POWER_HIBERNATE="${ANOSHELL_POWER_HIBERNATE:-yes}"
# The rig can't grab the screen (no render device): the wallpaper stands in for the desktop (dry run only).
export ANOSHELL_POWER_WORLD="file://$RIG/wall.png"
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $SWAY; }
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

cat > "$RIG/game-stub.json" <<'JSON'
{"profile":{"state":{"xp":280,"level":2,"rank":"ROOKIE","nextLevelXP":300,"streak":4,"bestStreak":6,"bestKps":7.2,"unlocks":31,"trophies":[]},
  "catalog":[],"live":{"hp":80,"mp":60,"stamina":-1,"hpSource":"battery","lives":3,"maxLives":3,"unlockTime":600,"class":"Arch · sway","equipment":[]},
  "user":{"name":"tester","realName":"","avatar":""}},"unlockDelayMs":0}
JSON
: > "$RIG/qs.log"
# /etc/hostname reads "mainframe" for the shell (a private mount namespace): no real host name in a shot.
ANOSHELL_GAME_STUB="$RIG/game-stub.json" setsid unshare -rm sh -c 'mount --bind "$1" /etc/hostname && exec qs -c ano' sh "$RIG/hostname" >>"$RIG/qs.log" 2>&1 &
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
# The bar and pill windows themselves: every one at the given opacity, input off (1) or on (0).
shell_veil() { # shell_veil <opacity> <noInput true|false>
    local b p chk='length > 0 and all(.opacity == $o and .noInput == $n)'
    for _ in $(seq 60); do
        b=$(ipc bar status); p=$(ipc anospot status)
        jq -e --argjson o "$1" --argjson n "$2" "$chk" <<<"$b" >/dev/null 2>&1 \
            && jq -e --argjson o "$1" --argjson n "$2" "$chk" <<<"$p" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    echo "bar: $b pill: $p"; return 1
}

fixtures() {
# 1. The stub package loads with ctx; reboot's ceremony (asked 9999 ms, capped at 2500); Esc at
#    about half way turns it back and nothing runs.
status | grep -q '"veil":1[,}]' || fail "veil before open: $(status)"
shell_veil 1 false || fail "bar/pill not drawn before the menu opens"
open_menu
shell_veil 0 true || fail "bar/pill windows still drawn or clickable under the menu"
# The bar and the pill fade out under the menu (GlobalStates.shellVeil, 300 ms) and are back on close.
for _ in $(seq 40); do status | grep -q '"veil":0[,}]' && break; sleep 0.05; done
status | grep -q '"veil":0[,}]' || fail "bar and pill didn't fade out under the menu: $(status)"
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
for _ in $(seq 40); do status | grep -q '"veil":1[,}]' && break; sleep 0.05; done
status | grep -q '"veil":1[,}]' || fail "bar and pill didn't come back on close: $(status)"
shell_veil 1 false || fail "bar/pill windows didn't come back on close"
# A lock preview (preview mode: nothing goes to PAM) veils them too.
ipc lock preview "" >/dev/null
shell_veil 0 true || fail "bar/pill windows still drawn or clickable under a lock preview"
ipc lock endPreview >/dev/null
shell_veil 1 false || fail "bar/pill windows didn't come back after the lock preview"
echo "ok: bar and pill veiled while open, back on close"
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
since | grep -q '\[power\] ready slow [0-9]* ms' || fail "slow: no host ready time logged"

# 6b. A package ready only after 4 s, past the host's 3 s: the ring opens and keeps the keys, and the
#     package's late ready() never counts.
ipc config set session.powerMenu '"late"' >/dev/null
sleep 0.5
open_menu
wait_log '\[power\] fallback: late' 5 || fail "late: no fallback"
status | grep -q '"ring":true' || fail "late: the ring isn't showing $(status)"
sleep 1.5 # past the package's own 4 s
since | grep -q '\[power\] ready late' && fail "late: its ready() counted after the fallback"
status | grep -q '"ring":true' || fail "late: the ring went away $(status)"
key Escape
closed || fail "late: Esc didn't close the ring"
echo "ok: a package ready after 4 s falls back to the ring; its late ready() doesn't count"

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

}

# Timing limits scale with the host's load (as test-lockscreens.sh): ANOSHELL_TEST_SLACK, else the
# 1-minute load average per CPU, at least 1, at most 4.
set_slack() {
    SLACK="${ANOSHELL_TEST_SLACK:-$(awk -v n="$(nproc)" '{ s = $1 / n; print (s < 1 ? 1 : s > 4 ? 4 : s) }' /proc/loadavg)}"
}
slack() { awk -v x="$1" -v s="$SLACK" 'BEGIN { printf "%d", x * s + 0.5 }'; }
field() { status | grep -o "\"$1\":[^,}]*" | cut -d: -f2- | tr -d '"'; }
# The rig's software renderer can take ~0.5 s a frame on shader-heavy packages, and a key from a new
# wtype (a new virtual keyboard) is then sometimes lost: keys that must land are checked and sent
# once more, never more.
key_until() { # key_until <key> <field> <value>
    key "$1"
    for _ in $(seq "$(slack 20)"); do [[ "$(field "$2")" == "$3" ]] && return 0; sleep 0.05; done
    echo "note: $id: re-pressed $1"; key "$1"
    for _ in $(seq "$(slack 30)"); do [[ "$(field "$2")" == "$3" ]] && return 0; sleep 0.05; done
    return 1
}

# A ceremony started and turned back: its key and Esc from one wtype (one virtual keyboard), so
# under load the Esc can't arrive before the key or after a re-press; 0.4 s apart. When neither
# landed (no ceremony, the menu still open, nothing chosen) the pair is sent once more.
rite_cancel() { # rite_cancel <letter> <key>
    wtype -s 500 -k "$1" -s 400 -k Escape
    if ! wait_log "\[power\] ceremony $2" "$(slack 3)"; then
        [[ "$(field open)" == true && "$(field chosen)" == "" ]] || return 1
        echo "note: $id: re-sent $1 and Escape"; wtype -s 500 -k "$1" -s 400 -k Escape
        wait_log "\[power\] ceremony $2" "$(slack 3)" || return 1
    fi
    wait_log "\[power\] cancelled $2" "$(slack 3)"
}

package() {
    local id=$1 ms n ceremony
    set_slack
    [[ -f "$ROOT/powermenus/$id/powermenu.json" ]] || fail "$id: no powermenus/$id/powermenu.json"
    ipc config set session.powerMenu "\"$id\"" >/dev/null
    sleep 0.5
    echo "[powertest] package $id" >> "$RIG/qs.log"
    open_menu
    wait_log "\[power\] ready $id [0-9]* ms" "$(slack 4)" || fail "$id: no ready logged: $(status)"
    ms=$(since | grep -o "\[power\] ready $id [0-9]* ms" | head -1 | grep -o '[0-9]* ms' | grep -o '[0-9]*')
    (( ms < 3000 )) || fail "$id: ready after $ms ms, past the host's 3 s"
    [[ "$(field ready)" == true ]] || fail "$id: logged ready but status says $(status)"
    [[ "$(field menu)" == "$id" && "$(field fallback)" == false ]] || fail "$id: $(status)"
    since | grep -q '\[power\] fallback' && fail "$id: fell back"
    n=$(status | grep -o '"actions":\[[^]]*\]' | grep -o '"[a-z]*"' | grep -vc actions)
    if [[ "$ANOSHELL_POWER_HIBERNATE" == yes ]]; then [[ "$n" == 6 ]] || fail "$id: $n actions, want 6"
    else [[ "$n" == 5 ]] || fail "$id: $n actions, want 5"; fi
    sleep "${WAIT:-3}" # the intro (the rig draws slowly)
    # The arrows move the lit action (the shell's keys; the package follows ctx.current).
    key_until Right current 1 || fail "$id: Right didn't move to 1 ($(status))"
    key_until Right current 2 || fail "$id: Right didn't move to 2"
    key_until Left current 1 || fail "$id: Left didn't move back to 1"
    sleep 1
    grim "$RIG/$id.png" || fail "$id: grim failed"
    if [[ "${SHOTS:-}" == 1 ]]; then
        if command -v cwebp >/dev/null; then cwebp -quiet -q 85 "$RIG/$id.png" -o "$ROOT/powermenus/$id/preview.webp"
        else magick "$RIG/$id.png" -quality 85 "$ROOT/powermenus/$id/preview.webp"; fi || fail "$id: preview.webp not written"
    fi
    # R: reboot's ceremony; Esc turns it back and nothing runs.
    mark
    rite_cancel r reboot || fail "$id: R and Esc didn't start and turn back reboot's ceremony"
    sleep 2.6
    since | grep -q '\[power\] run' && fail "$id: an action ran after cancel"
    [[ "$(field open)" == true ]] || fail "$id: cancel closed the menu"
    # H: hibernate, the sixth slot.
    mark
    if [[ "$n" == 6 ]]; then
        rite_cancel h hibernate || fail "$id: H and Esc didn't start and turn back hibernate's ceremony"
        sleep 2.6
        since | grep -q '\[power\] run' && fail "$id: an action ran after cancel"
    else
        key h
        sleep 1.5
        since | grep -qE '\[power\] (ceremony|beat|run)' && fail "$id: H acted with 5 actions"
    fi
    # P: shut down's ceremony runs to its end (dry run: logged); a shot near its end, and its last
    # frame stays as the menu closes.
    mark
    key_until p chosen shutdown || fail "$id: P didn't start shut down's ceremony"
    ceremony=$(since | grep -o '\[power\] ceremony shutdown [0-9]* ms' | grep -o '[0-9]*' | head -1)
    [[ -n "$ceremony" ]] || fail "$id: no ceremony logged"
    for _ in $(seq 100); do awk -v r="$(field rite)" 'BEGIN { exit !(r >= 0.85) }' && break; sleep 0.02; done
    grim "$RIG/$id-rite.png" || fail "$id: grim failed"
    wait_log '\[power\] run shutdown' 6 || fail "$id: shut down didn't run after its ceremony"
    sleep 0.15
    grim "$RIG/$id-end.png" || fail "$id: grim failed"
    closed || fail "$id: the menu stayed open"
    echo "ok: $id ready in $ms ms, $n actions, arrows, R cancelled, H $([[ "$n" == 6 ]] && echo cancelled || echo ignored), P ran (ceremony $ceremony ms)"
}

if [[ $# -eq 0 ]]; then
    fixtures
    set -- $(cd "$ROOT/powermenus" && ls -d */ 2>/dev/null | tr -d /)
fi
grim "$RIG/desktop.png" || true # the desktop the packages grab (for comparing shots)
for id in "$@"; do package "$id"; done
IDS=("$@")

# No QML warnings from the files this touches (the fixtures' own throws are on purpose).
if grep -E 'SessionScreen\.qml|PowerMenu(Host|Context|s)\.qml|powertest|modules/session/dh/|powermenus/|lockscreens/' "$RIG/qs.log" \
    | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined' | grep -v 'on purpose'; then
    fail "QML warnings above"
fi
echo "PASS ($ANOSHELL_POWER_HIBERNATE hibernate: ${#IDS[@]} packages)"
if [[ "$BOTH" == 1 && ${#IDS[@]} -gt 0 ]]; then
    cleanup; trap - EXIT
    echo "--- again with 5 actions (ANOSHELL_POWER_HIBERNATE=no), rig $RIG/five"
    ANOSHELL_POWER_HIBERNATE=no SHOTS= RIG="$RIG/five" exec bash "$0" "${IDS[@]}"
fi

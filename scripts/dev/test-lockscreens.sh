#!/usr/bin/env bash
# Rig test for lock screen packages: each id is previewed (never a real lock, nothing goes to PAM)
# in a headless sway with its own shell, XDG dirs, D-Bus session (no media from your session),
# HOME (a stub avatar), USER "tester", a generated wallpaper, and anod replaced by
# ANOSHELL_GAME_STUB. Keys go to the rig's compositor only.
# Per id: it loads within 3 s (no fallback), (dhrruvsharma ports) a played wrong password
# (IPC previewDenied: only ctx.failed(), never PAM) takes a life at once and three lock out,
# typing reaches ctx.typedLength, and (if it asks for the reward read-out) a stubbed reward
# shows and a key skips it. Also $RIG/<id>-lockout.png. Shots: $RIG/<id>.png (typed),
# $RIG/<id>-reward.png. With SHOTS=1 the first is also written to lockscreens/<id>/preview.webp
# (without the preview's note; WAIT=<s> before typing, e.g. 10, lets slow intros finish).
# Run: bash scripts/dev/test-lockscreens.sh zen terminal ...   (RIG=<dir> keeps the rig there)
# Timing limits are scaled by ANOSHELL_TEST_SLACK (default: the 1-minute load average per CPU,
# at least 1, at most 4, taken again for each id), and an id that was only too slow is run once
# more, so a busy host doesn't fail a package that's fine. Whether the key ended the read-out
# doesn't depend on timing: the shell logs "reward ran out" when the read-out ends on its own.
set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: $0 <lock screen id>..."; exit 2; }
# Its own D-Bus session, so no player from yours shows in a shot.
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session -- bash "$0" "$@"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
[[ -f "$RIG/wall.png" ]] || magick -size 1440x900 -seed 7 plasma:"#2b4a6f"-"#c98a5a" -blur 0x18 "$RIG/wall.png"
[[ -f "$RIG/home/.face" ]] || magick -size 256x256 xc:"#5b7fa8" -gravity center -fill white -pointsize 150 -annotate 0 T "png:$RIG/home/.face"
printf '{"onboarding":{"seen":true},"background":{"wallpaperPath":"%s"}}\n' "$RIG/wall.png" > "$RIG/cfg/anoshell/config.json"
echo mainframe > "$RIG/hostname"
printf 'output HEADLESS-1 resolution 1440x900 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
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

cat > "$RIG/game-stub.json" <<'EOF'
{"profile":{"state":{"xp":280,"level":2,"rank":"ROOKIE","nextLevelXP":300,"streak":4,"bestStreak":6,"bestKps":7.2,"unlocks":31,"trophies":[{"id":"player_one","name":"Player One","desc":"Unlock for the first time","icon":"sports_esports"}]},
  "catalog":[{"id":"player_one"},{"id":"night_owl"},{"id":"early_bird"},{"id":"weekend"},{"id":"blink"},{"id":"centurion"}],
  "live":{"hp":80,"mp":60,"stamina":-1,"hpSource":"battery","lives":3,"maxLives":3,"unlockTime":600,"class":"Arch · sway","equipment":[]},
  "user":{"name":"tester","realName":"","avatar":""}},
 "unlockReward":{"xp":48,"lines":[{"label":"Unlocked","xp":12},{"label":"Daily bonus","xp":36}],"levelUp":true,
  "newTrophies":[{"id":"night_owl","name":"Night Owl","desc":"Unlock between midnight and 5 AM","icon":"nightlight"}]},
 "unlockDelayMs":0}
EOF
: > "$RIG/qs.log"
# /etc/hostname reads "mainframe" for the shell (a private mount namespace): no real host name in a shot.
# TZ=UTC: themes that reckon a site from the time zone (the observing site, sunrise, planetary
# hours) put it at Greenwich, so no shot tells where the host is.
TZ=UTC ANOSHELL_SHOT="${SHOTS:-}" ANOSHELL_GAME_STUB="$RIG/game-stub.json" setsid unshare -rm sh -c 'mount --bind "$1" /etc/hostname && exec qs -c ano' sh "$RIG/hostname" >>"$RIG/qs.log" 2>&1 &
QS=$!
ipc() { qs ipc --pid "$QS" call lock "$@"; }
for _ in $(seq 200); do ipc status >/dev/null 2>&1 && break; sleep 0.1; done
ipc status >/dev/null 2>&1 || fail "the shell didn't answer IPC"
sleep 4 # lock screen packages are compile-checked before they count as usable

# How much longer a step may take on a loaded host (see the top).
set_slack() {
    SLACK="${ANOSHELL_TEST_SLACK:-$(awk -v n="$(nproc)" '{ s = $1 / n; print (s < 1 ? 1 : s > 4 ? 4 : s) }' /proc/loadavg)}"
    awk -v s="$SLACK" 'BEGIN { exit !(s + 0 >= 1) }' || { echo "ANOSHELL_TEST_SLACK must be a number >= 1"; exit 2; }
}
slack() { awk -v x="$1" -v s="$SLACK" 'BEGIN { printf "%d", x * s + 0.5 }'; } # slack <n>: n scaled, rounded
set_slack
echo "timing slack x$SLACK"

OFF=0
mark() { OFF=$(wc -l < "$RIG/qs.log"); }
since() { tail -n +$((OFF + 1)) "$RIG/qs.log"; }
wait_log() { # wait_log <pattern> <seconds> (scaled by SLACK)
    local n; n=$(slack $(( $2 * 20 )))
    for _ in $(seq "$n"); do since | grep -q -- "$1" && return 0; sleep 0.05; done
    return 1
}
field() { ipc status | grep -o "\"$1\":[^,}]*" | cut -d: -f2- | tr -d '"'; }
released_ms() { since | grep -o '\[lock\] released after [0-9]* ms' | tail -1 | grep -o '[0-9]*' | head -1; }

grep -E "\[lockscreens\] ($(IFS='|'; echo "$*"))\b" "$RIG/qs.log" && fail "a package didn't compile (above)"
# One id's run. Too slow (no reward in time, a skip that took too long) returns 3: the caller retries
# that id once, as a loaded host can stall the rig's software renderer for a moment.
one() {
    local id=$1
    set_slack
    mark
    ipc preview "$id" >/dev/null
    sleep "${WAIT:-3.5}" # past the host's 3 s ready check, and the intro (longer for shots: the rig draws slowly)
    [[ "$(field preview)" == "$id" ]] || fail "$id: the preview didn't open"
    since | grep -q "\[lock\] $id: .*built-in" && fail "$id: fell back to the built-in lock screen"
    # The game lease only for a lock screen that shows stats (ctx.wantStats: the dhrruvsharma ports).
    if grep -q 'DhContext' "$ROOT/lockscreens/$id/main.qml"; then
        [[ "$(field gameHeld)" == true ]] || fail "$id: shows stats but holds no game lease"
    else
        [[ "$(field gameHeld)" == false ]] || fail "$id: shows no stats but holds the game lease"
    fi
    wtype -s 500 abc
    sleep 0.6
    for _ in $(seq "$(slack 12)"); do [[ "$(field typed)" == 3 ]] && break; sleep 0.05; done
    [[ "$(field typed)" == 3 ]] || fail "$id: typed 3, ctx.typedLength is $(field typed)"
    grim "$RIG/$id.png" || fail "$id: grim failed"
    # cwebp -q 85 where installed, else ImageMagick at the same quality.
    if [[ "${SHOTS:-}" == 1 ]]; then
        if command -v cwebp >/dev/null; then cwebp -quiet -q 85 "$RIG/$id.png" -o "$ROOT/lockscreens/$id/preview.webp"
        else magick "$RIG/$id.png" -quality 85 "$ROOT/lockscreens/$id/preview.webp"; fi || fail "$id: preview.webp not written"
    fi
    # A wrong password (played by the preview, never PAM): a life goes at once, not at the next live push.
    if grep -q 'DhContext' "$ROOT/lockscreens/$id/main.qml"; then
        ipc previewDenied >/dev/null
        wait_log '\[dh\] denied: lives 2/3' 1 || fail "$id: a wrong password didn't take a life at once ($(since | grep -o '\[dh\] denied.*' | tail -1))"
        ipc previewDenied >/dev/null; ipc previewDenied >/dev/null
        wait_log '\[dh\] denied: lives 0/3' 1 || fail "$id: three wrong passwords didn't lock out"
        sleep 0.8
        grim "$RIG/$id-lockout.png" || fail "$id: grim failed"
        wtype -s 300 abc # a password again, for the unlock below
        sleep 0.4
    fi
    wants=$(field previewRewardMs)
    wtype -s 300 -k Return
    if [[ "$wants" != 0 ]]; then
        # The rig's software renderer can take ~0.5 s a frame on shader-heavy packages, and then a key
        # from a new wtype (a new virtual keyboard) is sometimes lost: one more press, never more.
        wait_log '\[lock\] reward shown' 2 || { [[ "$(field reward)" == false ]] && echo "note: $id: re-pressed Return" && wtype -s 300 -k Return; true; }
        wait_log '\[lock\] reward shown' 2 || { echo "slow: $id: no reward shown"; return 3; }
        sleep 0.8
        grim "$RIG/$id-reward.png" || fail "$id: grim failed"
        wtype -s 300 -k space
        wait_log '\[lock\] released' 1 || { echo "note: $id: re-pressed space"; wtype -s 100 -k space; } # lost (above): once more
        wait_log '\[lock\] released' 2 || fail "$id: not released on a key"
        since | grep -q '\[lock\] reward ran out' && { echo "slow: $id: the read-out ran out before a key ended it"; return 3; }
        ms=$(released_ms); [[ -n "$ms" && "$ms" -lt $(slack 2400) ]] || { echo "slow: $id: a key took too long to end the read-out (${ms:-?} ms, limit $(slack 2400), slack x$SLACK)"; return 3; }
        echo "ok: $id loads, types, reward shown and skipped ($ms ms)"
    else
        wait_log '\[lock\] released' 2 || fail "$id: not released"
        echo "ok: $id loads, types, released (no read-out asked)"
    fi
    [[ "$(field preview)" == "" ]] || fail "$id: preview still open"
    [[ "$(field gameHeld)" == false ]] || fail "$id: the game lease outlived the preview"
}
for id in "$@"; do
    rc=0; one "$id" || rc=$?
    [[ $rc == 0 ]] && continue
    [[ $rc == 3 ]] || fail "$id: failed ($rc)"
    for _ in $(seq "$(slack 100)"); do [[ "$(field preview)" == "" ]] && break; sleep 0.05; done # the read-out's own end
    [[ "$(field preview)" == "" ]] || fail "$id: preview still open, can't retry"
    echo "retrying $id once"
    rc=0; one "$id" || rc=$?
    [[ $rc == 0 ]] || fail "$id: too slow twice (above)"
done

# No QML warnings from the packages or the shared pieces.
if grep -E "lockscreens/($(IFS='|'; echo "$*"))/|modules/lock/dh/|LockScreen\.qml" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo PASS

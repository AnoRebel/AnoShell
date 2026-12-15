#!/usr/bin/env bash
# Rig test for the bundled wheel faces (launcher-faces/<id>/): a headless 1440x900 sway with its own
# shell, XDG dirs, D-Bus session and HOME. XDG_DATA_DIRS shows the rig's XDG_DATA_HOME again ($RIG/dup,
# its applications/ a link to the data dir's), so only the fixture apps below exist and every one of them
# is seen through two data dirs (as some home-manager and flatpak setups have it): Quickshell then
# replaces those entries on each rescan of the app folders, and
# a rescan follows any file made or removed in one of them or their parents. The rig makes them happen
# (poke: a file made and removed in the data dir every 0.25 s) while it counts frames.
# Churn: with the launcher closed, the core doesn't rebuild its home list (launcher status homeBuilds)
# and nothing renders while the data dir is poked.
# Edits (after the faces, the duplicate link removed, so no entry is replaced on a rescan): an app in a
# system-like data dir only ($RIG/sys) is added, its Name= and Exec= edited (Quickshell updates such an
# entry in place, `values` unchanged), a user override of it added to the rig's data dir and removed
# again; `launcher app <id>` follows each step.
# For each face id: search.face is set, the wheel opens, status reports that face drawn (not the plain
# fallback), the face's files (and the lock-screen and power-menu files the faces borrow) log no QML
# warning and no "[launcher] face" fallback line, the stage renders 0 frames in the 3 s after the
# opening has ended while the data dir is poked (QSG_RENDER_TIMING; one retry in case the bar's clock
# ticks over), and its preview is taken (preview.webp, 1440x900, TZ=UTC, the fixture apps only).
# Run: bash scripts/dev/test-launcher-faces.sh [face-id ...]   (default: every face below)
#      RIG=<dir> keeps the rig's files and logs; PREVIEWS=1 writes each face's preview.webp into the
#      package (default: the shots go to $RIG/previews/)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FACES=("$@")
[[ ${#FACES[@]} -gt 0 ]] || FACES=(hud reel neon sonar orrery astrolabe enso shield konark rose tsuba circle luopan phone valve garden sunburst)
RIG="${RIG:-$(mktemp -d)}"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data/applications,sys/applications,cache,run,home,previews}
rm -f "$RIG"/sys/applications/*.desktop
mkdir -p "$RIG/dup"; ln -sfn ../data/applications "$RIG/dup/applications"
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
# Fixture apps only (XDG_DATA_DIRS is the rig's data dir too): names and icons, nothing of the user's.
rm -f "$RIG"/data/applications/*.desktop
while IFS='|' read -r id name icon; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nComment=Rig fixture\nIcon=%s\nExec=true\n' "$name" "$icon" > "$RIG/data/applications/$id.desktop"
done <<'E'
browser|Browser|internet-web-browser
terminal|Terminal|utilities-terminal
files|Files|system-file-manager
calculator|Calculator|accessories-calculator
music|Music|multimedia-audio-player
calendar|Calendar|office-calendar
notes|Notes|accessories-text-editor
settings|Settings|preferences-system
photos|Photos|camera-photo
mail|Mail|mail-client
video|Video|multimedia-video-player
maps|Maps|applications-internet
E
printf '%s\n' '{"onboarding":{"seen":true},"background":{"hooks":[]},"appearance":{"theme":{"appColorScheme":"dark"}},"search":{"style":"wheel"}}' > "$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1440x900 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_DATA_DIRS="$RIG/dup:$RIG/sys" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 20 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

# qs.log lines carry the time they arrived (seconds since the epoch), to count frames after a mark.
stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
: > "$RIG/qs.log"
setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
QS=$!
cfg() { qs ipc --pid "$QS" call config "$@"; }
sq() { qs ipc --pid "$QS" call search "$@"; }
homebuilds() { qs ipc --pid "$QS" call launcher status 2>/dev/null | jq -r '.homeBuilds // "?"' 2>/dev/null || echo "?"; }
# poke <seconds>: a file made and removed in the rig's data dir every 0.25 s (each one a rescan of the apps).
poke() { local end; end=$(( $(date +%s%N) + ${1%.*} * 1000000000 ))
    while (( $(date +%s%N) < end )); do : > "$RIG/data/.rig-poke"; sleep 0.12; rm -f "$RIG/data/.rig-poke"; sleep 0.13; done
}
# idle_frames <seconds>: frames rendered while the data dir is poked that long (one retry if not 0).
idle_frames() { local t0 n=-1
    for try in 1 2; do t0=$EPOCHREALTIME; poke "$1"; n=$(frames_since "$t0"); [[ "$n" == 0 ]] && break; done
    echo "$n"
}
for _ in $(seq 200); do cfg get search.style >/dev/null 2>&1 && break; sleep 0.1; done
cfg get search.style >/dev/null 2>&1 || fail "the shell didn't answer IPC"
grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
sfield() { sq status 2>/dev/null | jq -c "$1" 2>/dev/null || echo "?"; }
sexpect() { # sexpect <jq filter> <json value> <what>: waits up to 8 s
    local got
    for _ in $(seq 160); do got=$(sfield "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: $1 is $got, expected $2 (search status: $(sq status 2>&1))"
}
frames_since() { # frames_since <epoch seconds>: scene-graph frames logged after it (all windows)
    awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"
}
sexpect '.stage.window' 'false' "stage closed at start"
# The shell is still loading its own parts for a few seconds (bar, services): let that finish, and
# open and close the wheel once, so the idle count below is the face's and nothing else's.
sleep 10
sq open; sexpect '[.stage.view]' '["wheel"]' "warm-up open"; sleep 4; sq close >/dev/null; sexpect '.stage.window' 'false' "warm-up closed"
sleep 1

# Churn: the apps rescanned (each entry replaced: it's in two data dirs) while the launcher is closed.
b0=$(homebuilds)
[[ "$b0" =~ ^[0-9]+$ ]] || fail "launcher status has no homeBuilds ($b0)"
frames=$(idle_frames 4)
b1=$(homebuilds)
[[ "$b1" == "$b0" ]] || fail "churn: the home list was rebuilt $((b1 - b0)) times while closed, with no app changed"
[[ "$frames" == 0 ]] || fail "churn: $frames frames rendered with the launcher closed while the apps were rescanned"
echo "ok: closed launcher: 0 home rebuilds and 0 frames over the rescans"

for id in "${FACES[@]}"; do
    cfg set search.face "\"$id\"" >/dev/null
    mark=$EPOCHREALTIME
    sq open
    sexpect '[.stage.view, .stage.face]' "[\"wheel\",\"$id\"]" "$id: the wheel draws the face (not the plain fallback)"
    sleep 3   # the opening and the wheel's settle
    frames=$(idle_frames 3)
    [[ "$frames" == 0 ]] || fail "$id: $frames frames rendered while idle (3 s after the opening, the apps rescanned)"
    WAYLAND_DISPLAY=wayland-rig grim "$RIG/previews/$id.png"
    magick "$RIG/previews/$id.png" -quality 80 "$RIG/previews/$id.webp"
    [[ "$(magick identify -format '%wx%h' "$RIG/previews/$id.webp")" == 1440x900 ]] || fail "$id: the preview isn't 1440x900"
    [[ -z "${PREVIEWS:-}" ]] || cp "$RIG/previews/$id.webp" "$ROOT/launcher-faces/$id/preview.webp"
    # close by IPC
    sq close >/dev/null 2>&1 || true
    sexpect '[.open, .stage.window]' '[false,false]' "$id: closed"
    # the face's own files logged nothing bad, and no fallback line
    if awk -v t="$mark" '$1 > t' "$RIG/qs.log" | grep -E "launcher-faces/$id/|lockscreens/|powermenus/|modules/lock/dh/" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined|not installed|failed'; then
        fail "$id: QML warnings above"
    fi
    if awk -v t="$mark" '$1 > t' "$RIG/qs.log" | grep -F "[launcher] face \"$id\""; then
        fail "$id: the wheel fell back to plain (log above)"
    fi
    echo "ok: $id draws, no warnings, 0 frames idle, preview taken ($RIG/previews/$id.webp)"
done
# Edits reach the launcher: an entry Quickshell updates in place, and a user override coming and going.
appfield() { qs ipc --pid "$QS" call launcher app "$1" 2>/dev/null | jq -c "$2" 2>/dev/null || echo "?"; }
aexpect() { # aexpect <id> <jq filter> <json value> <what>: waits up to 8 s
    local got
    for _ in $(seq 80); do got=$(appfield "$1" "$2"); [[ "$got" == "$3" ]] && return 0; sleep 0.1; done
    fail "$4: launcher app $1 | $2 is $got, expected $3"
}
rm -f "$RIG/dup/applications"
ED="$RIG/sys/applications/editor.desktop"
printf '[Desktop Entry]\nType=Application\nName=Editor\nExec=true\n' > "$ED"
aexpect editor '[.name, .command]' '["Editor",["true"]]' "a new app is listed"
sleep 1
printf '[Desktop Entry]\nType=Application\nName=Text Editor\nExec=true --edited\n' > "$ED.tmp"; mv "$ED.tmp" "$ED"
aexpect editor '[.name, .command]' '["Text Editor",["true","--edited"]]' "an edited Name= and Exec= (entry updated in place)"
printf '[Desktop Entry]\nType=Application\nName=My Editor\nExec=true --mine\n' > "$RIG/data/applications/editor.desktop"
aexpect editor '[.name, .command]' '["My Editor",["true","--mine"]]' "a user override"
rm -f "$RIG/data/applications/editor.desktop"
aexpect editor '[.name, .command]' '["Text Editor",["true","--edited"]]' "the user override removed"
rm -f "$ED"
aexpect editor '.' '' "the app removed"
echo "ok: edits, an override and its removal reach the launcher"
echo PASS

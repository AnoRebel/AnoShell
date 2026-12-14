#!/usr/bin/env bash
# Rig test for the bundled wheel faces (launcher-faces/<id>/): a headless 1440x900 sway with its own
# shell, XDG dirs (XDG_DATA_DIRS too: only the fixture apps below exist), D-Bus session and HOME.
# For each face id: search.face is set, the wheel opens, status reports that face drawn (not the plain
# fallback), the face's files log no QML warning and no "[launcher] face" fallback line, the stage
# renders 0 frames in the 3 s after the opening has ended (QSG_RENDER_TIMING; one retry in case the bar's
# clock ticks over), and its preview is taken (preview.webp, 1440x900, TZ=UTC, the fixture apps only).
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
[[ ${#FACES[@]} -gt 0 ]] || FACES=(hud reel neon sonar orrery astrolabe enso shield)
RIG="${RIG:-$(mktemp -d)}"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data/applications,cache,run,home,previews}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
# Fixture apps only (XDG_DATA_DIRS is the rig's data dir): names and icons, nothing of the user's.
# XDG_DATA_DIRS is the system's share minus applications/ (icons, mime, glib schemas stay); the rig's own
# XDG_DATA_HOME must not be in it too, or every fixture app is listed twice and the wheel churns.
mkdir -p "$RIG/share"
for e in /usr/share/*; do [[ "$(basename "$e")" == applications ]] || ln -sfn "$e" "$RIG/share/$(basename "$e")"; done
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

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_DATA_DIRS="$RIG/share" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS=""
cleanup() { for p in $QS $SWAY; do kill "$p" 2>/dev/null || true; done
    [[ -z "$RIG_BUS_PID" ]] || kill "$RIG_BUS_PID" 2>/dev/null || true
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

for id in "${FACES[@]}"; do
    [[ "$(cfg set search.face "\"$id\"")" ]] || true
    mark=$EPOCHREALTIME
    sq open
    sexpect '[.stage.view, .stage.face]' "[\"wheel\",\"$id\"]" "$id: the wheel draws the face (not the plain fallback)"
    sleep 3   # the opening and the wheel's settle
    frames=-1
    for try in 1 2; do
        t0=$EPOCHREALTIME
        sleep 3
        frames=$(frames_since "$t0")
        [[ "$frames" == 0 ]] && break
    done
    [[ "$frames" == 0 ]] || fail "$id: $frames frames rendered while idle (3 s after the opening)"
    WAYLAND_DISPLAY=wayland-rig grim "$RIG/previews/$id.png"
    magick "$RIG/previews/$id.png" -quality 80 "$RIG/previews/$id.webp"
    [[ "$(magick identify -format '%wx%h' "$RIG/previews/$id.webp")" == 1440x900 ]] || fail "$id: the preview isn't 1440x900"
    [[ -z "${PREVIEWS:-}" ]] || cp "$RIG/previews/$id.webp" "$ROOT/launcher-faces/$id/preview.webp"
    # close by IPC
    sq close >/dev/null 2>&1 || true
    sexpect '[.open, .stage.window]' '[false,false]' "$id: closed"
    # the face's own files logged nothing bad, and no fallback line
    if awk -v t="$mark" '$1 > t' "$RIG/qs.log" | grep -E "launcher-faces/$id/" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined|not installed|failed'; then
        fail "$id: QML warnings above"
    fi
    if awk -v t="$mark" '$1 > t' "$RIG/qs.log" | grep -F "[launcher] face \"$id\""; then
        fail "$id: the wheel fell back to plain (log above)"
    fi
    echo "ok: $id draws, no warnings, 0 frames idle, preview taken ($RIG/previews/$id.webp)"
done
echo PASS

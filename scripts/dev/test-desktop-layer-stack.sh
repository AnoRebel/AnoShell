#!/usr/bin/env bash
# Rig test: a desktop theme's layer stays above the wallpaper and under the shell's own desktop
# surfaces whatever maps first (modules/background/ShellBackground.qml, DesktopThemes.restack), in a
# nested Hyprland (a window on your desktop, its own instance signature; nothing reaches your real one)
# with a test shell on scratch XDG dirs, its own D-Bus session and runtime dir, GSETTINGS_BACKEND=memory.
# awww-daemon runs on the rig's runtime dir (never meets yours) and starts AFTER the shell, then is
# restarted, then a second output is created. Each time: Hyprland's layer list has the wallpaper on the
# Background layer and, on the Bottom layer, quickshell:desktopTheme under the pieces surfaces (pieces
# off: the theme's clock drawn in the layer's own window, no window of its own); and a grim of the output shows the
# layer's centre line (test-theme Layer.qml) over the green wallpaper.
# Run: bash scripts/dev/test-desktop-layer-stack.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
# dbus-run-session (our parent, exec'd above) kills its bus only when it exits normally: stop that bus by
# PID from the trap, so a killed or timed-out run doesn't leave a daemon behind. Only when we really are
# its child (RIG_DBUS inherited from elsewhere leaves RIG_BUS_PID empty: nothing of ours to stop).
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then   # comm is cut at 15 characters
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
rig_bus_stop() { [[ -z "$RIG_BUS_PID" ]] || kill "$RIG_BUS_PID" 2>/dev/null || true; }
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/scripts/dev/lib-nested-ws.sh"
RIG="${RIG:-$(mktemp -d)}"
REAL_RUN="${XDG_RUNTIME_DIR:?needs your session's runtime dir (the nested Hyprland's sockets)}"
HOST_WL="${WAYLAND_DISPLAY:?run this inside a Wayland session (Hyprland runs nested)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/desktop-themes,state,data,cache,run/hypr,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
rm -rf "$RIG/cfg/anoshell/desktop-themes/test-theme"
cp -r "$ROOT/scripts/dev/fixtures/desktop-themes/test-theme" "$RIG/cfg/anoshell/desktop-themes/test-theme"
CFG="$RIG/cfg/anoshell/config.json"
# The theme without its screen effect (it would tint the grim).
printf '%s\n' '{"onboarding":{"seen":true},"desktopTheme":{"id":"test-theme","parts":{"effect":false}}}' > "$CFG"
magick -size 64x64 xc:'#00ff00' "$RIG/green.png"
cat > "$RIG/hypr.lua" <<'LUA'
hl.config({ general = { gaps_in = 0, gaps_out = 0 }, misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })
hl.monitor({ output = "", mode = "1280x800@60", position = "auto", scale = 1 })
LUA

HL="" QS="" SIG="" AWWW=""
cleanup() {
    nested_ws_leave
    rig_bus_stop
    for p in $AWWW $QS $HL; do kill "$p" 2>/dev/null || true; done
    [[ -n "$SIG" ]] && { sleep 0.5; rm -rf -- "${REAL_RUN:?}/hypr/$SIG"; } # the nested instance's leftover socket dir
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

ls "$REAL_RUN/hypr" > "$RIG/hypr-before" 2>/dev/null || true
ls "$REAL_RUN" | grep '^wayland-[0-9]*$' > "$RIG/wl-before" || true
nested_ws_enter # the nested window on a fresh workspace of yours; back to yours on exit
env -u HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY="$HOST_WL" setsid Hyprland -c "$RIG/hypr.lua" >"$RIG/hypr.log" 2>&1 &
HL=$!
WL=""
for _ in $(seq 300); do
    SIG=$(comm -13 <(sort "$RIG/hypr-before") <(ls "$REAL_RUN/hypr" 2>/dev/null | sort) | head -1)
    WL=$(comm -13 <(sort "$RIG/wl-before") <(ls "$REAL_RUN" | grep '^wayland-[0-9]*$' | sort) | head -1)
    [[ -n "$SIG" && -n "$WL" && -S "$REAL_RUN/hypr/$SIG/.socket.sock" ]] && break
    sleep 0.1
done
[[ -n "$SIG" && -n "$WL" ]] || fail "nested Hyprland didn't start"
hc() { HYPRLAND_INSTANCE_SIGNATURE="$SIG" XDG_RUNTIME_DIR="$REAL_RUN" hyprctl "$@"; }
for _ in $(seq 50); do hc monitors >/dev/null 2>&1 && break; sleep 0.1; done
ln -sfn "$REAL_RUN/hypr/$SIG" "$RIG/run/hypr/$SIG"
ln -sf "$REAL_RUN/$WL" "$RIG/run/wayland-rig"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
export HYPRLAND_INSTANCE_SIGNATURE="$SIG" XDG_CURRENT_DESKTOP=Hyprland
unset NIRI_SOCKET DISPLAY SWAYSOCK

: > "$RIG/qs.log"
setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
QS=$!
for _ in $(seq 200); do qs ipc --pid "$QS" call config get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
qs ipc --pid "$QS" call config get bar.layout.height >/dev/null 2>&1 || fail "the shell didn't answer IPC"
loaded() { qs ipc --pid "$QS" call desktopLayer status 2>/dev/null | jq -c '[.[] | .loaded and .boot == 1]' 2>/dev/null || echo "?"; }

# Background-layer and Bottom-layer namespaces on <monitor>, in Hyprland's stacking order.
ns() { hc layers -j | jq -c --arg m "$1" --arg l "$2" '[.[$m].levels[$l][]?.namespace]'; }
check() { # check <monitor> <what>
    local bg bottom th pc
    for _ in $(seq 100); do
        bg=$(ns "$1" 0); bottom=$(ns "$1" 1)
        th=$(jq 'index("quickshell:desktopTheme")' <<<"$bottom")
        pc=$(jq '[index("quickshell:pieces"), index("quickshell:piece"), index("quickshell:themeClock")] | map(select(. != null)) | min' <<<"$bottom")
        # No pieces surface: pieces are off and the theme clock is drawn in the layer's own window.
        [[ "$bg" == *awww* && "$th" != null ]] && { [[ "$pc" == null ]] || (( th < pc )); } && break
        sleep 0.1
    done
    [[ "$bg" == *awww* ]] || fail "$2: no awww surface on $1's Background layer: $bg"
    [[ "$th" != null ]] && { [[ "$pc" == null ]] || (( th < pc )); } || fail "$2: Bottom layer on $1 is $bottom (want quickshell:desktopTheme under the pieces)"
    if [[ "$pc" == null ]]; then
        local lw mw
        mw=$(hc monitors -j | jq -r --arg m "$1" '.[] | select(.name == $m) | .width')
        for _ in $(seq 50); do # (a new output's clock registers a moment after its layer maps)
            lw=$(qs ipc --pid "$QS" call pieces autoClockDrawn 2>/dev/null | jq -r --arg m "$1" '.[$m].winW // 0' 2>/dev/null || echo "?")
            [[ "$lw" == "$mw" ]] && break
            sleep 0.1
        done
        [[ "$lw" == "$mw" ]] || fail "$2: the theme clock on $1 isn't in the layer window ($(qs ipc --pid "$QS" call pieces autoClockDrawn 2>&1))"
    fi
    # The layer's centre line over the green wallpaper; a point off it is the wallpaper.
    sleep 1.5 # past the layer's boot
    local w h line wall
    read -r w h < <(hc monitors -j | jq -r --arg m "$1" '.[] | select(.name == $m) | "\(.width) \(.height)"')
    grim -o "$1" "$RIG/shot.png"
    line=$(magick "$RIG/shot.png" -format "%[hex:p{$((w / 2)),$(((h - 2) / 2))}]" info:)
    wall=$(magick "$RIG/shot.png" -format "%[hex:p{$((w / 4)),$((h * 85 / 100))}]" info:)
    [[ "${wall:0:6}" == 00FF00 ]] || fail "$2: the wallpaper isn't showing on $1 (#$wall)"
    [[ "${line:0:6}" != 00FF00 ]] || fail "$2: the layer is under the wallpaper on $1 (centre #$line)"
    echo "ok: $2: on $1 the layer is over awww (#$line on #${wall:0:6}) and under the shell's desktop surfaces ($bottom)"
}

MON=$(hc monitors -j | jq -r '.[0].name')
for _ in $(seq 100); do [[ "$(loaded)" == '[true]' ]] && break; sleep 0.1; done
[[ "$(loaded)" == '[true]' ]] || fail "no theme layer: $(qs ipc --pid "$QS" call desktopLayer status 2>&1)"

# awww after the shell (as when it starts late at login).
start_awww() {
    setsid awww-daemon >"$RIG/awww.log" 2>&1 &
    AWWW=$!
    for _ in $(seq 100); do awww img --transition-type none "$RIG/green.png" >/dev/null 2>&1 && break; sleep 0.1; done
}
start_awww
check "$MON" "awww started after the shell"
# awww-daemon restarted.
kill "$AWWW"; wait "$AWWW" 2>/dev/null || true
start_awww
check "$MON" "awww restarted"
# A new output (hotplug): awww and the shell both put surfaces on it.
hc output create headless STACK-2 >/dev/null
for _ in $(seq 100); do [[ "$(loaded)" == '[true,true]' ]] && break; sleep 0.1; done
[[ "$(loaded)" == '[true,true]' ]] || fail "new output: no layer on it: $(qs ipc --pid "$QS" call desktopLayer status)"
awww img --transition-type none "$RIG/green.png" >/dev/null 2>&1 || true
check STACK-2 "a new output"
check "$MON" "the first output after the hotplug"
# Pieces on (a clock-faces piece), then the theme off and on: the layer maps last
# and the pieces re-map above it.
cfg() { local r; r=$(qs ipc --pid "$QS" call config "$@"); [[ "$r" == ok ]] || fail "config $*: $r"; }
cfg set pieces.screens "{\"$MON\":{\"page\":0,\"pages\":[[{\"uid\":\"c1\",\"id\":\"clock-faces\",\"x\":1,\"y\":1,\"w\":4,\"h\":2,\"settings\":{}}]]}}"
cfg set pieces.enable true
for _ in $(seq 100); do [[ "$(ns "$MON" 1)" == *'"quickshell:piece"'* ]] && break; sleep 0.1; done
cfg set desktopTheme.id '""'
for _ in $(seq 100); do [[ "$(loaded)" == '[]' ]] && break; sleep 0.1; done
cfg set desktopTheme.id '"test-theme"'
for _ in $(seq 100); do [[ "$(loaded)" == '[true,true]' ]] && break; sleep 0.1; done
check "$MON" "pieces on, the theme switched on after them"
[[ "$(ns "$MON" 1)" == *'"quickshell:pieces"'*'"quickshell:piece"'* || "$(ns "$MON" 1)" == *'"quickshell:piece"'*'"quickshell:pieces"'* ]] || fail "pieces on: $(ns "$MON" 1)"
echo PASS

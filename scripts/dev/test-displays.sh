#!/usr/bin/env bash
# Rig shot of Settings → Displays: a headless sway with its own shell, anod (ANOD_DISPLAY_DRYRUN=1:
# nothing is applied), XDG dirs, D-Bus session and HOME. A swaymsg shim answers get_outputs with
# fixtures/displays-outputs.json (HDMI-A-1 with 60 / 59.94 / 59.93 Hz 1080p and repeated 720p modes,
# as niri lists them), so the mode dropdown and the custom scale show real-looking data.
# Checks: the page loads without QML errors from DisplaysPage. Shots: $RIG/displays.png (closed),
# $RIG/displays-open.png (the mode dropdown open, through the rig pointer, never ydotool).
# Run: bash scripts/dev/test-displays.sh   (RIG=<dir> keeps the rig's files)
set -euo pipefail
# Its own bus with nothing D-Bus-activated (an activated portal would outlive the rig).
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"; mkdir -p "$RIG"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home,bin}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
printf '{"onboarding":{"seen":true}}\n' > "$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1600x1000 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"
REAL_SWAYMSG=$(command -v swaymsg)
cat > "$RIG/bin/swaymsg" <<SH
#!/bin/sh
[ "\$*" = "-r -t get_outputs" ] && exec cat "$ROOT/scripts/dev/fixtures/displays-outputs.json"
exec "$REAL_SWAYMSG" "\$@"
SH
chmod +x "$RIG/bin/swaymsg"
(cd "$ROOT/anod" && go build -o "$RIG/bin/anod" ./cmd/anod)

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC PATH="$RIG/bin:$PATH"
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory ANOD_DISPLAY_DRYRUN=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK UMBRIEL_SOCKET

SWAY="" QS="" ANOD="" PTR=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $ANOD $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $ANOD $PTR $SWAY; }
trap cleanup EXIT
fail() { echo "FAIL: $*"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
for _ in $(seq 50); do RIG_SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$RIG_SWAYSOCK" ]] && break; sleep 0.1; done
[[ -n "$RIG_SWAYSOCK" ]] || fail "no rig sway IPC socket"
export SWAYSOCK="$RIG_SWAYSOCK" XDG_CURRENT_DESKTOP=sway
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) || fail "couldn't build the rig pointer"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
pm() { echo "$*" >&7; sleep 0.15; }

setsid "$RIG/bin/anod" > "$RIG/anod.log" 2>&1 &
ANOD=$!
for _ in $(seq 50); do [[ -S "$RIG/run/ano/anod.sock" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/ano/anod.sock" ]] || fail "anod didn't start: $(tail -5 "$RIG/anod.log")"
grep -q "dry run\|DRYRUN" "$RIG/anod.log" || true
setsid qs -c ano > "$RIG/qs.log" 2>&1 &
QS=$!
q() { qs ipc --pid "$QS" call "$@"; }
for _ in $(seq 200); do q settings open >/dev/null 2>&1 && break; sleep 0.1; done
q settings page 11 >/dev/null || fail "the shell didn't answer IPC"
sleep 4
grim "$RIG/displays.png"
# The mode dropdown (its row at the right of "Mode" in a 1600×1000 rig).
pm move 1010 684 1600 1000; pm move 1011 684 1600 1000; pm down; pm up; sleep 1
grim "$RIG/displays-open.png"
if grep -E "DisplaysPage|displayModes" "$RIG/qs.log" | grep -Ei "warn|error|TypeError|ReferenceError|undefined"; then fail "QML errors on the Displays page"; fi
echo "ok: Displays page shot at $RIG/displays.png"

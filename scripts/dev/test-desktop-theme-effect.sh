#!/usr/bin/env bash
# Rig test for a desktop theme's screen effect (services/ScreenFilters.qml) on Hyprland: a nested
# Hyprland (a window on your desktop, its own instance signature; nothing reaches your real one) and a
# test shell with scratch XDG dirs, its own D-Bus session and runtime dir (so it never meets your anod),
# HOME, GSETTINGS_BACKEND=memory. The fixture test-theme (screen.frag.in) is copied into the rig.
# Checks: theme on, subtle -> the baked file (accent colours from the palette, strength 1.0) is the
# compositor's screen shader; strong -> the strong variant; effect part off / desktopTheme.screenEffect
# off / theme off -> your screen filter (sepia) is back; a filter chosen meanwhile waits behind the theme.
# (Clearing on shell exit is anod's job: the rig has no anod.)
# Run: bash scripts/dev/test-desktop-theme-effect.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
REAL_RUN="${XDG_RUNTIME_DIR:?needs your session's runtime dir (the nested Hyprland's sockets)}"
HOST_WL="${WAYLAND_DISPLAY:?run this inside a Wayland session (Hyprland runs nested)}"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/desktop-themes,state,data,cache,run/hypr,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
cp -r "$ROOT/scripts/dev/fixtures/desktop-themes/test-theme" "$RIG/cfg/anoshell/desktop-themes/test-theme"
CFG="$RIG/cfg/anoshell/config.json"
printf '%s\n' '{"onboarding":{"seen":true},"screenFilter":{"mode":"sepia"},"desktopTheme":{"id":"test-theme"}}' > "$CFG"
cat > "$RIG/hypr.lua" <<'LUA'
hl.config({ general = { gaps_in = 0, gaps_out = 0 }, misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })
hl.monitor({ output = "", mode = "1280x800@60", position = "0x0", scale = 1 })
LUA

HL="" QS="" SIG=""
cleanup() {
    for p in $QS $HL; do kill "$p" 2>/dev/null || true; done
    [[ -n "$SIG" ]] && { sleep 0.5; rm -rf -- "${REAL_RUN:?}/hypr/$SIG"; } # the nested instance's leftover socket dir
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

# The nested Hyprland: find its signature and wayland socket by what is new after it starts.
ls "$REAL_RUN/hypr" > "$RIG/hypr-before" 2>/dev/null || true
ls "$REAL_RUN" | grep '^wayland-[0-9]*$' > "$RIG/wl-before" || true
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
ipc() { qs ipc --pid "$QS" call "$@"; }
cfg() { local r; r=$(ipc config "$@"); [[ "$r" == ok ]] || fail "config $*: $r"; }
for _ in $(seq 200); do ipc config get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
ipc config get bar.layout.height >/dev/null 2>&1 || fail "the shell didn't answer IPC"

FRAG="$RIG/cache/anoshell/desktop-theme.frag"
FILTERS="$RIG/cfg/quickshell/ano/services/screenFilters" # the shell runs from the rig's symlink
SEPIA="$FILTERS/sepia.glsl"
shader() { hc -j getoption decoration:screen_shader | jq -r '.str // .value // ""'; }
expect_shader() { # expect_shader <path|""> <what>: waits up to 4 s
    local got
    for _ in $(seq 80); do got=$(shader); [[ "$got" == "$1" ]] && return 0; sleep 0.05; done
    fail "$2: screen shader is \"$got\", expected \"$1\""
}
vec() { grep -E "^const vec3 $1 =" "$FRAG" | sed -E 's/.*vec3\(([^)]*)\).*/\1/'; }
close() { # close "r, g, b" "#rrggbb": each within 0.003 of the colour
    awk -v a="$1" -v h="${2#\#}" 'BEGIN { split(a, v, /, */); ok = 1
        for (i = 0; i < 3; i++) { x = strtonum("0x" substr(h, 1 + 2 * i, 2)) / 255; d = v[i + 1] - x; if (d < 0) d = -d; if (d > 0.003) ok = 0 }
        exit !ok }'
}
status() { ipc desktopTheme status | jq -r "$1"; }

# On, subtle: the baked file with the palette's accents is the screen shader (not your sepia).
expect_shader "$FRAG" "theme on"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == true ]] || fail "themeEffectActive is not true"
close "$(vec accent)" "$(status .accent)" || fail "accent $(vec accent) isn't $(status .accent)"
close "$(vec accent2)" "$(status .accent2)" || fail "accent2 $(vec accent2) isn't $(status .accent2)"
grep -q '^const float strength = 1.0;' "$FRAG" && grep -q '^const float scanlines = 0.0;' "$FRAG" || fail "subtle variant not baked: $(grep -E 'strength|strong|scanlines' "$FRAG")"
! grep -q '@' "$FRAG" || fail "a placeholder is left in the baked file"
echo "ok: subtle: the baked file is the screen shader, accents $(vec accent) / $(vec accent2)"

# Strong.
cfg set desktopTheme.screenEffect '"strong"'
for _ in $(seq 60); do grep -q '^const float strength = 1.8;' "$FRAG" && break; sleep 0.05; done
grep -q '^const float strength = 1.8;' "$FRAG" && grep -q '^const float scanlines = 1.0;' "$FRAG" || fail "strong variant not baked"
expect_shader "$FRAG" "strong"
echo "ok: strong variant baked and applied"

# Off (the effect setting), the Effect part off, the theme off: your sepia is back each time.
cfg set desktopTheme.screenEffect '"off"'
expect_shader "$SEPIA" "screenEffect off"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == false ]] || fail "themeEffectActive after off"
cfg set desktopTheme.screenEffect '"subtle"'
expect_shader "$FRAG" "subtle again"
cfg set desktopTheme.parts.effect false
expect_shader "$SEPIA" "effect part off"
cfg reset desktopTheme.parts.effect
expect_shader "$FRAG" "effect part back on"
cfg set desktopTheme.id '""'
expect_shader "$SEPIA" "theme off"
echo "ok: effect off / part off / theme off: your sepia filter is back each time"

# On again; a user filter set meanwhile waits behind the theme.
cfg set desktopTheme.id '"test-theme"'
expect_shader "$FRAG" "theme on again"
cfg set screenFilter.mode '"grayscale"'
sleep 0.5
expect_shader "$FRAG" "a filter change while the theme is on"
cfg set desktopTheme.id '""'
expect_shader "$FILTERS/grayscale.glsl" "theme off: the filter chosen meanwhile"
echo "ok: a filter chosen while the theme is on waits behind it"
if grep -E "ScreenFilters\.qml|DesktopThemes\.qml|Directories\.qml" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|undefined'; then
    fail "QML warnings above"
fi
echo PASS

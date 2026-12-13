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
rm -f "$RIG"/cache/anoshell/desktop-theme-*.frag # a kept RIG's earlier bakes
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
for t in test-theme test-theme-b broken-effect; do cp -r "$ROOT/scripts/dev/fixtures/desktop-themes/$t" "$RIG/cfg/anoshell/desktop-themes/$t"; done
CFG="$RIG/cfg/anoshell/config.json"
printf '%s\n' '{"onboarding":{"seen":true},"screenFilter":{"mode":"sepia"},"desktopTheme":{"id":"broken-effect"}}' > "$CFG"
cat > "$RIG/hypr.lua" <<'LUA'
hl.config({ general = { gaps_in = 0, gaps_out = 0 }, misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })
hl.monitor({ output = "", mode = "1280x800@60", position = "0x0", scale = 1 })
LUA

HL="" QS="" SIG=""
cleanup() {
    nested_ws_leave
    rig_bus_stop
    for p in $QS $HL; do kill "$p" 2>/dev/null || true; done
    [[ -n "$SIG" ]] && { sleep 0.5; rm -rf -- "${REAL_RUN:?}/hypr/$SIG"; } # the nested instance's leftover socket dir
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

# The nested Hyprland: find its signature and wayland socket by what is new after it starts.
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
ipc() { qs ipc --pid "$QS" call "$@"; }
cfg() { local r; r=$(ipc config "$@"); [[ "$r" == ok ]] || fail "config $*: $r"; }
for _ in $(seq 200); do ipc config get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
ipc config get bar.layout.height >/dev/null 2>&1 || fail "the shell didn't answer IPC"

BAKES="$RIG/cache/anoshell" FRAG=""
bakes() { ls "$BAKES"/desktop-theme-*.frag 2>/dev/null || true; }
FILTERS="$RIG/cfg/quickshell/ano/services/screenFilters" # the shell runs from the rig's symlink
SEPIA="$FILTERS/sepia.glsl"
shader() { hc -j getoption decoration:screen_shader | jq -r '.str // .value // ""'; }
expect_shader() { # expect_shader <path|""> <what>: waits up to 4 s
    local got
    for _ in $(seq 80); do got=$(shader); [[ "$got" == "$1" ]] && return 0; sleep 0.05; done
    fail "$2: screen shader is \"$got\", expected \"$1\""
}
expect_frag() { # the theme's bake (desktop-theme-<hash>.frag) is the screen shader: FRAG is its path
    local got
    for _ in $(seq 80); do
        got=$(shader)
        [[ "$got" =~ ^$BAKES/desktop-theme-[0-9a-f]+\.frag$ && -f "$got" ]] && { FRAG=$got; return 0; }
        sleep 0.05
    done
    fail "$1: screen shader is \"$got\", expected a bake in $BAKES"
}
vec() { grep -E "^const vec3 $1 =" "$FRAG" | sed -E 's/.*vec3\(([^)]*)\).*/\1/'; }
close() { # close "r, g, b" "#rrggbb": each within 0.003 of the colour
    awk -v a="$1" -v h="${2#\#}" 'BEGIN { split(a, v, /, */); ok = 1
        for (i = 0; i < 3; i++) { x = strtonum("0x" substr(h, 1 + 2 * i, 2)) / 255; d = v[i + 1] - x; if (d < 0) d = -d; if (d > 0.003) ok = 0 }
        exit !ok }'
}
status() { ipc desktopTheme status | jq -r "$1"; }

# A theme whose template can't be read, at start: your sepia is on (not left unfiltered), nothing baked.
expect_shader "$SEPIA" "broken template at start"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == false && -z "$(bakes)" ]] || fail "broken template: $(ipc screenFilter status)"
echo "ok: a template that can't be read: your filter is on from the start"

cfg set desktopTheme.id '"test-theme"'
# On, subtle: the baked file with the palette's accents is the screen shader (not your sepia).
expect_frag "theme on"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == true ]] || fail "themeEffectActive is not true"
close "$(vec accent)" "$(status .accent)" || fail "accent $(vec accent) isn't $(status .accent)"
close "$(vec accent2)" "$(status .accent2)" || fail "accent2 $(vec accent2) isn't $(status .accent2)"
grep -q '^const float strength = 1.0;' "$FRAG" && grep -q '^const float scanlines = 0.0;' "$FRAG" || fail "subtle variant not baked: $(grep -E 'strength|strong|scanlines' "$FRAG")"
! grep -q '@' "$FRAG" || fail "a placeholder is left in the baked file"
echo "ok: subtle: the baked file is the screen shader, accents $(vec accent) / $(vec accent2)"

# Strong.
cfg set desktopTheme.screenEffect '"strong"'
for _ in $(seq 60); do FRAG=$(shader); grep -q '^const float strength = 1.8;' "$FRAG" 2>/dev/null && break; sleep 0.05; done
grep -q '^const float strength = 1.8;' "$FRAG" && grep -q '^const float scanlines = 1.0;' "$FRAG" || fail "strong variant not baked"
expect_frag "strong"
echo "ok: strong variant baked and applied"

# Off (the effect setting), the Effect part off, the theme off: your sepia is back each time.
cfg set desktopTheme.screenEffect '"off"'
expect_shader "$SEPIA" "screenEffect off"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == false ]] || fail "themeEffectActive after off"
cfg set desktopTheme.screenEffect '"subtle"'
expect_frag "subtle again"
cfg set desktopTheme.parts.effect false
expect_shader "$SEPIA" "effect part off"
cfg reset desktopTheme.parts.effect
expect_frag "effect part back on"
cfg set desktopTheme.id '""'
expect_shader "$SEPIA" "theme off"
echo "ok: effect off / part off / theme off: your sepia filter is back each time"

# On again; a user filter set meanwhile waits behind the theme.
cfg set desktopTheme.id '"test-theme"'
expect_frag "theme on again"
cfg set screenFilter.mode '"grayscale"'
sleep 0.5
expect_frag "a filter change while the theme is on"
cfg set desktopTheme.id '""'
expect_shader "$FILTERS/grayscale.glsl" "theme off: the filter chosen meanwhile"
echo "ok: a filter chosen while the theme is on waits behind it"
# A -> B directly: B's template, nothing of A's bake left; then a theme whose template is gone: your filter.
cfg set desktopTheme.id '"test-theme"'
expect_frag "A on"
grep -q 'theme A' "$FRAG" || fail "A's template not baked"
cfg set desktopTheme.id '"test-theme-b"'
for _ in $(seq 80); do FRAG=$(shader); grep -q 'theme B' "$FRAG" 2>/dev/null && break; sleep 0.05; done
expect_frag "A -> B"
grep -q 'theme B' "$FRAG" && ! grep -q 'theme A' "$FRAG" || fail "A -> B: $(grep -E '^// theme' "$FRAG")"
for _ in $(seq 40); do [[ "$(bakes | wc -l)" == 1 ]] && break; sleep 0.05; done
[[ "$(bakes)" == "$FRAG" ]] || fail "A -> B: bakes left behind: $(bakes)"
cfg set desktopTheme.id '"broken-effect"'
expect_shader "$FILTERS/grayscale.glsl" "B -> broken template: B's shader left behind"
[[ "$(ipc screenFilter status | jq -c .themeEffectActive)" == false ]] || fail "broken template: effect still active"
echo "ok: A -> B leaves nothing of A; B -> a theme with no template falls back to your filter"

# Anti-flashbang on top of the theme's effect, then off: the effect comes back.
cfg set desktopTheme.id '"test-theme"'
expect_frag "theme on for anti-flashbang"
ipc antiFlashbang enable >/dev/null
expect_shader "$RIG/cfg/quickshell/ano/services/antiFlashbang/anti-flashbang.glsl" "anti-flashbang on"
ipc antiFlashbang disable >/dev/null
expect_frag "anti-flashbang off: the theme's effect is back"
echo "ok: anti-flashbang over the theme's effect, then the effect comes back"

# A palette change re-bakes with the new colours under a new path (Hyprland may keep a shader it has
# read under the same path), and the old bake is removed: B is neon-toned, its Colours part off gives
# the palette's own accents.
cfg set desktopTheme.id '"test-theme-b"'
expect_frag "B on"
F1=$FRAG; V1=$(vec accent)
cfg set desktopTheme.parts.colours false
for _ in $(seq 80); do [[ "$(shader)" != "$F1" ]] && break; sleep 0.05; done
expect_frag "palette change"
[[ "$FRAG" != "$F1" ]] || fail "palette change: the same shader path ($F1)"
V2=$(vec accent); [[ "$V2" != "$V1" ]] || fail "palette change: same accent $V1"
close "$V2" "$(status .accent)" || fail "palette change: baked $V2, palette $(status .accent)"
for _ in $(seq 40); do [[ "$(bakes)" == "$FRAG" ]] && break; sleep 0.05; done
[[ "$(bakes)" == "$FRAG" ]] || fail "palette change: bakes left behind: $(bakes)"
echo "ok: a palette change re-bakes ($V1 -> $V2) under a new path, the old bake removed"

if grep -E "ScreenFilters\.qml|DesktopThemes\.qml|Directories\.qml" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|undefined'; then
    fail "QML warnings above"
fi
echo PASS

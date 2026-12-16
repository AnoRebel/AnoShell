#!/usr/bin/env bash
# Rig test for the welcome wizard (modules/onboarding/Welcome.qml): a headless sway with its own shell,
# XDG dirs, D-Bus session, HOME and TZ=UTC; a stand-in anod (fixtures/fake-anod.py) answering
# keybinds.active with a fixed set. An empty config opens it by itself and Skip leaves exactly
# {"onboarding":{"seen":true}}; IPC choose refuses other keys and bad JSON; `anos welcome` (built from
# this tree) opens it; every step is visited; Enter moves on; each pick previews live (config get, the
# desktop theme's one layer, lock screen and power menu, after a second theme and Back); later picks don't
# switch the theme off and on; AI "Not now" drops its key; Skip (and Esc) leave config.json
# byte-identical and the theme gone; Finish writes the chosen keys; a rerun's AI step shows the engine
# you have and pi keeps a work mode; "Where things are" reads the chords from
# keybinds.active; no QML warnings from Welcome.qml.
# Run: bash scripts/dev/test-welcome.sh   (RIG=<dir> keeps the rig's files and logs there; SHOT=<file.png>
# also saves the card on the Desktop theme step with HUD previewed)
set -euo pipefail
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run/ano,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
SEED='{"onboarding":{"seen":true},"background":{"hooks":[]},"appearance":{"theme":{"appColorScheme":"dark"}}}'
printf '%s\n' "$SEED" > "$CFG"
printf 'output HEADLESS-1 resolution 1920x1080 position 0,0\ndefault_border none\nseat * hide_cursor 1\n' > "$RIG/sway.conf"
cat > "$RIG/replies.json" <<'EOF'
{"keybinds.active": {"binds": [
  {"chord": "Super+A", "action": "shell", "args": ["search", "toggle"], "label": "shell search toggle", "submap": ""},
  {"chord": "Super+Comma", "action": "shell", "args": ["settings", "toggle"], "label": "shell settings toggle", "submap": ""},
  {"chord": "Super+B", "action": "shell", "args": ["sidebarLeft", "toggle"], "label": "shell sidebarLeft toggle", "submap": ""},
  {"chord": "Super+N", "action": "shell", "args": ["sidebarRight", "toggle"], "label": "shell sidebarRight toggle", "submap": ""},
  {"chord": "Super+Q", "action": "window.close", "args": [], "label": "window.close", "submap": ""}
 ], "unbound": [{"chord": "Super+Slash", "action": "shell", "args": ["cheatsheet", "toggle"], "label": "", "submap": ""}], "migrated": true}}
EOF
echo '{}' > "$RIG/profile.json"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" ANOD=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $ANOD $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $ANOD $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

(cd "$ROOT/anod" && go build -o "$RIG/anos" ./cmd/anos) || fail "anos didn't build"

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

python3 -I "$ROOT/scripts/dev/fixtures/fake-anod.py" "$RIG/run/ano/anod.sock" "$RIG/profile.json" "$RIG/fake-anod.log" "$RIG/replies.json" &
ANOD=$!
for _ in $(seq 50); do [[ -S "$RIG/run/ano/anod.sock" ]] && break; sleep 0.1; done

: > "$RIG/qs.log"
q() { qs ipc --pid "$QS" call "$@"; }
start_shell() {
    setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
    QS=$!
    for _ in $(seq 200); do q config get onboarding.seen >/dev/null 2>&1 && break; sleep 0.1; done
    q config get onboarding.seen >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
stop_shell() { kill "$QS" 2>/dev/null || true; reap_pids "$QS"; QS=""; }

st() { q welcome state 2>/dev/null || echo '{}'; }
until_ok() { local what=$1; shift; for _ in $(seq 120); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; fail "$what (state: $(st))"; }
is() { jq -e "$1" <<<"$(st)"; }
get() { q config get "$1"; }
theme() { q desktopTheme status; }
goto() { # goto <step name>: Next until that step is shown
    for _ in $(seq 12); do [[ "$(st | jq -r .name)" == "$1" ]] && return 0; q welcome next >/dev/null; done
    fail "never reached step $1"
}
pick() { local r; r=$(q welcome choose "$1" "$2"); [[ "$r" == ok ]] || fail "choose $1 $2: $r"; }
same_cfg() { cmp -s "$RIG/before.json" "$CFG"; }
lay() { q desktopLayer status 2>/dev/null || echo '[]'; }

# A first start: an empty config opens the wizard by itself; Skip leaves only onboarding.seen.
echo '{}' > "$CFG"
start_shell
until_ok "an empty config opens the wizard" is '.open and .step == 0'
goto "Desktop theme"; pick desktopTheme.id '"hud"'; goto Launcher; pick search.style '"trie"'
until_ok "first start: HUD previewed" bash -c "qs ipc --pid $QS call desktopTheme status | jq -e '.active == \"hud\"'"
q welcome close >/dev/null
until_ok "first start: Skip closes" is '.open == false'
# The sidebars write their one-time panel layout (sidebar.panels) on any first start, wizard or not
# (modules/sidebars/Arrange.qml); everything else must be onboarding.seen alone.
only_seen() { [[ "$(jq -cS 'del(.sidebar.panels) | if .sidebar == {} then del(.sidebar) else . end' "$CFG")" == '{"onboarding":{"seen":true}}' ]]; }
for _ in $(seq 40); do only_seen && break; sleep 0.1; done
only_seen || fail "first start: Skip left $(jq -c 'del(.sidebar.panels)' "$CFG")"
stop_shell
echo "ok: an empty config opens the wizard; Skip leaves {\"onboarding\":{\"seen\":true}} (and the sidebars' own first-start sidebar.panels)"

printf '%s\n' "$SEED" > "$CFG"
start_shell
cp "$CFG" "$RIG/before.json"

# IPC choose takes only the wizard's keys and JSON.
q welcome open >/dev/null
until_ok "open" is '.open'
[[ "$(q welcome choose lock.screen '"x"')" == error:* ]] || fail "choose took a key that isn't the wizard's"
[[ "$(q welcome choose search.style 'not json')" == error:* ]] || fail "choose took bad JSON"
is '.choices == {}' >/dev/null || fail "a refused choose left a pick"
q welcome close >/dev/null; until_ok "closed" is '.open == false'
same_cfg || fail "refused picks changed config.json"
echo "ok: IPC choose refuses keys that aren't the wizard's and bad JSON, with an error"

# `anos welcome` must reach this rig's shell only: it addresses `qs -c ano`, so check that's just ours.
[[ "$(qs list -c ano -j | jq -r '[.[].pid] | join(" ")')" == "$QS" ]] || fail "qs list sees other ano shells: $(qs list -c ano -j)"
"$RIG/anos" welcome >/dev/null || fail "anos welcome failed"
until_ok "anos welcome opens step 1 of 12" is '.open and .step == 0 and .name == "Welcome" and .count == 12'
echo "ok: anos welcome opens the wizard (12 steps)"

theme0=$(theme | jq -c '{active, lockScreen, powerMenu}')
pass_through() { # visits every step, picking on each; leaves the wizard on the last step
    goto Panels; pick panelFamily '"clean"'; goto Bar
    pick bar.style '"classic"'; pick bars.0.edge '"bottom"'; goto Look
    pick appearance.look '"ink"'; goto "Desktop theme"
    pick desktopTheme.id '"neon-noir"'; pick desktopTheme.id '"hud"'; goto Launcher
    q welcome back >/dev/null; until_ok "Back to the theme step" is '.name == "Desktop theme"'; goto Launcher
    pick search.style '"wheel"'; goto Sidebars
    pick sidebar.leftSide '"right"'; pick sidebar.rightSide '"left"'; goto Wallpapers; goto "Display & cursor"; goto AI
    pick ai.defaultEngine '"pi"'
    pick ai.defaultEngine null
    is '(.choices | has("ai.defaultEngine")) | not' >/dev/null || fail "AI: Not now left its key in the picks"
    pick ai.defaultEngine '"pi"'
    goto Keybinds; goto "Where things are"
}
pass_through
is '.previewing' >/dev/null || fail "nothing previewing after the picks"
for kv in 'panelFamily "clean"' 'bar.style "classic"' 'appearance.look "ink"' 'desktopTheme.id "hud"' 'search.style "wheel"' \
          'sidebar.leftSide "right"' 'sidebar.rightSide "left"' 'ai.defaultEngine "pi"'; do
    set -- $kv
    [[ "$(get "$1")" == "$2" || "\"$(get "$1")\"" == "$2" ]] || fail "preview: $1 is $(get "$1"), not $2"
done
[[ "$(get bars | jq -r '.[0].edge')" == bottom ]] || fail "preview: bars.0.edge isn't bottom"
until_ok "the HUD theme is active while previewed" bash -c "qs ipc --pid $QS call desktopTheme status | jq -e '.active == \"hud\"'"
themeP=$(theme | jq -c '{active, lockScreen, powerMenu}')
for f in active lockScreen powerMenu; do
    [[ "$(jq -c ".$f" <<<"$themeP")" != "$(jq -c ".$f" <<<"$theme0")" ]] || fail "HUD previewed: $f is still $(jq -c ".$f" <<<"$theme0")"
done
until_ok "one HUD layer shown" bash -c "qs ipc --pid $QS call desktopLayer status | jq -e 'length == 1 and .[0].loaded and (.[0].source | test(\"/hud/\"))'"
same_cfg || fail "a preview wrote config.json"
# No flicker: later picks don't touch the previewed theme.
sw=$(theme | jq .switches)
pick search.style '"trie"'; pick sidebar.leftSide '"left"'; pick search.style '"wheel"'; pick sidebar.leftSide '"right"'
sleep 0.3
[[ "$(theme | jq .switches)" == "$sw" ]] || fail "later picks switched the theme off and on (switches $sw → $(theme | jq .switches))"
echo "ok: every step visited; each pick shows live (config; HUD after Neon Noir and Back: one HUD layer, its lock screen and power menu) and nothing is written; later picks leave the theme alone (no flicker)"

# Where things are: chords from keybinds.active; an action it doesn't bind says so.
is '[.binds[] | select(.label == "Launcher")][0].chord == "Super+A"' >/dev/null || fail "Where: launcher chord ($(st | jq -c .binds))"
is '[.binds[] | select(.label == "Controls sidebar")][0].chord == "Super+N"' >/dev/null || fail "Where: controls chord"
is '[.binds[] | select(.label | test("cheatsheet"))][0].chord == ""' >/dev/null || fail "Where: unbound cheatsheet should have no chord"
grep -qx 'keybinds.active' "$RIG/fake-anod.log" || fail "Where: keybinds.active was never asked"
echo "ok: Where things are lists the chords anod's keybinds.active reports (unbound: no key)"

# Skip: everything back, byte for byte, theme included.
q welcome close >/dev/null
until_ok "Skip closes" is '.open == false and .previewing == false'
same_cfg || { diff <(jq -S . "$RIG/before.json") <(jq -S . "$CFG") || true; fail "Skip changed config.json"; }
[[ "$(get panelFamily)" != clean && "$(get desktopTheme.id)" != hud && "$(get search.style)" != wheel ]] || fail "Skip left previewed values live"
until_ok "Skip: the theme's layer, lock screen and power menu back" bash -c "[[ \$(qs ipc --pid $QS call desktopTheme status | jq -c '{active, lockScreen, powerMenu}') == '$theme0' ]]"
# No layer: desktopLayer's handler goes with its windows ("Target not found"), or none is loaded.
until_ok "Skip: no layer left" bash -c "r=\$(qs ipc --pid $QS call desktopLayer status 2>&1); [[ \$r == *'Target not found'* ]] || jq -e 'all(.[]; .loaded | not)' <<<\"\$r\""
echo "ok: Skip puts every previewed value back; config.json byte-identical; no theme layer, lock screen or power menu left"

# Esc on the card: same as Skip (keyboard focus comes with the card).
q welcome open >/dev/null
until_ok "reopen" is '.open and .step == 0'
sleep 1
pick panelFamily '"minimal"'
WAYLAND_DISPLAY=wayland-rig wtype -s 300 -k Return
until_ok "Enter moves to the next step" is '.step == 1'
WAYLAND_DISPLAY=wayland-rig wtype -s 300 -k Escape
until_ok "Esc skips" is '.open == false'
same_cfg || fail "Esc changed config.json"
echo "ok: Enter is Next; Esc skips and leaves config.json byte-identical"

# Finish: the chosen keys written.
q welcome open >/dev/null
until_ok "reopen" is '.open and .step == 0'
if [[ -n "${SHOT:-}" ]]; then
    pick desktopTheme.id '"hud"'; goto "Desktop theme"; sleep 3
    WAYLAND_DISPLAY=wayland-rig grim "$RIG/full.png"
    echo "shot: $RIG/full.png"
    q welcome close >/dev/null; until_ok "closed after the shot" is '.open == false'
    q welcome open >/dev/null; until_ok "reopen" is '.open and .step == 0'
fi
pass_through
q welcome next >/dev/null
until_ok "Finish closes" is '.open == false and .previewing == false'
for _ in $(seq 40); do jq -e '.search.style == "wheel"' "$CFG" >/dev/null 2>&1 && break; sleep 0.1; done
jq -e '.panelFamily == "clean" and .bar.style == "classic" and .bars[0].edge == "bottom" and .appearance.look == "ink"
    and .desktopTheme.id == "hud" and .search.style == "wheel" and .sidebar.leftSide == "right" and .sidebar.rightSide == "left"
    and .ai.defaultEngine == "pi" and .onboarding.seen == true
    and .appearance.theme.appColorScheme == "dark" and (.background.wallpaperDir == null)' "$CFG" >/dev/null \
    || { cat "$CFG"; fail "Finish didn't write the chosen keys"; }
echo "ok: Finish writes the chosen keys (the AI engine only, no key anywhere)"
grep -rqiE 'apikey|api_key|"key"' "$CFG" && fail "a key-looking field in config.json"

# A rerun shows the AI engine you have; picking pi keeps your work mode.
q config set ai.defaultEngine '"http"' >/dev/null; q config set ai.defaultMode '"work"' >/dev/null
q welcome open >/dev/null
until_ok "rerun opens" is '.open and .step == 0'
goto AI
is '.aiShown == "http"' >/dev/null || fail "rerun: the AI step doesn't show the current engine ($(st | jq -c .aiShown))"
pick ai.defaultEngine '"pi"'
goto "Where things are"; q welcome next >/dev/null
until_ok "rerun: Finish closes" is '.open == false'
for _ in $(seq 40); do jq -e '.ai.defaultEngine == "pi"' "$CFG" >/dev/null 2>&1 && break; sleep 0.1; done
jq -e '.ai.defaultEngine == "pi" and .ai.defaultMode == "work"' "$CFG" >/dev/null || fail "rerun: pi overwrote the work mode ($(jq -c .ai "$CFG"))"
echo "ok: a rerun's AI step shows the engine you have; picking pi keeps your work mode"

warn=$(grep -E 'onboarding/Welcome\.qml' "$RIG/qs.log" || true)
[[ -z "$warn" ]] || fail "QML warnings from Welcome.qml: $warn"
echo "ok: no QML warnings from Welcome.qml"
echo "PASS"

#!/usr/bin/env bash
# Rig test for the launcher core (services/Launcher.qml): a headless sway with its own shell, XDG dirs,
# D-Bus session and HOME, no anod. The fixture plugins (scripts/dev/fixtures/plugins/: test-results with
# the prefix "tr ", test-results-any with none) are copied into the rig's ~/.config/anoshell/plugins/ and
# turned on, and a fixture app (Exec touches a file) is installed in the rig's XDG_DATA_HOME.
# Checks: `launcher status` answers; "tr x" yields the test-results group with its prefix (and the
# no-prefix one too); a no-prefix query yields only test-results-any; "" yields no groups and the home
# list; launching the fixture app runs it and writes search.launchCounts (and recents); a second launch
# counts 2; `launcher style wheel` saves search.style, an unknown style is refused; the resolved
# branch style is organic with no theme; no QML warnings from the touched files.
# The list style (modules/search/Search.qml on the core), typed into with wtype: `search open` shows the
# list window and filters on every key (typing then Down highlights a row of the list shown then);
# "zqx" + Enter launches the fixture app; Esc closes it and the query is empty after; "fire"
# typed with Enter at once launches Firefox (a rig stand-in) though emoji and the no-prefix plugin trail;
# a right-click's actions menu (`search actions <id>`, as a right-click calls it) lists the fixture's
# [Desktop Action]; Ctrl+Tab saves the next style.
# The stage (modules/launcher/LauncherStage.qml) and the wheel: with style wheel, `search open` maps the
# stage window with the wheel loaded and no list window; the fixture plugin's result rides the rim; "2+2"
# puts the calculator at the pointer; "zqx" + Enter launches the fixture app; Ctrl+Tab saves trie;
# Ctrl+Tab then Esc within 100 ms leaves no stage window or view behind; reopening in trie, then
# wheel, then list works; Esc clears the query first, then closes.
# A real right-click in every style (list, wheel, trie, catalogue): the rig's own seat pointer (swaymsg
# seat - cursor, never ydotool; fixtures/rig-pointer.c gives the device-less seat a pointer) goes to the fixture app where the style shows it (`search pointOf`) and
# presses button 3; the actions menu opens for that app, at the pointer, inside the window; then ↓ and
# Enter run the highlighted action (its file), not the app under the menu.
# The trie (modules/launcher/LauncherTrie.qml): "tr x" walks into the fixture group's branch (its
# results the leaves); Backspace climbs back out; "zq" walks to the fixture app with the no-prefix
# plugin's bud on the trunk and the other apps ruled out; ← climbs to the fork above; "2+2" is one
# calculator leaf, chosen, and Enter copies the answer; "tr x" + Enter runs the group's result; the
# fixture's manifest keyword ("tk zz") summons its own branch; "zqx" + Enter launches; the stage's
# actions menu opens in the trie.
# The catalogue (modules/launcher/LauncherCatalogue.qml): opens at the most-used drawer (the most
# launched app the front card), ↓ flips, →/← change drawers; "tr x" opens the fixture group's drawer and
# Enter runs its card; "3+4" opens the calculator's card and Enter copies 7; "zq" opens the Z drawer
# holding what's found, the no-prefix plugin a drawer too, Tab moves on keeping the query; "tk zz" opens
# the keyword plugin's drawer; "zqx" + Enter launches; the stage's actions menu opens in it.
# Faces (services/LauncherFaces.qml; fixtures scripts/dev/fixtures/launcher-faces/ copied into the rig's
# ~/.config/anoshell/launcher-faces/): search.face "test-face" → the wheel draws it; "broken-face" (doesn't
# compile), an id with no package and a selected face whose folder is deleted → the plain face, one log
# line each however often the wheel opens; the HUD desktop theme on → face "hud" and branch style circuit
# resolved (the wheel draws hud's package when there is one, else plain), the standalone Settings shows
# "Set by HUD" on search.face and search.branchStyle; config.json as it was (but desktopTheme.id) after
# the theme on → off; the Launcher face part off → your face and auto branch style organic; a face
# folder named "plain" is ignored (logged) and search.face "plain" is the plain face.
# Run: bash scripts/dev/test-launcher.sh   (RIG=<dir> keeps the rig's files and logs there)
set -euo pipefail
# Its own D-Bus session that activates nothing (fixtures/rig-session-bus.conf).
[[ -n "${RIG_DBUS:-}" ]] || exec env RIG_DBUS=1 dbus-run-session --config-file="$(dirname "$0")/fixtures/rig-session-bus.conf" -- bash "$0" "$@"
RIG_BUS_PID=""
if [[ "$(ps -o comm= -p "$PPID")" == dbus-run-sessio* ]]; then   # comm is cut at 15 characters
    for p in $(pgrep -x -P "$PPID" dbus-daemon || true); do
        [[ "$(ps -o args= -p "$p")" == *rig-session-bus.conf* ]] && RIG_BUS_PID=$p
    done
fi
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RIG="${RIG:-$(mktemp -d)}"
RIG="$(cd "$RIG" && pwd)"   # absolute: Qt and GLib ignore a relative XDG path
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell/plugins,cfg/anoshell/launcher-faces,state,data/applications,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
for p in test-results test-results-any; do
    rm -rf "$RIG/cfg/anoshell/plugins/$p"
    cp -r "$ROOT/scripts/dev/fixtures/plugins/$p" "$RIG/cfg/anoshell/plugins/$p"
done
for f in test-face broken-face; do
    rm -rf "$RIG/cfg/anoshell/launcher-faces/$f"
    cp -r "$ROOT/scripts/dev/fixtures/launcher-faces/$f" "$RIG/cfg/anoshell/launcher-faces/$f"
done
rm -f "$RIG"/launched*
printf '[Desktop Entry]\nType=Application\nName=Zqx Fixture\nComment=Launcher test app\nExec=touch %s/launched\nActions=second;\n\n[Desktop Action second]\nName=Zqx Second Window\nExec=touch %s/launched-action\n' "$RIG" "$RIG" \
    > "$RIG/data/applications/zqx-fixture.desktop"
# Stands in for the system's Firefox (same id, so it wins): "fire" + Enter must open it.
printf '[Desktop Entry]\nType=Application\nName=Firefox\nComment=Rig stand-in\nExec=touch %s/launched-firefox\n' "$RIG" \
    > "$RIG/data/applications/firefox.desktop"
CFG="$RIG/cfg/anoshell/config.json"
printf '%s\n' '{"onboarding":{"seen":true},"background":{"hooks":[]},"search":{"userPlugins":["test-results","test-results-any"],"plugins":{"emoji":{"enable":true},"calculator":{"enable":true}}}}' > "$CFG"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" SET="" PTR=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $SET $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $SET $QS $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 30 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
# The rig sway's IPC socket, named on every swaymsg (never the session's own).
for _ in $(seq 50); do RIG_SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$RIG_SWAYSOCK" ]] && break; sleep 0.1; done
[[ -n "$RIG_SWAYSOCK" ]] || fail "no rig sway IPC socket"
# A pointer for the rig's seat (it has no input devices): scripts/dev/fixtures/rig-pointer.c.
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
"$RIG/rig-pointer" > "$RIG/pointer.log" 2>&1 &
PTR=$!
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"

: > "$RIG/qs.log"
setsid qs -c ano >>"$RIG/qs.log" 2>&1 &
QS=$!
lc() { qs ipc --pid "$QS" call launcher "$@"; }
cfg() { qs ipc --pid "$QS" call config "$@"; }
for _ in $(seq 200); do cfg get search.style >/dev/null 2>&1 && break; sleep 0.1; done
cfg get search.style >/dev/null 2>&1 || fail "the shell didn't answer IPC"
grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
lc status 2>/dev/null | jq -e . >/dev/null 2>&1 || fail "no launcher IPC target (status: $(lc status 2>&1 | head -1))"

field() { lc status 2>/dev/null | jq -c "$1" 2>/dev/null || echo "?"; }
expect() { # expect <jq filter> <json value> <what>: waits up to 5 s
    local got
    for _ in $(seq 100); do got=$(field "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: $1 is $got, expected $2 (status: $(lc status 2>&1))"
}

saved() { for _ in $(seq 100); do jq -e "$1" "$CFG" >/dev/null 2>&1 && return 0; sleep 0.05; done; return 1; }
expect '.open' 'false' "closed at start"
expect '.style' '"list"' "default style"
expect '.branchStyle' '"organic"' "auto branch style with no theme"
# The plugins compile asynchronously: wait for the prefix fixture's group.
lc query "tr x" >/dev/null
expect '[.groupList[] | select(.id == "test-results") | .prefix, .results, .trailing]' '["tr ",2,false]' "tr x: the prefix plugin's group"
expect '[.groupList[].id]' '["test-results","test-results-any"]' "tr x: both fixture groups, in package order"
expect '.query' '"tr x"' "query"
echo "ok: \"tr x\" yields the test-results group (prefix \"tr \", 2 results)"

lc query "zqx" >/dev/null
expect '[.groupList[].id]' '["test-results-any"]' "zqx: only the no-prefix plugin"
expect '.apps' '1' "zqx: the fixture app matches"
echo "ok: a no-prefix query yields the test-results-any group"

lc query "" >/dev/null
expect '.groups' '0' "empty query: no groups"
for _ in $(seq 100); do [[ "$(field .apps)" -gt 1 ]] 2>/dev/null && break; sleep 0.05; done
[[ "$(field .apps)" -gt 1 ]] || fail "empty query: the home list is empty"
echo "ok: an empty query shows the home list and no groups"

[[ "$(lc launch zqx-fixture)" == ok ]] || fail "launch zqx-fixture"
for _ in $(seq 60); do [[ -e "$RIG/launched" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched" ]] || fail "the fixture app didn't run (launch mode: $(qs ipc --pid "$QS" call apps launchMode))"
sleep 0.6 # past Config's write delay
[[ "$(cfg get search.launchCounts | jq -c '.["zqx-fixture"]')" == 1 ]] || fail "launchCounts after one launch: $(cfg get search.launchCounts)"
[[ "$(cfg get search.recentApps | jq -c '.[0]')" == '"zqx-fixture"' ]] || fail "recents: $(cfg get search.recentApps)"
saved '.search.launchCounts["zqx-fixture"] == 1' || fail "launchCounts not saved: $(jq -c .search "$CFG")"
lc launch zqx-fixture >/dev/null
saved '.search.launchCounts["zqx-fixture"] == 2' || fail "second launch: $(jq -c .search "$CFG")"
[[ "$(lc launch no-such-app)" != ok ]] || fail "launching a missing app said ok"
echo "ok: launching the fixture app runs it and saves search.launchCounts (1, then 2) and recents"

# ── The list style (Search.qml) on the core ──
sq() { qs ipc --pid "$QS" call search "$@"; }
sfield() { sq status 2>/dev/null | jq -c "$1" 2>/dev/null || echo "?"; }
sexpect() { # sexpect <jq filter> <json value> <what>: waits up to 5 s
    local got
    for _ in $(seq 100); do got=$(sfield "$1"); [[ "$got" == "$2" ]] && return 0; sleep 0.05; done
    fail "$3: $1 is $got, expected $2 (search status: $(sq status 2>&1))"
}
# wtype's virtual keyboard is new each call: wait for the compositor to take it (longer on a
# loaded machine, where a whole call was seen lost at 400 ms), and lead with a key that may be dropped.
WT_WAIT=${WT_WAIT:-700}
type() { wtype -s "$WT_WAIT" -k Shift_L "$@"; }
sq status 2>/dev/null | jq -e . >/dev/null 2>&1 || fail "no search status (got: $(sq status 2>&1 | head -1))"
# rclick <app id> <what>: right-click the app where the open style shows it, with the rig's seat pointer;
# its actions menu must open for it, at the pointer (or pushed back inside), wholly inside the window.
# Then ↓ Enter must run the highlighted desktop action, not launch the app under the menu.
rclick() {
    local xy="" box
    for _ in $(seq 60); do xy=$(sq pointOf "$1" 2>/dev/null || true); [[ -n "$xy" ]] && break; sleep 0.05; done
    [[ -n "$xy" ]] || fail "$2: $1 isn't shown (search status: $(sq status 2>&1))"
    sleep 0.8   # past the opening's motion: the app stays where it was found
    xy=$(sq pointOf "$1")
    swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor set $xy
    sleep 0.15
    swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor press button3
    swaymsg -s "$RIG_SWAYSOCK" -q seat - cursor release button3
    sexpect '.menuBox.app' "\"$1\"" "$2: a right-click on $1 at $xy opens its actions menu"
    box=$(sfield .menuBox)
    jq -e --arg xy "$xy" '($xy | split(" ") | map(tonumber)) as [$px, $py]
        | .x >= 0 and .y >= 0 and .x + .width <= .windowWidth and .y + .height <= .windowHeight
          and .x <= $px + 1 and .y <= $py + 1 and $px - .x < .width and $py - .y < .height + 8' <<<"$box" >/dev/null \
        || fail "$2: the menu isn't at the pointer ($xy) inside the window: $box"
    sexpect '.menu' '["Launch","Zqx Second Window"]' "$2: the menu lists the desktop action"
    rm -f "$RIG/launched" "$RIG/launched-action"
    type -k Down -k Return
    for _ in $(seq 60); do [[ -e "$RIG/launched-action" ]] && break; sleep 0.05; done
    [[ -e "$RIG/launched-action" ]] || fail "$2: ↓ Enter in the menu didn't run the highlighted action (menu: $box)"
    [[ ! -e "$RIG/launched" ]] || fail "$2: Enter with the menu open launched the app under it"
    sexpect '.open' 'false' "$2: closed after the action"
    echo "ok: $2: a right-click with the pointer opens $1's menu at the pointer; ↓ Enter runs the action"
}
lc query "" >/dev/null
sq open
sexpect '[.open, .window]' '[true,true]' "search open shows the list window"
rm -f "$RIG/launched"
type zqx
sexpect '.query' '"zqx"' "typed into the list"
sexpect '.selected' '{"kind":"app","id":"zqx-fixture"}' "zqx: the fixture app is first"
type -k Return
for _ in $(seq 60); do [[ -e "$RIG/launched" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched" ]] || fail "zqx + Enter didn't launch the fixture app"
sexpect '.open' 'false' "closed after a launch"
sexpect '[.window, .query]' '[false,""]' "window gone and query empty after closing"
echo "ok: search open shows the list; zqx + Enter launches the fixture app and closes it"

sq open
sexpect '[.open, .window]' '[true,true]' "reopened"
# Typing then Down at once: the highlight is on the row the list shows then, not on a row of a list
# that changes under it (the list filters on every key; read at once, inside the core's 150 ms debounce).
type fire -k Down
now=$(sfield .selected)
sleep 0.5
[[ "$now" == "$(sfield .selected)" ]] || fail "fire + Down: the highlight moved from $now to $(sfield .selected) once the query settled"
type -k Up
sexpect '.selected' '{"kind":"app","id":"firefox"}' "fire: Firefox is first"
expect '[.groupList[] | select(.trailing) | .id]' '["emoji","test-results-any"]' "fire: emoji and the no-prefix plugin trail"
type -k Escape
sexpect '[.open, .window, .query]' '[false,false,""]' "Esc closes the list and the query is empty after"
[[ ! -e "$RIG/launched-firefox" ]] || fail "Esc launched something"
echo "ok: Esc closes the list; the query is empty after"

sq open
sexpect '.open' 'true' "reopened"
type fire -k Return   # Enter in the same breath as the typing, before the query settles
for _ in $(seq 60); do [[ -e "$RIG/launched-firefox" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched-firefox" ]] || fail "fire + Enter didn't launch Firefox (selected: $(sfield .selected))"
sexpect '.open' 'false' "closed after fire + Enter"
echo "ok: fire + Enter launches Firefox with emoji and plugin results trailing"

sq open
sexpect '.open' 'true' "reopened"
[[ "$(sq actions zqx-fixture)" == ok ]] || fail "actions menu for zqx-fixture"
sexpect '.menu' '["Launch","Zqx Second Window"]' "the actions menu lists the desktop action"
type -k Escape
sexpect '[.menu, .open]' '[[],true]' "Esc closes the menu first"
type -k Escape
sexpect '.open' 'false' "then the list"
echo "ok: the actions menu lists the fixture's [Desktop Action]"

sq open
sexpect '.open' 'true' "reopened"
type zqx
sexpect '.selected' '{"kind":"app","id":"zqx-fixture"}' "zqx in the list"
rclick zqx-fixture "list"

sq open
sexpect '.open' 'true' "reopened"
type -M ctrl -k Tab -m ctrl
expect '.style' '"wheel"' "Ctrl+Tab: the next style"
saved '.search.style == "wheel"' || fail "Ctrl+Tab didn't save search.style: $(jq -c .search "$CFG")"
[[ "$(lc style list)" == ok ]] || fail "style list"
type -k Escape
sexpect '.open' 'false' "closed"
echo "ok: Ctrl+Tab saves the next style"

[[ "$(lc style wheel)" == ok ]] || fail "style wheel"
expect '.style' '"wheel"' "style after setStyle"
saved '.search.style == "wheel"' || fail "search.style not saved: $(jq -c .search "$CFG")"
[[ "$(lc style nonsense)" != ok ]] || fail "an unknown style was accepted"
expect '.style' '"wheel"' "an unknown style changes nothing"
echo "ok: setStyle(\"wheel\") saves search.style; an unknown style is refused"

# ── The stage and the wheel ──
stexpect() { # stexpect <jq filter on .stage> <json value> <what>
    sexpect ".stage | $1" "$2" "$3"
}
[[ "$(lc style wheel)" == ok ]] || fail "style wheel"
sexpect '.stage' '{"window":false,"view":"","rim":[],"pointer":null,"face":null,"trie":null,"catalogue":null}' "the stage costs nothing while closed"
sq open
stexpect '[.window, .view]' '[true,"wheel"]' "search open in style wheel maps the stage with the wheel"
sexpect '.window' 'false' "no list window in style wheel"
sexpect '.veiled' 'true' "the bar and the pill step aside under the stage"
expect '.style' '"wheel"' "status shows style wheel"
rm -f "$RIG/launched"
type zq
stexpect '.rim' '["app","test-results-any"]' "zq: the fixture app and the no-prefix plugin's result on the rim"
type x -k Return
for _ in $(seq 60); do [[ -e "$RIG/launched" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched" ]] || fail "zqx + Enter in the wheel didn't launch the fixture app (pointer: $(sfield .stage.pointer))"
stexpect '[.window, .view]' '[false,""]' "the stage is dropped after a launch"
echo "ok: the wheel opens on the stage (bar and pill veiled), plugin results ride the rim, Enter launches"

sq open
stexpect '.view' '"wheel"' "reopened"
[[ "$(sq actions zqx-fixture)" == ok ]] || fail "actions menu in the wheel"
sexpect '.menu' '["Launch","Zqx Second Window"]' "the wheel's actions menu (the stage's) lists the desktop action"
type -k Escape
sexpect '[.menu, .open]' '[[],true]' "Esc closes the stage's menu first"
type -k Escape
sexpect '.open' 'false' "then the stage"
echo "ok: a right-click's actions menu opens on the stage in the wheel"

sq open
stexpect '.view' '"wheel"' "reopened"
type zqx
stexpect '.pointer' '{"kind":"app","id":"zqx-fixture"}' "zqx at the wheel's pointer"
rclick zqx-fixture "wheel"

sq open
stexpect '.view' '"wheel"' "reopened"
expect '.query' '""' "the query is reset on reopen"
type 2+2
stexpect '.pointer' '{"kind":"calculator","title":"= 4"}' "2+2: the calculator's answer at the pointer"
type -k Escape
sexpect '[.open, .query, .stage.view]' '[true,"","wheel"]' "Esc clears the query first"
type -k Escape
sexpect '.open' 'false' "then closes"
stexpect '[.window, .view]' '[false,""]' "no stage window after Esc"
echo "ok: 2+2 puts the calculator at the pointer; Esc clears, then closes"

sq open
stexpect '.view' '"wheel"' "reopened"
type -M ctrl -k Tab -m ctrl
expect '.style' '"trie"' "Ctrl+Tab in the stage: the next style"
saved '.search.style == "trie"' || fail "Ctrl+Tab didn't save search.style: $(jq -c .search "$CFG")"
stexpect '[.window, .view]' '[true,"trie"]' "Ctrl+Tab hands the stage to the trie"
[[ "$(lc style wheel)" == ok ]] || fail "style wheel"
stexpect '.view' '"wheel"' "back to the wheel"
# Review Focus 4: Ctrl+Tab then Esc within 100 ms.
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 -k Escape
sexpect '.open' 'false' "Ctrl+Tab then Esc closes"
expect '.style' '"trie"' "the Ctrl+Tab still took"
stexpect '[.window, .view]' '[false,""]' "no stage window or view left after Ctrl+Tab then Esc"
sq open
stexpect '[.window, .view]' '[true,"trie"]' "reopened in trie"
[[ "$(lc style wheel)" == ok ]] || fail "style wheel"
stexpect '[.window, .view]' '[true,"wheel"]' "then the wheel"
[[ "$(lc style list)" == ok ]] || fail "style list"
sexpect '[.window, .stage.window]' '[true,false]' "then the list, the stage gone"
sexpect '.veiled' 'false' "the list doesn't veil the bar and the pill"
type -k Escape
sexpect '.open' 'false' "closed"
echo "ok: Ctrl+Tab saves trie; Ctrl+Tab then Esc leaves no stage behind; reopening in trie, wheel and list works"

# Review Focus 4 across windows: stage → list (Ctrl+Tab from catalogue, the style before list) and
# list → wheel, each with Esc 60 ms later: closed, no window of either kind left.
[[ "$(lc style catalogue)" == ok ]] || fail "style catalogue"
sq open
stexpect '.window' 'true' "the stage up in catalogue"
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 -k Escape
expect '.style' '"list"' "Ctrl+Tab from the stage to the list"
sexpect '[.open, .window, .stage.window, .stage.view, .veiled]' '[false,false,false,"",false]' "stage → list then Esc: closed, no window"
sq open
sexpect '.window' 'true' "the list up"
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 -k Escape
expect '.style' '"wheel"' "Ctrl+Tab from the list to the wheel"
sexpect '[.open, .window, .stage.window, .stage.view, .veiled]' '[false,false,false,"",false]' "list → wheel then Esc: closed, no window"
sq open
stexpect '.view' '"wheel"' "reopens in the wheel after that"
type -k Escape
sexpect '.open' 'false' "closed"
echo "ok: Ctrl+Tab then Esc across the list and the stage leaves the launcher closed with no window"
# With something typed: the outgoing stage's Esc closes, as the incoming list's does (it doesn't clear).
[[ "$(lc style catalogue)" == ok ]] || fail "style catalogue"
sq open
stexpect '.view' '"catalogue"' "the stage up in catalogue"
type ab
sexpect '.query' '"ab"' "typed into the catalogue"
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 -k Escape
expect '.style' '"list"' "Ctrl+Tab to the list"
sexpect '[.open, .window, .stage.window]' '[false,false,false]' "stage → list with a query, then Esc: closed (not cleared)"
echo "ok: Esc in the outgoing stage closes, as the list's Esc"

# Letters typed right after Ctrl+Tab reach the query, both ways (no launcher surface is without
# keyboard focus while the other window maps); once the outgoing window is gone (on schedule), the
# incoming one has the focus: a letter typed then lands too.
[[ "$(lc style catalogue)" == ok ]] || fail "style catalogue"
sq open
stexpect '.view' '"catalogue"' "the stage up in catalogue"
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 ab
expect '[.style, .query]' '["list","ab"]' "catalogue → list: letters typed at once reach the query"
sexpect '[.window, .stage.window]' '[true,false]' "the stage window is gone after the handover"
type c
sexpect '.query' '"abc"' "after the handover the list has the focus"
type -k Escape
sexpect '[.open, .window, .query]' '[false,false,""]' "Esc closes the list"
sq open
sexpect '.window' 'true' "the list up"
wtype -s "$WT_WAIT" -k Shift_L -M ctrl -k Tab -m ctrl -s 60 ab
expect '[.style, .query]' '["wheel","ab"]' "list → wheel: letters typed at once reach the query"
stexpect '[.window, .view]' '[true,"wheel"]' "the wheel on the stage"
for _ in $(seq 100); do [[ "$(sfield .window)" == false ]] && break; sleep 0.05; done
[[ "$(sfield .window)" == false ]] || fail "the list window didn't unmap after the handover"
type c
sexpect '.query' '"abc"' "after the handover the stage has the focus"
type -k Escape -k Escape
sexpect '[.open, .stage.window]' '[false,false]' "Esc clears, then closes"
echo "ok: letters typed right after Ctrl+Tab reach the query both ways; the new window has the focus after"

# ── The trie ──
[[ "$(lc style trie)" == ok ]] || fail "style trie"
sq open
stexpect '[.window, .view, .trie.path, .trie.group]' '[true,"trie","",""]' "the trie opens on the stage at its root"
stexpect '.trie.ruledOut' '0' "nothing ruled out at the root"
type 'tr x'
stexpect '[.trie.group, .trie.path, .trie.branches]' '["test-results","tr",["test-results"]]' "tr x walks into the fixture group's branch"
stexpect '.trie.selected' '{"kind":"test-results","title":"Test result one: x"}' "tr x: its first result chosen"
type -k Return
sexpect '.open' 'false' "tr x + Enter runs the group's result (and closes)"
sq open
stexpect '.view' '"trie"' "reopened in the trie"
type 'tr x'
stexpect '.trie.group' '"test-results"' "tr x again"
type -k BackSpace -k BackSpace
sexpect '.query' '"tr"' "Backspace takes letters back"
stexpect '.trie.group' '""' "Backspace climbs out of the group's branch"
type -k Escape
sexpect '[.open, .query]' '[true,""]' "Esc clears"
type zq
stexpect '[.trie.path, .trie.group, .trie.branches]' '["zq","",["app","test-results-any"]]' "zq walks to the fixture app, the no-prefix plugin a bud on the trunk"
stexpect '.trie.selected' '{"kind":"app","id":"zqx-fixture"}' "zq: the fixture app chosen"
[[ "$(sfield .stage.trie.ruledOut)" -gt 0 ]] 2>/dev/null || fail "zq rules no app out: $(sfield .stage.trie)"
type -k Left
for _ in $(seq 100); do [[ "$(sfield '.stage.trie.path | length')" -lt 2 ]] 2>/dev/null && break; sleep 0.05; done
[[ "$(sfield '.stage.trie.path | length')" -lt 2 ]] 2>/dev/null || fail "← didn't climb from zq: $(sfield .stage.trie)"
type -k Escape
sexpect '[.open, .query]' '[true,""]' "Esc clears"   # before typing on
type 2+2
stexpect '.trie.selected' '{"kind":"calculator","title":"= 4"}' "2+2: the answer is a leaf, chosen"
[[ "$(sfield '[.stage.trie.branches[] | select(. == "calculator")] | length')" == 1 ]] || fail "2+2: one calculator leaf: $(sfield .stage.trie)"
type -k Return
sexpect '.open' 'false' "2+2 + Enter runs the answer (and closes)"
[[ "$(timeout 3 wl-paste -n 2>/dev/null)" == 4 ]] || fail "2+2 + Enter didn't copy 4 (clipboard: $(timeout 3 wl-paste -n 2>&1 | head -1))"
sq open
stexpect '.view' '"trie"' "reopened in the trie"
type 'tk zz'
stexpect '[.trie.group, .trie.path, .trie.branches]' '["test-results-any","tk",["test-results-any"]]' "tk zz: the manifest keyword summons the plugin's branch"
stexpect '.trie.selected' '{"kind":"test-results-any","title":"Any result: tk zz"}' "tk zz: its result chosen"
type -k Escape
sexpect '[.open, .query]' '[true,""]' "Esc clears"   # before typing on
rm -f "$RIG/launched"
type zqx -k Return
for _ in $(seq 60); do [[ -e "$RIG/launched" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched" ]] || fail "zqx + Enter in the trie didn't launch the fixture app (trie: $(sfield .stage.trie))"
stexpect '[.window, .view]' '[false,""]' "the stage is dropped after a launch from the trie"
sq open
stexpect '.view' '"trie"' "reopened in the trie"
[[ "$(sq actions zqx-fixture)" == ok ]] || fail "actions menu in the trie"
sexpect '.menu' '["Launch","Zqx Second Window"]' "the trie's actions menu (the stage's)"
type -k Escape
sexpect '[.menu, .open]' '[[],true]' "Esc closes the menu first"
type -k Escape
sexpect '.open' 'false' "then the stage"
sq open
stexpect '.view' '"trie"' "reopened in the trie"
type zqx
stexpect '.trie.selected' '{"kind":"app","id":"zqx-fixture"}' "zqx: the fixture app chosen in the trie"
rclick zqx-fixture "trie"
echo "ok: the trie walks into a group's branch (by prefix or keyword) and back, buds a no-prefix group, climbs, grows a sum's leaf, runs results, launches"

# ── The card catalogue ──
[[ "$(lc style catalogue)" == ok ]] || fail "style catalogue"
sq open
stexpect '[.window, .view, .catalogue.open]' '[true,"catalogue","most"]' "the catalogue opens on the stage at the most-used drawer"
stexpect '[.catalogue.drawers[] | select(. == "most" or . == "F" or . == "Z")]' '["most","F","Z"]' "drawers: most used, then the letters that have apps"
stexpect '.catalogue.front' '"Zqx Fixture"' "the most launched app is the front card"
type -k Down
stexpect '.catalogue.front' '"Firefox"' "↓ flips to the next card"
type -k Up -k Right
stexpect '.catalogue.open == .catalogue.drawers[1]' 'true' "→ goes to the next drawer"
type -k Left
stexpect '.catalogue.open' '"most"' "← back"
type 'tr x'
stexpect '[.catalogue.open, .catalogue.front]' '["test-results","Test result one: x"]' "tr x opens the fixture group's drawer"
stexpect '[.catalogue.drawers[] | select(. == "test-results")]' '["test-results"]' "tr x: the group has a drawer"
type -k Return
sexpect '.open' 'false' "tr x + Enter runs the group's card (and closes)"
sq open
stexpect '.view' '"catalogue"' "reopened in the catalogue"
type 3+4   # not 2+2: the trie's sum left 4 on the clipboard
stexpect '[.catalogue.open, .catalogue.front]' '["calculator","= 7"]' "3+4: the calculator's card, at the front"
type -k Return
sexpect '.open' 'false' "3+4 + Enter runs the sum (and closes)"
[[ "$(timeout 3 wl-paste -n 2>/dev/null)" == 7 ]] || fail "3+4 + Enter didn't copy 7 (clipboard: $(timeout 3 wl-paste -n 2>&1 | head -1))"
sq open
stexpect '.view' '"catalogue"' "reopened in the catalogue"
type zq
stexpect '[.catalogue.open, .catalogue.front]' '["Z","Zqx Fixture"]' "zq: the Z drawer holds what's found"
stexpect '[.catalogue.drawers[] | select(. == "test-results-any")]' '["test-results-any"]' "zq: the no-prefix plugin has a drawer"
type -k Tab
for _ in $(seq 100); do [[ "$(sfield .stage.catalogue.open)" != '"Z"' ]] && break; sleep 0.05; done
[[ "$(sfield .stage.catalogue.open)" != '"Z"' ]] || fail "Tab didn't move from the Z drawer"
sexpect '.query' '"zq"' "Tab keeps the query"
type -k Escape
sexpect '[.open, .query]' '[true,""]' "Esc clears"   # before typing on: a late Esc would clear that too
type 'tk zz'
stexpect '[.catalogue.open, .catalogue.front]' '["test-results-any","Any result: tk zz"]' "tk zz: the manifest keyword opens the plugin's drawer"
type -k Escape
sexpect '[.open, .query]' '[true,""]' "Esc clears"
rm -f "$RIG/launched"
type zqx -k Return
for _ in $(seq 60); do [[ -e "$RIG/launched" ]] && break; sleep 0.05; done
[[ -e "$RIG/launched" ]] || fail "zqx + Enter in the catalogue didn't launch the fixture app (catalogue: $(sfield .stage.catalogue))"
stexpect '[.window, .view]' '[false,""]' "the stage is dropped after a launch from the catalogue"
sq open
stexpect '.view' '"catalogue"' "reopened in the catalogue"
[[ "$(sq actions zqx-fixture)" == ok ]] || fail "actions menu in the catalogue"
sexpect '.menu' '["Launch","Zqx Second Window"]' "the catalogue's actions menu (the stage's)"
type -k Escape
sexpect '[.menu, .open]' '[[],true]' "Esc closes the menu first"
type -k Escape
sexpect '.open' 'false' "then the stage"
sq open
stexpect '.view' '"catalogue"' "reopened in the catalogue"
type zq
stexpect '.catalogue.front' '"Zqx Fixture"' "zq: the fixture app's card at the front"
rclick zqx-fixture "catalogue"
echo "ok: the catalogue opens the most-used drawer, flips and changes drawers, opens a group's drawer (by prefix or keyword), a sum's card, runs results, launches"

# ── Faces ──
[[ "$(lc style wheel)" == ok ]] || fail "style wheel"
faceopen() { # faceopen <face drawn> <what>: open the wheel, check its face, close
    sq open
    stexpect '[.view, .face]' "[\"wheel\",\"$1\"]" "$2"
    type -k Escape
    sexpect '[.open, .stage.window]' '[false,false]' "$2: closed"
}
faces_logged() { grep -c "\[launcher\] face \"$1\"" "$RIG/qs.log" || true; }
cfg set search.face '"test-face"' >/dev/null
expect '.face' '"test-face"' "search.face test-face"
faceopen test-face "the wheel draws the chosen face package"
cfg set search.face '"broken-face"' >/dev/null
faceopen plain "a face that doesn't compile: the plain face"
faceopen plain "broken-face again"
cfg set search.face '"no-such-face"' >/dev/null
faceopen plain "a face id with no package: the plain face"
faceopen plain "no-such-face again"
cfg set search.face '"test-face"' >/dev/null
faceopen test-face "test-face again"
rm -rf "$RIG/cfg/anoshell/launcher-faces/test-face"
for _ in $(seq 60); do [[ "$(faces_logged test-face)" == 1 ]] && break; sleep 0.05; done
faceopen plain "the chosen face's folder deleted: the plain face"
faceopen plain "deleted test-face again"
[[ "$(faces_logged broken-face)" == 1 && "$(faces_logged no-such-face)" == 1 && "$(faces_logged test-face)" == 1 ]] \
    || fail "each missing or broken face is logged once: $(grep '\[launcher\] face' "$RIG/qs.log")"
echo "ok: the wheel draws the chosen face; a broken, missing or deleted face falls back to plain, logged once"

cfg set search.face '""' >/dev/null
saved '.search.face == ""' || fail "search.face not saved"
sleep 1   # nothing else pending
# All but the theme's own id (which the test sets) must come back as it was.
notheme() { jq -S 'del(.desktopTheme.id) | if .desktopTheme == {} then del(.desktopTheme) else . end' "$CFG"; }
notheme > "$RIG/config-before-theme.json"
cfg set desktopTheme.id '"hud"' >/dev/null
expect '[.face, .branchStyle]' '["hud","circuit"]' "HUD on: its face and branch style"
[[ -f "$ROOT/launcher-faces/hud/face.json" ]] && HUDFACE=hud || HUDFACE=plain
faceopen "$HUDFACE" "HUD on: the wheel draws hud's face (plain until the package exists)"
setsid qs -n -p "$ROOT/settings.qml" >"$RIG/settings.log" 2>&1 &
SET=$!
by=""
for _ in $(seq 200); do by=$(qs ipc --pid "$SET" call desktopTheme overriddenBy search.face 2>/dev/null || true); [[ "$by" == HUD ]] && break; sleep 0.1; done
[[ "$by" == HUD ]] || fail "Settings: search.face not \"Set by HUD\" (got \"$by\")"
[[ "$(qs ipc --pid "$SET" call desktopTheme overriddenBy search.branchStyle)" == HUD ]] || fail "Settings: search.branchStyle not \"Set by HUD\""
[[ "$(qs ipc --pid "$SET" call desktopTheme overriddenBy search.style)" == "" ]] || fail "Settings: search.style shows as set by the theme"
kill "$SET" 2>/dev/null || true; SET=""
cfg set desktopTheme.id '""' >/dev/null
expect '[.face, .branchStyle]' '["","organic"]' "HUD off: your face and branch style"
sleep 1.5   # past Config's write delay: a write the theme caused would have landed
notheme | diff "$RIG/config-before-theme.json" - >/dev/null || fail "config.json changed after the theme on → off: $(notheme | diff "$RIG/config-before-theme.json" -)"
cfg set desktopTheme.id '"hud"' >/dev/null
expect '.face' '"hud"' "HUD on again"
cfg set desktopTheme.parts.launcher false >/dev/null
expect '[.face, .branchStyle]' '["","organic"]' "Launcher face part off: your face, and auto branch style is organic"
cfg reset desktopTheme.parts.launcher >/dev/null
expect '.face' '"hud"' "part back on"
cfg set desktopTheme.id '""' >/dev/null
expect '.face' '""' "HUD off"
mkdir -p "$RIG/cfg/anoshell/launcher-faces/plain" && cp "$ROOT/scripts/dev/fixtures/launcher-faces/test-face/"* "$RIG/cfg/anoshell/launcher-faces/plain/"
for _ in $(seq 100); do grep -q '"plain" is the built-in face' "$RIG/qs.log" && break; sleep 0.05; done
grep -q '"plain" is the built-in face' "$RIG/qs.log" || fail "a face folder named plain wasn't flagged"
cfg set search.face '"plain"' >/dev/null
expect '.face' '""' "search.face plain is the built-in face"
faceopen plain "a folder named plain is not loaded for search.face plain"
cfg set search.face '""' >/dev/null
rm -rf "$RIG/cfg/anoshell/launcher-faces/plain"
echo "ok: HUD resolves face hud and circuit branches, Settings shows \"Set by HUD\", the part off gives yours back, config unchanged"

if grep -E "Launcher\.qml|AppActionsMenu\.qml|StyleSwitch\.qml|Providers\.qml|DefaultApps\.qml|rank\.js|Search\.qml|LauncherStage\.qml|LauncherWheel\.qml|WheelItem\.qml|PlainFace\.qml|LauncherTrie\.qml|TrieNode\.qml|appTrie\.js|LauncherCatalogue\.qml|CatalogueCard\.qml|LauncherFaces\.qml|launcher-faces/test-face/Face\.qml|fixtures/plugins|plugins/test-results" "$RIG/qs.log" \
    | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then
    fail "QML warnings above"
fi
echo PASS

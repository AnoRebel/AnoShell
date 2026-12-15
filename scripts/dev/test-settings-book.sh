#!/usr/bin/env bash
# Rig test for the Style Book (modules/settings/book, settings.style = book): a headless sway with
# its own shell, XDG dirs, D-Bus session and HOME; a real pointer on the rig's seat
# (scripts/dev/fixtures/rig-pointer.c, never ydotool); keys with wtype under the rig's
# WAYLAND_DISPLAY only (docs/testing.md).
# Checks: pages by default and no book until it's asked for; style = book opens the book; keys turn
# pages (→ ←, Home the contents, 1–9/0 chapters), Esc closes; at most two spreads alive, even on a
# jump; a switch on a right page writes the same key as its Settings page; 0 frames open and still;
# reduced motion turns at once; the binding follows HUD / Mainframe / Neon Noir; Ctrl+K "bar height"
# turns to the bar chapter; `settings book` / `settings bookChapter`; back to pages.
# Run: bash scripts/dev/test-settings-book.sh   (RIG=<dir> keeps the rig's files; SHOTS=1 pictures)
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
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; grep -v "frame rendered\|polishAndSync\|time in renderer\|syncAndRender\|^[0-9.]* *$" "$RIG/qs.log" 2>/dev/null | tail -n 30; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"
for _ in $(seq 50); do RIG_SWAYSOCK=$(ls "$RIG"/run/sway-ipc.*.sock 2>/dev/null | head -1); [[ -n "$RIG_SWAYSOCK" ]] && break; sleep 0.1; done
[[ -n "$RIG_SWAYSOCK" ]] || fail "no rig sway IPC socket"
cc -o "$RIG/rig-pointer" "$ROOT/scripts/dev/fixtures/rig-pointer.c" $(pkg-config --cflags --libs wayland-client) \
    || fail "couldn't build the rig pointer (needs cc and wayland's client headers)"
rm -f "$RIG/pointer.fifo"; mkfifo "$RIG/pointer.fifo"
"$RIG/rig-pointer" < "$RIG/pointer.fifo" > "$RIG/pointer.log" 2>&1 &
PTR=$!
exec 7>"$RIG/pointer.fifo"
for _ in $(seq 50); do grep -q ready "$RIG/pointer.log" && break; sleep 0.1; done
grep -q ready "$RIG/pointer.log" || fail "the rig pointer didn't start: $(cat "$RIG/pointer.log")"

stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
q() { qs ipc --pid "$QS" call "$@"; }
cfg() { q config "$@"; }
st() { q settings bookState 2>/dev/null || echo '{}'; }
sj() { jq -e "$1" <<<"$(st)"; }
e() { jq -c "$1" <<<"$(st)"; }
until_ok() { local what=$1; shift; for _ in $(seq 160); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done
    fail "$what (state: $(e 'del(.rows)' | head -c 1500))"; }
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
idle_frames() { local t0 n=-1; sleep 1.5; for _ in 1 2; do t0=$EPOCHREALTIME; sleep 3; n=$(frames_since "$t0"); (( n <= 2 )) && break; done; echo "$n"; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.8; grim "$RIG/$1.png"; }; }
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1280 800" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
click() { pm move "$1" "$2"; sleep 0.15; pm move $(( $1 + 1 )) "$2"; sleep 0.1; pm down; sleep 0.05; pm up; sleep 0.25; }
# swipe <x0> <y0> <x1> <y1> <steps> <pause>: press, move in steps (the two-spread limit watched
# between them), let go. The rig pointer is a mouse; the book's handlers take mouse and touch alike.
swipe() { local i; pm move "$1" "$2"; sleep 0.15; pm move $(( $1 + 1 )) "$2"; sleep 0.1; pm move "$1" "$2"; sleep 0.1; pm down; sleep 0.05
    local last=$5; [[ "$6" == 0 || -n "${7:-}" ]] && last=$(( $5 - 1 ))
    for (( i = 1; i <= last; i++ )); do pm move $(( $1 + ($3 - $1) * i / $5 )) $(( $2 + ($4 - $2) * i / $5 ))
        [[ "$6" == 0 ]] || { sleep "$6"; (( $(jq '.alive // 0' <<<"$(st)") <= 2 )) || fail "more than two spreads alive during a swipe"; }; done
    if [[ -n "${7:-}" ]]; then pm move "$3" "$4"; sleep "$7"; pm up   # $7: hold still this long, then let go
    elif [[ "$6" == 0 ]]; then   # a flick: the last move and the release at once, as a finger lets go
        local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
        printf 'move %s %s 1280 800\nup\n' "$3" "$4" >&7
        for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n + 1 )) && break; sleep 0.01; done
    else pm up; fi; sleep 0.1; }
key() { wtype -s 120 "$@"; sleep 0.1; }
at() { jq -r ".$1 | \"\\(.[0] | floor) \\(.[1] | floor)\"" <<<"$(st)"; }
# Turn and wait for the turn to settle; the two-spread limit is watched all the while.
settle() { local what=$1; shift; local s
    for _ in $(seq 160); do s=$(st)
        (( $(jq '.alive // 0' <<<"$s") <= 2 )) || fail "$(jq .alive <<<"$s") spreads alive ($what)"
        jq -e "$1" <<<"$s" >/dev/null 2>&1 && return 0; sleep 0.04; done
    fail "$what (state: $(e 'del(.rows)'))"; }
start_shell() { # start_shell <config json>
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    SWAYSOCK="$RIG_SWAYSOCK" XDG_CURRENT_DESKTOP=sway setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q config get settings.style >/dev/null 2>&1 && break; sleep 0.1; done
    q config get settings.style >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
warnings() { { grep -E "modules/settings/book|SettingsOverlay|CommandPalette" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'
    grep -i "recursive rearrange" "$RIG/qs.log"; } || true; }

BASE='"onboarding":{"seen":true},"background":{"hooks":[]},"animations":{"reducedMotion":false}'
start_shell "{$BASE}"

# ── 1. Pages by default; no book until asked ──
[[ "$(cfg get settings.style)" == '"pages"' ]] || fail "settings.style isn't pages by default: $(cfg get settings.style)"
cfg set settings.style '"book"' >/dev/null
sleep 0.5
sj '.loaded == false' >/dev/null || fail "Settings' window exists before it was opened: $(st)"
echo "ok: pages by default; nothing loaded while closed"

# ── 2. style = book opens the book, on its contents ──
q settings open >/dev/null
settle "the book opens" '.mode == "book" and .open and (.shut | not) and (.turning | not) and .spreadId == "contents"'
shot book-contents
read -r fx fy < <(at focus)
click "$fx" "$fy"
echo "ok: style = book opens the book ($(e '{current, spreadId, alive}'))"

# ── 3. Keys turn the pages; at most two spreads alive ──
key -k Right;  settle "→ turns a page" '.current == 1 and (.turning | not)'
key -k Left;   settle "← turns back" '.current == 0 and (.turning | not)'
key -k Next;   settle "PgDn turns a page" '.current == 1 and (.turning | not)'
key 3;         settle "3: the disc chapter" '.chapter == 3 and .spreadId == "disc" and (.turning | not)'
key -k Home;   settle "Home: the contents" '.current == 0 and (.turning | not)'
key 0;         settle "0: chapter 10" '.chapter == 10 and (.turning | not)'
key 1;         settle "1: back to chapter 1 (a jump)" '.chapter == 1 and (.turning | not)'
sj '.alive <= 2' >/dev/null || fail "more than two spreads alive at rest: $(e .alive)"
echo "ok: → ← PgDn 1–9/0 Home turn the pages, never more than two spreads"

# ── 3b. A chapter's right page shows only its cards ──
q settings bookChapter theme >/dev/null
settle "the theme chapter" '.spreadId == "theme" and (.turning | not)'
sj '(.cards | index("Look")) != null and (.cards | index("Theme source")) != null' >/dev/null || fail "the theme page lacks its cards: $(e .cards)"
sj '(.cards | index("Wallpaper engine")) == null and (.cards | index("Animations")) == null' >/dev/null || fail "the theme page shows other chapters' cards: $(e .cards)"
n=$(e '.cards | length')
q settings bookChapter 1 >/dev/null; settle "back to chapter 1" '.chapter == 1 and (.turning | not)'
echo "ok: a chapter's page shows only its cards ($n on Theme & colour)"

# ── 4. 0 frames open and still ──
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s with the book open and still"
echo "ok: open and still, $n frames in 3 s"
q settings bookChapter disc >/dev/null; settle "the disc" '.spreadId == "disc" and (.turning | not)'
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s on the disc spread"
# The pointer resting on a tab's outer edge (where the old tab slid in and out under it).
read -r tx ty < <(jq -r '.tabs[8] | "\(.[0] + .[2] - 4 | floor) \(.[1] + .[3] / 2 | floor)"' <<<"$(st)")
pm move "$tx" "$ty"; sleep 0.8
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s with the pointer resting on a tab's edge"
pm move "$fx" "$fy"; sleep 0.3
q settings bookChapter 1 >/dev/null; settle "back to chapter 1" '.chapter == 1 and (.turning | not)'
echo "ok: still on the disc spread and with the pointer on a tab's edge ($n frames)"

# ── 4b. Swipes: follow, turn past a third or on a flick, spring back, scroll ──
q settings bookChapter disc >/dev/null; settle "the disc for swiping" '.spreadId == "disc" and (.turning | not)'
read -r lx ly lw lh rx ry rw rh < <(jq -r '.pages | flatten | map(floor) | join(" ")' <<<"$(st)")
at0=$(e .current); foot=$(( ry + rh - 28 ))
read -r hx hy < <(at heading)
swipe $hx $hy $(( hx - rw * 2 / 5 )) $hy 12 0.04
settle "a 40% swipe turns to the next page" ".current == $(( at0 + 1 )) and (.turning | not)"
swipe $(( lx + lw / 5 )) $foot $(( lx + lw / 5 + rw * 15 / 100 )) $foot 18 0.08
sleep 0.2; settle "a slow 15% swipe springs back" ".current == $(( at0 + 1 )) and (.turning | not)"
swipe $(( lx + lw / 5 )) $foot $(( lx + lw / 5 + 70 )) $foot 3 0 0.15
sleep 0.2; settle "a flick held still 150 ms before letting go doesn't turn" ".current == $(( at0 + 1 )) and (.turning | not)"
swipe $(( lx + lw / 5 )) $foot $(( lx + lw / 5 + 70 )) $foot 3 0
settle "a fast short flick turns back" ".current == $at0 and (.turning | not)"
read -r bx by < <(at body)
swipe $bx $by $(( bx - rw * 2 / 5 )) $by 12 0.04
settle "a 40% swipe from a card's body (no control) turns" ".current == $(( at0 + 1 )) and (.turning | not)"
q settings bookChapter page:Appearance >/dev/null; settle "a long page" '.spreadId == "page:Appearance" and (.turning | not)'
y0=$(e .scrollY); at1=$(e .current); mx=$(( rx + rw / 2 ))
swipe $mx $(( ry + rh * 3 / 4 )) $(( mx + 10 )) $(( ry + rh / 4 )) 10 0.04
settle "a vertical drag scrolls and doesn't turn" ".current == $at1 and (.turning | not) and .scrollY > $y0 + 50"
# The swipe handlers leave clicks to what they lie over: the right page's corner turns.
at3=$(e .current); click $(( rx + rw - 18 )) $(( ry + rh - 18 ))
settle "a click on the corner turns" ".current == $(( at3 + 1 )) and (.turning | not)"
# Taps (a click here; TapHandlers take touch alike): a tab, the ribbon, a contents entry.
read -r tx ty < <(jq -r '.tabs[2] | "\(.[0] + .[2] / 2 | floor) \(.[1] + .[3] / 2 | floor)"' <<<"$(st)")
click "$tx" "$ty"; settle "a tap on tab III turns to chapter 3" '.chapter == 3 and (.turning | not)'
click $(at ribbon); settle "a tap on the ribbon turns to the contents" '.spreadId == "contents" and (.turning | not)'
read -r ex ey es < <(jq -r '.entries[4] | map(floor) | join(" ")' <<<"$(st)")
click "$ex" "$ey"; settle "a tap on a contents entry turns to it" ".current == $es and (.turning | not)"
# Controls keep their drags and the keys: a slider drags (no turn); a text field typed into keeps focus.
find_spread() { local id; for id in bar opening windows theme desktop notices sidebars launcher player disc page:Appearance page:Bar page:Modules; do
    q settings bookChapter "$id" >/dev/null; settle "spread $id" '.turning | not'; sleep 0.3
    sj "$1" >/dev/null && return 0; done; return 1; }
find_spread '.slider != null' || fail "no spread shows a slider in view"
at4=$(e .current); v0=$(e .slider.value); read -r kx ky < <(at slider.at)
swipe "$kx" "$ky" $(( kx + 140 )) "$ky" 14 0.03; sleep 0.5
sj ".current == $at4 and (.turning | not) and .slider.value != $v0" >/dev/null || fail "a slider drag turned the page or didn't move it: $(e '{current, slider}') from $at4 $v0"
swipe "$kx" "$ky" $(( kx - 140 )) "$ky" 14 0.03; sleep 0.5
sj ".current == $at4" >/dev/null || fail "a slider drag back turned the page: $(e .current)"
find_spread '.field != null' || fail "no spread shows a text field in view"
at5=$(e .current); read -r gx gy < <(at field.at)
click "$gx" "$gy"; sleep 0.3
# One wtype for both keys, half a second apart (each wtype is a new virtual keyboard: sway sends the
# window a keyboard leave when it quits, and Qt doesn't give focus back to the field on the next enter).
wtype -s 120 z -s 500 q -s 300 & wt=$!   # (the first -s lets the new keyboard's enter land first)
sleep 0.8; mid_state=$(st); wait $wt
jq -e ".field.focused" <<<"$mid_state" >/dev/null || fail "the field lost its focus between keys: $(jq -c .field <<<"$mid_state")"
sj ".current == $at5 and (.field.text | test(\"zq\"))" >/dev/null || fail "a click into a text field lost its keys: $(e .field)"
echo "ok: a slider keeps its drag; a text field keeps the keys"
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s after the swipes"
echo "ok: swipes turn past a third and on a flick, spring back short, scroll when vertical; corner, tab, ribbon and entry taps; $n frames after"
click "$fx" "$fy"

# ── 5. A switch on a right page writes the same key ──
[[ "$(q settings bookChapter bar)" == ok ]] || fail "settings bookChapter bar refused"
settle "the bar chapter" '.spreadId == "bar" and (.turning | not)'
shot book-bar
q settings reveal bar.showBackground >/dev/null
settle "its Show background switch in view" '.spreadId == "bar" and (.rows["bar.showBackground"] != null)'
before=$(cfg get bar.showBackground)
read -r sx sy < <(at 'rows["bar.showBackground"]')
click "$sx" "$sy"
for _ in $(seq 40); do [[ "$(cfg get bar.showBackground)" != "$before" ]] && break; sleep 0.05; done
[[ "$(cfg get bar.showBackground)" != "$before" ]] || fail "the book's Show background switch didn't write bar.showBackground ($before)"
click "$sx" "$sy"
echo "ok: the bar chapter's switch writes bar.showBackground"

# ── 6. Ctrl+K "bar height" turns to the bar chapter ──
q settings bookChapter disc >/dev/null; settle "to the disc" '.spreadId == "disc" and (.turning | not)'
q settings palette "bar height" >/dev/null
sleep 0.6
key -k Return
settle "Ctrl+K bar height turns to the bar" '.spreadId == "bar" and (.turning | not) and .open'
sj '.shownCard == "Layout & Sizing"' >/dev/null || fail "the bar page isn't on its Layout & Sizing card: $(e .shownCard)"
echo "ok: Ctrl+K 'bar height' turns to the bar chapter, on its card"

# ── 7. The binding follows the desktop theme ──
for t in hud mainframe neon-noir ""; do
    cfg set desktopTheme.id "\"$t\"" >/dev/null
    until_ok "the book bound for '$t'" sj ".binding == \"$t\""
    [[ "$t" == hud ]] && shot book-hud
done
echo "ok: the binding follows HUD, Mainframe, Neon Noir and none"

# ── 8. Reduced motion turns at once ──
cfg set animations.reducedMotion true >/dev/null
sleep 0.3
q settings bookChapter notices >/dev/null
sleep 0.15
sj '.spreadId == "notices" and (.turning | not)' >/dev/null || fail "reduced motion still animates the turn: $(e 'del(.rows)')"
at2=$(e .current)
swipe $(( lx + lw / 5 )) $foot $(( lx + lw / 5 + 70 )) $foot 3 0
sleep 0.3; sj ".current == $at2" >/dev/null || fail "reduced motion turned on a flick: $(e .current)"
swipe $(( lx + lw / 5 )) $foot $(( lx + lw / 5 + lw / 2 )) $foot 8 0.04
sleep 0.15; sj ".current == $(( at2 - 1 )) and (.turning | not)" >/dev/null || fail "reduced motion: a long swipe doesn't turn at once: $(e .current)"
cfg set animations.reducedMotion false >/dev/null
echo "ok: reduced motion turns at once, by key and by a long swipe (a flick doesn't)"

# ── 9. Esc closes ──
click "$fx" "$fy"
key -k Escape
settle "Esc closes the book" '(.open | not) and .shut and (.shown | not)'
echo "ok: Esc closes"

# ── 10. `settings book` with style = pages; back to pages ──
cfg set settings.style '"pages"' >/dev/null
q settings open >/dev/null
settle "pages again" '.mode == "pages" and .open and .alive == 0'
q settings close >/dev/null
settle "closed" '.open | not'
q settings book >/dev/null
settle "settings book opens the book once" '.mode == "book" and .open and (.shut | not) and (.turning | not)'
q settings close >/dev/null
settle "the book closes, and with it the one-off" '(.open | not) and (.shown | not) and .mode == "pages"'
q settings open >/dev/null
settle "pages after the one-off book" '.mode == "pages" and .open'
q settings close >/dev/null
echo "ok: settings book opens the book once; pages otherwise"

w=$(warnings); [[ -z "$w" ]] || { echo "$w"; fail "QML warnings above"; }
echo "PASS: settings book"

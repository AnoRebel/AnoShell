#!/usr/bin/env bash
# Rig test for the screenshot editor (modules/screenshot/editor, `screenshot edit <path|last>`): a
# headless sway with its own shell, XDG dirs, D-Bus session and HOME, a scratch fixture PNG and a
# scratch save folder; a real pointer on the rig's seat (scripts/dev/fixtures/rig-pointer.c, never
# ydotool); text typed with wtype under the rig's WAYLAND_DISPLAY only (docs/testing.md).
# Checks: builtin by default and nothing loaded until used; each tool adds a mark; undo/redo; a crop
# applies; Save writes the marks (a pixel under a filled box) and the crop into a new file that
# replaces the original by rename (new inode, no temp left); a folder it can't write to leaves the
# original as it was; Copy puts a PNG on the clipboard; closing with unsaved marks asks (Keep editing,
# Discard); a file deleted underneath says so and writes nothing; `edit last` opens the newest temp
# shot and Save moves it into screenshot.saveDir; Delete sends it to the trash; screenshot.editor =
# satty runs satty (a fake one on PATH) and opens nothing; 0 frames once closed.
# Run: bash scripts/dev/test-screenshot-editor.sh   (RIG=<dir> keeps the rig's files; SHOTS=1 pictures)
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
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home,pics,saved,bin}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
export PATH="$RIG/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" PTR=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { chmod 755 "$RIG/pics" 2>/dev/null || true; for p in $QS $PTR $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $QS $PTR $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; grep -v "frame rendered\|polishAndSync\|time in renderer\|syncAndRender\|^[0-9.]* *$" "$RIG/qs.log" 2>/dev/null | tail -n 30; exit 1; }

# The fixture: 900 x 600, mid grey with a darker band (no personal data).
python3 - "$RIG/fixture.png" <<'EOF'
import sys
from PIL import Image, ImageDraw
im = Image.new("RGB", (900, 600), (128, 128, 128))
d = ImageDraw.Draw(im)
d.rectangle((0, 0, 899, 90), fill=(70, 80, 95))
for i in range(0, 900, 60):
    d.rectangle((i, 520, i + 30, 560), fill=(200, 200, 210))
im.save(sys.argv[1])
EOF
# A satty that only says it was run.
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/satty.args"\n' "$RIG" > "$RIG/bin/satty"; chmod +x "$RIG/bin/satty"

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
start_shell() { # start_shell <config json>
    printf '%s\n' "$1" > "$CFG"
    : > "$RIG/qs.log"
    SWAYSOCK="$RIG_SWAYSOCK" XDG_CURRENT_DESKTOP=sway setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q config get screenshot.editor >/dev/null 2>&1 && break; sleep 0.1; done
    q config get screenshot.editor >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
stop_shell() {
    if grep -E "screenshot/editor|Screenshot.qml" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined'; then fail "QML warnings above"; fi
    kill "$QS" 2>/dev/null || true; for _ in $(seq 50); do kill -0 "$QS" 2>/dev/null || break; sleep 0.1; done; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
cfg() { q config "$@"; }
st() { q screenshot editorState 2>/dev/null || echo '{}'; }
sj() { jq -e "$1" <<<"$(st)"; }
e() { jq -c "$1" <<<"$(st)"; }
until_ok() { local what=$1; shift; for _ in $(seq 160); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done
    fail "$what (state: $(e '.marks = [.marks[]? | .kind] | del(.buttons)' | head -c 1500))"; }
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
idle_frames() { local t0 n=-1; sleep 1.5; for _ in 1 2; do t0=$EPOCHREALTIME; sleep 3; n=$(frames_since "$t0"); (( n <= 2 )) && break; done; echo "$n"; }
shot() { [[ -z "${SHOTS:-}" ]] || { sleep 0.6; grim "$RIG/$1.png"; }; }
pm() { local n; n=$(grep -c '^ok' "$RIG/pointer.log" || true)
    case $1 in move) echo "move $2 $3 1280 800" >&7 ;; *) echo "$1" >&7 ;; esac
    for _ in $(seq 100); do (( $(grep -c '^ok' "$RIG/pointer.log" || true) > n )) && return 0; sleep 0.01; done
    fail "the rig pointer didn't take '$*'"; }
click() { pm move "$1" "$2"; sleep 0.15; pm move $(( $1 + 1 )) "$2"; sleep 0.1; pm down; sleep 0.05; pm up; sleep 0.25; }
drag() { local i; pm move "$1" "$2"; sleep 0.15; pm down; sleep 0.08
    for i in 1 2 3 4 5 6 7 8; do pm move $(( $1 + ($3 - $1) * i / 8 )) $(( $2 + ($4 - $2) * i / 8 )); sleep 0.03; done
    sleep 0.1; pm up; sleep 0.3; }
# btn <id>: click the editor's button <id> where it is on screen
btn() { local xy; xy=$(jq -r ".buttons[\"$1\"] // empty | \"\\(.[0] | floor) \\(.[1] | floor)\"" <<<"$(st)")
    [[ -n "$xy" ]] || fail "no button '$1' on screen: $(e .buttons)"; click $xy; }
# ip <x> <y>: an image pixel to the screen ("x y")
ip() { jq -r --argjson x "$1" --argjson y "$2" '.map | "\(.x + ($x - .vx) * .scale | floor) \(.y + ($y - .vy) * .scale | floor)"' <<<"$(st)"; }
idrag() { local a b; a=$(ip "$1" "$2"); b=$(ip "$3" "$4"); drag $a $b; }
iclick() { click $(ip "$1" "$2"); }
nmarks() { jq '.marks | length' <<<"$(st)"; }
WT_WAIT=${WT_WAIT:-700}
type() { wtype -s "$WT_WAIT" -k Shift_L "$@"; }
open_editor() { # open_editor <path|last>
    [[ "$(q screenshot edit "$1")" == ok ]] || fail "screenshot edit $1 refused: $(q screenshot edit "$1" 2>&1)"
    until_ok "the editor opens on $1" sj '.open and .ready and .shown == 1'
}

BASE='"onboarding":{"seen":true},"background":{"hooks":[]},"animations":{"reducedMotion":false}'
start_shell "{$BASE,\"screenshot\":{\"saveDir\":\"$RIG/saved\"}}"

# ── 1. Builtin by default; nothing loaded until used ──
[[ "$(cfg get screenshot.editor)" == '"builtin"' ]] || fail "screenshot.editor isn't builtin by default: $(cfg get screenshot.editor)"
sleep 1
sj '.open == false' >/dev/null || fail "an editor before any edit: $(st)"
grep -q "screenshot/editor" "$RIG/qs.log" && fail "the editor's files were loaded before it was used"
echo "ok: builtin by default; nothing loaded until used"

# ── 2. Each tool adds a mark ──
cp "$RIG/fixture.png" "$RIG/pics/shot.png"
open_editor "$RIG/pics/shot.png"
[[ "$(e .image)" == "[900,600]" ]] || fail "the fixture isn't 900 x 600 in the editor: $(e .image)"
shot editor-open
x=60
for t in pen marker line arrow rect ellipse pixelate; do
    n=$(nmarks); btn "$t"
    until_ok "$t in hand" sj ".tool == \"$t\""
    idrag $x 130 $((x + 70)) 200
    until_ok "$t added a mark" sj ".marks | length == $((n + 1)) and .[-1].kind == \"$t\""
    x=$((x + 105))
done
n=$(nmarks); btn counter; until_ok "counter in hand" sj '.tool == "counter"'
iclick 820 140; iclick 850 180
until_ok "two counters" sj ".marks | length == $((n + 2)) and .[-1].kind == \"counter\""
n=$(nmarks); btn text; until_ok "text in hand" sj '.tool == "text"'
iclick 120 300; until_ok "typing" sj '.typing'
type Hi -k Return
until_ok "a text mark" sj ".marks | length == $((n + 1)) and .[-1].kind == \"text\" and .[-1].text == \"Hi\""
echo "ok: each tool adds a mark ($(e '[.marks[].kind]'))"
shot editor-marks

# ── 3. Undo, redo ──
n=$(nmarks)
btn undo; until_ok "undo" sj "(.marks | length) == $((n - 1)) and .canRedo"
btn undo; until_ok "undo again" sj ".marks | length == $((n - 2))"
btn redo; btn redo; until_ok "redo twice" sj "(.marks | length) == $n and (.canRedo | not)"
echo "ok: undo and redo step through the marks"

# ── 4. Crop, a filled box, Save: a new file by rename ──
btn crop; until_ok "crop in hand" sj '.tool == "crop" and .cropping'
idrag 100 100 700 500
btn apply
until_ok "the crop applied" sj '.crop != null and .tool != "crop"'
read -r cx cy cw ch < <(jq -r '.crop | "\(.x) \(.y) \(.width) \(.height)"' <<<"$(st)")
(( cx >= 97 && cx <= 103 && cy >= 97 && cy <= 103 && cw >= 595 && cw <= 605 && ch >= 395 && ch <= 405 )) || fail "the crop isn't about 100,100 600x400: $(e .crop)"
echo "ok: the crop applies ($cx,$cy ${cw}x$ch)"
btn rect; btn fill; until_ok "fill on" sj '.fill and .tool == "rect"'
idrag 500 380 620 470
until_ok "a filled box" sj '.marks[-1].kind == "rect" and .marks[-1].fill'
sj '.dirty' >/dev/null || fail "not dirty with marks"
ino0=$(stat -c %i "$RIG/pics/shot.png")
btn save
until_ok "saved and closed" sj '.open == false'
[[ -f "$RIG/pics/shot.png" ]] || fail "the shot's gone after Save"
ino1=$(stat -c %i "$RIG/pics/shot.png")
[[ "$ino0" != "$ino1" ]] || fail "Save wrote over the original in place (same inode $ino0), not a finished file renamed over it"
ls -A "$RIG/pics" | grep -qv '^shot.png$' && fail "something left beside it: $(ls -A "$RIG/pics")"
read -r w h px < <(python3 -c "
from PIL import Image; im = Image.open('$RIG/pics/shot.png').convert('RGB')
print(im.width, im.height, '%d,%d,%d' % im.getpixel((560 - $cx, 425 - $cy)))")
(( w == cw && h == ch )) || fail "the saved shot is ${w}x$h, not the crop's ${cw}x$ch"
IFS=, read -r pr pg pb <<<"$px"
(( pr > 230 && pg < 90 && pb < 80 )) || fail "no red box in the saved shot at (560,425): $px"
echo "ok: Save wrote the crop (${w}x$h) and the marks (red $px under the box), renamed over the original"

# ── 5. A folder it can't write to: the original stays as it was ──
cp "$RIG/fixture.png" "$RIG/pics/ro.png"
open_editor "$RIG/pics/ro.png"
btn pen; idrag 100 200 300 250; until_ok "a stroke" sj '.marks | length == 1'
md0=$(md5sum < "$RIG/pics/ro.png"); chmod 555 "$RIG/pics"
btn save
until_ok "it says it couldn't" sj '.noteBad and (.note | test("save"; "i")) and .open and (.busy | not)'
chmod 755 "$RIG/pics"
[[ "$(md5sum < "$RIG/pics/ro.png")" == "$md0" ]] || fail "the original changed after a failed save"
ls -A "$RIG/pics" | grep -qv '^\(shot\|ro\).png$' && fail "something left behind: $(ls -A "$RIG/pics")"
echo "ok: a folder it can't write to leaves the original as it was ($(e .note))"

# ── 6. Copy ──
btn copy
until_ok "copied" sj '.note == "Copied"'
until_ok "a PNG on the clipboard" bash -c "wl-paste -l 2>/dev/null | grep -qx image/png"
wl-paste -t image/png > "$RIG/clip.png" 2>/dev/null || fail "wl-paste couldn't read the clipboard"
[[ "$(python3 -c "from PIL import Image; print(*Image.open('$RIG/clip.png').size)")" == "900 600" ]] || fail "the clipboard picture isn't the 900 x 600 shot"
echo "ok: Copy puts the shot (with its marks) on the clipboard as image/png"

# ── 7. Closing with unsaved marks asks ──
btn close
until_ok "it asks" sj '.asking and .open'
shot editor-ask
btn keep; until_ok "keep editing" sj '(.asking | not) and .open and (.marks | length) == 1'
btn close; until_ok "asks again" sj '.asking'
btn discard; until_ok "discarded" sj '.open == false'
[[ "$(md5sum < "$RIG/pics/ro.png")" == "$md0" ]] || fail "Discard changed the file"
echo "ok: closing with unsaved marks asks; Keep editing stays, Discard closes and writes nothing"

# ── 8. A file deleted underneath ──
cp "$RIG/fixture.png" "$RIG/pics/gone.png"
open_editor "$RIG/pics/gone.png"
btn pen; idrag 100 200 300 250; until_ok "a stroke" sj '.marks | length == 1'
rm "$RIG/pics/gone.png"
btn save
until_ok "it says the file's gone" sj '.noteBad and (.note | test("deleted|moved"; "i")) and .open'
[[ -e "$RIG/pics/gone.png" ]] && fail "Save wrote a file the user had deleted"
ls -A "$RIG/pics" | grep -qv '^\(shot\|ro\).png$' && fail "something left behind: $(ls -A "$RIG/pics")"
echo "ok: a file deleted underneath: $(e .note); nothing written"
btn close; until_ok "asks" sj '.asking'; btn discard; until_ok "closed" sj '.open == false'

# ── 8b. An edit that arrives while the editor is closing stays open ──
cp "$RIG/fixture.png" "$RIG/pics/a.png"; cp "$RIG/fixture.png" "$RIG/pics/b.png"
open_editor "$RIG/pics/a.png"
btn close; q screenshot edit "$RIG/pics/b.png" >/dev/null
sleep 1.2
sj ".open and .shown == 1 and .file == \"$RIG/pics/b.png\"" >/dev/null || fail "an edit during the close animation was dropped: $(e '{open, shown, file}')"
echo "ok: screenshot edit during the close animation keeps the editor open on the new file"
btn close; until_ok "closed" sj '.open == false'
rm -f "$RIG/pics/a.png" "$RIG/pics/b.png"

# ── 9. edit last: the newest temp shot; Save moves it into screenshot.saveDir ──
TMP="$RIG/run/anoshell/screenshots"; mkdir -p "$TMP"
cp "$RIG/fixture.png" "$TMP/Screenshot_2026-12-15_10.00.00.000.png"
open_editor last
[[ "$(e .file)" == "\"$TMP/Screenshot_2026-12-15_10.00.00.000.png\"" ]] || fail "edit last opened $(e .file)"
[[ "$(e .dir)" == "\"$RIG/saved\"" ]] || fail "a temp shot isn't saved into screenshot.saveDir: $(e .dir)"
btn ellipse; idrag 200 200 400 350; until_ok "an ellipse" sj '.marks | length == 1'
btn save; until_ok "saved" sj '.open == false'
[[ -f "$RIG/saved/Screenshot_2026-12-15_10.00.00.000.png" ]] || fail "not saved into $RIG/saved: $(ls -A "$RIG/saved")"
[[ -e "$TMP/Screenshot_2026-12-15_10.00.00.000.png" ]] && fail "the temp shot stayed behind"
echo "ok: edit last opens the newest temp shot; Save moves it (with its marks) into screenshot.saveDir"

# ── 10. Delete goes to the trash ──
cp "$RIG/fixture.png" "$RIG/pics/bin.png"
open_editor "$RIG/pics/bin.png"
# (a gio whose trash fails: trash-cli takes it)
printf '#!/bin/sh\nexit 1\n' > "$RIG/bin/gio"; chmod +x "$RIG/bin/gio"
btn delete; until_ok "asks once" sj '.askDelete'
btn delete; until_ok "deleted and closed" sj '.open == false'
rm -f "$RIG/bin/gio"
[[ -e "$RIG/pics/bin.png" ]] && fail "Delete left the file"
ls "$RIG/data/Trash/files/" 2>/dev/null | grep -q '^bin' || fail "bin.png isn't in the trash ($RIG/data/Trash/files: $(ls -A "$RIG/data/Trash/files" 2>&1))"
echo "ok: Delete (asked twice) sends it to the trash (trash-cli when gio's trash fails)"

# ── 10a. No trash tool at all: the second click asks "delete for good"; nothing goes until it's confirmed ──
cp "$RIG/fixture.png" "$RIG/pics/nobin.png"
open_editor "$RIG/pics/nobin.png"
printf '#!/bin/sh\nexit 1\n' > "$RIG/bin/gio"; printf '#!/bin/sh\nexit 1\n' > "$RIG/bin/trash-put"; chmod +x "$RIG/bin/gio" "$RIG/bin/trash-put"
btn delete; until_ok "asks once" sj '.askDelete'
btn delete; until_ok "no trash: asks to delete for good" sj '.askForever'
rm -f "$RIG/bin/gio" "$RIG/bin/trash-put"
[[ -e "$RIG/pics/nobin.png" ]] || fail "the file went before the confirmation"
sj '.open' >/dev/null || fail "the editor closed before the confirmation"
btn deleteForever; until_ok "gone for good" bash -c "[[ ! -e '$RIG/pics/nobin.png' ]]"
echo "ok: with no trash tool Delete asks to delete for good and removes nothing until confirmed"
until_ok "closed after the confirmation" sj '.open == false'
n=$(idle_frames); (( n >= 0 && n <= 2 )) || fail "$n frames in 3 s with the editor closed"
echo "ok: closed, $n frames in 3 s"

# ── 10b. The card's Edit while the editor has unsaved marks: the card stays and says so ──
cp "$RIG/fixture.png" "$RIG/pics/busy.png"
open_editor "$RIG/pics/busy.png"
btn pen; idrag 100 200 300 250; until_ok "a stroke" sj '.marks | length == 1'
cs() { q screenshotCard state 2>/dev/null || echo '{}'; }
q screenshot screen >/dev/null
for _ in $(seq 100); do jq -e '.shown and (.file | length > 0)' <<<"$(cs)" >/dev/null 2>&1 && break; sleep 0.1; done
jq -e '.shown' <<<"$(cs)" >/dev/null || fail "no card after a capture: $(cs)"
sleep 0.8
read -r cw chh bx by < <(jq -r '"\(.window[0]) \(.window[1]) \(.editButton[0] | floor) \(.editButton[1] | floor)"' <<<"$(cs)")
click $((1280 - 16 - cw + bx)) $((800 - 16 - chh + by))
for _ in $(seq 40); do jq -e '.note | test("unsaved")' <<<"$(cs)" >/dev/null 2>&1 && break; sleep 0.1; done
jq -e '.shown and (.note | test("unsaved"))' <<<"$(cs)" >/dev/null || fail "the card's Edit with an unsaved editor: $(cs)"
sj ".open and .file == \"$RIG/pics/busy.png\" and (.marks | length) == 1" >/dev/null || fail "the editor lost its shot: $(e '{open, file}')"
echo "ok: the card's Edit while the editor has unsaved marks keeps the card, saying $(jq -c .note <<<"$(cs)")"
btn close; until_ok "asks" sj '.asking'; btn discard; until_ok "closed" sj '.open == false'
# The card's Edit button, clicked with the editor closed, opens the editor on the card's shot.
read -r cw chh bx by < <(jq -r '"\(.window[0]) \(.window[1]) \(.editButton[0] | floor) \(.editButton[1] | floor)"' <<<"$(cs)")
cfile=$(jq -r .file <<<"$(cs)")
click $((1280 - 16 - cw + bx)) $((800 - 16 - chh + by))
until_ok "the card's Edit opens the editor on its shot" sj ".open and .file == \"$cfile\""
echo "ok: the card's Edit button opens the editor on the card's shot"
btn close; sleep 0.6; if sj '.asking' >/dev/null 2>&1; then btn discard; fi
until_ok "closed" sj '.open == false'

# ── 11. screenshot.editor = satty runs satty ──
cfg set screenshot.editor '"satty"' >/dev/null
cp "$RIG/fixture.png" "$RIG/pics/sat.png"
q screenshot edit "$RIG/pics/sat.png" >/dev/null
for _ in $(seq 60); do [[ -s "$RIG/satty.args" ]] && break; sleep 0.1; done
grep -qx -- "$RIG/pics/sat.png" "$RIG/satty.args" 2>/dev/null || fail "satty wasn't run on the file: $(cat "$RIG/satty.args" 2>&1)"
grep -qx -- "--filename" "$RIG/satty.args" || fail "satty without --filename: $(cat "$RIG/satty.args")"
sleep 0.5; sj '.open == false' >/dev/null || fail "the builtin editor opened too"
echo "ok: screenshot.editor = satty runs satty --filename <file> and opens nothing else"

# ── The docs picture (SHOTS=1): a made-up window, a few marks ──
if [[ -n "${SHOTS:-}" ]]; then
    cfg set screenshot.editor '"builtin"' >/dev/null
    mkdir -p "$HOME/Pictures"
    python3 - "$HOME/Pictures/settings-window.png" <<'EOF2'
import sys
from PIL import Image, ImageDraw, ImageFont
im = Image.new("RGB", (900, 560), (236, 238, 242))
d = ImageDraw.Draw(im)
f = ImageFont.load_default(size=22); s = ImageFont.load_default(size=16)
d.rectangle((0, 0, 899, 54), fill=(52, 58, 72)); d.text((24, 15), "Account settings", font=f, fill="white")
for i, (k, v) in enumerate([("Name", "Sam Example"), ("E-mail", "sam@example.org"), ("Plan", "Free"), ("Region", "Europe")]):
    y = 100 + i * 70
    d.text((40, y), k, font=s, fill=(90, 96, 110)); d.rounded_rectangle((200, y - 8, 620, y + 30), 8, fill="white", outline=(200, 204, 212))
    d.text((216, y), v, font=s, fill=(30, 34, 44))
d.rounded_rectangle((200, 420, 360, 470), 10, fill=(58, 110, 230)); d.text((240, 434), "Save", font=s, fill="white")
d.rounded_rectangle((380, 420, 540, 470), 10, fill=(220, 224, 232)); d.text((418, 434), "Cancel", font=s, fill=(30, 34, 44))
im.save(sys.argv[1])
EOF2
    open_editor "$HOME/Pictures/settings-window.png"
    btn pixelate; idrag 205 163 615 197
    btn marker; idrag 205 254 615 254
    btn rect; sj '.fill | not' >/dev/null || btn fill; idrag 190 410 370 480
    btn arrow; idrag 700 330 366 440
    btn counter; iclick 175 112; iclick 175 252; iclick 175 445
    btn text; btn fill; iclick 650 300; type "Pick a plan first" -k Return
    btn select; pm move 640 790; sleep 0.4
    until_ok "the docs marks" sj '.marks | length == 8'
    shot editor-docs
    btn close; until_ok "asks" sj '.asking'; btn discard; until_ok "closed" sj '.open == false'
fi

stop_shell
echo "PASS: screenshot editor"

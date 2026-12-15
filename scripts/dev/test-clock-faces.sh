#!/usr/bin/env bash
# Rig test for the clock-faces piece's lock-screen-world faces and the Quote piece: a headless 1280x800 sway
# with its own shell, XDG dirs, D-Bus session, HOME and TZ=UTC.
# Faces: each face is set on a clock-faces piece (pieces.screens) and must draw (the piece is cut from a
# full screenshot into $RIG/previews/<Face>.png), log no QML warning from the piece, the lock screen
# packages or the shell's lock helpers, and render 0 frames in the 3 s after it settles (two retries for
# the bar clock's minute tick). contact-sheet.png is the 11 new ones side by side.
# Quote: a real anod (built from this tree, the rig's runtime dir) whose quote.next reads a local fake
# of icanhazdadjoke.com (ANOSHELL_QUOTE_URL, scripts/dev/fixtures/fake-quote.py): a fresh cache is shown
# without a request, a stale one asks once (text/plain, user agent AnoShell-quote) and the new joke is
# cached, and with the site gone the cached one stays. The shot of each is $RIG/previews/quote-*.png.
# Run: bash scripts/dev/test-clock-faces.sh [Face ...]   (default: the 11 new faces, then Quote)
#      RIG=<dir> keeps the rig's files and logs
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
[[ ${#FACES[@]} -gt 0 ]] || FACES=(Abyss Deco Devaloka Gothic Grimoire Observatory Sekiro Siege Wabi Wasteland Xianxia Quote)
RIG="${RIG:-$(mktemp -d)}"
mkdir -p "$RIG"
RIG="$(cd "$RIG" && pwd)"
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home,previews}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
printf '%s\n' '{"onboarding":{"seen":true},"background":{"hooks":[]},"appearance":{"theme":{"appColorScheme":"dark"}},"pieces":{"enable":true}}' > "$CFG"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 ANOSHELL_DEMO=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" ANOD="" FAKE=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $FAKE $ANOD $QS $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $FAKE $ANOD $QS $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; tail -n 20 "$RIG/qs.log" 2>/dev/null; exit 1; }

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
: > "$RIG/qs.log"
setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
QS=$!
cfg() { qs ipc --pid "$QS" call config "$@"; }
for _ in $(seq 200); do cfg get bar.layout.height >/dev/null 2>&1 && break; sleep 0.1; done
cfg get bar.layout.height >/dev/null 2>&1 || fail "the shell didn't answer IPC"
grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
idle_frames() { local t0 n=-1
    for _ in 1 2 3; do t0=$EPOCHREALTIME; sleep "$1"; n=$(frames_since "$t0"); [[ "$n" == 0 ]] && break; done
    echo "$n"
}
OUT=$(qs ipc --pid "$QS" call pieces grid | jq -r '.focused')
[[ -n "$OUT" && "$OUT" != null ]] || fail "no focused screen in pieces grid"
# place <json piece entry>: the one piece on the first page of the rig's screen.
place() { cfg set pieces.screens "{\"$OUT\":{\"pages\":[[$1]]}}" >/dev/null; }
sleep 8   # the shell is still loading its parts (bar, services): let that finish
GRID=$(qs ipc --pid "$QS" call pieces grid)
echo "grid: $GRID"
shot() { WAYLAND_DISPLAY=wayland-rig grim "$RIG/previews/$1.png"; }
# warnings from the shell's files touched by the faces and the quote piece, after a mark
warned() { awk -v t="$1" '$1 > t' "$RIG/qs.log" | grep -E "pieces/(clock-faces|quote)/|lockscreens/|powermenus/devaloka|launcher-faces/shield|modules/lock/dh/" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined|not installed|failed|unavailable' || true; }

for f in "${FACES[@]}"; do
    [[ "$f" != Quote ]] || continue
    mark=$EPOCHREALTIME
    place "{\"uid\":\"t-$f\",\"id\":\"clock-faces\",\"x\":1,\"y\":1,\"w\":6,\"h\":4,\"settings\":{\"face\":\"$f\"}}"
    sleep 3
    w=$(warned "$mark"); [[ -z "$w" ]] || fail "$f: QML warnings: $w"
    frames=$(idle_frames 3)
    [[ "$frames" == 0 ]] || fail "$f: $frames frames rendered while idle"
    shot "$f"
    echo "ok: $f draws, no warnings, 0 frames idle ($RIG/previews/$f.png)"
done

# The 11 faces side by side: each shot trimmed of its black, fitted to a 420x300 cell.
sheet=()
for f in "${FACES[@]}"; do
    [[ "$f" == Quote || ! -f "$RIG/previews/$f.png" ]] && continue
    magick "$RIG/previews/$f.png" -crop 1280x700+0+40 +repage -fuzz 4% -trim +repage -bordercolor black -border 18 -resize 420x300\> \
        -background black -gravity center -extent 420x300 "$RIG/previews/cell-$f.png"
    sheet+=("$RIG/previews/cell-$f.png")
done
if (( ${#sheet[@]} > 1 )); then
    montage "${sheet[@]}" -tile 4x -geometry +6+6 -background '#0b0b0b' "$RIG/contact-sheet.png"
    echo "ok: contact sheet $RIG/contact-sheet.png"
fi

# ── Quote ───────────────────────────────────────────────────────────────────────────────────────────
printf '%s\n' "${FACES[@]}" | grep -qx Quote || { echo PASS; exit 0; }
(cd "$ROOT/anod" && go build -o "$RIG/anod" ./cmd/anod) || fail "anod didn't build"
QC="$RIG/cache/anoshell/quote.json"; mkdir -p "$(dirname "$QC")"
seed() { printf '{"text":"%s","fetchedAt":%s,"cached":false,"offline":false}\n' "$1" "$(( $(date +%s) * 1000 - $2 * 1000 ))" > "$QC"; }
: > "$RIG/fake-quote.log"
python3 -I "$ROOT/scripts/dev/fixtures/fake-quote.py" "$RIG/fake-quote.port" "$RIG/fake-quote.log" &
FAKE=$!
for _ in $(seq 50); do [[ -s "$RIG/fake-quote.port" ]] && break; sleep 0.1; done
PORT=$(cat "$RIG/fake-quote.port")
seed "Why do programmers prefer dark mode? Because light attracts bugs." 60
mkdir -p "$RIG/run/ano"
ANOSHELL_QUOTE_URL="http://127.0.0.1:$PORT/" setsid "$RIG/anod" >"$RIG/anod.log" 2>&1 &
ANOD=$!
for _ in $(seq 100); do [[ -S "$RIG/run/ano/anod.sock" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/ano/anod.sock" ]] || fail "anod didn't start: $(tail -5 "$RIG/anod.log")"
sleep 2
hits() { wc -l < "$RIG/fake-quote.log"; }
qplace() { place "{\"uid\":\"t-quote\",\"id\":\"quote\",\"x\":1,\"y\":1,\"w\":4,\"h\":2,\"settings\":{}}"; }
qclear() { cfg set pieces.screens "{\"$OUT\":{\"pages\":[[]]}}" >/dev/null; sleep 1; }
mark=$EPOCHREALTIME
qplace; sleep 4
[[ "$(hits)" == 0 ]] || fail "quote: a fresh cache still asked the site ($(cat "$RIG/fake-quote.log"))"
w=$(warned "$mark"); [[ -z "$w" ]] || fail "quote: QML warnings: $w"
n=$(idle_frames 3); [[ "$n" == 0 ]] || fail "quote: $n frames in 3 s while idle"
shot quote-cached
echo "ok: quote: a one-minute-old cache is shown with no request ($RIG/previews/quote-cached.png)"
qclear; seed "Stale joke, an hour old" 3600
qplace; sleep 4
[[ "$(hits)" == 1 ]] || fail "quote: a stale cache should ask the site once (hits $(hits))"
grep -qx '1 text/plain AnoShell-quote' "$RIG/fake-quote.log" || fail "quote: request headers: $(cat "$RIG/fake-quote.log")"
jq -e '.text == "Fake joke 1"' "$QC" >/dev/null || fail "quote: the new joke isn't cached: $(cat "$QC")"
shot quote-fetched
echo "ok: quote: a stale cache asks once (text/plain, AnoShell-quote), the new joke is cached ($RIG/previews/quote-fetched.png)"
qclear; kill "$FAKE"; FAKE=""; seed "Fake joke 1" 3600
qplace; sleep 4
w=$(warned "$mark"); [[ -z "$w" ]] || fail "quote: QML warnings (offline): $w"
shot quote-offline
echo "ok: quote: with the site gone the cached joke stays ($RIG/previews/quote-offline.png)"
echo PASS

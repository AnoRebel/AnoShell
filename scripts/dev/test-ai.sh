#!/usr/bin/env bash
# Rig test for the AI sidebar panel on anod's `ai` engine: a headless 1280x800 sway with its own
# shell, XDG dirs, D-Bus session, HOME and TZ=UTC; a real anod built from this tree on the rig's
# runtime dir; a fake OpenAI-style server (scripts/dev/fixtures/fake-ai, Go, 127.0.0.1 only) as the
# only provider, keyless (a custom http provider on loopback). No real keys or providers: the
# Ollama and LM Studio presets point at a closed port.
# Checks: anod down → the panel says so; a message typed into the panel starts a tab and the reply
# streams in (seen part-way) and lands; Stop mid-stream keeps the partial reply marked "stopped";
# an error mid-stream keeps the partial text with the error and ends idle; a model note shows once;
# the model picker lists the fake models and switches this chat (the next request uses it); Fork
# from here opens a tab with the history up to that message (the fake sees it); the stats toggle
# shows model and tokens, "—" for what wasn't reported, and is remembered; /key saves to anod
# (0600 file) and the key appears nowhere else; closing a working tab asks (Keep / Stop and close);
# Conversations lists the chats and reopens a closed one; tabs (order and history) come back after a
# shell restart; an anod restart mid-turn leaves that chat "interrupted", never a spinner; the
# an approval card (ANOSHELL_AI_TEST=1 puts one in the chat) shows a 60-line command and answers on
# Enter and Esc; pi work mode on the fake pi: cards end to end (Esc denies, Enter once, Ctrl+Enter
# remembers, sudo asks every time, long commands whole, reads outside home ask), a shell reload
# mid-approval brings the card back with nothing allowed, a closed sidebar notifies and Open shows the
# card, /cd on a started chat asks and forks the pi session; the sidebar closed: no attach before it's
# shown, 0 frames idle; the security wall (bwrap; skipped where it can't start): pi work mode inside
# the sandbox with its approval socket working, "Run outside the sandbox (once)" runs on the host and is
# never remembered; no QML warnings from the AI files.
# Run: bash scripts/dev/test-ai.sh   (RIG=<dir> keeps the rig's files, logs and shots there)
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
mkdir -p "$RIG"
RIG="$(cd "$RIG" && pwd)"
rm -rf "$RIG"/{cfg,state,data,cache,run,home,shots}   # a kept rig starts clean
mkdir -p "$RIG"/{cfg/quickshell,cfg/anoshell,state,data,cache,run,home,shots}
chmod 700 "$RIG/run"
ln -sfn "$ROOT" "$RIG/cfg/quickshell/ano"
CFG="$RIG/cfg/anoshell/config.json"
printf 'output HEADLESS-1 resolution 1280x800 position 0,0\ndefault_border none\nseat * hide_cursor 1\n' > "$RIG/sway.conf"

export XDG_CONFIG_HOME="$RIG/cfg" XDG_STATE_HOME="$RIG/state" XDG_DATA_HOME="$RIG/data" XDG_CACHE_HOME="$RIG/cache" XDG_RUNTIME_DIR="$RIG/run"
export HOME="$RIG/home" USER=tester LOGNAME=tester TZ=UTC
export ANOSHELL_AI_TEST=1 WAYLAND_DISPLAY=wayland-rig ANOSHELL_NO_LIVE=1 ANOSHELL_DEMO=1 QT_QPA_PLATFORM=wayland GSETTINGS_BACKEND=memory QSG_RENDER_TIMING=1
unset HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET DISPLAY SWAYSOCK

SWAY="" QS="" ANOD="" FAKE=""
source "$(dirname "$0")/lib-reap.sh"
cleanup() { for p in $FAKE $ANOD $QS $SWAY; do kill "$p" 2>/dev/null || true; done; reap_pids $FAKE $ANOD $QS $SWAY
    [[ -z "$RIG_BUS_PID" ]] || { kill "$RIG_BUS_PID" 2>/dev/null || true; reap_pids "$RIG_BUS_PID"; }
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; echo "--- qs.log (tail)"; grep -v "frame rendered\|polishAndSync\|time in renderer\|syncAndRender\|^[0-9.]* *$" "$RIG/qs.log" 2>/dev/null | tail -n 25
    echo "--- anod.log (tail)"; tail -n 10 "$RIG/anod.log" 2>/dev/null; echo "--- state"; st 2>/dev/null | head -c 2000; echo; exit 1; }

# ── Builds and the fake provider ──
(cd "$ROOT/anod" && go build -o "$RIG/anod" ./cmd/anod) || fail "anod didn't build"
(cd "$ROOT/scripts/dev/fixtures/fake-ai" && go build -o "$RIG/fake-ai" .) || fail "fake-ai didn't build"
# A fake `pi` first on PATH (anod finds pi there): the pi engine's test binary replaying its recorded
# fixtures; the real pi is never run here. It lives in the rig's home so the security wall (step 20,
# home read-only inside) can see it; its log can't be written from inside the wall.
FP="$HOME/.local/fakepi"
mkdir -p "$FP/bin" "$RIG/bin"; : > "$RIG/pi.log"
(cd "$ROOT/anod" && go test -c -o "$FP/pi.test" ./internal/ai/pi) || fail "the fake pi didn't build"
cp -r "$ROOT/anod/internal/ai/pi/testdata" "$FP/data"
printf '#!/bin/sh\nFAKE_PI=1 FAKE_PI_DATA=%q FAKE_PI_LOG=%q exec %q "$@"\n' "$FP/data" "$RIG/pi.log" "$FP/pi.test" > "$FP/bin/pi"
chmod +x "$FP/bin/pi"
export PATH="$FP/bin:$RIG/bin:$PATH"
# A fake ACP agent (scripted JSON-RPC over stdio; runs nothing itself) as the only configured harness.
(cd "$ROOT/anod" && go build -o "$RIG/fake-acp" ./internal/ai/acp/testdata/fakeagent) || fail "the fake ACP agent didn't build"
mkdir -p "$RIG/acp-sessions"; : > "$RIG/acp.log"
export FAKE_ACP_LOG="$RIG/acp.log" FAKE_ACP_DIR="$RIG/acp-sessions"
rm -f "$RIG/fake.port"; : > "$RIG/fake.log"
"$RIG/fake-ai" "$RIG/fake.port" "$RIG/fake.log" &
FAKE=$!
for _ in $(seq 50); do [[ -s "$RIG/fake.port" ]] && break; sleep 0.1; done
PORT=$(cat "$RIG/fake.port")
jq -n --arg base "http://127.0.0.1:$PORT/v1" --arg acp "$RIG/fake-acp" '{onboarding: {seen: true}, background: {hooks: []}, appearance: {theme: {appColorScheme: "dark"}},
    sidebar: {instantOpen: true}, scratchpad: {enable: true},
    ai: {defaultModel: "fake/fake-1", harnesses: [{id: "fake-acp", name: "Fake agent", command: [$acp, "--stdio"]}], providers: [{id: "fake", type: "openai", name: "Fake", baseUrl: $base},
        {id: "ollama", baseUrl: "http://127.0.0.1:9/v1"}, {id: "lmstudio", baseUrl: "http://127.0.0.1:9/v1"}]}}' > "$CFG"

WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman setsid sway -c "$RIG/sway.conf" -d >"$RIG/sway.log" 2>&1 &
SWAY=$!
for _ in $(seq 100); do [[ -S "$RIG/run/wayland-1" ]] && break; sleep 0.1; done
[[ -S "$RIG/run/wayland-1" ]] || fail "sway didn't start"
ln -sf "$RIG/run/wayland-1" "$RIG/run/wayland-rig"

stamp() { local l; while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
start_anod() {
    mkdir -p "$RIG/run/ano"
    setsid "$RIG/anod" >>"$RIG/anod.log" 2>&1 &
    ANOD=$!
    for _ in $(seq 100); do [[ -S "$RIG/run/ano/anod.sock" ]] && break; sleep 0.1; done
    [[ -S "$RIG/run/ano/anod.sock" ]] || fail "anod didn't start"
}
stop_anod() { kill "$ANOD" 2>/dev/null || true; reap_pids "$ANOD"; ANOD=""; }
start_shell() {
    setsid qs -c ano > >(stamp >> "$RIG/qs.log") 2>&1 &
    QS=$!
    for _ in $(seq 200); do q ai state >/dev/null 2>&1 && break; sleep 0.1; done
    q ai state >/dev/null 2>&1 || fail "the shell didn't answer IPC"
    grep -qx "XDG_CONFIG_HOME=$RIG/cfg" <(tr '\0' '\n' < "/proc/$QS/environ") || fail "the rig shell doesn't have the rig's XDG_CONFIG_HOME"
}
stop_shell() { kill "$QS" 2>/dev/null || true; reap_pids "$QS"; QS=""; }
q() { qs ipc --pid "$QS" call "$@"; }
st() { q ai state; }
sj() { jq -e "$1" <<<"$(st)" >/dev/null; }                 # sj <jq test on the state>
sv() { jq -r "$1" <<<"$(st)"; }                            # sv <jq expr>
until_ok() { local what=$1; shift; for _ in $(seq 200); do "$@" >/dev/null 2>&1 && return 0; sleep 0.05; done; fail "$what"; }
until_st() { until_ok "$1" sj "$2"; }
run() { q ai run "$1" >/dev/null; }
shot() { sleep 0.5; WAYLAND_DISPLAY=wayland-rig grim "$RIG/shots/$1.png"; echo "  shot: $RIG/shots/$1.png"; }
frames_since() { awk -v t="$1" '$1 > t && /frame rendered/ { n++ } END { print n + 0 }' "$RIG/qs.log"; }
# idle_frames <s>: frames in <s> seconds; two more tries if something unrelated (a clock tick) drew.
idle_frames() { local t0 n=-1
    for _ in 1 2 3; do t0=$EPOCHREALTIME; sleep "$1"; n=$(frames_since "$t0"); [[ "$n" == 0 ]] && break; done
    echo "$n"; }
fake_last() { tail -n 1 "$RIG/fake.log"; }
fake_n() { wc -l < "$RIG/fake.log"; }
last_reply() { sv '[.messages[] | select(.role == "assistant")] | last'; }

: > "$RIG/qs.log"; : > "$RIG/anod.log"
# ── 1. anod down: the panel says so ──
start_shell
sleep 3
q sidebarLeft open >/dev/null
until_st "the AI panel is shown" '.shown == true and .ui != null'
until_st "anod down: banner, input off" '.available == false and (.ui.banner | test("anod")) and .ui.inputEnabled == false'
shot anod-down
echo "ok: anod down → the panel says so and the input is off"
q sidebarLeft close >/dev/null

# ── 2. Not shown → no attach; then a typed message starts a tab and streams ──
start_anod
until_st "connects" '.available == true'
sleep 1
sj '.attached == false' || fail "attached while the sidebar is closed and no chat is busy"
n=$(idle_frames 3)
[[ "$n" == 0 ]] || fail "$n frames in 3 s with the sidebar closed"
echo "ok: sidebar closed: not attached, 0 frames in 3 s"
q sidebarLeft open >/dev/null
until_st "attached once shown" '.attached == true and .ui.placeholder == true and .tabs == []'
shot empty
sleep 0.5
wtype -s 600 -k Shift_L "hello rig" -k Return
for _ in $(seq 60); do sj '(.tabs | length) == 1' && break; sleep 0.05; done
if ! sj '(.tabs | length) == 1'; then echo "  (typing didn't reach the field; sending over IPC)"; run "hello rig"; fi
until_st "a tab with the reply" '(.tabs | length) == 1 and .meta.state == "idle" and ([.messages[] | select(.role == "assistant")] | length) == 1'
[[ "$(last_reply | jq -r .content | xargs)" == "fake-1 heard 1 messages: hello rig" ]] || fail "reply: $(last_reply)"
sj '.ui.header == "HTTP · chat · fake/fake-1" and (.tabs[0].title == "hello rig")' || fail "header/title: $(sv '[.ui.header, .tabs[0].title]')"
shot first-reply
echo "ok: a typed message opens a tab, the reply lands, the tab is named after it, header 'HTTP · chat · fake/fake-1'"

# Streaming is seen part-way, then Stop keeps the partial reply marked "stopped".
run "please be slow"
[[ -z "${DEBUG:-}" ]] || for _ in $(seq 20); do sv '[.meta.state, .ui.stop, (([.messages[] | select(.role == "assistant")] | last).content | length), (.messages|length)] | tostring'; sleep 0.3; done
until_st "streaming part-way" '(([.messages[] | select(.role == "assistant")] | last).content | split(" ") | length) >= 4 and .meta.state == "working" and .ui.stop == true'
sj '([.messages[] | select(.role == "assistant")] | last).state == "streaming"' || fail "not streaming: $(last_reply)"
shot streaming
q ai stop >/dev/null
until_st "stopped" '.meta.state == "stopped" and .ui.stop == false'
r=$(last_reply)
jq -e '.state == "stopped" and (.content | test("^w1 w2 w3")) and (.content | test("w60") | not)' <<<"$r" >/dev/null || fail "stopped reply: $r"
shot stopped
echo "ok: the reply streams in part-way; Stop keeps $(jq -r '.content | split(" ") | length - 1' <<<"$r") words marked stopped"

# An error mid-stream keeps the partial text with the error, and the chat ends idle.
run "boom please"
until_st "error kept" '.meta.state == "idle" and ([.messages[] | select(.role == "assistant")] | last).state == "error"'
r=$(last_reply)
jq -e '(.content | test("Partial answer here")) and (.error | test("fake overload"))' <<<"$r" >/dev/null || fail "error reply: $r"
shot error
echo "ok: an error mid-stream keeps the partial text and shows the error; the chat is idle"

# Thinking arrives folded under the reply.
run "think first"
until_st "thinking kept" '.meta.state == "idle" and (([.messages[] | select(.role == "assistant")] | last) | .thinking == "Let me think about it." and (.content | test("Thought it through")))'
echo "ok: thinking is kept with the reply"

# A long reply in 3000 small chunks: the panel keeps drawing (few slow frames, the GUI thread
# answers IPC quickly) and the final text is complete.
t0=$EPOCHREALTIME
run "a long one please"
lat=0 samples=0
until_st "long reply working" '.meta.state == "working"'
while :; do
    a=$EPOCHREALTIME; s=$(st); b=$EPOCHREALTIME
    l=$(awk -v a="$a" -v b="$b" 'BEGIN { printf "%d", (b - a) * 1000 }')
    jq -e '.meta.state == "working"' <<<"$s" >/dev/null || { done_ms=$l; break; }   # the end: the one-time segmented layout
    (( l > lat )) && lat=$l; samples=$((samples + 1))
    sleep 0.1
done
took=$(awk -v a="$t0" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }')
slow=$(awk -v t="$t0" '$1 > t && /frame rendered in/ { if (match($0, /rendered in ([0-9]+)ms/, m) && m[1] + 0 > 50) n++ } END { print n + 0 }' "$RIG/qs.log")
echo "  long reply: ${took} s, $slow frames over 50 ms, slowest IPC answer while streaming ${lat} ms over $samples samples; at the end ${done_ms} ms"
[[ -n "${STOP_AFTER_LONG:-}" ]] && exit 0
r=$(last_reply)
jq -e '.state == "" and (.content | test("word3000 \\n\\n```sh\\necho block 3000\\n```\\n\\n$")) and (.content | test("echo block 2800"))' <<<"$r" >/dev/null || fail "long reply incomplete: $(jq -c '.content[-80:], .state' <<<"$r")"
(( slow <= 5 && lat < 1000 )) || fail "the long reply stalled the panel: $slow frames over 50 ms, IPC answered in up to $lat ms"
echo "ok: a 3000-chunk reply streams with $slow frames over 50 ms and IPC answering within $lat ms; the final text is complete"

# ── 3. Stats toggle ──
sj '.ui.stats == false and .showStats == false' || fail "stats on by default"
q ai toggleStats >/dev/null
until_st "stats shown" '.ui.stats == true and .stats.model == "fake/fake-1" and .stats.outTokens == 3000 and .stats.cost == null'
until_ok "showStats saved" jq -e '.ai.showStats == true' "$CFG"
sj '.ui.statsRows.Cost == "—" and .ui.statsRows.Thinking == "—" and (.ui.statsRows["In / out"] | test("/ 3.?000$")) and (.ui.statsRows.Cached == "2")' || fail "stats rows: $(sv .ui.statsRows)"
shot stats
echo "ok: stats show the model and tokens, '—' for cost and thinking; the toggle is saved"

# ── 4. Model picker, model note ──
q ai pickModels >/dev/null
until_st "picker lists the fake models" '.ui.menu != null and (.ui.menu | index("fake/fake-2")) != null'
shot model-picker
q ai setModel fake/fake-2 >/dev/null
until_st "model switched" '.meta.model == "fake/fake-2" and (.ui.header | test("fake-2"))'
run "which model"
until_st "replied" '.meta.state == "idle" and (([.messages[] | select(.role == "assistant")] | last).content | test("which model"))'
[[ "$(fake_last | jq -r .model)" == fake-2 ]] || fail "the request didn't use fake-2: $(fake_last)"
echo "ok: the model picker lists the fake models; picking one switches this chat and the next request uses it"

q config set ai.defaultModel '"no-such/model"' >/dev/null
until_ok "config written" jq -e '.ai.defaultModel == "no-such/model"' "$CFG"
q ai newChat "" "" >/dev/null
until_st "a second tab with a note" '(.tabs | length) == 2 and ([.messages[] | select(.local and .kind == "note")] | length) == 1'
note=$(sv '[.messages[] | select(.kind == "note")][0].content')
echo "  note: $note"
q config set ai.defaultModel '"fake/fake-1"' >/dev/null
until_ok "config written" jq -e '.ai.defaultModel == "fake/fake-1"' "$CFG"
shot model-note
echo "ok: a model that can't be used gets a quiet note in the new chat"

# ── 5. Fork from here ──
q ai select 0 >/dev/null
until_st "first tab" '.current == .tabs[0].id and (.messages | length) >= 6'
n_before=$(fake_n)
q ai fork 1 >/dev/null   # the first reply
until_st "fork tab" '(.tabs | length) == 3 and .current == .tabs[1].id and (.messages | length) == 2 and (.tabs[1].title | test("fork"))'
run "after the fork"
until_st "fork replied" '.meta.state == "idle" and (.messages | length) == 4'
[[ "$(fake_n)" -gt "$n_before" && "$(fake_last | jq -r .messages)" == 3 ]] || fail "the fork's request: $(fake_last)"
shot fork
echo "ok: Fork from here opens a tab next to its chat with the history up to that message (the provider saw 3 messages)"

# ── 6. /key ──
SECRET="sk-rigtest-$(printf '%04d' $RANDOM)-not-a-real-key"
# Typed into the field: after it's sent, Ctrl+Z can't bring the line (and the key) back.
wtype -s 600 -k Shift_L "/key fakekeyed $SECRET" -k Return
until_st "Key saved" '[.messages[] | select(.local and .content == "Key saved")] | length == 1'
wtype -s 600 -M ctrl -k z -m ctrl
sleep 0.5
sj '.ui.inputLength == 0 and .ui.canUndo == false' || fail "Ctrl+Z after /key: $(sv '[.ui.inputLength, .ui.canUndo]')"
# One word that is a provider id isn't taken as this chat's key.
run "/key openai"
until_st "refused" '[.messages[] | select(.local and (.content | test("^Use `/key")))] | length == 1'
[[ ! -e "$RIG/data/anoshell/secrets/ai-fake" ]] || fail "'/key openai' saved a key for the chat's provider"
f="$RIG/data/anoshell/secrets/ai-fakekeyed"
[[ -f "$f" && "$(stat -c %a "$f")" == 600 && "$(cat "$f")" == "$SECRET" ]] || fail "key file: $(ls -l "$f" 2>&1)"
hits=$(grep -rlF -- "$SECRET" "$RIG/cfg/anoshell" "$RIG/state" "$RIG/cache" "$RIG/qs.log" "$RIG/anod.log" 2>/dev/null || true)
[[ -z "$hits" ]] || fail "the key shows up in: $hits"
st | grep -qF -- "$SECRET" && fail "the key is in the panel's state"
echo "ok: /key saves to anod (0600 secrets file); the key is nowhere else (config, state, cache, logs, panel) and Ctrl+Z can't bring it back; '/key openai' is refused"

# ── 7. Closing a working tab asks ──
run "slow again please"
until_st "working" '.meta.state == "working"'
cur=$(sv .current)
q ai closeTab 1 >/dev/null
until_st "asks first" ".closeAsk == \"$cur\" and (.ui.banner | test(\"still working\"))"
shot close-ask
q ai answerClose false >/dev/null
until_st "kept" "(.tabs | map(.id) | index(\"$cur\")) != null and .closeAsk == \"\""
q ai closeTab 1 >/dev/null
until_st "asks again" ".closeAsk == \"$cur\""
q ai answerClose true >/dev/null
until_st "closed" "(.tabs | length) == 2 and (.tabs | map(.id) | index(\"$cur\")) == null"
until_ok "closed tab gone from ai.tabs" jq -e --arg id "$cur" '(.ai.tabs | index($id)) == null' "$CFG"
echo "ok: closing a working tab asks (Keep it keeps it; Stop and close closes it and saves the tabs)"

# ── 8. Conversations reopen a closed chat ──
q ai sessions true >/dev/null
until_st "conversations list" '.ui.sessions != null and (.ui.sessions | map(select(startswith("# "))) | length) >= 1 and (.ui.sessions | length) >= 4'
shot conversations
q ai openChat "$cur" >/dev/null
until_st "reopened" "(.tabs | length) == 3 and .current == \"$cur\" and (.messages | length) >= 3 and .sessionsOpen == false"
sj '([.messages[] | select(.role == "assistant")] | last).state == "stopped"' || fail "the closed working chat's reply isn't 'stopped': $(last_reply)"
echo "ok: Conversations lists the chats by engine and folder; picking one reopens it with its history (cut reply stopped)"

# ── 9. Tabs come back after a shell restart ──
q ai moveTab 2 0 >/dev/null
until_st "moved" ".tabs[0].id == \"$cur\""
before=$(sv '[.tabs[].id] | join(",")')
q ai select 1 >/dev/null
nmsg=$(sv '.messages | map(select(.local | not)) | length')
sel=$(sv .current)
until_ok "tab order saved" jq -e --arg t "$before" '(.ai.tabs | join(",")) == $t' "$CFG"
stop_shell
start_shell
q sidebarLeft open >/dev/null
until_st "tabs restored" ".available and ([.tabs[].id] | join(\",\")) == \"$before\" and all(.tabs[]; .loaded)"
q ai select 1 >/dev/null
until_st "history restored" ".current == \"$sel\" and (.messages | length) == $nmsg"
shot restored
echo "ok: tabs (order and history) come back after a shell restart"

# ── 10. anod restart mid-turn → interrupted, never a spinner ──
run "slow and then anod goes away"
until_st "working" '.meta.state == "working"'
stop_anod
until_st "anod down shown" '.available == false and (.ui.banner | test("anod"))'
start_anod
until_st "back, interrupted" '.available and .meta.state == "interrupted" and .ui.interrupted == true and .ui.stop == false and all(.messages[]; .state != "streaming")'
shot interrupted
run "are you back"
until_st "resumes" '.meta.state == "idle" and (([.messages[] | select(.role == "assistant")] | last).content | test("are you back"))'
echo "ok: anod restarting mid-turn leaves the chat interrupted (no spinner); the next message works"

# ── 11. An approval card (the layout and keys; engines raise real ones from Task 5 on) ──
long=$(jq -n '{id: "t1", options: ["once", "chat", "deny"], detail: {command: ([range(1; 61)] | map("echo line \(.) of a long command that keeps going well past the width of the sidebar") | join("\n"))}}')
q ai testApproval "$long" >/dev/null
until_st "card shown" '.ui.cards == 1'
shot approval
nerr() { sv '[.messages[] | select(.local and .kind == "error")] | length'; }
e0=$(nerr)
wtype -s 900 -k Return
until_st "Enter answered it (anod refuses: nothing pends)" "([.messages[] | select(.local and .kind == \"error\")] | length) == $((e0 + 1))"
wtype -s 600 -k Escape
until_st "Esc answered it" "([.messages[] | select(.local and .kind == \"error\")] | length) == $((e0 + 2)) and .shown == true"
run "and the card goes"
until_st "a turn's end clears it" '.ui.cards == 0 and .meta.state == "idle"'
echo "ok: an approval card shows the whole command (scrolls, $RIG/shots/approval.png); Enter and Esc answer it through ai.approve, Esc doesn't close the sidebar"

# An argv command shows as one shell-quoted line, the other fields under it.
argv=$(jq -n '{id: "t2", options: ["once", "deny"], detail: {command: ["rm", "-rf", "my dir", "it'"'"'s"], cwd: "/home/tester/p", env: ["PATH", "HOME"]}}')
q ai testApproval "$argv" >/dev/null
until_st "argv card" '.ui.cards == 1 and (.ui.cardTexts | length) == 1'
exp="rm -rf 'my dir' 'it'\\''s'"
[[ "$(sv '.ui.cardTexts[0].body')" == "$exp" ]] || fail "argv body: $(sv '.ui.cardTexts[0].body') (want $exp)"
sj '(.ui.cardTexts[0].extras | test("cwd: /home/tester/p")) and (.ui.cardTexts[0].extras | test("env: PATH, HOME"))' || fail "extras: $(sv '.ui.cardTexts[0].extras')"
shot approval-argv
run "and this card goes too"
until_st "cleared" '.ui.cards == 0 and .meta.state == "idle"'
echo "ok: an argv command is one shell-quoted line with cwd and env names under it"

# ── 12. /clear on a working chat asks; another client's rename shows ──
run "slow, then clear"
until_st "working" '.meta.state == "working"'
cur=$(sv .current)
run "/clear"
until_st "asks" ".closeAsk == \"$cur\" and .askKind == \"clear\" and (.ui.banner | test(\"start over\"))"
q ai answerClose true >/dev/null
until_st "started over" ".current != \"$cur\" and (.tabs | map(.id) | index(\"$cur\")) == null and (.messages | length) == 0"
echo "ok: /clear on a working chat asks first, then starts the tab over"
cur=$(sv .current)
python3 -I - "$RIG/run/ano/anod.sock" "$cur" <<'PY'
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])
s.sendall((json.dumps({"v": 1, "id": 1, "method": "ai.rename", "params": {"id": sys.argv[2], "title": "Renamed elsewhere"}}) + "\n").encode())
s.recv(4096); s.close()
PY
until_st "meta event" '.tabs[] | select(.id == "'"$cur"'") | .title == "Renamed elsewhere"'
echo "ok: a rename from another anod client shows in the tab (meta event)"

# ── 13. Scratchpad "??" asks in its own chat ──
[[ "$(q scratchpad prompt "?? scratch question")" == *Asking* ]] || fail "scratchpad prompt"
until_st "scratch answer" '.scratch.state == "" and (.scratch.content | test("heard 1 messages: scratch question"))'
sj '(.tabs | map(.title) | index("Scratchpad")) == null' || fail "the scratchpad chat opened a tab"
echo "ok: the Scratchpad's ?? gets its answer from anod in a chat of its own (no tab)"

# ── 13b. A pi chat (fake pi): chat mode without tools, its models in the picker ──
q sidebarLeft open >/dev/null
q ai newChat pi "" >/dev/null
until_st "a pi tab" '.meta.engine == "pi" and (.ui.header | test("^pi · chat"; "i"))'
run "Say hi in three words."
until_st "pi replied" '.meta.state == "idle" and (([.messages[] | select(.role == "assistant")] | last) | .content == "Hi there, friend!" and (.thinking | length) > 0)'
q ai pickModels >/dev/null
until_st "picker lists pi's models" '.ui.menu != null and (.ui.menu | index("opencode-go/deepseek-v4-pro")) != null and (.ui.menu | index("fake/fake-1")) == null'
q ai setModel opencode-go/deepseek-v4-pro >/dev/null
until_st "pi model set" '.meta.model == "opencode-go/deepseek-v4-pro"'
run "again"
until_st "pi replied again" '.meta.state == "idle" and ([.messages[] | select(.role == "assistant")] | length) == 2'
argv=$(jq -rs '[.[] | select(.argv and (.argv | index("--mode")))] | last | .argv | join(" ")' "$RIG/pi.log")
[[ "$argv" == "--mode rpc --no-tools --no-extensions --no-skills --no-context-files "*"--model opencode-go/deepseek-v4-pro" ]] || fail "pi argv: $argv"
pipid=$(jq -rs '[.[] | select(.argv and (.argv | index("--mode")))] | last | .pid' "$RIG/pi.log")
kill -0 "$pipid" 2>/dev/null || fail "pi $pipid stopped while the sidebar is shown"
shot pi-chat
echo "ok: a pi chat runs a plain pi --mode rpc --no-tools, its reply and thinking land, the picker lists pi's models and the next pi uses the pick"

# ── 15. pi work mode (fake pi as our gate extension): approval cards end to end ──
q ai newChat pi work >/dev/null
until_st "a pi work tab" '.meta.engine == "pi" and .meta.mode == "work"'
gates() { jq -cs '[.[] | select(.gate) | .gate]' "$RIG/pi.log"; }
ng() { gates | jq length; }
reply_is() { until_st "reply: $1" ".meta.state == \"idle\" and (([.messages[] | select(.role == \"assistant\")] | last).content == \"$1\")"; }
g0=$(ng)
run "bash: echo hi"
until_st "a card with the whole command" '.meta.state == "waiting" and .ui.cards == 1 and .ui.cardTexts[0].body == "echo hi" and (.ui.cardTexts[0].extras | test("cwd: '"$HOME"'")) and .approvals[0].options == ["once","chat","deny"]'
argv=$(jq -rs '[.[] | select(.argv and (.argv | index("--mode")))] | last | .argv | join(" ")' "$RIG/pi.log")
[[ "$argv" == "--mode rpc --no-extensions -e $ROOT/ai/pi/anoshell-approvals.ts --session-dir "* || "$argv" == "--mode rpc --no-extensions -e $RIG/cfg/quickshell/ano/ai/pi/anoshell-approvals.ts --session-dir "* ]] || fail "work argv: $argv"
shot work-card
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
[[ "$(gates | jq -c '.[-1] | [.allow, .input.command]')" == '[false,"echo hi"]' ]] || fail "Esc: gate $(gates | jq -c '.[-1]')"
sj '.shown == true and .ui.cards == 0' || fail "Esc closed the sidebar or left the card"
echo "ok: pi work mode: the card shows the whole command and its folder; Esc denies, pi is told, nothing ran"
run "bash: echo hi"
until_st "card" '.ui.cards == 1'
ig=$(sv .cardKeysIgnored)
wtype -s 150 -k Return
until_st "an Enter right as the card came is ignored" ".cardKeysIgnored == $((ig + 1)) and .ui.cards == 1 and .meta.state == \"waiting\""
wtype -s 900 -k Return
reply_is "allowed"
[[ "$(gates | jq -c '.[-1].allow')" == true ]] || fail "Enter: gate $(gates | jq -c '.[-1]')"
echo "ok: Enter allows once, but not an Enter in the first 700 ms of a card"
run "bash: make test"
until_st "card" '.ui.cards == 1'
wtype -s 900 -M ctrl -k Return -m ctrl
reply_is "allowed"
n=$(ng)
run "bash: make test"
reply_is "allowed"
[[ "$(ng)" == $((n + 1)) && "$(gates | jq -c '.[-1].allow')" == true ]] || fail "remembered: $(gates | jq -c '.[-1]')"
sj '.ui.cards == 0' || fail "a card for a remembered command"
run "bash: make test "
until_st "a trailing space asks again" '.ui.cards == 1'
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
run "bash: sudo ls"
until_st "sudo card without 'for this chat'" '.ui.cards == 1 and .approvals[0].options == ["once","deny"] and (.ui.cardTexts[0].title | test("run a command"))'
wtype -s 900 -M ctrl -k Return -m ctrl
sleep 1
sj '.ui.cards == 1' || fail "Ctrl+Enter answered a sudo card"
wtype -s 900 -k Return
reply_is "allowed"
run "bash: sudo ls"
until_st "sudo asks again" '.ui.cards == 1'
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
echo "ok: Ctrl+Enter remembers that exact command for the chat (no card next time); a trailing space asks; sudo can't be remembered and asks every time"

# A long multi-line command: the card holds all of it and scrolls.
long=$(for i in $(seq 1 60); do printf 'echo line %d of a long command that keeps going well past the width of the sidebar\n' "$i"; done)
long=${long%$'\n'}
q ai run "bash: $long" >/dev/null
until_st "long card" '.ui.cards == 1'
[[ "$(sv '.ui.cardTexts[0].body')" == "$long" ]] || fail "the long command was cut"
shot work-card-long
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
echo "ok: a 60-line command shows whole in the card (scrolls; $RIG/shots/work-card-long.png)"

# Reading outside home asks; inside goes ahead.
run "read: /etc/hostname"
until_st "read card" '.ui.cards == 1 and (.ui.cardTexts[0].title | test("read outside")) and .ui.cardTexts[0].body == "/etc/hostname"'
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
: > "$HOME/notes.txt"
n=$(ng)
run "read: $HOME/notes.txt"
reply_is "allowed"
[[ "$(ng)" == $((n + 1)) ]] || fail "the read in home didn't reach the gate"
mkdir -p "$HOME/.ssh" && : > "$HOME/.ssh/id_test"
run "read: $HOME/.ssh/id_test"
until_st "a card for ~/.ssh" '.ui.cards == 1 and (.approvals[0].detail.note | test("touches ~/.ssh")) and .approvals[0].options == ["once","deny"] and (.ui.cardTexts[0].title | test("private files"))'
shot work-card-sensitive
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
echo "ok: a read outside home asks; one inside home goes ahead with no card; one in ~/.ssh asks and says why"

# ── 16. Shell reload mid-approval: the card comes back, nothing was allowed ──
run "bash: echo reload"
until_st "card" '.ui.cards == 1'
n=$(ng)
wid=$(sv .current)
stop_shell
sleep 1
[[ "$(ng)" == "$n" ]] || fail "the gate got an answer while the shell was gone: $(gates | jq -c '.[-1]')"
start_shell
q sidebarLeft open >/dev/null
until_st "tabs back" "(.tabs | map(.id) | index(\"$wid\")) != null"
q ai select "$(sv "[.tabs[].id] | index(\"$wid\")")" >/dev/null
until_st "the card is back" '.ui.cards == 1 and .ui.cardTexts[0].body == "echo reload" and .meta.state == "waiting"'
[[ "$(ng)" == "$n" ]] || fail "answered on reattach"
shot work-card-reload
wtype -s 900 -k Return
reply_is "allowed"
echo "ok: a shell reload mid-approval: the card comes back and nothing ran until Enter"

# ── 17. Sidebar closed → a notification; its Open shows the card ──
q sidebarLeft close >/dev/null
until_st "hidden" '.shown == false'
run "bash: echo from the notification"
until_ok "a notification" bash -c "qs ipc --pid $QS call notifications list | jq -e 'any(.[]; .summary == \"pi wants to run a command\" and (.body | contains(\"echo\") | not))'"
nid=$(q notifications list | jq -r '[.[] | select(.summary == "pi wants to run a command")] | last | .id')
[[ "$(q notifications invoke "$nid" default)" == ok ]] || fail "invoke"
until_st "Open shows the card" '.shown == true and .ui.cards == 1 and .ui.cardTexts[0].body == "echo from the notification"'
shot work-notification-open
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
until_ok "answered cards' notifications are closed" bash -c "qs ipc --pid $QS call notifications list | jq -e 'all(.[]; .summary != \"pi wants to run a command\")'"
echo "ok: with the sidebar closed a card pops a notification; Open shows the sidebar on that card; answered, the notification goes"

# ── 18. /cd on a started work chat: the move card, then pi forks into the folder ──
mkdir -p "$HOME/proj"
old=$(sv .meta.folder)
run "/cd $HOME/proj"
until_st "move card" '.askKind == "move" and (.ui.banner | test("forks this conversation")) and (.ui.banner | test("Nothing changes"))'
shot move-card
q ai answerClose false >/dev/null
until_st "kept" '.closeAsk == "" and .meta.folder == "'"$old"'"'
run "/cd $HOME/proj"
until_st "move card" '.askKind == "move"'
q ai answerClose true >/dev/null
until_st "moved" '.meta.folder == "'"$HOME/proj"'"'
run "bash: echo moved"
until_st "card in the new folder" '.ui.cards == 1 and (.ui.cardTexts[0].extras | test("cwd: '"$HOME/proj"'"))'
last=$(jq -cs '[.[] | select(.argv and (.argv | index("--mode")))] | last' "$RIG/pi.log")
jq -e --arg d "$HOME/proj" '.cwd == $d and (.argv | index("--fork")) != null' <<<"$last" >/dev/null || fail "not forked into the folder: $last"
wtype -s 600 -k Escape
reply_is "blocked: The user denied this in AnoShell."
sj '([.messages[] | select(.role == "user")] | length) > 5' || fail "the history didn't come along"
echo "ok: /cd on a started chat asks first (Keep it here keeps it); Move it forks the pi session into the folder and the chat carries on there"

# ── 19. Your own harness (the fake ACP agent): chat refuses, work asks through cards ──
acp_in() { jq -cs --arg m "$1" '[.[] | select(.in.method == $m) | .in]' "$RIG/acp.log"; }
q sidebarLeft open >/dev/null
until_st "shown" '.shown == true'
q ai newMenu >/dev/null
until_st "the new-chat menu lists the agent" '.ui.menu != null and (.ui.menu | index("Chat (fake-acp)")) != null and (.ui.menu | index("Work (fake-acp), safety net")) != null and (.ui.menu | index("Work (fake-acp), sandbox")) != null'
shot acp-new-menu
q ai newChat acp chat >/dev/null   # a new tab closes the menu
until_st "an agent tab" '.meta.engine == "acp" and .meta.model == "fake-acp" and (.ui.header | test("^Agent · chat.* · chat only$"))'
run "hi"
reply_is "Hello there"
[[ "$(acp_in initialize | jq -c '.[-1].params.clientCapabilities')" == '{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false}' ]] || fail "chat capabilities: $(acp_in initialize)"
jq -es --arg h "$HOME" --arg b "$RIG/fake-acp" '[.[] | select(.start)] | last | .start.argv == ["--stdio"] and .start.cwd != $h and (.start.cwd | test("/anoshell/ai/acp-chat/[^/]+$"))' "$RIG/acp.log" >/dev/null || fail "agent start (chat mode: its empty private folder, not home): $(grep start "$RIG/acp.log" | tail -1)"
run "perm: rm -rf x"
reply_is "outcome: selected r1"
run "term: echo hi"
reply_is "error: AnoShell's chat mode gives the agent no files, terminal or permissions; start a work chat for that."
sj '.ui.cards == 0' || fail "a card in an agent chat-mode chat"
shot acp-chat
echo "ok: an agent chat: no fs/terminal advertised, the reply streams in, permission requests are rejected and terminal requests refused without a card"
q ai newChat acp work >/dev/null
until_st "an agent work tab" '.meta.engine == "acp" and .meta.mode == "work"'
run "term: echo hi"
until_st "a terminal card" '.meta.state == "waiting" and .ui.cards == 1 and .ui.cardTexts[0].body == "echo hi" and (.ui.cardTexts[0].title | test("Your agent"))'
[[ "$(acp_in initialize | jq -c '.[-1].params.clientCapabilities')" == '{"fs":{"readTextFile":true,"writeTextFile":true},"terminal":true}' ]] || fail "work capabilities: $(acp_in initialize)"
shot acp-work-card
wtype -s 900 -k Return
until_st "the command ran" '.meta.state == "idle" and (([.messages[] | select(.role == "assistant")] | last).content == "exit 0: hi\n")'
run "read: /etc/hostname"
until_st "a read card" '.ui.cards == 1 and .ui.cardTexts[0].body == "/etc/hostname" and .approvals[0].options == ["once","deny"]'
wtype -s 600 -k Escape
reply_is "error: The user denied this in AnoShell."
run "perm: make test"
until_st "the agent's own permission as a card" '.ui.cards == 1 and .ui.cardTexts[0].body == "make test" and .approvals[0].options == ["once","chat","deny"]'
wtype -s 900 -M ctrl -k Return -m ctrl
reply_is "outcome: selected a1"
run "perm: make test"
reply_is "outcome: selected a1"
sj '.ui.cards == 0' || fail "a card for a command remembered for this chat"
jq -es '[.[] | select(.in.result.outcome) | .in.result.outcome.optionId] | index("a2") == null' "$RIG/acp.log" >/dev/null || fail "allow_always was sent to the agent"
echo "ok: agent work mode: terminal, read and the agent's own permission requests come as cards (Enter, Esc, Ctrl+Enter); 'for this chat' answers allow_once and AnoShell answers the repeat; never allow_always"
run "slow"
until_st "streaming" '.meta.state == "working" and ((([.messages[] | select(.role == "assistant")] | last).content) | test("tick"))'
q ai stop >/dev/null
until_st "stopped" '.meta.state == "stopped"'
[[ "$(acp_in session/cancel | jq length)" -ge 1 ]] || fail "no session/cancel"
echo "ok: Stop sends session/cancel and the partial reply stays, marked stopped"
acppid=$(jq -s '[.[] | select(.start)] | last | .start.pid' "$RIG/acp.log")
kill -0 "$acppid" 2>/dev/null || fail "the agent $acppid stopped while the sidebar is shown"

# ── 20. The security wall: a pi work chat inside bwrap; its gate still answers, "outside" runs once ──
wallpid=""
if ! bwrap --ro-bind / / true 2>/dev/null; then
    echo "skip: the security wall (bwrap can't start a sandbox here)"
else
    jq '.ai.protection = "wall"' "$CFG" > "$CFG.tmp" && mv "$CFG.tmp" "$CFG"
    q ai newChat pi work >/dev/null
    until_st "a wall tab, its header says sandbox" '.meta.engine == "pi" and .meta.mode == "work" and .meta.protection == "wall" and (.ui.header | test(" · sandbox$"))'
    jq '.ai.protection = "net"' "$CFG" > "$CFG.tmp" && mv "$CFG.tmp" "$CFG"
    mkdir -p "$HOME/wallproj"
    run "/cd $HOME/wallproj"
    until_st "moved" '.meta.folder == "'"$HOME/wallproj"'"'
    run "bash: echo hi"
    until_st "a wall card: Allow once, for this chat, Deny and Run outside" '.meta.state == "waiting" and .ui.cards == 1 and .approvals[0].options == ["once","chat","deny","outside"] and .ui.cardTexts[0].outside == true'
    shot wall-card
    wallpid=$(pgrep -x bwrap -P "$ANOD" | head -n 1)
    [[ -n "$wallpid" ]] || fail "pi isn't running under bwrap"
    inside=""
    for p in $(pgrep -f "$FP/pi.test"); do
        [[ "$(readlink "/proc/$p/ns/pid")" != "$(readlink "/proc/$ANOD/ns/pid")" ]] && inside=$p
    done
    [[ -n "$inside" ]] || fail "no fake pi in its own pid namespace"
    wtype -s 900 -k Return
    reply_is "allowed"
    echo "ok: wall: pi runs inside bwrap (pid $inside in its own pid namespace); the approval socket works through the sandbox; Enter allows once inside"
    run "bash: touch $HOME/wallproj/outside-ran"
    until_st "card" '.ui.cards == 1'
    q ai answerCard outside >/dev/null
    until_st "ran outside" '.meta.state == "idle" and ((([.messages[] | select(.role == "assistant")] | last).content) | test("outside the sandbox"))'
    [[ -e "$HOME/wallproj/outside-ran" ]] || fail "outside didn't run on the host"
    run "bash: touch $HOME/wallproj/outside-ran"
    until_st "outside isn't remembered: a card again" '.ui.cards == 1'
    wtype -s 600 -k Escape
    reply_is "blocked: The user denied this in AnoShell."
    echo "ok: wall: 'Run outside the sandbox (once)' runs it on the host and pi is told; the next time asks again"
fi

# ── 14. Closed sidebar: no pi kept, 0 frames idle; no warnings ──
q sidebarLeft close >/dev/null
if [[ -n "$wallpid" ]]; then
    for _ in $(seq 50); do kill -0 "$wallpid" 2>/dev/null || break; sleep 0.1; done
    ! kill -0 "$wallpid" 2>/dev/null || fail "the wall's bwrap $wallpid still running with the sidebar closed"
    pgrep -f "$FP/pi.test" >/dev/null && fail "a fake pi left running: $(pgrep -af "$FP/pi.test")"
    echo "ok: sidebar closed: the idle sandboxed pi was stopped (bwrap and all inside)"
fi
for _ in $(seq 50); do kill -0 "$pipid" 2>/dev/null || break; sleep 0.1; done
! kill -0 "$pipid" 2>/dev/null || fail "pi $pipid still running with the sidebar closed"
echo "ok: sidebar closed: the idle pi was stopped"
for _ in $(seq 50); do kill -0 "$acppid" 2>/dev/null || break; sleep 0.1; done
! kill -0 "$acppid" 2>/dev/null || fail "the agent $acppid still running with the sidebar closed"
echo "ok: sidebar closed: the idle agent was stopped"
sleep 1.5
n=$(idle_frames 3)
[[ "$n" == 0 ]] || fail "$n frames in 3 s with the sidebar closed"
echo "ok: sidebar closed: 0 frames in 3 s"
w=$(grep -E "sidebarLeft/(AiChat|aiChat/)|services/Ai\.qml|services/ai/" "$RIG/qs.log" | grep -Ei 'warn|error|TypeError|ReferenceError|is not a type|undefined|Unable to assign' || true)
[[ -z "$w" ]] || fail "QML warnings: $w"
echo "ok: no QML warnings from the AI files"
echo "PASS ($RIG)"

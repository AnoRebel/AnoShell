# Task 3 report: sidebar on anod (tabs, conversations, stop/fork, stats; HTTP end to end)

Status: DONE_WITH_CONCERNS (concerns at the end)

## Commits (branch feat/ai-sidebar)
- 17f6cdf feat(anod/ai): ai.setModel {id, model} for the sidebar's model picker (engine restarts the chat with its history; refused mid-turn)
- f7cbee3 feat(ai): services/Ai.qml is a thin anod client (tabs in ai.tabs, live messages, events by chat, slash commands; /key goes to anod only)
- d23f463 feat(sidebar/ai): chat tabs, header with model picker, conversations, stats, stop, fork from here, approval cards
- 8d0b301 fix(ai): Translator reads the Gemini key from anod's secrets file; Settings' AI card drops the old client's model list
- 0702dee test(ai): sidebar rig on a real anod with a fake OpenAI-style server
- d00c705 chore(settings): regenerate the search index for the AI card
- 3a364e8 test(ai): approval card layout and keys in the rig (ANOSHELL_AI_TEST hook); config writes waited for
- 8edf432 docs(testing): the AI sidebar rig
- 9991a10 fix(sidebar/ai): an interrupted chat says so; Stop and close readable

## Files
- services/Ai.qml (rewritten): thin anod client. State: `chats` (ai.chats), `tabs` (ids, config `ai.tabs`), `current`, `open` (id → AiChatData), `currentChat`, `anyBusy`, `shown`, `showStats` (config `ai.showStats`), `creating`, `notice`, `closeAsk`, `sessionsOpen`, `models`. Functions: `newChat/openChat/select/closeTab/moveTab/rename/send/stop/fork/approve/setModel/move/loadModels/refreshChats/toggleStats/input`. IPC target `ai`: `run`, `state`, `newChat`, `select`, `stop`, `fork`, `closeTab`, `answerClose`, `sessions`, `openChat`, `moveTab`, `toggleStats`, `setModel`, `pickModels`, `testApproval` (rig only, `ANOSHELL_AI_TEST=1`).
- services/ai/AiChatData.qml (new): one open chat: `meta`, `state`, `busy`, `loaded`, `rows` (ListModel of `{mid}`), `byId`, `approvals`, `stats`, `totals`.
- services/ai/AiMessageData.qml (rewritten to anod's Message): `mid, role, content, thinking, model, state, error, kind, data, time, local`. services/ai/AiModel.qml deleted (unused).
- modules/sidebarLeft/AiChat.qml (rebuilt; panel id `ai` and its PanelRegistry entry unchanged): tabs, header, stats, banner (anod down / notice / close-a-working-tab question), ListView of messages with pending approval cards in its footer and an "interrupted" line, Conversations overlay, command chips, input with Send/Stop, a small in-panel menu.
- modules/sidebarLeft/aiChat/AiTabs.qml, AiHeader.qml, AiStats.qml, AiSessions.qml, AiApprovalCard.qml (new); AiMessage.qml (rewritten: Fork from here, "stopped"/"error" marks, error under the partial text, thinking folded, tool steps one folded line, plans as a list); qmldir.
- modules/sidebarLeft/Translator.qml: the Gemini fallback reads `secrets/ai-gemini` in its script (was `Ai.apiKeys`, which no longer exists).
- modules/settings/ServicesConfig.qml: the AI card shows whether anod is up, a "Default model" row (`<provider>/<model>`, empty = anod picks) and the key note; the old model list is gone (Task 8 builds the real cards). settings-index.json regenerated.
- anod/internal/ai/ai.go + ai_test.go: `ai.setModel` (below).
- scripts/dev/fixtures/fake-ai/ (go.mod + main.go): fake OpenAI-style SSE server.
- scripts/dev/test-ai.sh: the rig. docs/testing.md: "AI sidebar" section.

## anod contract change: `ai.setModel` (why)
There was no way to change a chat's model after `ai.new`, and the header's model picker and `/model` are meant to switch the current chat. Added `ai.setModel {id, model}` → ChatMeta: trims, 1–300 chars, refused while working/waiting; if the engine had started the chat it gets `Close` and the chat is marked not started, so the next send calls `Start` again with the new model and the stored history (no new engine interface needed). Saved in the index. No ModelPicker fallback: an explicit pick is used as given (a bad one errors on send). Test: TestSetModelRestartsEngineWithHistory (restart with the new model, 4 messages kept, refused mid-turn and empty, survives reload). `go -C anod test ./...` all ok, `go vet` clean.

## How the QML client maps IPC and events
Every call goes through `Anod.call` (its callbacks are keyed by request id, so `ai.new`'s slow reply arriving after later replies is fine; ai.new and ai.models get a 60 s timeout).
- Connect (`Anod.available && Config.ready`): tabs read from `ai.tabs`, then `ai.chats`. Tabs whose id isn't in the index are dropped. Tabs are opened (`ai.open`) the first time a panel is shown; while hidden, only tabs whose chat is working/waiting are opened at once. On disconnect every open chat object is dropped, so a reconnect reloads from anod (an anod restart marks busy chats interrupted).
- `ai.attach`: anod's attach is connection-scoped (holds until the connection closes; `Drop` on disconnect), so the client sends it once per connection when a panel is shown or a tab is busy. No heartbeat timer (none is needed; nothing runs while idle).
- `ai.open` → meta, messages (upserted as live objects), approvals, stats.
- `ai.new` (Send with no tab, "+", new chat menu, /engine, /mode, /clear) → new tab after the current one; `modelNote` shown once as a quiet local note in that chat (not stored in anod, gone after a reload).
- `ai.send` → on success, a chat still called "New chat" is renamed (`ai.rename`) after its first message (40 chars).
- `ai.stop`, `ai.fork {id, msgId}` (new tab next to the source, opened via ai.open), `ai.close` (tab close; a busy chat sets `closeAsk` first: "Keep it" / "Stop and close"), `ai.rename` (double-click or right-click a tab), `ai.approve`, `ai.setModel`, `ai.move` (/cd), `ai.models {engine:"http", refresh}` (header picker; "Refresh the list" passes refresh), `ai.setKey` (/key).
- `ai_event` by `chat`: `state` updates the index row and the chat's meta (a busy state for an unopened tab opens it); a non-busy state clears approvals and settles "streaming" messages (stopped → "stopped", else ""). `delta`/`thinking` append to the message object in place (created as a streaming assistant message if new), so the list never rebuilds. `message` upserts the final message (also the user's own). `tool`/`plan` upsert role tool messages. `approval`/`approval_done` add/remove cards. `error` with msgId marks that message error + text (partial kept); without msgId adds an error line. `stats` sets the latest turn's stats and adds to the chat's totals.
- Slash commands (Ai.input): `/model [p/m]` (no arg: loads ai.models and says how to pick), `/key <provider> <key>` or `/key <key>` (provider from the chat's model) → ai.setKey only; the text isn't stored, logged or echoed (answer "Key saved"), `/prompt [text]` and `/temp [v]` → config (anod reads them each turn), `/save <name>` → ai.rename, `/load [name]` → Conversations or open by title, `/clear` → new chat in this tab's place (same engine/mode/model), `/engine http|pi|acp`, `/mode chat|work` → new tab, `/cd /abs` → ai.move for an unstarted work chat.

## Tab persistence
`ai.tabs` holds the open chat ids in tab order, written on add, close, reorder, replace (/clear). The current tab isn't persisted (first tab after a restart). Rig: after a shell restart the 3 tabs come back in the moved order with their history.

## UI notes
- Header: "HTTP · chat" + model button (picker menu; current model checked; a busy chat can't switch) + folder for work chats + Conversations, stats toggle, new chat menu (HTTP chat, pi chat/work, your agent chat/work; pi/acp give anod's "engine isn't available" until Tasks 4/6).
- Stats (toggle saved in `ai.showStats`, off by default): model, thinking level, in/out, cached, tok/s, first token, context of limit, cost; chat sums since the tab opened; "—" for anything not reported.
- Approval card: title from `detail.title`, else derived ("… wants to run a command / change a file / read a file / use a tool"), `detail.note` under it, then the full `command`, or `path` + `diff`/`content`, or `text`, or the detail as JSON, in a mono block that wraps anywhere and scrolls past 260 px ("Scroll to see all of it"). Buttons only for offered answers; Deny always. Keys: card focused, or the input while empty: Enter = once, Ctrl+Enter = chat (only if offered), Esc = deny (and doesn't close the sidebar).
- Opening the sidebar on the AI panel focuses the message field.
- Idle: no timers, no animations; the copy button's "copied" icon resets on hover-out instead of a timer.

## Rig: scripts/dev/test-ai.sh
Headless 1280x800 sway (pixman), own D-Bus session (rig-session-bus.conf), HOME, absolute XDG dirs, `GSETTINGS_BACKEND=memory`, `TZ=UTC`; anod built from the tree on the rig's runtime dir; fake-ai on 127.0.0.1 as provider `fake` (custom openai-type, keyless loopback), Ollama/LM Studio presets pointed at 127.0.0.1:9; cleanup kills only its own PIDs through lib-reap.sh; wtype only on the rig display. Result (two consecutive full runs green after the last change):
```
ok: anod down → the panel says so and the input is off
ok: sidebar closed: not attached, 0 frames in 3 s
ok: a typed message opens a tab, the reply lands, the tab is named after it, header 'HTTP · chat · fake/fake-1'
ok: the reply streams in part-way; Stop keeps 7 words marked stopped
ok: an error mid-stream keeps the partial text and shows the error; the chat is idle
ok: thinking is kept with the reply
ok: stats show the model and tokens, '—' for cost and thinking; the toggle is saved
ok: the model picker lists the fake models; picking one switches this chat and the next request uses it
ok: a model that can't be used gets a quiet note in the new chat   (note: The default model's provider "no-such" isn't set up; using fake/fake-1.)
ok: Fork from here opens a tab next to its chat with the history up to that message (the provider saw 3 messages)
ok: /key saves to anod (0600 secrets file) and the key is nowhere else (config, state, cache, logs, panel)
ok: closing a working tab asks (Keep it keeps it; Stop and close closes it and saves the tabs)
ok: Conversations lists the chats by engine and folder; picking one reopens it with its history (cut reply stopped)
ok: tabs (order and history) come back after a shell restart
ok: anod restarting mid-turn leaves the chat interrupted (no spinner); the next message works
ok: an approval card shows the whole command (scrolls); Enter and Esc answer it through ai.approve, Esc doesn't close the sidebar
ok: sidebar closed: 0 frames in 3 s
ok: no QML warnings from the AI files
PASS
```
RED: the same script run against 17f6cdf (old QML client) fails at its first panel check ("the AI panel is shown").
Other checks: `go -C anod test ./...` ok, `go vet` clean; every `node scripts/dev/test-*.js` passes; settings-audit has no BLOCK (index regenerated); `export-schema.py --check` ok; lint-motion has no hits in the new files (its two existing hits, NeonClock.qml and ShellBackground.qml, predate this); `systemctl --user --failed` empty after the runs.

## Screenshots (rig, cropped to the sidebar)
`.superpowers/sdd/2026-12-14-ai-sidebar/task-3-shots/`: anod-down.png, empty.png, first-reply.png, streaming.png, stopped.png, error.png, stats.png, model-picker.png, model-note.png, fork.png, close-ask.png, conversations.png, restored.png, interrupted.png, approval.png (60-line command, scrolling).

## Concerns
- anod contract: `ai.setModel` added (reason above). Nothing else in anod changed.
- `ai.attach` is sent once per connection, not as a periodic heartbeat, because anod's attach lasts for the connection. If Task 5 wants attach to expire without heartbeats, the client needs a timer while shown/busy.
- An event emitted between anod's `ai.open` snapshot and its reply can be missed by the client (a lost delta; the final `message` event repairs the text). Sequence numbers in anod would close it.
- MessageTextBlock (kept from the old chat) re-splits the whole reply on each delta; fine for chat-sized replies, costly for very long streams.
- Approval cards are exercised only through the shell-side `ANOSHELL_AI_TEST` hook (anod refuses the answer, nothing pends); Allow/Deny round-trips need Task 5's engines. The `detail` shape is my guess (`title?, command?, path?, diff?, content?, text?, note?`); Task 5 should emit that or adjust AiApprovalCard.body/title.
- `/cd` only moves an unstarted work chat; the "Move this chat to …?" card for a started one is left to Tasks 4/6 (http has no work mode, so nothing reaches it yet).
- Tab drag-to-reorder is built (press-drag a tab) but the rig reorders over IPC (`moveTab`), not with the rig pointer.
- Chat totals in stats count only turns seen since the tab opened (anod replays only the latest stats).
- The new chat menu lists pi and agent engines; until Tasks 4/6 register them, choosing one shows anod's "engine isn't available" in the chat.
- Translator now reads `secrets/ai-gemini` directly (anod's migrated key) instead of the old client's keys map.

## Fix round 1

Commits: 1fbc990, 85941fd, 1de1d24, 06dd0e5, cffaf6c, 7e4447f (plus this report).

### Important
- **Scratchpad "??"** now goes through anod. `Ai.ask(q)` opens a chat of its own with `ai.new`, renames it "Scratchpad" and reuses it for later questions. This chat is not a tab, but it is listed in Conversations.
  - `Ai.scratchAnswer` is the newest assistant reply after the last question.
  - `services/Scratchpad.qml` exposes `answer`, `asking`, and `answerDone`, which is true when the state is not "streaming" and nothing is being asked.
  - ScratchpadContent uses `answerDone` and shows an error as "The answer broke off" with the error text.
  - A grep over `*.qml` finds no other use of the removed members (`pendingRequest`, `currentModelId`, `messageIDs`, `messageByID`, `sendUserMessage`, `currentModelHasApiKey`, `answer.done`).
  - Rig step 13 sends `scratchpad prompt "?? scratch question"` and checks the answer text and that no tab opens.
- **Streaming cost.**
  - Deltas and thinking are buffered in `_pend` per chat and message. They are flushed by a single-shot 50 ms timer that only starts when a delta arrives, and before any other event so order is kept.
  - While a message streams it renders as one StyledText: markdown up to 6000 characters, plain text after that, because markdown re-parses the whole text on each update. The segmented MessageTextBlock loads once the state leaves "streaming".
  - The rig's long step streams 3000 one-word chunks 1 ms apart, with paragraphs and 15 code blocks. Over 2 runs: 1–2 frames over 50 ms during the stream, and the slowest `qs ipc` answer while streaming was about 200 ms (that includes starting the qs client process). The final text is checked down to the last fence.
  - Baseline before the change: the GUI thread answered one IPC call in about 9.5 s, and the reply took 11 s instead of about 4.5 s.
- **A hang found while doing this**: the old MessageTextBlock (`split(/```(\w*)\n/)` plus an `index % 3` rule, wrapped markdown inside nested ColumnLayouts) spun the GUI thread at 100% for minutes when the 3000-word reply was re-shown after a tab switch.
  - Its parsing was also wrong for more than one code block.
  - It is rewritten as a fence parser in JS (an unclosed fence runs to the end) feeding a plain Column with fixed widths. The parser was checked in node: 30 segments and 15 code blocks for the long reply in 0.2 ms.
  - The tab switch back to the long reply no longer hangs (rig step 5).

### Minors
- anod `SetModel` re-checks for a running turn after relocking and refuses if it finds one.
  - SetModel, Rename and Move now emit a new event kind `meta` (Data: ChatMeta), so other shells update their tabs and header. The client handles `meta`.
  - Contract addition: the `meta` kind, needed for cross-client updates. The anod tests are green and `TestSetModelRestartsEngineWithHistory` asserts one meta event.
  - Close already refuses while busy, so it is unchanged.
- `/key`: with one argument, the argument is refused if it is a provider id, whether a preset (openai, anthropic, gemini, openrouter, groq, mistral, deepseek, xai, opencode-go, opencode-go-anthropic, ollama, lmstudio), a configured provider, or the chat's own provider.
  - After any submit the field is cleared by setting `text = ""`, which resets the undo stack.
  - The rig types `/key …` with wtype, presses Ctrl+Z, and checks that the field is empty with `canUndo == false`. It also checks that `/key openai` is refused and saves nothing.
- Translator: the header is passed as `-H @<(printf 'x-goog-api-key: %s\n' …)`, a header file with no config quoting. A key containing `"` and `\` was checked against a local listener and arrived byte-exact.
- A tab never opened in this shell that turns working or waiting from another client now opens through `_load`.
- AiStats and AiSessions sit in Loaders, active only while shown. The sessions search gets focus on load.
- "Fork the whole chat" uses the newest message that is not local (`tab.lastMid`).
- Pressing the scrollbar stops follow-to-bottom; releasing it at the end resumes following.
- `send()` while the first chat is still being created leaves the text in the field and shows a notice, so only one chat is created.
- `/clear` on a working chat asks first, using the close banner with "Stop and start over" (`askKind` "clear", `Ai.answerAsk`). Rig step 12 checks this.
- `_attached` resets when `ai.attach` errors.
- Events that arrive while a chat's `ai.open` is in flight are queued on the chat (`_queue`) and applied after the snapshot.
  - Non-text events are idempotent.
  - A delta is skipped if its message is no longer streaming or its text already ends with that delta. This is a heuristic; anod sequence numbers would make it exact.
- `Directories.aiKeysPath` and `legacyAiKeysPath` are removed; nothing used them.
- Approval card: the exact `detail` shape it renders.
  - Title: `detail.title`, else the command line, else `detail.path`, else "Allow this?".
  - Note line: `detail.note`.
  - Body is the first of these that is present:
    - `command`: a string as-is, or an argv list shell-quoted into one line. A word is left bare if it matches `[A-Za-z0-9_@%+=:,./-]+`, otherwise it is single-quoted with `'` written as `'\''`.
    - `path` with `diff` or `content`: the path line, then the text.
    - `text`.
    - Otherwise the whole detail as JSON.
  - Every other field (for example `cwd`, `env`, `tool`) shows under the body as `name: value`; lists are joined with ", ".
  - Rig step 11b sends `["rm","-rf","my dir","it's"]` with cwd and env and gets `rm -rf 'my dir' 'it'\''s'`, then `cwd: …` and `env: PATH, HOME`.
  - QML `var` turns arrays into sequences where `Array.isArray` is false, so lists are detected by shape.

### Tests
- `scripts/dev/test-ai.sh` (rig, one at a time): PASS twice in a row (23 ok lines; long stream: 1–2 frames over 50 ms, IPC ≤ 200 ms while streaming).
- `go -C anod test ./...` and vet ok; fake-ai gofmt and vet clean.
- All `node scripts/dev/test-*.js` pass.
- lint-motion: only the two older hits (NeonClock.qml, ShellBackground.qml).

### Concerns left
- The catch-up for deltas that arrive while a chat is opening is a heuristic (see above). Exact replay needs event sequence numbers in anod.
- The one-time layout of a very long finished reply (3000 words, 15 code blocks) is about 1 s on the pixman rig when it finishes or is re-shown. Streaming itself stays smooth.
- Rig screenshots are in the rig dir (`$RIG/shots`). The new ones are approval-argv.png and the earlier set; copies of the first pass are in task-3-shots/.

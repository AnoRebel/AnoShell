# AI Sidebar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the hard-coded AI chat with a generic, tabbed AI sidebar: HTTP chat with any provider (default), pi for chat and work, any ACP agent as "your own harness", approvals, an optional bubblewrap sandbox, sessions, stop/fork and stats.

**Architecture:** A new Go package `anod/internal/ai` owns chats, engines (http, pi, acp), approvals, keys and the sandbox launcher; anod exposes it over its IPC socket (methods `ai.*`, broadcast event `ai_event`). `services/Ai.qml` becomes a thin client of anod; the left sidebar's AI tab is rebuilt around tabs. A small TypeScript pi extension (`ai/pi/anoshell-approvals.ts`) gates pi's tools by asking anod.

**Tech Stack:** Go (anod), QML/Quickshell, pi 1.10 RPC mode, ACP (JSON-RPC 2.0 over stdio), bubblewrap 0.13.

**Spec:** `docs/superpowers/specs/2026-12-14-ai-sidebar-design.md`

## Global Constraints

- Engines: `http` (chat only, default), `pi` (chat, work), `acp` (chat, work). Modes: `chat`, `work`. Protection (work only): `net` (safety net, default), `wall` (sandbox).
- Config (`ai.*`): `defaultEngine` = "http", `defaultMode` = "chat", `defaultModel` = "<providerId>/<modelId>", `protection` = "net", `providers[]` {`id`,`type` ∈ openai|anthropic|gemini,`name`,`baseUrl`} — never a key, `harnesses[]` {`id`,`name`,`command`,`args[]`,`envSecrets[]`}, `piExtensions[]` (enabled extension sources, default []), `showStats` = false, `temperature`, `systemPrompt` kept. Old `ai.models`/`ai.extraModels` still parse, unused.
- Keys: `$XDG_DATA_HOME/anoshell/secrets/ai-<providerId>` (0600), written by anod only; old keys file migrated once. anod never logs `ai.*` params. No key in config, URL, argv or env of a shell string.
- Presets: OpenAI, Anthropic, Gemini, OpenRouter, Groq, Mistral, DeepSeek, xAI, Ollama (no key), LM Studio (no key). Model lists fetched (`GET {base}/models`, Anthropic `GET /v1/models`, Gemini `GET /v1beta/models`), cached 24 h; typed ids allowed. No hard-coded model list.
- Approval rules: reads inside `$HOME` or the chat folder (symlinks resolved) allowed; other reads ask; every command/write/edit asks; any other tool asks; commands containing `sudo`, `doas`, `pkexec` or `su ` always ask, never remembered. Remember = pi `bash` only, byte-exact, per chat, in memory. ACP: only allow-once/reject shown, never "allow always". Nothing displayable → Deny only. Cards: Enter = allow once, Esc = deny, Ctrl+Enter/click = allow for chat.
- pi work mode: `pi --mode rpc --no-extensions -e <ours> [-e <each ai.piExtensions>]`, cwd = chat folder (default `$HOME`); fail closed if ours doesn't confirm load. pi chat mode: `pi --mode rpc --no-tools`.
- ACP chat mode: no fs/terminal capabilities, every permission request rejected. ACP work mode: serve `fs/read_text_file` and `fs/write_text_file` with the rules; no terminal capability.
- Sandbox: `bwrap`, fs read-only, chat folder rw, private /tmp, agent state dir rw, secrets/`~/.ssh`/`~/.gnupg`/browser profiles/keyrings hidden, `--new-session --die-with-parent --unshare-pid`, no-new-privs, network kept, no Wayland/D-Bus/AnoShell sockets; one bound socket for "run on the desktop" (pi only) → "outside the sandbox" card, never remembered. bwrap missing/failing → refuse work mode, never fall back.
- Lifetime: shell reload keeps chats and pending approvals (replayed on attach); no shell attached 10 min → pending approvals denied, turn aborted; anod restart stops agents, chats "interrupted", resumable.
- Idle: closed sidebar → no agent process unless a chat is working or waiting on approval; no timers while idle.
- Every feature: README dependency row + `anos doctor` entry. Plain-language docs. Secrets never interpolated into shell strings. Tests never run real actions on the host (fake agents, scratch dirs) and use no real keys.
- Standing test rules (docs/testing.md): rig shells only, `GSETTINGS_BACKEND=memory`, absolute scratch XDG dirs, kill own PIDs only, no `sed -i` on QML, no live `hyprctl eval/keyword`, nested compositors only via `scripts/dev/lib-nested-ws.sh`.

## Review Focus

1. An approval card that doesn't show the full command / path+diff (long content truncated, multi-line commands collapsed) → must scroll, never hide.
2. A remembered "allow for this chat" matching a different command (trailing space, `cmd; other`, sudo inside) → must not match; test byte-exact and sudo exclusion.
3. Reads via symlink or `..` escaping `$HOME`/chat folder → must ask (resolve before checking).
4. Shell reload mid-turn / mid-approval → the turn continues, the card reappears, nothing auto-allowed; anod restart → chat "interrupted", never a hung spinner.
5. Provider returns an error/401/rate limit mid-stream or a malformed SSE line → shown in the chat as an error with the partial text kept; no crash, no stuck "thinking".

---

> Task 0 (sidebar side) moved to `docs/superpowers/plans/2026-12-15-remaining-ports.md` Task 1; the AI tab is now the `ai` panel (that plan's Task 3), so Task 3 below builds its tabs inside that panel.

### Task 1: anod `ai` core — chats, events, keys, IPC

**Files:**
- Create: `anod/internal/ai/{ai.go,chat.go,store.go,keys.go,engine.go}` + `_test.go`
- Modify: `anod/cmd/anod/main.go` (register `ai.*`), `anod/internal/config/schema.json` (`ai.*` keys above), `modules/common/Config.qml` (`ai.*` defaults)

**Interfaces:**
- Produces: `type Engine interface { Start(ctx, *Chat) error; Send(ctx, chatID, text string) error; Stop(chatID) error; Fork(chatID, msgID string) (*Chat, error); Close(chatID) error }`; `type Event struct { Chat, Kind, MsgID string; Data any }` with kinds `delta`, `thinking`, `message`, `tool`, `plan`, `approval`, `approval_done`, `stats`, `error`, `state` (`idle|working|waiting|stopped|interrupted`); `Manager.Emit(Event)` → `srv.Broadcast("ai_event", …)`.
- IPC: `ai.chats` → `[]ChatMeta{id,title,engine,mode,model,folder,protection,updated,state}`; `ai.open {id}` → ChatMeta + `messages[]` + pending approvals (replay); `ai.new {engine,mode,model,folder,protection}` → ChatMeta; `ai.send {id,text}`; `ai.stop {id}`; `ai.fork {id,msgId}` → ChatMeta; `ai.close {id}`; `ai.rename {id,title}`; `ai.approve {id,approvalId,answer: once|chat|deny, note}`; `ai.setKey {provider,key}`; `ai.models {engine,provider?}`; `ai.move {id,folder}`; `ai.attach` (heartbeat; 10-min detach timer).
- Store: `$XDG_STATE_HOME/anoshell/ai/index.json` + one file per http chat; atomic writes. Old `~/.cache/anoshell/ai_chats/*.json` listed read-write via the index.

- [ ] **Step 1:** Tests: index round-trip with atomic write; old chat file imported; `setKey` writes 0600 file `secrets/ai-<id>` and nothing in config; old keys file migrates to presets once; IPC param logging off for `ai.*`; detach timer denies pending approvals after 10 min (fake clock); a fake engine's events replay on `ai.open`.
- [ ] **Step 2:** Run `go -C anod test ./internal/ai/...` → FAIL. **Step 3:** Implement. **Step 4:** PASS + `go -C anod test ./...`. **Step 5:** Commit.

### Task 2: HTTP engine — providers, models, streaming, stats

**Files:** Create `anod/internal/ai/http/{http.go,openai.go,anthropic.go,gemini.go,models.go}` + tests with `httptest` fixtures (recorded SSE for each type).

**Interfaces:** Consumes Task 1 `Engine`, `Event`. Produces `ProviderPresets() []Preset{id,name,type,baseUrl,needsKey}`; stats event Data `{model,thinking,inTokens,outTokens,cachedTokens,tps,ttftMs,context,contextLimit,cost}` (missing = null).

- [ ] **Step 1:** Tests per type: stream deltas assemble; reasoning blocks → `thinking` events; usage → `stats`; 401/429/500 and a malformed line mid-stream → `error` with partial text kept, state `idle` (Review Focus 5); `Stop` aborts the request and marks `stopped`; `Fork` copies history to msgId; model list fetched and cached 24 h; Ollama/LM Studio need no key.
- [ ] **Step 2:** RED. **Step 3:** Implement. **Step 4:** GREEN. **Step 5:** Commit.

### Task 3: Sidebar on anod — tabs, sessions, stop/fork, stats (HTTP end to end)

**Files:**
- Rewrite: `services/Ai.qml` (thin anod client: `chats`, `tabs`, `current`, `open/new/send/stop/fork/close/rename/approve/move`; slash commands `/model /key /prompt /temp /save /load /clear /engine /mode /cd`), `modules/sidebarLeft/AiChat.qml`
- Create: `modules/sidebarLeft/aiChat/{AiTabs.qml,AiSessions.qml,AiStats.qml,AiHeader.qml,AiApprovalCard.qml}`
- Modify: `modules/sidebarLeft/aiChat/AiMessage.qml` (Fork from here, stopped marker, collapsed thinking/tool steps)
- Test: `scripts/dev/test-ai.sh` (rig + fake OpenAI-style server in Go: `scripts/dev/fixtures/fake-ai/`)

**Interfaces:** Consumes Task 1 IPC. Tabs persisted in config `ai.tabs` (ids only). Stats toggle → `ai.showStats`.

- [ ] **Step 1:** Rig tests: new tab → send → streamed reply; Stop mid-stream keeps partial "stopped"; Fork opens a new tab with history to that message; tabs restored after shell reload; closing a working tab asks; session list shows chats and reopens one; stats toggle shows tokens/tps/model and "—" when missing; anod down → sidebar says so; idle 0 frames with sidebar closed.
- [ ] **Step 2:** RED. **Step 3:** Implement. **Step 4:** GREEN (+ node tests). **Step 5:** Commit.

### Task 4: pi engine — spike, chat mode, models, sessions, fork

**Files:** Create `anod/internal/ai/pi/{pi.go,rpc.go}` + tests; `docs/superpowers/notes/pi-rpc-shapes.md` (spike result).

**Interfaces:** Consumes Task 1. Produces pi models via `pi --list-models`; sessions via pi session dir per folder; `Fork` via pi's fork (RPC or `--fork`).

- [ ] **Step 1:** Spike: run `pi --mode rpc --no-tools --no-session` against a local Ollama if present, else a fake provider configured for pi; record prompt/delta/thinking/usage/abort/fork event shapes into the notes file and into Go fixtures. Never enable tools in the spike.
- [ ] **Step 2:** Tests from the fixtures (a fake `pi` script replays them): chat mode spawns `--no-tools`; deltas/thinking/stats map to events; Stop → `abort`; Fork works; models list parsed; sessions listed for a folder; pi missing → clear error.
- [ ] **Step 3:** RED → implement → GREEN. **Step 4:** Commit.

### Task 5: Approvals + pi work mode + folder move + own extensions

**Files:** Create `anod/internal/ai/approve/{rules.go,cards.go}` + tests, `ai/pi/anoshell-approvals.ts` (talks to anod over `$ANOSHELL_AI_SOCK` per chat), `anod/internal/ai/pi/work.go`; modify `modules/sidebarLeft/aiChat/AiApprovalCard.qml`, notification hook (shell-side from `ai_event` kind `approval` when sidebar closed).

**Interfaces (as built):** package `anod/internal/ai/approve`:
- `Rules{Home string; Sensitive func() []string; WriteGuard []string}`; `r.Check(tool string, input map[string]any, folder string, remembered []string) Decision{Verdict: Allow|Ask, Reason}` (tool names as pi's: bash, read, write, edit, ls, grep, find; anything else asks); `Privileged(cmd)`, `Hidden(cmd)`, `Rememberable(cmd)`; `Resolve`/`ResolveNew(p, cwd, home)`.
- `r.Card(tool, input, folder, Decision) Card{Options []string /* ⊂ once|chat|deny */, Detail map[string]any}`; Detail: `kind` (command|read|write|edit|tool), `title?`, `note?`, then `command`+`cwd`, or `path`+`content`/`diff`+`cwd`+`real?`, or `path`+`tool`+`real?`, or `tool`+`text`; other fields render as "name: value" lines.
- `Approvals{Rules, Emit func(ai.Event), Decorate func(tool, folder string, detail map[string]any)}`; `p.Request(ctx, chatID, tool, input, folder) (allow bool, reason string)` blocks until answered (emits `approval` + state `waiting`, then `working`); ctx done → withdrawn (`approval_done` with answer "") and denied; `p.Answer(chatID, approvalID, answer, note) error` (the engine's `ai.Approver.Approve`); `p.Forget(chatID)`.

- [ ] **Step 1:** Go tests (Review Focus 2, 3): in-home and in-folder reads allowed; `/etc/x`, `~/../x`, a symlink in `$HOME` pointing to `/etc` → ask; sudo/doas/pkexec/`su ` → ask and never remembered; remembered command matches byte-exact only (`ls` ≠ `ls `, ≠ `ls; rm x`); nothing displayable → deny-only card; 10-min detach denies.
- [ ] **Step 2:** Extension tests with a fake `tool_call` driver (no real bash): every pi tool call reaches anod; extension load failure → work mode refuses (fail closed); `ai.piExtensions` entries load with `-e`, others don't.
- [ ] **Step 3:** Rig: fake pi agent requests `bash echo hi` → card shows full command → Esc denies → agent sees denial; Enter allows once; Ctrl+Enter remembers; long multi-line command scrolls (Review Focus 1); sidebar closed → notification → click opens card; `/cd` mid-chat → move card → confirm forks session into folder; reload mid-approval → card back (Review Focus 4).
- [ ] **Step 4:** RED → implement → GREEN. **Step 5:** Commit.

### Task 6: ACP engine — your own harness

**Files:** Create `anod/internal/ai/acp/{acp.go,client.go,fs.go}` + tests; fake ACP agent `anod/internal/ai/acp/testdata/fakeagent/` (Go, scripted).

**Interfaces:** Consumes Tasks 1, 5: one `approve.Approvals` per engine; each fs/terminal/permission request goes through `Request(ctx=the turn's, chatID, tool, input, folder)` with tool mapped to pi's names where it fits (fs read → `read {path}`, fs write → `write {path, content}`, terminal → `bash {command}`; anything else under its own name → generic card), `Approve` → `Answer`. Harness presets when on PATH: Claude Code `claude-code-acp`, Gemini CLI `gemini --experimental-acp`, Codex `codex-acp`, OpenCode `opencode acp`. Env values from `secrets/` via `envSecrets`.

- [ ] **Step 1:** Tests with the fake agent: initialize/new(cwd)/prompt/update mapping; chat mode advertises no fs/terminal and rejects every permission request; work mode serves fs read/write through Rules (outside read asks; write shows diff); permission options mapped to once/reject only; `session/cancel` on Stop; `session/load`/`list`/fork used only when offered, else fork hidden and reopen read-only; agent crash → `error` + `interrupted`.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 7: Sandbox protection

**Interfaces (as built):** `ai.protection` = `net` | `wall` (old `sandbox` read as `wall`; `ChatMeta.Wall()`). Package `anod/internal/ai/sandbox`: `Profile{Home, Folder, Write, Read, Hide, Keep, Bind, Chdir}`, `p.Args()` (bwrap options; refuses a folder that is home or above it), `Wrap(p, argv)` (`Available()` first: bwrap on PATH and `bwrap --ro-bind / / true`; errors start with `sandbox.Unavailable` = "The sandbox isn't available: "), `HostRun(ctx, command, dir, timeout) string`. `approve.Approvals.Ask(ctx, chat, tool, input, folder, outside bool) (Denied|Allowed|Outside, reason)`: with outside, command cards add the option `outside` (never remembered, never Enter); `Request` = `Ask(…, false)`. pi: the whole work pi runs inside `Wrap` (gate socket bound in, our extension bound and passed at its real path, `SessionDir` writable, pi's `auth*` kept readable); an `outside` answer → `HostRun` and the call is blocked with the output as its reason (no extension change, no "run on the desktop" tool). ACP: the agent runs inside `Wrap` (preset `Agent.State` dirs writable) and so does each allowed terminal; `outside` runs the terminal unwrapped.

**Files:** Create `anod/internal/ai/sandbox/{bwrap.go,hostrun.go}` + tests; modify pi/acp launchers to wrap when protection = sandbox; extension adds tool "run on the desktop" when `$ANOSHELL_AI_HOSTRUN` is set.

- [ ] **Step 1:** Tests: bwrap argv built as in Global Constraints (secrets, `~/.ssh`, `~/.gnupg`, browser profiles, keyrings absent; chat folder rw; no Wayland/D-Bus/IPC sockets); bwrap missing or failing → work mode refused with reason, no fallback; host-run request → `outside` card, never remembered; live sandbox smoke test in a scratch HOME: inside, `cat ~/.ssh/id_x` fails, writing outside the folder fails, writing inside succeeds.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 8: Settings — AI page

**Files:** Modify `modules/settings/ServicesConfig.qml` (or a new `AiConfig.qml` page if the card set outgrows it), `modules/settings/settings-index.json`, `SettingsPageHeader.configRoots` + each card's `configKeys` (Ctrl+K rule), `scripts/dev/test-settings-search.js`.

- [ ] **Step 1:** Tests: search phrases "ai model", "api key", "chat provider", "pi", "agent", "approve commands", "sandbox" resolve; settings audit clean.
- [ ] **Step 2:** Cards: defaults (engine/mode/model/protection), Providers (add from presets, key, test connection, refresh models), pi (found/version, log-in help, skill linked, extensions with switches + trust warning), Harnesses, Protection (safety net text + limits; sandbox + bwrap status), Approvals rules as text. Rig screenshot check.
- [ ] **Step 3:** Commit.

### Task 9: Docs, doctor, README, demos

**Files:** `docs/ai.md` (new), `README.md`, `docs/configuration.md`, `anod/cmd/anos/doctor.go` (+ test), `docs/images/ai-*.webp`, one clip.

- [ ] **Step 1:** Doctor rows: anod ai reachable; providers missing keys; pi found + version; extension file present; each harness command found; bwrap (info). README dependency rows: pi, ACP agents, bubblewrap, network. Docs in plain words incl. the safety-net limits and sandbox trade-offs.
- [ ] **Step 2:** Screenshots/clip in the rig with fake providers/agents only (tabs, stats, an approval card, session list, Settings). Idle/memory check: closed sidebar adds no process and no frames.
- [ ] **Step 3:** All tests (`go test ./...`, node tests, `test-ai.sh`, existing rigs). Commit.

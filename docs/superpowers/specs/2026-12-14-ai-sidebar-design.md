# AI sidebar: generic chat, pi, and your own harness — design

Date: 2026-12-14. Status: draft for the user's approval (builder check done).

## Intent and the why

The AI sidebar (left sidebar, "AI" tab) is one place to ask things and get
things done. The user uses it mostly for managing AnoShell and the desktop
and for errands on the machine, sometimes for coding projects, and for plain
questions.

Today it is a chat client with six hard-coded models (newest Gemini 3 Flash,
default `gemini-2.5-flash`), fixed endpoints, Ollama and OpenRouter
discovery, keys in `$XDG_DATA_HOME/anoshell/secrets/`. It is out of date and
can't act on the machine.

The user wants:
- **Chat** that works with any provider and its current models, read from
  the provider, not a built-in list. The built-in HTTP client stays the
  default.
- **Work**: an agent that does things on the machine, but only with the
  user's approval.
- **pi** offered for both chat and work.
- **Their own harness** for both chat and work.
- To choose between these per chat.

## Goals

1. Chat mode, default engine **HTTP**: providers the user adds (type, base
   URL, key); model list fetched from each provider; streaming; markdown;
   saved chats; existing slash commands kept.
2. Work mode with **approvals**: every command, file write and file edit
   asks; reading inside `$HOME` goes ahead; reading outside `$HOME` asks;
   anything with sudo always asks and is never remembered.
3. Engines: **HTTP** (chat only), **pi** (chat and work), **any ACP agent**
   (chat and work) — "your own harness".
4. The user picks the engine and the mode per chat; defaults in Settings.
5. pi work starts in `$HOME` and has the AnoShell skill (already linked into
   `~/.pi/agent/skills/anoshell`); a chat can be pointed at a project folder
   and stays there.
6. Closed sidebar costs nothing extra; no agent process runs unless a chat
   that uses one is open or working.

## Non-goals

- No agent "background autonomy": nothing runs without the sidebar chat
  that started it.
- No MCP management UI (pi and ACP agents manage their own).
- No voice, no image generation.
- No migration of old chat files to pi sessions.

## Anti-goals (failure even if it works)

- An action on the machine that the user didn't approve, or approved
  without seeing the full command / the file change.
- A remembered approval that covers more than the exact command it was
  given for, or any remembered sudo.
- Keys or tokens in config.json, in a URL, in a process command line, or in
  logs.
- The sidebar freezing while a model streams or an agent works.

## Constraints

- AnoShell rules: secrets only in `$XDG_DATA_HOME/anoshell/secrets/` (0600);
  never interpolate user text into shell strings; every feature gets a
  README dependency row and an `anos doctor` entry; docs in plain language.
- pi 1.10 RPC mode: `pi --mode rpc` — JSON commands on stdin
  (`{"type":"prompt","message":…}` etc.), events and responses on stdout.
  pi has no approvals of its own; an extension's
  `pi.on("tool_call", …)` + `ctx.ui.confirm` surfaces as an
  `extension_ui_request` that the client answers with an
  `extension_ui_response`. pi also offers `--no-tools`, `--list-models`,
  `--session`, `--session-dir`, `--no-session`, `-e <path>`.
- ACP (agentclientprotocol.com): JSON-RPC 2.0 over the agent's stdio;
  `initialize`, `session/new` (with `cwd`), `session/prompt`,
  `session/update` notifications (message chunks, tool calls, plans),
  `session/request_permission` (client answers with one of the offered
  options), optional client capabilities `fs.readTextFile`,
  `fs.writeTextFile`, `terminal/*`. The client decides which capabilities to
  advertise.

## Approaches considered

1. **(Picked.)** HTTP chat by default; pi driven natively over its RPC mode
   with an AnoShell pi extension enforcing the approval rules; any ACP agent
   as "your own harness". Exact control over pi, the agent used most; any
   ACP agent works too. Cost: for outside agents, AnoShell can only gate what
   the agent asks about (Claude Code asks before edits and commands, not
   before reads), so "reading outside home asks" is guaranteed for pi only —
   stated in Settings.
2. Everything through ACP, pi via a community adapter. One protocol, but the
   approval rules would depend on a third-party adapter (one doesn't wire
   file/terminal delegation at all) and the outside-home rule couldn't be
   enforced.
3. A plain command per harness (stdin in, stdout out). Works with anything,
   but no approvals, tool display or step streaming — unsafe for work.

## The design

### Engines and modes

| Engine | Chat | Work | Models from |
|---|---|---|---|
| HTTP (default) | yes | no | each provider's model list |
| pi | `pi --mode rpc --no-tools` | `pi --mode rpc -e <anoshell approval extension>` | `pi --list-models` (pi's own logins, `pi auth`) |
| ACP agent | yes, AnoShell advertises no fs/terminal and refuses every permission request | yes, permission requests become approval cards | the agent's own (ACP `session/set_model` / config options when offered; otherwise the agent's default) |

A chat records its engine, mode, model and (for work) folder. The chat
header shows them and lets the user change engine/mode for a new chat;
switching engine mid-chat starts a new chat (history formats differ).

### Where it runs (builder's call stated: in anod)

The engines move out of QML into anod (Go), in a new `ai` package; the
sidebar becomes a client of anod IPC methods and events. Reasons:
- Keys stay in one Go process; they never travel through QML or a shell
  environment (today they pass via `sh -c` env).
- Long-lived pi/ACP processes survive a shell reload; a chat that is working
  keeps working, and the sidebar reattaches.
- JSON-RPC/streaming parsing and the approval logic get Go tests.
anod already hosts long-lived work (screentime, game layer) and has an IPC
event stream the shell subscribes to.

If anod isn't running, the sidebar says so (like other anod-backed pages);
no QML fallback client.

### Providers (HTTP chat)

- Provider entries in config: `ai.providers[]` with `id`, `type`
  (`openai` = OpenAI-compatible, `anthropic`, `gemini`), `name`, `baseUrl`.
  Keys in `secrets/ai-<id>` (0600), set from Settings or `/key`.
- Built-in presets offered when adding a provider (pre-filled base URL):
  OpenAI, Anthropic, Gemini, OpenRouter, Groq, Mistral, DeepSeek, xAI,
  Ollama (local, no key), LM Studio (local, no key). Ollama/LM Studio are
  detected and offered when running.
- Models: fetched from the provider's list endpoint (OpenAI-style
  `GET {base}/models`, Anthropic `GET /v1/models`, Gemini `GET
  /v1beta/models`), cached per provider for 24 h, refreshable; the user can
  also type a model id the list lacks. No hard-coded model list.
- Model choice: `ai.defaultModel` becomes `"<providerId>/<modelId>"`.
- Migration: existing keys in the old secrets file map to presets
  (OpenAI/Anthropic/Gemini/Mistral/OpenRouter) on first start; an old
  `defaultModel` that no longer exists falls back to the first model of the
  first provider with a key, and the sidebar says which one it picked.

### pi

- Chat: `pi --mode rpc --no-tools --session-dir <anoshell pi sessions>`.
- Work: `pi --mode rpc -e <repo>/ai/pi/anoshell-approvals.ts`, cwd = chat
  folder (default `$HOME`). Sessions saved where pi saves them, so a work
  chat can be resumed in a terminal (`pi --resume`) and vice versa; the
  sidebar lists pi sessions for the chat's folder.
- The extension gates pi's built-in tools on `tool_call`:
  - `read`/`ls`/`grep`/`find` (pi's read-side tools): allowed when every
    path resolves (symlinks resolved) inside `$HOME`; otherwise ask.
  - `bash`: always ask, showing the full command; commands containing
    `sudo`, `doas`, `pkexec` or `su ` always ask and are never remembered.
  - `write`/`edit`: always ask, showing the target path and a diff.
  - Any other tool (extensions, MCP): ask.
- Answers: Allow once / Allow this exact command for this chat (bash only,
  exact string match, never for sudo) / Deny (with an optional note sent
  back to pi as the reason).
- pi's model for a chat: picked from `pi --list-models`; logins via
  `pi auth` (the sidebar links to how; it never handles pi credentials).

### ACP agents ("your own harness")

- Settings → AI → Harnesses: name + command + args + optional env names
  (values from secrets, never inline). Presets offered when the binary is on
  PATH: Claude Code (`claude-code-acp`), Gemini CLI (`gemini
  --experimental-acp`), Codex (`codex-acp`), OpenCode (`opencode acp`), pi
  via ACP (not needed, pi is native).
- Chat mode: client capabilities advertise no fs and no terminal; every
  `session/request_permission` is refused with the reject option; the chat
  header says "chat only — actions are refused".
- Work mode: AnoShell advertises `fs.readTextFile` and `fs.writeTextFile`
  and serves them itself, applying the same rules as pi (reads in `$HOME`
  allowed, outside ask; writes ask with a diff). Terminal is not
  advertised; agents that run commands themselves ask through
  `session/request_permission`, which becomes an approval card showing what
  the agent sent (title, kind, raw input). Settings states plainly that an
  outside agent decides what it asks about.

### Approval cards (all engines)

- Shown inline in the chat, and as a notification when the sidebar is
  closed ("pi wants to run a command" → opens the sidebar on that card).
- Always show the full command, or path + diff; long content scrolls, never
  truncates silently.
- Keyboard: Enter = Allow once, Esc = Deny; "allow for this chat" needs a
  click or Ctrl+Enter.
- A pending approval blocks only its own chat. Closing the chat (or the
  shell quitting) denies pending approvals.
- Remembered approvals live only in memory for that chat.

### Sidebar UI

- Chat header: engine + mode + model (+ folder in work), a "new chat" menu
  with the three engines and the two modes.
- Messages: markdown as today; work chats also show tool steps (collapsed
  by default: "Read ~/.config/anoshell/config.json", "Ran `ls`") and plans.
- A Stop button cancels the current turn (HTTP: abort the request; pi:
  `abort`; ACP: `session/cancel`).
- Slash commands kept: `/model`, `/key`, `/prompt`, `/temp`, `/save`,
  `/load`, `/clear`; new `/engine`, `/mode`, `/cd <folder>` (work only).

### Settings

Settings → Services → AI becomes its own card set:
- Default engine and mode; default model per engine.
- Providers (add from presets, key, test connection, refresh models).
- pi: found / version; "log in" help; skill linked yes/no.
- Harnesses (ACP).
- Approvals: the rules above shown as text (not configurable in v1).
Plain-word search phrases: "ai model", "api key", "chat provider", "pi",
"agent", "approve commands".

### Dependencies and doctor

- README rows: pi (optional, for pi engine), ACP agents (optional),
  network access for HTTP providers.
- `anos doctor`: anod `ai` reachable; providers with missing keys; pi found
  and version; pi extension file present; each configured harness command
  found.

### Testing (no real keys, no real actions)

- Go: provider list/stream parsing against recorded fixtures for the three
  API types (httptest servers); approval-rule tests (paths in/out of home,
  symlinks, sudo detection, exact-command memory); pi RPC and ACP framing
  against fake agent processes written in Go that emit scripted events and
  permission requests.
- Rig: sidebar with a fake provider (local httptest-like server) and a fake
  ACP agent; approval card Allow/Deny round-trips; nothing executes on the
  host (fake agents only).
- pi: one live check with `--no-tools` against a local Ollama if present;
  the approval extension tested with pi's own test harness or a fake
  `tool_call` driver; never a real `bash` run outside a scratch dir.

## Decisions from the builder check (my calls unless marked)

- **Remembered approvals (my call):** only for pi `bash`, byte-exact command
  string, in memory for that chat, never for a command containing
  sudo/doas/pkexec/su. ACP permission requests are never remembered: the
  card offers only the agent's allow-once and reject options; an
  "allow always" option from the agent is never shown.
- **Nothing to show (my call):** if an approval request carries nothing
  displayable (no command, no path, no raw input), Allow is disabled and
  only Deny is offered.
- **pi extensions in work mode (my call):** work mode runs
  `pi --mode rpc --no-extensions -e <anoshell approvals>`, so no other
  extension (pi-lens, project-local `.pi/`) can add tools or handlers around
  ours. If our extension fails to load, or pi doesn't confirm it loaded, the
  chat refuses to start work mode (fail closed). Chat mode keeps pi's normal
  extensions but `--no-tools`.
- **Reads (my call):** reads inside `$HOME` *or inside the chat's folder* go
  ahead; anything else asks.
- **Folder:** superseded by the user's addition below (explicit move card).
- **Reload and restart (my call):** a shell reload keeps chats and pending
  approvals; the sidebar reattaches and replays them. An agent waiting on an
  approval simply waits. If no shell is attached for 10 minutes, pending
  approvals are denied and the turn is aborted. anod restarting stops its
  agent processes; their chats show "interrupted" and can be resumed (pi
  sessions, ACP `session/load` when the agent offers it).
- **Chat list (my call):** anod owns one chat index (engine, mode, model,
  folder, title, updated) for all three kinds; HTTP chats keep their files
  (old format still loads); pi chats point at pi session files; ACP chats
  use `session/load` when offered, otherwise they reopen read-only.
- **Notifications (my call):** shell-side, from an anod event, through
  AnoShell's own notifications; clicking opens the sidebar on the card. A
  chat waiting on an approval counts as working.
- **Keys (my call):** keys go from Settings or `/key` to anod over its
  socket; anod writes `secrets/ai-<id>`; anod never logs AI method params;
  `ai.providers[]` in config.json never holds a key.
- **pi RPC shapes (my call):** the plan starts with a spike that runs
  `pi --mode rpc` against a fake or local model to pin event shapes before
  the pi client is built.
- **HTTP extras (my call):** no attachments beyond today's, reasoning blocks
  shown collapsed when a provider streams them; `anos doctor` checks keys
  exist, it doesn't call providers.

## Protection: safety net (default) or sandbox (user decision)

Settings → AI → Protection offers two choices for work mode; the user asked
for both, with the safety net as the default and the sandbox for people who
want it or aren't sure.

- **Safety net (default):** the approval rules above. They catch what a
  normal, cooperating model does; they can be got around by a model that
  tries (a disguised `sudo`, a script written then run, a read through an
  approved command). Settings says so in plain words: read each command
  before allowing it.
- **Sandbox:** the agent process itself runs inside bubblewrap (`bwrap`),
  for pi and for ACP agents alike, *in addition to* the approval rules:
  - the whole filesystem read-only, the chat's folder read-write, a private
    `/tmp`, and the agent's own state dir read-write (pi: `~/.pi/agent`
    sessions; ACP agents: their documented config/state dir, listed per
    preset);
  - secrets dir, `~/.ssh`, `~/.gnupg`, browser profiles and keyrings not
    visible at all;
  - no new privileges (no sudo/setuid), its own PID namespace, network
    allowed (the model API needs it);
  - no Wayland, D-Bus or AnoShell IPC sockets inside, so desktop errands
    don't work from inside the sandbox.
- **Stepping outside (sandbox only):** our pi extension adds one tool,
  "run on the desktop": the request goes over a single socket bound into the
  sandbox to anod, which shows a clearly marked "outside the sandbox"
  approval card (never remembered, never auto-allowed) and runs the command
  on the host only if allowed. ACP agents don't get this tool; with them,
  desktop errands need the safety net.
- **Can't sandbox:** if `bwrap` is missing or fails to start (e.g. user
  namespaces disabled), a chat set to sandbox refuses to start work mode and
  says why; it never silently falls back to the safety net.
- `anos doctor` gets a row for `bwrap` (info when missing: sandbox option
  unavailable); README dependency row: bubblewrap (optional, for the
  sandbox).
- Per chat: the chat header shows "Sandbox" or "Safety net"; a chat can be
  started with the other choice from the new-chat menu.

## Additions from the user's approval (2026-12-14)

The user approved the design with these additions:

- **Your own pi extensions:** Settings → AI → pi lists the extensions pi
  has installed (`pi list`) with a switch each, all off by default for work
  mode. Work mode loads `--no-extensions -e <ours> -e <each enabled one>`;
  chat mode loads pi's normal set. Our approval gate still sees every tool
  call, including tools an enabled extension adds ("any other tool asks").
  Settings warns that an extension can change how pi behaves and should only
  be enabled if trusted. The sandbox, when chosen, still applies.
- **Tabs:** the sidebar holds several chats as tabs: new, close, rename,
  drag to reorder, each with its own engine, mode, model and folder. Tabs
  are restored after a reload or restart. Closing a tab with a turn running
  asks first.
- **Session list:** a "Conversations" list (anod's chat index plus pi
  sessions and ACP `session/list` when an agent offers it), searchable,
  newest first, grouped by engine and folder; picking one opens it in a tab
  and continues it.
- **Changing folder mid-conversation:** `/cd` (or the folder button) after
  the first message shows an explicit card: "Move this chat to <folder>?"
  with what will happen. pi: the session is forked into the new folder
  (`--fork`), so the conversation continues with its history; ACP: a new
  session in that folder, and the card says the agent won't remember the
  earlier messages unless it offers session forking. Nothing changes until
  the user confirms.
- **Stop and fork:** Stop cancels the current turn mid-stream and keeps
  what arrived so far (marked "stopped"). Any message has "Fork from here":
  it opens a new tab with the conversation up to that message (HTTP: copied
  history; pi: pi's fork; ACP: only when the agent supports forking,
  otherwise the action is hidden).
- **Stats toggle:** a header toggle shows, per turn and per chat: model,
  thinking level, input/output/cached tokens, tokens per second, time to
  first token, context used vs the model's limit, and cost when the provider
  reports it. Sources: the providers' usage fields (HTTP), pi's stats/usage
  events, ACP usage updates when offered; anything not reported shows "—".
  Off by default; the choice is remembered.

## Left to the builder

- Exact anod IPC method and event names; the on-disk chat format for HTTP
  chats (keep loading the old format).
- Which pi read-side tool names exist in 1.10 (verify against pi docs).
- ACP model selection details per agent; presets list may shrink to what's
  installed.
- UI layout details within the existing sidebar style.

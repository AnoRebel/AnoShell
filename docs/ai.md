# AI sidebar

The AI panel lives in the AI & notifications sidebar (Super+B, IPC
`sidebarLeft`). It talks to a model for you, and in **work** mode it lets a
coding agent read and change files and run commands, with your yes on each
step. anod runs the chats; the panel only shows them, so a shell reload keeps
every chat, and a reply goes on streaming while the sidebar is closed.

![Two chats as tabs, a reply streaming, the stats strip on](images/ai-tabs.webp)

## The panel

- **Tabs.** Each open chat is a tab. Type in an empty panel to start one, or
  use the new-chat button in the header to pick the engine, the mode and (for work) safety net or sandbox first.
  Closing a tab that is still working asks first. Tabs come back after a
  restart of the shell.
- **Conversations.** The Conversations button (speech bubbles) in the header shows every chat anod
  keeps, newest first, open or not: click one to open it again. `/save <name>`
  names the current chat, `/load <name>` opens one by name.
- **Stop and Fork.** Stop cuts a reply short and keeps what came so far,
  marked "stopped". Under any message, **Fork from here** opens a new chat with
  the conversation up to that message, so you can try another way without
  losing the first.

  [Watch a reply stopped and forked (WebM)](images/ai-stop-fork.webm)
- **Model.** The model button in the header lists the models your providers
  offer (`/model` too). A chat keeps its model; changing it adds a note in the
  chat.
- **Stats.** The stats button turns on a strip under the header (`ai.showStats`):
  the last reply's model, tokens in, out and cached, speed and time to the
  first word, plus the chat's totals. What a provider doesn't report shows as
  "—".
- **Commands.** Type `/` to list them: `/model`, `/key`, `/clear`, `/temp`,
  `/prompt`, `/save`, `/load`, `/engine http|pi|acp`, `/mode chat|work`, and
  `/cd /folder` for work chats.

![Conversations: every chat anod keeps](images/ai-sessions.webp)

If anod isn't running, the panel says so and waits for it. If anod restarts in
the middle of a reply, that chat is marked "interrupted": send again to carry
on.

Text from the screen or a picture can start a message: [picture search](extras.md#search-a-picture)
(Super+Shift+G) puts what it read in the message field, with "Explain this:" and
the like in front if you choose. It is sent only when you send it.

## Chat and work

- **Chat** (the default) is talking only. The model gets your messages and
  nothing else: no files, no commands, no tools. (An agent of your own is the
  exception: AnoShell refuses its requests, but its own built-in tools may
  still run, in an empty folder; see below.)
- **Work** gives an agent (pi, or an agent of your own) a folder to work in:
  your home, or the folder you give it with `/cd /absolute/folder`. Moving a
  chat that has already started asks first: pi forks the conversation into the
  new folder, and an agent of your own starts a new session there and gets the
  conversation so far as text. The header shows the folder and whether the
  chat runs behind the safety net or the security wall.

## Engines

- **HTTP** (the default, chat only): AnoShell talks to a provider's API
  itself. Presets: OpenAI, Anthropic, Gemini, OpenRouter, Groq, Mistral,
  DeepSeek, xAI, and two that run on your computer with no key, **Ollama** and
  **LM Studio**. Any other OpenAI-, Anthropic- or Gemini-style server can be
  added under Settings → Services → AI: providers with its address. Model lists
  come from the provider and are kept for a day; you can also type a model id.
- **pi** (chat and work): the [pi coding agent](https://github.com/badlogic/pi-mono),
  if you have it (on `PATH` or in `~/.local/bin`). Log in once in a terminal
  (`pi auth`); pi chats use pi's own logins and
  models. In chat mode pi gets no tools. In work mode it loads AnoShell's
  approval extension, which sends every tool call to anod first. Your own pi
  extensions stay off until you turn them on in Settings (they run with your
  permissions, around the cards).
- **Your own agents (ACP)**: any agent that speaks the
  [Agent Client Protocol](https://agentclientprotocol.com). Claude Code
  (`claude-code-acp`), Gemini CLI, Codex (`codex-acp`) and OpenCode show in the
  new-chat menu when they are on your `PATH`; add others under Settings → Services
  → AI: your agents (`ai.harnesses`). Log each one in from a terminal first.
  In chat mode (the header says "chat only") AnoShell refuses the agent's
  requests; the agent's own built-in tools may still run, in an empty folder
  (a private one per chat, removed when the chat closes, never your home). In work mode
  AnoShell serves its file reads, writes and commands through the same cards.
  **An agent decides what it asks about**: a tool it runs inside itself without
  asking isn't seen by AnoShell. Only pi's gate covers every tool.

## Keys

A provider's key is kept by anod in
`~/.local/share/anoshell/secrets/ai-<provider>` (readable by you only), never
in `config.json`, a log or a command line. Set it in Settings → Services → AI:
providers, or with `/key <provider> <key>` in a chat. The key goes from the
panel straight to anod and isn't shown again; Settings only says whether one
is set. Values for your own agents' variables (`envSecrets`) are kept the same
way, in `secrets/ai-env-<name>` (the variable's name in lower case); removing
a name from an agent in Settings deletes its saved value. pi and the ACP
agents keep their own logins. One exception reads a key outside anod: the
sidebar's Translator (Gemini) reads `secrets/ai-gemini` from a short shell
process it starts.

## Approvals

In work mode, the agent asks before it acts. A card in the chat shows exactly
what it wants: the command in full, the file and the change, the address.

![A command card in a work chat](images/ai-approval.webp)

- **Goes ahead without a card:** reading a file inside your home or the chat's
  folder (links followed to where they really point).
- **Asks every time:** every command, every write and edit, a read outside your
  home, a read of a sensitive place, any other tool.
- **Sensitive places** (`ai.sensitivePaths`, editable in Settings): `~/.ssh`,
  `~/.gnupg`, pi's logins, `~/.netrc`, `~/.aws`, `~/.config/gh`, Docker's
  login, your keyrings and password store, browser profiles, and `.env` files
  anywhere. AnoShell's own secrets folder is always on the list.
- **Keys:** Enter allows once, Esc denies, Ctrl+Enter (or the button) allows
  that exact command for the rest of this chat. "For this chat" is offered
  only on command cards (pi's commands, and your own agents' terminal
  commands and command permission requests), only for common build, test and
  read commands in plain words (`make test`, `cargo build`, `ls src`; no
  pipes, `&&`, quotes or `$`), and it holds only for byte for byte the same
  text, until the chat closes. Anything else can still be allowed once. A
  command with `sudo`, `doas`, `pkexec`, `su` or `run0` always asks. Your own
  agents' other requests show allow once or deny, never "always".
- **Sidebar closed:** a waiting card also pops a notification; Open brings
  you to it. A shell reload keeps waiting cards. With no shell at all for 10
  minutes, they are denied and the turn stops.

**What the safety net can't do.** The cards see what the agent *asks* to do,
not everything a command then does. A script it writes and then runs, a
command that does more than its name says, a file that runs later: you are the
check. Read each command before you allow it. For a wall around the agent as
well, use the security wall.

## The security wall

With `ai.protection` set to `wall` (Settings → Services → AI: work mode
protection, or per chat in the new-chat menu: "sandbox"), a work chat's agent runs in a
sandbox (bubblewrap and Landlock) *as well as* asking on cards.

![Settings → Services → AI: work mode protection](images/ai-settings.webp)

**What it keeps out:** your home and the system are read-only; only the chat's
folder is writable. Your secrets, `~/.ssh`, `~/.gnupg`, keyrings and browser
profiles (the sensitive places) are hidden, and so are `.env` files in the
chat's folder. No Wayland, X11, D-Bus, SSH agent or AnoShell sockets, no local
daemons (Docker and the like), a private `/tmp`, its own process list, no
signals out, no `sudo`.

**What it doesn't:**

- **The network stays on**: the agent needs its model's API. That includes
  services on this computer listening on a port: dev servers, Ollama, a
  browser's debug port.
- It can still read the rest of your home that isn't on the sensitive list.
- **Files it writes can run later, outside, when *you* use the folder**:
  a `Makefile`, `package.json` scripts, `.envrc`, editor tasks, an agent's
  project settings. Look at the changes before you build or run anything there.
- **Git is guarded as well as AnoShell can, not fully.** The folder's `.git`,
  its hooks and the config git would load are kept read-only, so a sandboxed
  agent can't commit (commit yourself, outside). But it can `git init` a
  repo of its own (in a subfolder, or in the chat folder if it has none yet),
  and that repo's hooks run when you use git there.
- **Claude Code**: its session files for the folder are written through, so a
  session you resume outside runs unsandboxed with whatever the agent put in
  it. Claude Code may also not work inside the wall at all: its
  `~/.claude.json` is read-only there. Log in and use it outside, or use the
  safety net.
- **pi's own folder (`~/.pi/agent`) gets a throwaway layer inside**: pi can
  write there (it locks its settings, login and trust files before reading
  them), but nothing reaches the real folder and the layer is gone when pi
  stops. That includes its login: a login pi refreshes inside is thrown
  away, so you may have to log in to pi again (`pi auth`, outside). The
  layer needs bubblewrap 0.10 or newer and overlayfs in user namespaces;
  without them a pi wall chat refuses to start. Only the chat's own session
  file (`pi-sessions/wall/<chat>`) is written through; other chats' sessions
  stay read-only.
- The agents' own settings and logins in your home are read-only inside, so a
  login that needs a refresh fails there: log in again outside. Most of an
  agent's other state (logs, snapshots, memory) is private to the chat and
  gone when it ends; OpenCode, Codex and Gemini sessions don't carry over from
  a sandboxed chat.

The full list, preset by preset, is the "security wall" row of the
[system integration dependency map](../README.md#system-integration-dependency-map).

**What it needs:** `bwrap` (bubblewrap), user namespaces, and Linux 6.12 or
newer (Landlock ABI 6). A wall chat needs a project folder (`/cd`), not your
home. A command card adds **Run outside the sandbox (once)**: a click only,
never remembered. If the sandbox can't start, the chat refuses and says why;
it never quietly falls back to the safety net.

## When it's closed

With the sidebar closed and no chat working or waiting on you, no agent runs
and the panel draws nothing. pi and your own agents start when a chat needs
them and are stopped once the sidebar is closed and their chat has nothing
left to do. (Measured in the test rig: with the sidebar
closed, 0 frames drawn in 5 s and no process under anod, both before the panel
was ever opened and after chats, a work chat and an approval.)

## Troubleshooting

`anos doctor` has a row for each part:

| Row | What it means |
|---|---|
| `AI sidebar (anod)` | anod answers the panel. If not, start anod (`anod &`). |
| `AI sidebar: provider keys` | a provider in your list has no key yet: set it in Settings or with `/key`. |
| `AI sidebar: pi` / `optional: AI sidebar pi engine` | pi found, with its version, or not installed. |
| `AI sidebar: pi work mode approvals` | AnoShell's approval extension for pi is in place; without it pi work chats refuse to run. |
| `AI sidebar agent: <name>` / `AI sidebar agents on PATH` | your agents' programs, and the known ones found. |
| `AI sidebar: security wall (bubblewrap)` | whether the sandbox can start here, and the kernel's Landlock version. |
| `AI sidebar: security wall helper` | anod must be a static build (`install.sh` does it) to work inside the sandbox. |

Common messages:

- **"… has no key"** or a 401 from the provider: set the key (Settings, or
  `/key <provider> <key>`).
- **No models in the picker:** press Test on the provider in Settings to fetch
  its list (Ollama and LM Studio: start them first), or type a model id with
  `/model <provider>/<model>`.
- **"pi isn't installed"**: install pi or put it in `~/.local/bin`, then `pi auth`.
- **A pi work chat refuses to run**: the approval extension is missing or
  didn't load (`anos doctor`); nothing was sent to the model.
- **"pi's login can't be refreshed inside the sandbox"**: pi's login
  expired and the refresh inside is thrown away (see the security wall). Log
  in to pi outside (`pi auth`), then try again.
- **"bwrap can't put a throwaway layer over a folder here"**: pi wall chats
  need bubblewrap 0.10+ and overlayfs in user namespaces; use the safety net
  for pi there.
- **"The sandbox isn't available: …"**: the reason follows (no `bwrap`, user
  namespaces off, a kernel older than 6.12). Switch that chat to the safety
  net or fix what it names.
- **A chat says "interrupted"**: anod restarted mid-reply. Send again.

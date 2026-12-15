# pi RPC shapes (spike, pi 1.10.0)

Recorded on 2026-12-15 against pi 1.10.0, logged in through an OpenCode Go
subscription, model `opencode-go/glm-5.3-flash`. Every run was chat mode only:
`pi --mode rpc --no-tools`, with `--no-session` or a scratch `--session-dir`.
Five model requests in total (three greetings, a counting prompt that ended
early, and a story aborted mid-stream). Fork, clone and `--fork` make no model
request.

The command names below come from pi's own docs (`docs/rpc.md`,
`docs/rpc-commands.md`, `docs/json.md`, `docs/session-format.md` and
`docs/rpc-extension-ui.md` in pi's install) and match what pi did. The Go
fixtures are in `anod/internal/ai/pi/testdata/`. In them, paths are `/work`,
response ids are `chatcmpl-test`, and extension statuses and thinking text are
replaced with neutral text.

## Framing

- JSONL. Split stdout on LF only and strip an optional CR. Do not use a
  line reader that splits on U+2028.
- Every command can carry an `id`, and its `response` repeats it. Events have
  no id.
- stdout carries protocol records only. Diagnostics go to stderr, for example
  `Warning: No project session found with id '…'; creating a new session with
  that id.`
- Shutdown: close stdin, or send SIGTERM. A second signal exits at once.

## Commands used by the engine

| Command | Response `data` |
|---|---|
| `{"id","type":"prompt","message"}` | `{"disposition":"started"}`, `"queued"` (only while streaming, and only with `streamingBehavior`), or `"handled"` (an extension command such as `/foo`: no run follows) |
| `{"type":"abort"}` | none. pi first finishes the turn (the aborted `message_end`, then `agent_settled {"aborted":true}`) and then responds |
| `{"type":"get_state"}` | `{model:{id,provider,contextWindow,maxTokens,reasoning,cost,…}, thinkingLevel, isStreaming, sessionFile, sessionId, messageCount, …}` |
| `{"type":"get_fork_messages"}` | `{messages:[{entryId,text}]}`: the user messages on the active branch, in order |
| `{"type":"fork","entryId"}` | `{text, cancelled}`. The process moves to a NEW session holding everything before that user message. `text` is the forked prompt |
| `{"type":"clone"}` | `{cancelled}`. The process moves to a new session holding the whole active branch |
| `{"type":"get_session_stats"}` | `{tokens:{input,output,cacheRead,cacheWrite,total}, cost, contextUsage:{tokens,contextWindow,percent}, …}` (not used: per-turn usage comes from `message_end`) |
| `{"type":"set_model","provider","modelId"}` | not used. The engine passes `--model provider/id` when it starts pi, and anod restarts the chat when its model changes |

A failed command returns `{"type":"response","command":…,"success":false,"error":"…"}`.

## Events of one chat turn (in order)

```
agent_start
turn_start
message_start/_end  role "system"    (first prompt of a session: prompt sections, tools "(none)")
message_start/_end  role "user"      content: [{type:"text",text}]   (blocks, not a string)
message_start/_end  role "custom"    (extension-injected, e.g. a workspace note; display:false)
message_start       role "assistant" content [], stopReason "pending", usage all 0
message_update      assistantMessageEvent {type:"thinking_start", contentIndex:0}
message_update      … {type:"thinking_delta", contentIndex:0, delta}   ×n
message_update      … {type:"text_start", contentIndex:1}
message_update      … {type:"text_delta", contentIndex:1, delta}       ×n
message_update      … {type:"thinking_end", content} / {type:"text_end", content}
message_end         role "assistant": content [{type:"thinking",thinking,thinkingSignature},{type:"text",text}],
                    api, provider, model, usage, stopReason "stop", responseId, durationMs, thinkingLevel "high"
turn_end            {message, toolResults:[]}
agent_end           {messages, willRetry:false}
agent_settled       {aborted:false}
```

- `message_update.usage` is cumulative and stays all zeros until the end (this
  provider sends no usage while streaming).
- `usage` on `message_end`: `{input, output, cacheRead, cacheWrite, reasoning,
  totalTokens, cost:{input,output,cacheRead,cacheWrite,total,totalFromProvider}}`.
  `reasoning` is already counted in `output`.
- The `thinking_end` and `text_end` records arrive just before `message_end`.
  Both blocks stream in parallel `contentIndex` slots.

Abort, sent after the first text deltas:

```
message_update thinking_end / text_end   (the partial content)
message_end    assistant, stopReason "aborted", errorMessage "Request was aborted…", usage all 0
turn_end, agent_end, agent_settled {aborted:true}
response       {command:"abort", success:true}          (after the settle)
```

Provider error: `message_end` with `stopReason:"error"` and `errorMessage`
(keeping the partial content), then `agent_settled {aborted:false}`. The
`error.jsonl` fixture is synthesised from the recorded shapes, because no real
error occurred. pi may retry with `auto_retry_start` / `auto_retry_end`, which
adds another assistant message.

## Mapping to anod events (internal/ai/pi)

| pi | anod |
|---|---|
| assistant `message_start` | new reply MsgID |
| `thinking_delta` / `text_delta` | `thinking` / `delta` with that MsgID |
| assistant `message_end` | `message` (final: content = text blocks joined, thinking = thinking blocks, model `provider/model`, state "" / "stopped" for aborted). For `stopReason` "error", also an `error` event with that MsgID, with credentials scrubbed |
| `agent_settled` | `stats` (unless the last message errored), then `state` idle, or stopped when `aborted` |
| process exits mid-turn | `error` "pi stopped: <last stderr lines, scrubbed>", then idle |
| prompt `success:false` | `error` "pi refused the message: …", then idle |
| prompt `disposition:"handled"` | idle |
| `extension_ui_request` select/confirm/input/editor | answered `{"type":"extension_ui_response","id","cancelled":true}` (chat mode shows no dialogs) |
| `extension_ui_request` notify/setStatus/setWidget/setTitle/set_editor_text | ignored |

Stats (ai.Stats): `inTokens` = input + cacheRead + cacheWrite, `outTokens` =
output, `cachedTokens` = cacheRead, `cost` = cost.total, `context` = in + out,
`contextLimit` = `get_state` model.contextWindow, `thinking` = the message's
`thinkingLevel`, `ttftMs` = prompt to first delta, `tps` = output over first
delta to end. Usage that is all zero (an abort) gives nulls.

## Sessions

- File: `<session-dir>/<ISO time with - for :.>_<session id>.jsonl`. The first
  line is the header `{type:"session",version:3,id,timestamp,cwd[,parentSession]}`.
  Each later line is an entry `{type,id (8 hex),parentId,timestamp,…}`.
- Entry types seen: `model_change {provider,modelId}`,
  `thinking_level_change {thinkingLevel}`, `message {message}` (system / user /
  assistant), `custom_message {customType,content,display}`. Also documented:
  `session_info {name}`, `compaction`, `branch_summary`, `label`, `custom`,
  `usage`, `context_edit`.
- Active branch: from the leaf (the last entry) up through `parentId`.
- `--session-dir <dir>`: sessions are stored flat in that folder. Lookup by id
  (`--session-id`) only matches files whose header `cwd` equals the current
  directory. A missing id creates a new session with that id; pi prints a
  warning and writes the file once the first message lands.
- `--session-id` must match `^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?$`.
  anod's 16-hex chat ids qualify, so a pi chat's id is its session id.
- `--session <path>` opens that file, and pi runs in the header's `cwd`.
- `--fork <path> --session-id <id>` copies every entry into a new file whose
  header has the current directory as `cwd` and the source as `parentSession`.
  pi refuses if a session with that id already exists for that directory.
- anod's fork: `get_fork_messages` lists `{entryId,text}`; anod matches the
  chat's user messages to that list in order, by text (messages pi never got
  are skipped), and forks before pi's next user message, or clones when none
  is left. Forking from a user message forks before it; anod keeps the
  message in the new chat and sends it ahead of the fork's first prompt
  (joined with a blank line), so the reply isn't carried (as with http).
- RPC `fork` and `clone` write the new file right away. The new session id is
  pi's UUIDv7 (`01a27a72-…`); the file goes to `--session-dir`, with
  `parentSession` set.
- `--list-models`: a table `provider  model  context  max-out  thinking  images`
  with one row per model (pi showed 103 rows here: claude-bridge, openai,
  opencode, opencode-go). anod reads the first two columns.

## For Task 5 (work mode), from pi's docs

- Tool lifecycle events: `tool_execution_start {toolCallId, toolName, args}`,
  `tool_execution_update {…, partialResult}`, and
  `tool_execution_end {toolCallId, toolName, result:{content,details}, isError, durationMs}`.
  Assistant `toolcall_start {contentIndex,id,toolName}`, `toolcall_delta` and
  `toolcall_end {toolCall:{type:"toolCall",id,name,arguments}}` stream the
  call itself. Tool results are `message` entries with role `toolResult`.
- An extension gates a call with `pi.on("tool_call", (event, ctx) => …)`.
  `event.toolName` is `bash`, `read`, `write`, `edit`, `ls`, `grep`, `find`, or
  an extension or MCP tool. `event.input` is mutable, and the handler returns
  `{block:true, reason, terminate?}`. A handler that throws blocks the call
  (fail-safe). Before `tool_call` runs, `tool_execution_start` has already been
  emitted.
- Asking the user from an extension in RPC mode: `ctx.ui.select/confirm/input/editor`
  becomes `{"type":"extension_ui_request","id","method":"select","title","options":[…],"timeout"?}`
  on stdout. The answer goes on stdin as
  `{"type":"extension_ui_response","id","value":"…"}`, as `{"confirmed":true}`,
  or as `{"cancelled":true}`. A `timeout` resolves on pi's side. Fire-and-forget
  `notify` / `setStatus` / `setWidget` / `setTitle` / `set_editor_text` need no
  answer.
- RPC also has `extension_error {extensionPath, event, error}`.

## Seen in this install (affects chat mode)

The user's own pi extensions, skills and context files load in chat mode too,
because `--no-tools` turns off tools only. In the spike they injected a
"coding assistant" system prompt, a workspace note, skill-check text in the
model's thinking, and many `setStatus` / `setWidget` records. One extension
also provides the `claude-bridge` models. The first reply took about 6 s on
this machine, mostly pi starting up with those extensions.

Decision (fix round 1): chat mode is plain by default. anod passes
`--no-extensions --no-skills --no-context-files` to chat-mode pi and to
`--list-models` (the plain list here: openai and opencode-go, 76 rows; no
claude-bridge). `ai.piChatExtensions: true` drops the three flags, so the
user's extensions, skills, context files and extension models come back.
Work mode (Task 5) decides its own argv.

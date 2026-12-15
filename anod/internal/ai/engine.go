package ai

import "context"

// Engine runs chats of one kind (http, pi, acp). The Manager owns the chat
// index, messages, pending approvals and the user's own messages; an engine
// streams the reply back through the emit function it was built with
// (Manager.Emit).
//
// Rules every engine follows:
//   - Start is called once per chat per anod run, before the first Send/Fork,
//     with a copy of the chat (meta + history). Start must not spawn a
//     process that idles: spawn on Send, stop when the turn is done (Idle rule).
//   - Send returns once the turn has started; the turn runs in the engine's
//     goroutine under ctx (the Manager's long-lived context, not the request's).
//     The Manager has already stored and emitted the user's message.
//   - A turn emits state "working" first and "idle"/"stopped" (or "waiting"
//     while an approval is pending) when it ends; replies stream as delta/
//     thinking events with a MsgID, then one "message" event carrying the
//     final Message (same ID).
//   - Errors: emit kind "error" (Data: text). Error text must not contain
//     credentials; scrub before emitting (no request headers, URL query or
//     request body; the Manager also redacts stored keys as a last line). With the reply's MsgID the message
//     keeps its partial text and gets State "error" + Error (stored, replayed);
//     without a MsgID an interface message with State "error" is added.
//     Then end the turn with a state event as usual.
//   - Tool calls and plans: emit kind "tool"/"plan" with a MsgID (repeat the
//     same MsgID to update one); each is stored as a role "tool" message
//     (Message.Kind = "tool"|"plan", Message.Data = the payload) and replayed
//     by ai.open. Stats: kind "stats" is broadcast and the latest per chat is
//     kept in memory (this anod run) and returned by ai.open; not saved.
//   - Order: events from one goroutine arrive in order; Broadcast order across
//     concurrent Emit calls is not guaranteed.
//   - Approvals: emit kind "approval" with an Approval value. The Manager
//     emits "approval_done" when it delivers an answer; the engine emits
//     "approval_done" only for one that ends unanswered (turn cancelled).
//   - Stop cancels the turn and keeps what arrived (message State "stopped").
//   - Fork returns a new chat holding the history up to msgID (ID may be
//     empty: the Manager assigns one). Messages == nil asks the Manager to
//     copy its own stored history up to msgID (http).
//   - Close frees whatever the chat holds; a running turn is stopped.
type Engine interface {
	Start(ctx context.Context, c *Chat) error
	Send(ctx context.Context, chatID, text string) error
	Stop(chatID string) error
	Fork(chatID, msgID string) (*Chat, error)
	Close(chatID string) error
}

// Approver is implemented by engines that ask before acting (pi, acp work mode).
type Approver interface {
	Approve(chatID, approvalID, answer, note string) error
}

// Historian is implemented by engines whose chats have no message file in
// anod (pi, acp: the session lives with the agent). The Manager calls History
// when such a chat is first opened or started this run, to fill its messages.
type Historian interface {
	History(chatID string) ([]Message, error)
}

// ModelLister is implemented by engines that can list models (http: per
// provider; refresh skips the cache).
type ModelLister interface {
	Models(ctx context.Context, provider string, refresh bool) ([]string, error)
}

// ModelPicker is implemented by engines that check a chat's model at ai.new
// (http: an unusable ai.defaultModel falls back to the first usable model).
// note says what was picked and why ("" when want was used as is).
type ModelPicker interface {
	PickModel(ctx context.Context, want string) (model, note string)
}

// Brancher is implemented by engines whose history lives with the agent (pi).
// ai.fork calls Branch instead of Fork, with the chat's messages up to and
// including msgID as the Manager holds them, so the engine can find where to
// cut its own history. The new chat's ID is the agent's own session id and is
// kept (an unsafe id, or one already used by another chat, fails the fork; an
// unopened entry ai.chats imported for that session is taken over). Messages
// are the new chat's history.
type Brancher interface {
	Branch(chatID string, upto []Message) (*Chat, error)
}

// Sessioner is implemented by engines that keep sessions anod may not have in
// its index (pi). ai.chats adds each one whose id it doesn't know yet (Engine
// set, State ignored), so the Conversations list shows and reopens them.
type Sessioner interface {
	Sessions() ([]ChatMeta, error)
}

// Releaser is implemented by engines that keep processes between turns (pi).
// The Manager calls Release when no connected shell shows an AI panel any
// more: every process without a running turn is stopped (Idle rule).
type Releaser interface {
	Release()
}

// Pruner is implemented by engines that keep per-chat state of their own on
// disk (acp: each chat's agent session). The Manager calls Prune with the
// chat ids its index holds, at Load and on ai.chats; state for any other id
// is dropped.
type Pruner interface {
	Prune(known map[string]bool)
}

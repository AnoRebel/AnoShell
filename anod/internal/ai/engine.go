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
//   - Approvals: emit kind "approval" with an Approval value. The Manager
//     emits "approval_done" when it delivers an answer; the engine emits
//     "approval_done" only for one that ends unanswered (turn cancelled).
//   - Stop cancels the turn and keeps what arrived (message State "stopped").
//   - Fork returns a new chat holding the history up to msgID (ID may be
//     empty: the Manager assigns one).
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

// ModelLister is implemented by engines that can list models (http: per provider).
type ModelLister interface {
	Models(ctx context.Context, provider string) ([]string, error)
}

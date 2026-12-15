package ai

// Chat states.
const (
	StateIdle        = "idle"
	StateWorking     = "working"
	StateWaiting     = "waiting" // on an approval; counts as working
	StateStopped     = "stopped"
	StateInterrupted = "interrupted" // anod restarted mid-turn; resumable
)

// Event kinds (Event.Kind).
const (
	KindDelta        = "delta"    // Data: string, appended to message MsgID's content
	KindThinking     = "thinking" // Data: string, appended to message MsgID's thinking
	KindMessage      = "message"  // Data: Message (final, replaces MsgID)
	KindTool         = "tool"
	KindPlan         = "plan"
	KindApproval     = "approval"      // Data: Approval
	KindApprovalDone = "approval_done" // Data: {"id","answer"}
	KindStats        = "stats"
	KindError        = "error" // Data: string
	KindState        = "state" // Data: one of the states above
)

// ChatMeta is one row of the chat index (ai.chats).
type ChatMeta struct {
	ID         string `json:"id"`
	Title      string `json:"title"`
	Engine     string `json:"engine"`
	Mode       string `json:"mode"`
	Model      string `json:"model"`
	Folder     string `json:"folder"`
	Protection string `json:"protection,omitempty"` // work mode only
	Updated    int64  `json:"updated"`              // unix seconds
	State      string `json:"state"`
}

// Message is one turn of a chat.
type Message struct {
	ID       string `json:"id"`
	Role     string `json:"role"` // user | assistant | interface | tool
	Content  string `json:"content"`
	Thinking string `json:"thinking,omitempty"`
	Model    string `json:"model,omitempty"`
	State    string `json:"state,omitempty"` // "" | streaming | stopped | error
	Time     int64  `json:"time,omitempty"`
}

// Chat is a chat with its history, as handed to Engine.Start/Fork.
type Chat struct {
	ChatMeta
	Messages []Message `json:"messages"`
}

// Approval is a pending question to the user. Options lists the answers the
// card may offer (subset of once|chat|deny); nothing displayable → only deny.
type Approval struct {
	ID      string   `json:"id"`
	Options []string `json:"options"`
	Detail  any      `json:"detail,omitempty"`
}

// Event is what engines emit and the shell receives as "ai_event".
type Event struct {
	Chat  string `json:"chat"`
	Kind  string `json:"kind"`
	MsgID string `json:"msgId,omitempty"`
	Data  any    `json:"data,omitempty"`
}

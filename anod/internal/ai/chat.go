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
	KindDelta        = "delta"         // Data: string, appended to message MsgID's content
	KindThinking     = "thinking"      // Data: string, appended to message MsgID's thinking
	KindMessage      = "message"       // Data: Message (final, replaces MsgID)
	KindTool         = "tool"          // Data: engine-defined; stored as a role "tool" message (MsgID upserts)
	KindPlan         = "plan"          // same as tool, Message.Kind "plan"
	KindApproval     = "approval"      // Data: Approval
	KindApprovalDone = "approval_done" // Data: {"id","answer"}
	KindStats        = "stats"         // Data: engine-defined; latest kept in memory, returned by ai.open
	KindError        = "error"         // Data: string; MsgID → that message gets State "error", else an interface message
	KindState        = "state"         // Data: one of the states above
	KindMeta         = "meta"          // Data: ChatMeta after a rename, move or model change (other shells update)
)

// ChatMeta is one row of the chat index (ai.chats).
type ChatMeta struct {
	ID         string `json:"id"`
	Title      string `json:"title"`
	Engine     string `json:"engine"`
	Mode       string `json:"mode"`
	Model      string `json:"model"`
	Folder     string `json:"folder"`
	Protection string `json:"protection,omitempty"` // work mode only: net (safety net) | wall (sandbox)
	Updated    int64  `json:"updated"`              // unix seconds
	State      string `json:"state"`
}

// Wall: a work chat behind the security wall (protection "wall"; "sandbox"
// is its name from before it existed).
func (m ChatMeta) Wall() bool {
	return m.Mode == "work" && (m.Protection == "wall" || m.Protection == "sandbox")
}

// Message is one turn of a chat.
type Message struct {
	ID       string `json:"id"`
	Role     string `json:"role"` // user | assistant | interface | tool
	Content  string `json:"content"`
	Thinking string `json:"thinking,omitempty"`
	Model    string `json:"model,omitempty"`
	State    string `json:"state,omitempty"` // "" | streaming | stopped | error
	Error    string `json:"error,omitempty"` // with State "error": what went wrong (content keeps the partial text)
	Kind     string `json:"kind,omitempty"`  // role "tool": tool | plan
	Data     any    `json:"data,omitempty"`  // role "tool": the engine's tool/plan payload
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

// Event is what engines emit and the shell receives as "ai_event". Seq is set
// by the Manager: per chat, +1 for every event (engines leave it 0). ai.open's
// snapshot carries the seq it has applied up to, so a client drops events with
// seq <= that one (they're in the snapshot). Seq restarts with anod.
type Event struct {
	Chat  string `json:"chat"`
	Kind  string `json:"kind"`
	MsgID string `json:"msgId,omitempty"`
	Data  any    `json:"data,omitempty"`
	Seq   uint64 `json:"seq,omitempty"`
}

// Stats is the Data of a stats event (every engine): one turn. Every key is
// always present; nil is what the engine or provider didn't report.
type Stats struct {
	Model        string   `json:"model"`
	Thinking     *string  `json:"thinking"`
	InTokens     *int     `json:"inTokens"`
	OutTokens    *int     `json:"outTokens"`
	CachedTokens *int     `json:"cachedTokens"`
	TPS          *float64 `json:"tps"`
	TTFTMs       *int64   `json:"ttftMs"`
	Context      *int     `json:"context"`
	ContextLimit *int     `json:"contextLimit"`
	Cost         *float64 `json:"cost"`
}

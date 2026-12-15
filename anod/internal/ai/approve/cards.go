package approve

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"

	"ano/anod/internal/ai"
)

// Card is one approval as the sidebar shows it: the answers offered (subset
// of once|chat|deny) and Detail in the shape AiApprovalCard renders:
// kind (command|read|write|edit|tool), then command, or path with
// content/diff, or text; note under the title; every other field (cwd, tool,
// real, glob…) as "name: value" lines. Nothing is shortened.
type Card struct {
	Options []string
	Detail  map[string]any
}

// NewCard builds the card for a tool call the rules said to ask about.
// Nothing displayable → only Deny is offered.
func NewCard(tool string, input map[string]any, folder, home string, d Decision) Card {
	det := map[string]any{}
	str := func(k string) (string, bool) {
		s, ok := input[k].(string)
		return s, ok && strings.TrimSpace(s) != ""
	}
	shown := false
	switch {
	case tool == "bash":
		if c, ok := str("command"); ok {
			det["kind"], det["command"], det["cwd"] = "command", c, folder
			if Privileged(c) {
				det["note"] = d.Reason
			}
			shown = true
		}
	case tool == "write":
		p, ok := str("path")
		c, isStr := input["content"].(string)
		if ok && (isStr || input["content"] == nil) {
			det["kind"], det["path"], det["content"] = "write", p, c
			if c == "" {
				det["note"] = "Writes an empty file."
			}
			shown = true
		}
	case tool == "edit":
		if p, ok := str("path"); ok {
			if diff, ok := editDiff(input); ok {
				det["kind"], det["path"], det["diff"] = "edit", p, diff
				shown = true
			}
		}
	case readTools[tool]:
		p, ok := str("path")
		if !ok && tool != "read" {
			p, ok = folder, input["path"] == nil
		}
		if ok {
			det["kind"], det["path"], det["tool"], det["note"] = "read", p, tool, d.Reason
			if real, err := Resolve(p, folder, home); err == nil && real != p {
				det["real"] = real
			}
			for _, k := range []string{"glob", "pattern"} {
				if s, ok := str(k); ok {
					det[k] = s
				}
			}
			shown = true
		}
	}
	if !shown && len(input) > 0 && tool != "bash" { // a bash call without a command has nothing to run
		b, err := json.MarshalIndent(input, "", "  ")
		if err == nil {
			det = map[string]any{"kind": "tool", "tool": tool, "text": string(b), "note": d.Reason}
			shown = true
		}
	}
	if !shown {
		return Card{Options: []string{"deny"}, Detail: map[string]any{"kind": "tool", "tool": tool,
			"note": "It sent nothing AnoShell can show, so it can only be denied."}}
	}
	opts := []string{"once", "deny"}
	if c, _ := det["command"].(string); det["kind"] == "command" && !Privileged(c) {
		opts = []string{"once", "chat", "deny"}
	}
	return Card{Options: opts, Detail: det}
}

// editDiff shows pi's edit ({path, edits:[{oldText,newText}]}, or one
// oldText/newText) as removed and added lines.
func editDiff(input map[string]any) (string, bool) {
	type ed struct{ old, new string }
	var eds []ed
	if list, ok := input["edits"].([]any); ok {
		for _, x := range list {
			m, _ := x.(map[string]any)
			o, ok1 := m["oldText"].(string)
			n, ok2 := m["newText"].(string)
			if !ok1 || !ok2 {
				return "", false
			}
			eds = append(eds, ed{o, n})
		}
	} else if o, ok := input["oldText"].(string); ok {
		n, ok := input["newText"].(string)
		if !ok {
			return "", false
		}
		eds = append(eds, ed{o, n})
	}
	if len(eds) == 0 {
		return "", false
	}
	var b strings.Builder
	for i, e := range eds {
		if i > 0 {
			b.WriteString("\n")
		}
		fmt.Fprintf(&b, "@@ change %d of %d\n", i+1, len(eds))
		for _, l := range strings.Split(e.old, "\n") {
			b.WriteString("- " + l + "\n")
		}
		for _, l := range strings.Split(e.new, "\n") {
			b.WriteString("+ " + l + "\n")
		}
	}
	return strings.TrimSuffix(b.String(), "\n"), true
}

// Approvals asks the user about tool calls the rules don't allow outright and
// keeps each chat's "allow for this chat" commands (in memory). Engine-agnostic:
// an engine calls Request from its tool gate and Answer from Approver.Approve.
type Approvals struct {
	Rules Rules
	Emit  func(ai.Event)

	mu         sync.Mutex
	waits      map[string]*wait // approval id → its question
	remembered map[string][]string
}

type wait struct {
	chat, tool, command string
	options             []string
	answer              chan answer
}

type answer struct{ a, note string }

// Request decides one tool call of chat: allowed by the rules, or a card the
// user answers. It returns once decided; ctx ending (turn stopped, chat
// closed, agent gone) denies it and withdraws the card. reason is what the
// agent is told when it's denied.
func (p *Approvals) Request(ctx context.Context, chatID, tool string, input map[string]any, folder string) (allow bool, reason string) {
	p.mu.Lock()
	remembered := append([]string{}, p.remembered[chatID]...)
	p.mu.Unlock()
	d := p.Rules.Check(tool, input, folder, remembered)
	if d.Verdict == Allow {
		return true, ""
	}
	card := NewCard(tool, input, folder, p.Rules.Home, d)
	cmd, _ := input["command"].(string)
	w := &wait{chat: chatID, tool: tool, command: cmd, options: card.Options, answer: make(chan answer, 1)}
	id := newID()
	p.mu.Lock()
	if p.waits == nil {
		p.waits = map[string]*wait{}
	}
	p.waits[id] = w
	p.mu.Unlock()
	p.Emit(ai.Event{Chat: chatID, Kind: ai.KindApproval, Data: ai.Approval{ID: id, Options: card.Options, Detail: card.Detail}})
	p.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: ai.StateWaiting})
	select {
	case a := <-w.answer:
		p.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: ai.StateWorking})
		switch a.a {
		case "once", "chat":
			return true, ""
		}
		reason = "The user denied this in AnoShell."
		if n := strings.TrimSpace(a.note); n != "" {
			reason = "The user denied this in AnoShell: " + n
		}
		return false, reason
	case <-ctx.Done():
		p.mu.Lock()
		_, still := p.waits[id]
		delete(p.waits, id)
		p.mu.Unlock()
		if still {
			p.Emit(ai.Event{Chat: chatID, Kind: ai.KindApprovalDone, Data: ai.ApprovalDone{ID: id}})
		}
		return false, "Stopped before the user answered."
	}
}

// Answer delivers the user's answer (once | chat | deny) to a pending
// Request. "chat" remembers the exact command for this chat, only when the
// card offered it (bash, never a privileged command); an answer not offered
// is refused (deny always works).
func (p *Approvals) Answer(chatID, approvalID, ans, note string) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	w := p.waits[approvalID]
	if w == nil || w.chat != chatID {
		return errors.New("no such pending approval")
	}
	if ans != "deny" && !slices.Contains(w.options, ans) {
		return fmt.Errorf("%q isn't offered for this approval", ans)
	}
	delete(p.waits, approvalID)
	if ans == "chat" && w.tool == "bash" && !Privileged(w.command) {
		if p.remembered == nil {
			p.remembered = map[string][]string{}
		}
		if !slices.Contains(p.remembered[chatID], w.command) {
			p.remembered[chatID] = append(p.remembered[chatID], w.command)
		}
	}
	w.answer <- answer{ans, note}
	return nil
}

// Forget drops a chat's remembered commands (the chat closed or restarted).
func (p *Approvals) Forget(chatID string) {
	p.mu.Lock()
	delete(p.remembered, chatID)
	p.mu.Unlock()
}

func newID() string {
	b := make([]byte, 8)
	rand.Read(b)
	return hex.EncodeToString(b)
}

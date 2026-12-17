package approve

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strings"
	"sync"

	"ano/anod/internal/ai"
)

// Card is one approval as the sidebar shows it: the answers offered (subset
// of once|chat|deny, plus outside behind the security wall: Approvals.Ask) and Detail in the shape AiApprovalCard renders:
// kind (command|read|write|edit|tool), then command, or path with
// content/diff, or text; note under the title; every other field (cwd, tool,
// real, glob…) as "name: value" lines. Nothing is shortened.
type Card struct {
	Options []string
	Detail  map[string]any
}

// Card builds the card for a tool call the rules said to ask about.
// Nothing displayable → only Deny is offered.
func (r Rules) Card(tool string, input map[string]any, folder string, d Decision) Card {
	home := r.Home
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
			if !r.Rememberable(c, folder) {
				det["note"] = d.Reason
			}
			shown = true
		}
	case tool == "write":
		p, ok := str("path")
		c, isStr := input["content"].(string)
		if ok && (isStr || input["content"] == nil) {
			det["kind"], det["path"], det["content"] = "write", p, c
			r.whereTo(det, p, folder)
			if n, ok := input["replaces"].(int); ok { // an engine that doesn't show the old content (acp)
				det["note"] = strings.TrimSpace(fmt.Sprintf("%s This replaces an existing file (%d bytes); its current content isn't shown.", noteOf(det), n))
			}
			if c == "" {
				det["note"] = strings.TrimSpace(noteOf(det) + " Writes an empty file.")
			}
			engineNote(input, det)
			shown = true
		}
	case tool == "edit":
		if p, ok := str("path"); ok {
			if diff, ok := editDiff(input); ok {
				det["kind"], det["path"], det["diff"] = "edit", p, diff
				r.whereTo(det, p, folder)
				engineNote(input, det)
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
			if forms, _, err := r.where(p, folder); err == nil {
				if hit := r.sensitive(forms, tool != "read", tool == "grep"); hit != "" {
					det["private"] = hit // the sensitive place it touches (the card's title)
				}
			}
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
	if c, _ := det["command"].(string); det["kind"] == "command" && r.Rememberable(c, folder) {
		opts = []string{"once", "chat", "deny"}
	}
	return Card{Options: opts, Detail: det}
}

func noteOf(det map[string]any) string { s, _ := det["note"].(string); return s }

// Note is an engine's line for a write or edit card, passed in the tool input
// under "note" (its own type: an agent's JSON can never carry one).
type Note string

func engineNote(input map[string]any, det map[string]any) {
	if n, ok := input["note"].(Note); ok && n != "" {
		det["note"] = strings.TrimSpace(noteOf(det) + " " + string(n))
	}
}

// whereTo adds where a write or edit really lands to its card: cwd, real
// (symlinks followed; for a new file its nearest existing folder plus the
// rest) and a note when that's not plainly the path as given inside home or
// the chat folder, or it touches a sensitive place.
func (r Rules) whereTo(det map[string]any, p, folder string) {
	det["cwd"] = folder
	a, err1 := abs(p, folder, r.Home)
	real, err2 := ResolveNew(p, folder, r.Home)
	if err1 != nil || err2 != nil {
		det["note"] = "AnoShell couldn't tell where this path leads."
		return
	}
	var notes []string
	if real != filepath.Clean(a) {
		det["real"] = real
		notes = append(notes, "This path leads somewhere else: "+real+".")
	}
	if !r.within(real, folder) {
		notes = append(notes, "This is outside your home folder and this chat's folder.")
	}
	if hit := r.touches(append(r.SensitiveList(), r.WriteGuard...), []string{real, filepath.Clean(a)}, false, false); hit != "" {
		notes = append(notes, "This touches "+hit+".")
	}
	if len(notes) > 0 {
		det["note"] = strings.Join(notes, " ")
	}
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
	// Decorate adds engine facts to a card's detail before it's shown (pi:
	// the shell prefix it runs before every command).
	Decorate func(tool, folder string, detail map[string]any)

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
	o, reason, _ := p.Ask(ctx, chatID, tool, input, folder, false)
	return o == Allowed, reason
}

// Outcome is how Ask was answered.
type Outcome int

const (
	Denied Outcome = iota
	Allowed
	Outside // run it outside the sandbox, this once (the engine does that itself)
)

// Ask is Request for a chat behind the security wall when outside is true:
// a command card also offers "outside" (run it outside the sandbox, once;
// never remembered, never the Enter default), answered with Outside. shown
// is the card's detail as the user saw it (nil when no card was needed).
func (p *Approvals) Ask(ctx context.Context, chatID, tool string, input map[string]any, folder string, outside bool) (Outcome, string, map[string]any) {
	p.mu.Lock()
	remembered := append([]string{}, p.remembered[chatID]...)
	p.mu.Unlock()
	d := p.Rules.Check(tool, input, folder, remembered)
	if d.Verdict == Allow {
		return Allowed, "", nil
	}
	card := p.Rules.Card(tool, input, folder, d)
	if outside && card.Detail["kind"] == "command" {
		card.Options = append(card.Options, "outside")
	}
	if p.Decorate != nil {
		p.Decorate(tool, folder, card.Detail)
	}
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
		if ctx.Err() != nil { // answered as the turn stopped: nothing runs, the state is the turn's end
			return Denied, "Stopped before the user answered.", card.Detail
		}
		p.mu.Lock()
		state := ai.StateWorking
		for _, o := range p.waits {
			if o.chat == chatID { // another card of this chat still waits
				state = ai.StateWaiting
				break
			}
		}
		p.mu.Unlock()
		p.Emit(ai.Event{Chat: chatID, Kind: ai.KindState, Data: state})
		switch a.a {
		case "once", "chat":
			return Allowed, "", card.Detail
		case "outside":
			return Outside, "", card.Detail
		}
		reason := "The user denied this in AnoShell."
		if n := strings.TrimSpace(a.note); n != "" {
			reason = "The user denied this in AnoShell: " + n
		}
		return Denied, reason, card.Detail
	case <-ctx.Done():
		p.mu.Lock()
		_, still := p.waits[id]
		delete(p.waits, id)
		p.mu.Unlock()
		if still {
			p.Emit(ai.Event{Chat: chatID, Kind: ai.KindApprovalDone, Data: ai.ApprovalDone{ID: id}})
		}
		return Denied, "Stopped before the user answered.", card.Detail
	}
}

// Withdraw takes back every card still waiting in chatID, at once: a card is
// gone (and answers to it are refused) before Stop returns, not whenever its
// Ask notices the cancelled turn. The waiting Asks then return Denied.
func (p *Approvals) Withdraw(chatID string) {
	p.mu.Lock()
	var ids []string
	for id, w := range p.waits {
		if w.chat == chatID {
			ids = append(ids, id)
			delete(p.waits, id)
		}
	}
	p.mu.Unlock()
	for _, id := range ids {
		p.Emit(ai.Event{Chat: chatID, Kind: ai.KindApprovalDone, Data: ai.ApprovalDone{ID: id}})
	}
}

// Answer delivers the user's answer (once | chat | outside | deny) to a pending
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
	if ans == "chat" && w.tool == "bash" { // offered only when Rememberable (Card)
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

package pi

// Work mode: pi with its tools, every tool call gated by AnoShell.
//
//	pi --mode rpc --no-extensions [-e <each ai.piExtensions entry>] -e <ShellDir>/ai/pi/anoshell-approvals.ts
//
// Our extension is loaded last (pi runs tool_call handlers in load order and a
// later one may rewrite the input in place, so the gate must be last to see
// what runs). anod gives each work pi a socket of its own (ANOSHELL_AI_SOCK,
// 0600 in a 0700 dir under the runtime dir); the extension connects, says
// hello, and sends every tool call; anod answers allow or block through
// approve.Approvals (the rules, then a card). Nothing runs on a missing
// answer: the extension blocks when it has no connection.
//
// Fail closed: before the first prompt anod waits (LoadTimeout) for the hello
// and for pi's get_commands to list /anoshell-approvals from our file; if
// either is missing, pi is stopped, the turn ends with an error and nothing
// was sent to the model.

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/approve"
)

// DefaultLoadTimeout: how long work mode waits for the gate to load.
const DefaultLoadTimeout = 30 * time.Second

// gateCommand is the command our extension registers (its load check).
const gateCommand = "anoshell-approvals"

func (e *Engine) loadTimeout() time.Duration {
	if e.LoadTimeout > 0 {
		return e.LoadTimeout
	}
	return DefaultLoadTimeout
}

func (e *Engine) gate() *approve.Approvals {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.approvals == nil {
		e.approvals = &approve.Approvals{Rules: approve.Rules{Home: e.Home, Sensitive: e.Sensitive, WriteGuard: e.WriteGuard},
			Emit: e.Emit, Decorate: shellPrefix}
	}
	return e.approvals
}

// shellPrefix shows pi's shellCommandPrefix on a command card: pi runs it
// (then a newline) before every command. Read the way pi does: the agent
// folder's settings.json ($PI_CODING_AGENT_DIR, else ~/.pi/agent), then the
// project's .pi/settings.json over it.
func shellPrefix(tool, folder string, det map[string]any) {
	if det["kind"] != "command" {
		return
	}
	agent := os.Getenv("PI_CODING_AGENT_DIR")
	if agent == "" {
		if h, err := os.UserHomeDir(); err == nil {
			agent = filepath.Join(h, ".pi", "agent")
		}
	}
	prefix := ""
	for _, f := range []string{filepath.Join(agent, "settings.json"), filepath.Join(folder, ".pi", "settings.json")} {
		var s struct {
			Prefix *string `json:"shellCommandPrefix"`
		}
		if b, err := os.ReadFile(f); err == nil && json.Unmarshal(b, &s) == nil && s.Prefix != nil {
			prefix = *s.Prefix
		}
	}
	if strings.TrimSpace(prefix) != "" {
		det["shell prefix (pi runs it first)"] = prefix
	}
}

// Approve answers a pending card (ai.Approver; the Manager checked it).
func (e *Engine) Approve(chatID, approvalID, answer, note string) error {
	return e.gate().Answer(chatID, approvalID, answer, note)
}

// workArgs: the user's enabled extensions (each a pi extension source; empty
// or option-like entries are skipped), then ours.
func (e *Engine) workArgs() ([]string, error) {
	if e.Ext == "" {
		return nil, errors.New("AnoShell's pi approval extension isn't set up")
	}
	if _, err := os.Stat(e.Ext); err != nil {
		return nil, fmt.Errorf("AnoShell's pi approval extension is missing (%s), so work mode can't run", e.Ext)
	}
	args := []string{"--mode", "rpc", "--no-extensions"}
	if e.Extensions != nil {
		for _, x := range e.Extensions() {
			x = strings.TrimSpace(x)
			if x == "" || strings.HasPrefix(x, "-") || strings.ContainsRune(x, 0) {
				continue
			}
			args = append(args, "-e", x)
		}
	}
	return append(args, "-e", e.Ext), nil
}

// sockGate is one work pi's end of the socket: one connection (the first),
// hello, then tool calls answered as they come.
type sockGate struct {
	ln    net.Listener
	path  string
	hello chan struct{}
	once  sync.Once
	shut  sync.Once
	mu    sync.Mutex
	conn  net.Conn
}

func (e *Engine) listenGate(ch *chat) (*sockGate, error) {
	dir := e.SockDir
	if dir == "" {
		dir = filepath.Join(os.TempDir(), fmt.Sprintf("anoshell-ai-%d", os.Getuid()))
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	os.Chmod(dir, 0o700)
	path := filepath.Join(dir, "g-"+newID()+".sock")
	ln, err := net.Listen("unix", path)
	if err != nil {
		return nil, err
	}
	os.Chmod(path, 0o600)
	g := &sockGate{ln: ln, path: path, hello: make(chan struct{})}
	go g.serve(e, ch)
	return g, nil
}

func (g *sockGate) close() {
	g.shut.Do(func() {
		g.ln.Close()
		g.mu.Lock()
		if g.conn != nil {
			g.conn.Close()
		}
		g.mu.Unlock()
		os.Remove(g.path)
	})
}

func (g *sockGate) serve(e *Engine, ch *chat) {
	for first := true; ; first = false {
		c, err := g.ln.Accept()
		if err != nil {
			return
		}
		if !first { // one gate per pi: anyone else is turned away
			c.Close()
			continue
		}
		g.mu.Lock()
		g.conn = c
		g.mu.Unlock()
		go g.read(e, ch, c)
	}
}

func (g *sockGate) read(e *Engine, ch *chat, c net.Conn) {
	defer c.Close()
	var wmu sync.Mutex
	reply := func(id string, allow bool, reason string) {
		b, _ := json.Marshal(map[string]any{"type": "decision", "id": id, "allow": allow, "reason": reason})
		wmu.Lock()
		c.Write(append(b, '\n'))
		wmu.Unlock()
	}
	r := bufio.NewReaderSize(c, 64<<10)
	for {
		line, err := readLine(r)
		if len(line) > 0 {
			var m struct {
				Type  string         `json:"type"`
				ID    string         `json:"id"`
				Tool  string         `json:"tool"`
				Input map[string]any `json:"input"`
			}
			if json.Unmarshal(line, &m) == nil {
				switch m.Type {
				case "hello":
					g.once.Do(func() { close(g.hello) })
				case "tool_call":
					go func() {
						allow, reason := e.decide(ch, m.Tool, m.Input)
						reply(m.ID, allow, reason)
					}()
				}
			}
		}
		if err != nil {
			return
		}
	}
}

// decide asks Approvals about one tool call of ch's running turn; with no
// turn running nothing is allowed.
func (e *Engine) decide(ch *chat, tool string, input map[string]any) (bool, string) {
	e.mu.Lock()
	t, folder := ch.t, ch.folder
	e.mu.Unlock()
	if t == nil || t.ctx == nil {
		return false, "No turn is running in AnoShell."
	}
	if input == nil {
		input = map[string]any{}
	}
	return e.gate().Request(t.ctx, ch.id, tool, input, folder)
}

// confirm waits for the gate to load in p: the hello on its socket and our
// command listed by pi from our file.
func (e *Engine) confirm(p *proc, g *sockGate) error {
	end := time.Now().Add(e.loadTimeout())
	r, err := p.callWait(map[string]any{"type": "get_commands"}, time.Until(end))
	if err != nil {
		return err
	}
	var d struct {
		Commands []struct {
			Name       string `json:"name"`
			Source     string `json:"source"`
			SourceInfo struct {
				Path string `json:"path"`
			} `json:"sourceInfo"`
		} `json:"commands"`
	}
	json.Unmarshal(r.Data, &d)
	want, _ := filepath.EvalSymlinks(e.Ext)
	found := false
	for _, c := range d.Commands {
		if c.Name == gateCommand && c.Source == "extension" {
			if got, err := filepath.EvalSymlinks(c.SourceInfo.Path); err == nil && got == want {
				found = true
			}
		}
	}
	if !found {
		return errors.New("pi didn't load it")
	}
	select {
	case <-g.hello:
		return nil
	case <-p.done:
		return errors.New(p.exitText())
	case <-time.After(time.Until(end)):
		return fmt.Errorf("it didn't connect within %v", e.loadTimeout())
	}
}

// toolEvent maps pi's tool_execution_start/end to a "tool" step in the chat.
func (e *Engine) toolEvent(ch *chat, t *turn, typ string, line []byte) {
	var r struct {
		ToolCallID string         `json:"toolCallId"`
		ToolName   string         `json:"toolName"`
		Args       map[string]any `json:"args"`
		IsError    bool           `json:"isError"`
		Result     struct {
			Content json.RawMessage `json:"content"`
		} `json:"result"`
	}
	if json.Unmarshal(line, &r) != nil || r.ToolCallID == "" {
		return
	}
	if t.toolArgs == nil {
		t.toolArgs = map[string]map[string]any{}
	}
	if r.Args != nil {
		t.toolArgs[r.ToolCallID] = r.Args
	} else {
		r.Args = t.toolArgs[r.ToolCallID] // pi's end event has no args
	}
	d := map[string]any{"name": r.ToolName}
	for _, k := range []string{"command", "path"} {
		if s, ok := r.Args[k].(string); ok {
			d[k] = s
		}
	}
	d["status"] = "running"
	if typ == "tool_execution_end" {
		d["status"] = "done"
		if r.IsError {
			d["status"] = "failed"
		}
		text, _ := (&piMessage{Content: r.Result.Content}).texts()
		if rs := []rune(text); len(rs) > 2000 {
			text = string(rs[:2000]) + "…"
		}
		d["output"] = text
	}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindTool, MsgID: "tool-" + t.tag + "-" + r.ToolCallID, Data: d})
}

var _ ai.Approver = (*Engine)(nil)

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
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/approve"
	"ano/anod/internal/ai/sandbox"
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
			Emit: e.Emit, Decorate: e.decorate}
	}
	return e.approvals
}

// decorate adds pi's facts to a card: the shell prefix on commands, and a
// note on writes to pi's own settings (agent folder, the project's .pi).
func (e *Engine) decorate(tool, folder string, det map[string]any) {
	shellPrefix(tool, folder, det)
	if det["kind"] != "write" && det["kind"] != "edit" {
		return
	}
	p, _ := det["path"].(string)
	real, err := approve.ResolveNew(p, folder, e.Home)
	if r, ok := det["real"].(string); ok {
		real, err = r, nil
	}
	if err != nil {
		return
	}
	for _, d := range []string{piAgentDir(), filepath.Join(folder, ".pi")} {
		if d == "" {
			continue
		}
		if rd, err := filepath.EvalSymlinks(d); err == nil {
			d = rd
		}
		if real == d || strings.HasPrefix(real, d+"/") {
			note, _ := det["note"].(string)
			det["note"] = strings.TrimSpace(note + " This changes how pi runs commands (its settings or extensions).")
			return
		}
	}
}

// piAgentDir is pi's agent folder: $PI_CODING_AGENT_DIR, else ~/.pi/agent.
func piAgentDir() string {
	if d := os.Getenv("PI_CODING_AGENT_DIR"); d != "" {
		return d
	}
	if h, err := os.UserHomeDir(); err == nil {
		return filepath.Join(h, ".pi", "agent")
	}
	return ""
}

// shellPrefix shows pi's shellCommandPrefix on a command card: pi runs it
// (then a newline) before every command. Read the way pi does: the agent
// folder's settings.json ($PI_CODING_AGENT_DIR, else ~/.pi/agent), then the
// project's .pi/settings.json over it.
func shellPrefix(tool, folder string, det map[string]any) {
	if det["kind"] != "command" {
		return
	}
	if prefix := piShellPrefix(folder); strings.TrimSpace(prefix) != "" {
		det[prefixKey] = prefix
	}
}

// prefixKey: the command card's line for pi's shell prefix.
const prefixKey = "shell prefix (pi runs it first)"

// piShellPrefix is pi's shellCommandPrefix for a command run in folder.
func piShellPrefix(folder string) string {
	agent := piAgentDir()
	prefix := ""
	for _, f := range []string{filepath.Join(agent, "settings.json"), filepath.Join(folder, ".pi", "settings.json")} {
		var s struct {
			Prefix *string `json:"shellCommandPrefix"`
		}
		if b, err := os.ReadFile(f); err == nil && json.Unmarshal(b, &s) == nil && s.Prefix != nil {
			prefix = *s.Prefix
		}
	}
	return prefix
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
	pid   int           // the pi it serves (set once started)
	ready chan struct{} // closed once pid is set
	done  chan struct{} // closed by close
	pidOk sync.Once
}

// started tells the gate which process is its pi: only that process (or one
// it started) may connect.
func (g *sockGate) started(pid int) {
	g.pidOk.Do(func() {
		g.mu.Lock()
		g.pid = pid
		g.mu.Unlock()
		close(g.ready)
	})
}

// sockDir is a folder only we can use for the sockets: SockDir when it is
// ours (a real folder, owned by us, 0700), else a fresh private temp folder.
func (e *Engine) sockDir() (string, error) {
	e.sockMu.Lock() // not e.mu: spawnLocked holds it
	defer e.sockMu.Unlock()
	if e.sockTmp != "" {
		return e.sockTmp, nil
	}
	if dir := e.SockDir; dir != "" {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			return "", err
		}
		if err := private(dir); err != nil {
			return "", err
		}
		return dir, nil
	}
	dir, err := os.MkdirTemp("", "anoshell-ai-")
	if err != nil {
		return "", err
	}
	e.sockTmp = dir
	return dir, nil
}

// private: dir is a folder (not a link), ours, and nobody else's (0700).
func private(dir string) error {
	fi, err := os.Lstat(dir)
	if err != nil {
		return err
	}
	st, ok := fi.Sys().(*syscall.Stat_t)
	switch {
	case !fi.IsDir():
		return fmt.Errorf("%s isn't a folder", dir)
	case !ok || int(st.Uid) != os.Getuid():
		return fmt.Errorf("%s isn't yours", dir)
	case fi.Mode().Perm() != 0o700:
		return fmt.Errorf("%s is open to others (%o)", dir, fi.Mode().Perm())
	}
	return nil
}

// peerIs: the process at the other end of c is ours and is pid or runs
// under it (pi's launcher may start node as a child).
func peerIs(c net.Conn, pid int) bool {
	uc, ok := c.(*net.UnixConn)
	if !ok {
		return false
	}
	raw, err := uc.SyscallConn()
	if err != nil {
		return false
	}
	var cred *syscall.Ucred
	raw.Control(func(fd uintptr) {
		cred, err = syscall.GetsockoptUcred(int(fd), syscall.SOL_SOCKET, syscall.SO_PEERCRED)
	})
	if err != nil || cred == nil || int(cred.Uid) != os.Getuid() {
		return false
	}
	for p, n := int(cred.Pid), 0; p > 1 && n < 64; n++ {
		if p == pid {
			return true
		}
		b, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", p))
		if err != nil {
			return false
		}
		// pid (comm) state ppid …: comm may hold spaces and parens, so cut at the last ')'
		f := strings.Fields(string(b[strings.LastIndexByte(string(b), ')')+1:]))
		if len(f) < 2 {
			return false
		}
		p, _ = strconv.Atoi(f[1])
	}
	return false
}

func (e *Engine) listenGate(ch *chat) (*sockGate, error) {
	dir, err := e.sockDir()
	if err != nil {
		return nil, err
	}
	path := filepath.Join(dir, "g-"+newID()+".sock")
	ln, err := net.Listen("unix", path)
	if err != nil {
		return nil, err
	}
	os.Chmod(path, 0o600)
	g := &sockGate{ln: ln, path: path, hello: make(chan struct{}), ready: make(chan struct{}), done: make(chan struct{})}
	go g.serve(e, ch)
	return g, nil
}

func (g *sockGate) close() {
	g.shut.Do(func() {
		close(g.done)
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
	for taken := false; ; {
		c, err := g.ln.Accept()
		if err != nil {
			return
		}
		select { // who may connect is known once pi has started
		case <-g.ready:
		case <-g.done:
			c.Close()
			return
		}
		g.mu.Lock()
		pid := g.pid
		g.mu.Unlock()
		if taken || !peerIs(c, pid) { // one gate per pi, and only from that pi
			c.Close()
			continue
		}
		taken = true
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
// turn running nothing is allowed. Behind the wall a command card may be
// answered "run outside the sandbox (once)": anod runs it on the desktop and
// the call is blocked inside, its reason carrying what ran and its output.
func (e *Engine) decide(ch *chat, tool string, input map[string]any) (bool, string) {
	e.mu.Lock()
	t, folder, wall := ch.t, ch.folder, ch.wall
	e.mu.Unlock()
	if t == nil || t.ctx == nil {
		return false, "No turn is running in AnoShell."
	}
	if input == nil {
		input = map[string]any{}
	}
	o, reason, shown := e.gate().Ask(t.ctx, ch.id, tool, input, folder, wall)
	if o == approve.Outside {
		cmd, _ := shown["command"].(string) // exactly what the card showed: its command
		if prefix, _ := shown[prefixKey].(string); strings.TrimSpace(prefix) != "" {
			cmd = prefix + "\n" + cmd // and the prefix it showed (not re-read: the folder's .pi is the agent's to write)
		}
		var limit time.Duration
		if n, ok := input["timeout"].(float64); ok && n > 0 {
			limit = time.Duration(n * float64(time.Second))
		}
		return false, sandbox.HostRun(t.ctx, cmd, folder, limit)
	}
	return o == approve.Allowed, reason
}

// wall is argv (pi and its arguments) inside the security wall, and bwrap's
// environment: home read-only, the chat folder and its own pi session
// folder writable (the shared one read-only: other chats' files), the
// sensitive paths hidden except pi's own auth file (pi reads it to log in),
// pi's own folder (~/.pi/agent) behind a throwaway writable layer (pi locks
// its files before reading them; nothing written there, a refreshed login
// included, reaches the real folder), this chat's approval socket bound in. Our extension is bound at its real
// path (pi reports that path and confirm compares it).
func (e *Engine) wall(ch *chat, g *sockGate, argv []string) ([]string, []string, error) {
	if !validID(ch.id) {
		return nil, nil, errors.New(sandbox.Unavailable + "this chat's id can't name its session folder")
	}
	prof := sandbox.Profile{Home: e.Home, Folder: ch.folder, Write: []string{e.sessionDir(ch)}, Read: []string{e.SessionDir}, Hide: approve.Rules{Sensitive: e.Sensitive}.SensitiveList(),
		Keep: []string{filepath.Join(piAgentDir(), "auth*")}, Bind: []string{g.path},
		Layer: []string{piAgentDir()}, // pi locks its files before reading them: a throwaway layer, its login stays as it is
		Env:   [][2]string{{"ANOSHELL_AI_SOCK", g.path}}}
	for i := 1; i+1 < len(argv); i++ {
		if argv[i] != "-e" {
			continue
		}
		x := argv[i+1]
		if x == e.Ext {
			if r, err := filepath.EvalSymlinks(x); err == nil {
				argv[i+1], x = r, r
			}
		}
		if filepath.IsAbs(x) {
			prof.Read = append(prof.Read, x)
		}
	}
	if err := sandbox.Available(); err != nil {
		return nil, nil, err
	}
	if err := sandbox.OverlayAvailable(); err != nil {
		return nil, nil, err
	}
	if err := os.MkdirAll(piAgentDir(), 0o700); err != nil { // the layer needs it to exist (pi would make it anyway)
		return nil, nil, errors.New(sandbox.Unavailable + err.Error())
	}
	return sandbox.Wrap(prof, argv)
}

// confirm waits for the gate to load in p: the hello on its socket and our
// command listed by pi from our file.
func (e *Engine) confirm(p *proc, g *sockGate) error {
	end := time.Now().Add(e.loadTimeout())
	r, err := p.callWait(map[string]any{"type": "get_commands"}, time.Until(end))
	if err != nil {
		select {
		case <-p.done: // pi exited: say what it printed (a read-only login inside the wall…)
			return errors.New(p.exitText())
		default:
			return err
		}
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
		text = ai.Scrub(ai.RedactKeys(text)) // as ACP's: a stored key a command printed never reaches the panel
		if rs := []rune(text); len(rs) > 2000 {
			text = string(rs[:2000]) + "…"
		}
		d["output"] = text
	}
	e.Emit(ai.Event{Chat: ch.id, Kind: ai.KindTool, MsgID: "tool-" + t.tag + "-" + r.ToolCallID, Data: d})
}

var _ ai.Approver = (*Engine)(nil)

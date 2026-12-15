package pi

// A fake `pi` for the tests: the test binary itself, run with FAKE_PI=1. It
// speaks pi's RPC by replaying the recorded fixtures in testdata (see
// docs/superpowers/notes/pi-rpc-shapes.md) and keeps session files the way pi
// does (header + entries with id/parentId), so History, Sessions and fork read
// what they would read from pi. It never calls a model.
//
// Env: FAKE_PI_DATA (testdata dir), FAKE_PI_LOG (append: argv, cwd, pid, every
// stdin record), FAKE_PI_START_FAIL=1 (exit at start with a model error).
//
// Work mode (an -e anoshell-approvals.ts that exists): it acts as our gate
// extension would — connects to ANOSHELL_AI_SOCK, says hello, lists
// /anoshell-approvals in get_commands — unless FAKE_PI_GATE_BROKEN=1 (the
// extension "fails to load": neither) or FAKE_PI_NO_HELLO=1 (listed, never
// connects). A prompt "<tool>: <arg>" (bash, read, write, edit, web) makes one
// tool call that goes through the gate; the fake never runs anything, it
// replies "allowed" or "blocked: <reason>" and logs {"gate": …}.

import (
	"ano/anod/internal/ai/sandbox"
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestMain(m *testing.M) {
	sandbox.MaybeExec() // the wall's helper in the wall tests
	if os.Getenv("FAKE_PI") == "1" {
		os.Exit(fakePi(os.Args[1:]))
	}
	if os.Getenv("AI_LIVE_PI") != "1" { // the cards' pi settings come from a scratch agent folder, never ~/.pi
		dir, _ := os.MkdirTemp("", "pi-agent-")
		os.Setenv("PI_CODING_AGENT_DIR", dir)
		code := m.Run()
		os.RemoveAll(dir)
		os.Exit(code)
	}
	os.Exit(m.Run())
}

type fake struct {
	data, dir, cwd string
	file           string           // current session file ("" until written)
	header         map[string]any   // current session header
	entries        []map[string]any // current session entries
	out            *json.Encoder
	omu            sync.Mutex
	log            *os.File
	abort          chan struct{}
	turn           chan struct{} // open while a prompt replays
	forks          int
	gate           *fakeGate // work mode: our extension's part
	gateFile       string
}

type fakeGate struct {
	mu      sync.Mutex
	conn    net.Conn
	n       int
	waiting map[string]chan [2]any // id → {allow bool, reason string}
	closed  chan struct{}
}

// connect plays the extension's session_start: connect and say hello.
func (g *fakeGate) connect(path string) {
	c, err := net.Dial("unix", path)
	if err != nil {
		close(g.closed)
		return
	}
	g.conn = c
	c.Write([]byte(`{"type":"hello","version":1}` + "\n"))
	go func() {
		sc := bufio.NewScanner(c)
		for sc.Scan() {
			var m struct {
				Type, ID, Reason string
				Allow            bool
			}
			if json.Unmarshal(sc.Bytes(), &m) == nil && m.Type == "decision" {
				g.mu.Lock()
				ch := g.waiting[m.ID]
				delete(g.waiting, m.ID)
				g.mu.Unlock()
				if ch != nil {
					ch <- [2]any{m.Allow, m.Reason}
				}
			}
		}
		close(g.closed)
	}()
}

// ask plays the extension's tool_call handler.
func (f *fake) ask(tool string, input map[string]any) (bool, string) {
	g := f.gate
	if g == nil || g.conn == nil {
		return false, "AnoShell's approvals aren't connected, so nothing runs"
	}
	g.mu.Lock()
	g.n++
	id := fmt.Sprint(g.n)
	ch := make(chan [2]any, 1)
	g.waiting[id] = ch
	g.mu.Unlock()
	b, _ := json.Marshal(map[string]any{"type": "tool_call", "id": id, "tool": tool, "input": input})
	g.conn.Write(append(b, '\n'))
	select {
	case d := <-ch:
		return d[0].(bool), d[1].(string)
	case <-f.abort:
		return false, "Stopped"
	case <-g.closed:
		return false, "AnoShell's approvals were disconnected, so nothing runs"
	}
}

// work replays one tool-calling turn for prompt "<tool>: <arg>".
func (f *fake) work(tool, arg string) {
	input := map[string]any{}
	switch tool {
	case "bash":
		input["command"] = arg
	case "read":
		input["path"] = arg
	case "write":
		input["path"], input["content"] = arg, "hello\n"
	case "edit":
		input["path"], input["edits"] = arg, []any{map[string]any{"oldText": "a", "newText": "b"}}
	case "web":
		tool, input["url"] = "web_fetch", arg
	}
	call := map[string]any{"type": "toolCall", "id": "call_1", "name": tool, "arguments": input}
	asst := func(content []any, stop string) map[string]any {
		return map[string]any{"role": "assistant", "content": content, "provider": "fake", "model": "m", "stopReason": stop,
			"usage": map[string]any{"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "totalTokens": 0}}
	}
	f.emit(map[string]any{"type": "message_start", "message": asst([]any{}, "pending")})
	f.emit(map[string]any{"type": "message_end", "message": asst([]any{call}, "toolUse")})
	f.emit(map[string]any{"type": "tool_execution_start", "toolCallId": "call_1", "toolName": tool, "args": input})
	allow, reason := f.ask(tool, input)
	f.logf(map[string]any{"gate": map[string]any{"tool": tool, "input": input, "allow": allow, "reason": reason}})
	out := reason
	if allow {
		out = "fake pi pretended to run it"
	}
	f.emit(map[string]any{"type": "tool_execution_end", "toolCallId": "call_1", "toolName": tool,
		"result": map[string]any{"content": []any{map[string]any{"type": "text", "text": out}}}, "isError": !allow})
	text, stop := "allowed", "stop"
	if !allow {
		text = "blocked: " + reason
	}
	if reason == "Stopped" {
		stop = "aborted"
	}
	f.emit(map[string]any{"type": "message_start", "message": asst([]any{}, "pending")})
	f.emit(map[string]any{"type": "message_update", "assistantMessageEvent": map[string]any{"type": "text_delta", "contentIndex": 0, "delta": text}})
	final := asst([]any{map[string]any{"type": "text", "text": text}}, stop)
	f.add(map[string]any{"type": "message", "message": final})
	f.save()
	f.emit(map[string]any{"type": "message_end", "message": final})
	f.emit(map[string]any{"type": "agent_settled", "aborted": stop == "aborted"})
}

func (f *fake) emit(v any) {
	f.omu.Lock()
	defer f.omu.Unlock()
	f.out.Encode(v)
}

func (f *fake) logf(v any) {
	if f.log != nil {
		b, _ := json.Marshal(v)
		f.log.Write(append(b, '\n'))
	}
}

func readJSONL(path string) []map[string]any {
	b, _ := os.ReadFile(path)
	var out []map[string]any
	for _, l := range strings.Split(string(b), "\n") {
		var m map[string]any
		if json.Unmarshal([]byte(l), &m) == nil {
			out = append(out, m)
		}
	}
	return out
}

func (f *fake) load(path string) {
	all := readJSONL(path)
	f.file, f.header, f.entries = path, all[0], all[1:]
}

func (f *fake) save() {
	if f.file == "" {
		f.file = filepath.Join(f.dir, fmt.Sprintf("%d_%s.jsonl", time.Now().UnixNano(), f.header["id"]))
	}
	var b strings.Builder
	for _, e := range append([]map[string]any{f.header}, f.entries...) {
		j, _ := json.Marshal(e)
		b.Write(append(j, '\n'))
	}
	os.WriteFile(f.file, []byte(b.String()), 0o600)
}

// path: the active branch (leaf = last entry).
func (f *fake) path() []map[string]any {
	byID := map[string]map[string]any{}
	for _, e := range f.entries {
		byID[e["id"].(string)] = e
	}
	var p []map[string]any
	if len(f.entries) == 0 {
		return nil
	}
	for e := f.entries[len(f.entries)-1]; e != nil; {
		p = append([]map[string]any{e}, p...)
		pid, _ := e["parentId"].(string)
		e = byID[pid]
	}
	return p
}

func (f *fake) add(e map[string]any) {
	var parent any
	if len(f.entries) > 0 {
		parent = f.entries[len(f.entries)-1]["id"]
	}
	e["id"], e["parentId"], e["timestamp"] = fmt.Sprintf("%08x", len(f.entries)+1+f.forks*1000), parent, time.Now().UTC().Format(time.RFC3339)
	f.entries = append(f.entries, e)
}

func (f *fake) newSession(id string, entries []map[string]any, parent string) {
	f.header = map[string]any{"type": "session", "version": 3, "id": id, "timestamp": time.Now().UTC().Format(time.RFC3339), "cwd": f.cwd}
	if parent != "" {
		f.header["parentSession"] = parent
	}
	f.file, f.entries = "", entries
}

func fakePi(args []string) int {
	f := &fake{data: os.Getenv("FAKE_PI_DATA"), out: json.NewEncoder(os.Stdout), abort: make(chan struct{}, 1)}
	f.cwd, _ = os.Getwd()
	if p := os.Getenv("FAKE_PI_LOG"); p != "" {
		f.log, _ = os.OpenFile(p, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	}
	f.logf(map[string]any{"argv": args, "cwd": f.cwd, "pid": os.Getpid(), "sock": os.Getenv("ANOSHELL_AI_SOCK")})
	for i, a := range args {
		if a == "-e" && i+1 < len(args) && filepath.Base(args[i+1]) == "anoshell-approvals.ts" {
			if _, err := os.Stat(args[i+1]); err == nil && os.Getenv("FAKE_PI_GATE_BROKEN") != "1" {
				f.gateFile = args[i+1]
			}
		}
	}
	arg := func(name string) string {
		for i, a := range args {
			if a == name && i+1 < len(args) {
				return args[i+1]
			}
		}
		return ""
	}
	has := func(name string) bool {
		for _, a := range args {
			if a == name {
				return true
			}
		}
		return false
	}
	if has("--list-models") {
		b, _ := os.ReadFile(filepath.Join(f.data, "models.txt"))
		os.Stdout.Write(b)
		return 0
	}
	if arg("--mode") != "rpc" {
		fmt.Fprintln(os.Stderr, "fake pi: rpc mode only")
		return 2
	}
	if os.Getenv("FAKE_PI_START_FAIL") == "1" {
		fmt.Fprintln(os.Stderr, `Error: Model "nope/none" not found (token=abc123secretvalue)`)
		return 1
	}
	f.dir = arg("--session-dir")
	switch {
	case arg("--fork") != "":
		src := readJSONL(arg("--fork"))
		f.newSession(arg("--session-id"), src[1:], arg("--fork"))
		f.save()
	case arg("--session") != "":
		f.load(arg("--session"))
	default:
		id := arg("--session-id")
		matches, _ := filepath.Glob(filepath.Join(f.dir, "*.jsonl"))
		for _, m := range matches {
			if h := readJSONL(m); len(h) > 0 && h[0]["id"] == id && h[0]["cwd"] == f.cwd {
				f.load(m)
			}
		}
		if f.header == nil {
			fmt.Fprintf(os.Stderr, "Warning: No project session found with id '%s'; creating a new session with that id.\n", id)
			f.newSession(id, nil, "")
		}
	}
	if f.gateFile != "" {
		f.gate = &fakeGate{waiting: map[string]chan [2]any{}, closed: make(chan struct{})}
		if p := os.Getenv("ANOSHELL_AI_SOCK"); p != "" && os.Getenv("FAKE_PI_NO_HELLO") != "1" {
			f.gate.connect(p)
		}
	}
	in := bufio.NewScanner(os.Stdin)
	in.Buffer(make([]byte, 1<<20), 1<<20)
	var wg sync.WaitGroup
	for in.Scan() {
		var c map[string]any
		if json.Unmarshal(in.Bytes(), &c) != nil {
			f.emit(map[string]any{"type": "response", "command": "parse", "success": false, "error": "Failed to parse command"})
			continue
		}
		f.logf(map[string]any{"in": c})
		id, typ := c["id"], c["type"]
		ok := func(data any) {
			r := map[string]any{"id": id, "type": "response", "command": typ, "success": true}
			if data != nil {
				r["data"] = data
			}
			f.emit(r)
		}
		switch typ {
		case "get_state":
			var st map[string]any
			b, _ := os.ReadFile(filepath.Join(f.data, "state.json"))
			json.Unmarshal(b, &st)
			st["sessionFile"], st["sessionId"] = f.file, f.header["id"]
			ok(st)
		case "prompt":
			msg, _ := c["message"].(string)
			if strings.HasPrefix(msg, "/") {
				ok(map[string]any{"disposition": "handled"})
				continue
			}
			if strings.Contains(msg, "crash") {
				ok(map[string]any{"disposition": "started"})
				fmt.Fprintln(os.Stderr, "fatal: request failed\nAuthorization: Bearer sk-live-SECRET1234567890")
				return 3
			}
			ok(map[string]any{"disposition": "started"})
			if tool, arg, isTool := strings.Cut(msg, ": "); isTool && slices.Contains([]string{"bash", "read", "write", "edit", "web"}, tool) {
				f.add(map[string]any{"type": "message", "message": map[string]any{"role": "user",
					"content": []any{map[string]any{"type": "text", "text": msg}}, "timestamp": time.Now().UnixMilli()}})
				f.turn = make(chan struct{})
				wg.Add(1)
				go func(done chan struct{}) {
					defer wg.Done()
					defer close(done)
					f.work(tool, arg)
				}(f.turn)
				continue
			}
			fixture := "hi.jsonl"
			if strings.Contains(msg, "slow") {
				fixture = "abort.jsonl"
			} else if strings.Contains(msg, "fail") {
				fixture = "error.jsonl"
			}
			f.add(map[string]any{"type": "message", "message": map[string]any{"role": "user",
				"content": []any{map[string]any{"type": "text", "text": msg}}, "timestamp": time.Now().UnixMilli()}})
			f.turn = make(chan struct{})
			wg.Add(1)
			go func(done chan struct{}) {
				defer wg.Done()
				defer close(done)
				f.replay(filepath.Join(f.data, fixture))
			}(f.turn)
		case "abort":
			if t := f.turn; t != nil {
				select {
				case f.abort <- struct{}{}:
				default:
				}
				<-t
				f.turn = nil
			}
			ok(nil)
		case "extension_ui_response":
		case "get_commands":
			cmds := []any{}
			if f.gateFile != "" {
				cmds = append(cmds, map[string]any{"name": "anoshell-approvals", "source": "extension",
					"sourceInfo": map[string]any{"path": f.gateFile, "source": "cli", "scope": "temporary", "origin": "top-level"}})
			}
			ok(map[string]any{"commands": cmds})
		case "get_fork_messages":
			var list []any
			for _, e := range f.path() {
				if m, _ := e["message"].(map[string]any); m != nil && m["role"] == "user" {
					text := m["content"].([]any)[0].(map[string]any)["text"]
					list = append(list, map[string]any{"entryId": e["id"], "text": text})
				}
			}
			ok(map[string]any{"messages": list})
		case "fork", "clone":
			p := f.path()
			cut := len(p)
			for i, e := range p {
				if typ == "fork" && e["id"] == c["entryId"] {
					cut = i
				}
			}
			all, _ := filepath.Glob(filepath.Join(f.dir, "*.jsonl"))
			f.forks = len(all) // ids unique across fake processes, as pi's are
			parent := f.file
			f.newSession(fmt.Sprintf("f0000000-0000-7000-8000-%012d", f.forks), append([]map[string]any{}, p[:cut]...), parent)
			f.save()
			if typ == "fork" {
				ok(map[string]any{"text": "the prompt", "cancelled": false})
			} else {
				ok(map[string]any{"cancelled": false})
			}
		default:
			f.emit(map[string]any{"id": id, "type": "response", "command": typ, "success": false, "error": "fake pi: unknown command"})
		}
	}
	wg.Wait()
	return 0
}

// replay writes a fixture's records; at {"#":"abort"} it waits for an abort
// (the tail is what pi sends once aborted). The assistant message is saved.
func (f *fake) replay(path string) {
	for _, r := range readJSONL(path) {
		if r["#"] == "abort" {
			select {
			case <-f.abort:
			case <-time.After(10 * time.Second):
			}
			continue
		}
		if r["type"] == "message_update" {
			time.Sleep(time.Millisecond)
		}
		if r["type"] == "message_end" {
			if m, _ := r["message"].(map[string]any); m["role"] == "assistant" {
				f.add(map[string]any{"type": "message", "message": m})
				f.save()
			}
		}
		f.emit(r)
	}
}

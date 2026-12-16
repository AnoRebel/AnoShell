// fakeagent is a scripted ACP v1 agent for the acp engine's tests and the
// AI rig (never a model, never runs anything itself: commands go through the
// client's terminal/create). JSON-RPC over stdio.
//
// Env: FAKE_ACP_LOG (append JSON lines: {"start":{argv,cwd,pid,secret}},
// {"in":<every message received>}), FAKE_ACP_DIR (its sessions: the prompts
// each one got), FAKE_ACP_LOAD=1 (advertise loadSession).
//
// A prompt (after a seeded transcript, the new message) picks what it does:
//
//	hi                 a thought, then "Hello there" in two chunks
//	perm: <cmd>        an execute tool call asking permission (all four option kinds); replies "outcome: <id|cancelled>"
//	perm-always: <cmd> the same, offering only allow_always and reject_once
//	perm-edit: <path>  an edit tool call with a one-file diff asking permission
//	read: <path>       fs/read_text_file → "read: <content>" or "error: <message>"
//	write: <path> <s>  fs/write_text_file → "wrote" or "error: <message>"
//	term: <cmd> [args] terminal/create (command + args), wait, output, release → "exit <code>: <output>"
//	termline: <line>   terminal/create with the whole line as the command, no args
//	termpreload: <so> <line>  termline with LD_PRELOAD=<so> in its env
//	readrange: <line> <limit> <path>  fs/read_text_file with line and limit (any integers)
//	termenv: <cmd>     terminal/create with env CI=1 and cwd /
//	termkill           terminal/create "sleep 30", kill, wait, release, then output → "killed <signal>; after release: <error>"
//	unknown            calls a method AnoShell doesn't have → "unknown: <error>"
//	huge               writes one 33 MB line (AnoShell must stop it)
//	deaf               ignores session/cancel and stops reading its stdin for 60 s
//	slow               "tick " every 50 ms for 10 s unless cancelled (stopReason cancelled)
//	plan               a plan update
//	crash              a line on stderr (with a fake token), exit 3
//	echo               the whole prompt it got
//	history            "history: <n>": prompts this session had before
//	anything else      "ok"
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

type msg struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id,omitempty"`
	Method  string          `json:"method,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
	Result  json.RawMessage `json:"result,omitempty"`
	Error   *struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

var deaf atomic.Bool

var (
	omu     sync.Mutex
	out     = json.NewEncoder(os.Stdout)
	lmu     sync.Mutex
	logf    *os.File
	pmu     sync.Mutex
	pending = map[string]chan msg{}
	nreq    int
	cmu     sync.Mutex
	cancel  = map[string]chan struct{}{} // session → closed on session/cancel
)

func send(m map[string]any) {
	m["jsonrpc"] = "2.0"
	omu.Lock()
	out.Encode(m)
	omu.Unlock()
}

func logj(v any) {
	if logf == nil {
		return
	}
	b, _ := json.Marshal(v)
	lmu.Lock()
	logf.Write(append(b, '\n'))
	lmu.Unlock()
}

// call asks the client something and waits for the answer.
func call(method string, params any) msg {
	pmu.Lock()
	nreq++
	id := fmt.Sprintf("\"s%d\"", nreq)
	ch := make(chan msg, 1)
	pending[id] = ch
	pmu.Unlock()
	send(map[string]any{"id": json.RawMessage(id), "method": method, "params": params})
	return <-ch
}

func update(sid string, u map[string]any) {
	send(map[string]any{"method": "session/update", "params": map[string]any{"sessionId": sid, "update": u}})
}

func chunk(sid, kind, text string) {
	update(sid, map[string]any{"sessionUpdate": kind, "content": map[string]any{"type": "text", "text": text}})
}

func sessFile(sid string) string { return filepath.Join(os.Getenv("FAKE_ACP_DIR"), sid+".json") }

func prompts(sid string) []string {
	var p []string
	if b, err := os.ReadFile(sessFile(sid)); err == nil {
		json.Unmarshal(b, &p)
	}
	return p
}

func main() {
	if p := os.Getenv("FAKE_ACP_LOG"); p != "" {
		logf, _ = os.OpenFile(p, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	}
	cwd, _ := os.Getwd()
	logj(map[string]any{"start": map[string]any{"argv": os.Args[1:], "cwd": cwd, "pid": os.Getpid(), "secret": os.Getenv("FAKE_SECRET")}})
	r := bufio.NewReaderSize(os.Stdin, 1<<20)
	n := 0
	for {
		line, err := r.ReadBytes('\n')
		if len(line) > 0 {
			var m msg
			if json.Unmarshal(line, &m) == nil {
				logj(map[string]any{"in": json.RawMessage(line)})
				handle(m, &n)
			}
		}
		if err != nil {
			return
		}
		for deaf.Load() {
			time.Sleep(time.Second)
		}
	}
}

func handle(m msg, n *int) {
	reply := func(res any) { send(map[string]any{"id": m.ID, "result": res}) }
	fail := func(text string) {
		send(map[string]any{"id": m.ID, "error": map[string]any{"code": -32000, "message": text}})
	}
	switch {
	case m.Method == "" && len(m.ID) > 0: // an answer from the client
		pmu.Lock()
		ch := pending[string(m.ID)]
		delete(pending, string(m.ID))
		pmu.Unlock()
		if ch != nil {
			ch <- m
		}
	case m.Method == "initialize":
		reply(map[string]any{"protocolVersion": 1, "agentInfo": map[string]any{"name": "fake", "version": "0"},
			"agentCapabilities": map[string]any{"loadSession": os.Getenv("FAKE_ACP_LOAD") == "1"}})
	case m.Method == "session/new":
		*n++
		sid := fmt.Sprintf("sess-%d-%d", os.Getpid(), *n)
		os.WriteFile(sessFile(sid), []byte("[]"), 0o600)
		reply(map[string]any{"sessionId": sid})
	case m.Method == "session/load":
		var p struct {
			SessionID string `json:"sessionId"`
		}
		json.Unmarshal(m.Params, &p)
		if os.Getenv("FAKE_ACP_LOAD") != "1" {
			fail("loadSession isn't supported")
			return
		}
		if _, err := os.Stat(sessFile(p.SessionID)); err != nil {
			fail("no such session")
			return
		}
		for _, q := range prompts(p.SessionID) {
			chunk(p.SessionID, "user_message_chunk", q)
			chunk(p.SessionID, "agent_message_chunk", "replayed")
		}
		reply(map[string]any{})
	case m.Method == "session/cancel":
		var p struct {
			SessionID string `json:"sessionId"`
		}
		json.Unmarshal(m.Params, &p)
		cmu.Lock()
		if c := cancel[p.SessionID]; c != nil {
			close(c)
			delete(cancel, p.SessionID)
		}
		cmu.Unlock()
	case m.Method == "session/prompt":
		go func() {
			var p struct {
				SessionID string `json:"sessionId"`
				Prompt    []struct {
					Text string `json:"text"`
				} `json:"prompt"`
			}
			json.Unmarshal(m.Params, &p)
			text := ""
			for _, b := range p.Prompt {
				text += b.Text
			}
			c := make(chan struct{})
			cmu.Lock()
			cancel[p.SessionID] = c
			cmu.Unlock()
			stop := prompt(p.SessionID, text, c)
			cmu.Lock()
			delete(cancel, p.SessionID)
			cmu.Unlock()
			reply(map[string]any{"stopReason": stop})
		}()
	case len(m.ID) > 0:
		send(map[string]any{"id": m.ID, "error": map[string]any{"code": -32601, "message": "method not found"}})
	}
}

func errText(m msg) string {
	if m.Error != nil {
		return "error: " + m.Error.Message
	}
	return ""
}

func prompt(sid, text string, cancelled chan struct{}) string {
	before := prompts(sid)
	b, _ := json.Marshal(append(before, text))
	os.WriteFile(sessFile(sid), b, 0o600)
	cmd := text
	if i := strings.LastIndex(text, "[End of the earlier conversation. The new message follows.]\n\n"); i >= 0 {
		cmd = text[i+len("[End of the earlier conversation. The new message follows.]\n\n"):]
	}
	say := func(s string) { chunk(sid, "agent_message_chunk", s) }
	verb, arg, _ := strings.Cut(cmd, ": ")
	switch verb {
	case "hi":
		chunk(sid, "agent_thought_chunk", "The user greets me.")
		say("Hello")
		say(" there")
	case "perm", "perm-always", "perm-edit":
		tc := map[string]any{"toolCallId": "c1", "title": "Run " + arg, "kind": "execute", "status": "pending", "rawInput": map[string]any{"command": arg}}
		if verb == "perm-edit" {
			tc = map[string]any{"toolCallId": "c1", "title": "Edit " + arg, "kind": "edit", "status": "pending",
				"content": []any{map[string]any{"type": "diff", "path": arg, "oldText": "old line", "newText": "new line"}}}
		}
		update(sid, map[string]any{"sessionUpdate": "tool_call", "toolCallId": "c1", "title": tc["title"], "kind": tc["kind"], "status": "pending", "rawInput": tc["rawInput"]})
		opts := []any{
			map[string]any{"optionId": "a1", "name": "Allow", "kind": "allow_once"},
			map[string]any{"optionId": "a2", "name": "Always", "kind": "allow_always"},
			map[string]any{"optionId": "r1", "name": "Reject", "kind": "reject_once"},
			map[string]any{"optionId": "r2", "name": "Never", "kind": "reject_always"},
		}
		if verb == "perm-always" {
			opts = []any{opts[1], opts[2]}
		}
		r := call("session/request_permission", map[string]any{"sessionId": sid, "toolCall": tc, "options": opts})
		var res struct {
			Outcome struct {
				Outcome  string `json:"outcome"`
				OptionID string `json:"optionId"`
			} `json:"outcome"`
		}
		json.Unmarshal(r.Result, &res)
		if res.Outcome.Outcome == "cancelled" {
			update(sid, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "c1", "status": "failed"})
			return "cancelled"
		}
		status := "failed"
		if strings.HasPrefix(res.Outcome.OptionID, "a") {
			status = "completed"
		}
		update(sid, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "c1", "status": status,
			"content": []any{map[string]any{"type": "content", "content": map[string]any{"type": "text", "text": "ran"}}}})
		say("outcome: " + res.Outcome.Outcome + " " + res.Outcome.OptionID)
	case "read":
		r := call("fs/read_text_file", map[string]any{"sessionId": sid, "path": arg})
		if e := errText(r); e != "" {
			say(e)
			break
		}
		var res struct {
			Content string `json:"content"`
		}
		json.Unmarshal(r.Result, &res)
		say("read: " + res.Content)
	case "write":
		path, content, _ := strings.Cut(arg, " ")
		r := call("fs/write_text_file", map[string]any{"sessionId": sid, "path": path, "content": content})
		if e := errText(r); e != "" {
			say(e)
			break
		}
		say("wrote")
	case "term", "termline", "termpreload":
		params := map[string]any{"sessionId": sid, "command": arg}
		if verb == "term" {
			w := strings.Fields(arg)
			params["command"], params["args"] = w[0], w[1:]
		}
		if verb == "termpreload" { // "<lib.so> <line>": the line with LD_PRELOAD set
			so, line, _ := strings.Cut(arg, " ")
			params["command"], params["env"] = line, []any{map[string]any{"name": "LD_PRELOAD", "value": so}}
		}
		r := call("terminal/create", params)
		if e := errText(r); e != "" {
			say(e)
			break
		}
		var tc struct {
			TerminalID string `json:"terminalId"`
		}
		json.Unmarshal(r.Result, &tc)
		w := call("terminal/wait_for_exit", map[string]any{"sessionId": sid, "terminalId": tc.TerminalID})
		var ex struct {
			ExitCode *int `json:"exitCode"`
		}
		json.Unmarshal(w.Result, &ex)
		o := call("terminal/output", map[string]any{"sessionId": sid, "terminalId": tc.TerminalID})
		var res struct {
			Output string `json:"output"`
		}
		json.Unmarshal(o.Result, &res)
		call("terminal/release", map[string]any{"sessionId": sid, "terminalId": tc.TerminalID})
		code := -1
		if ex.ExitCode != nil {
			code = *ex.ExitCode
		}
		say(fmt.Sprintf("exit %d: %s", code, res.Output))
	case "readrange":
		var line, limit int64
		var path string
		fmt.Sscanf(arg, "%d %d %s", &line, &limit, &path)
		r := call("fs/read_text_file", map[string]any{"sessionId": sid, "path": path, "line": line, "limit": limit})
		if e := errText(r); e != "" {
			say(e)
			break
		}
		var res struct {
			Content string `json:"content"`
		}
		json.Unmarshal(r.Result, &res)
		say("read: " + res.Content)
	case "termenv":
		r := call("terminal/create", map[string]any{"sessionId": sid, "command": arg, "cwd": "/",
			"env": []any{map[string]any{"name": "CI", "value": "1"}}})
		say("termenv: " + errText(r))
	case "termkill":
		r := call("terminal/create", map[string]any{"sessionId": sid, "command": "sleep", "args": []string{"30"}})
		if e := errText(r); e != "" {
			say(e)
			break
		}
		var tc struct {
			TerminalID string `json:"terminalId"`
		}
		json.Unmarshal(r.Result, &tc)
		id := map[string]any{"sessionId": sid, "terminalId": tc.TerminalID}
		call("terminal/kill", id)
		w := call("terminal/wait_for_exit", id)
		var ex struct {
			Signal *string `json:"signal"`
		}
		json.Unmarshal(w.Result, &ex)
		call("terminal/release", id)
		o := call("terminal/output", id)
		sig := "none"
		if ex.Signal != nil {
			sig = *ex.Signal
		}
		say("killed " + sig + "; after release: " + errText(o))
	case "unknown":
		say("unknown: " + errText(call("fake/nothing", map[string]any{})))
	case "huge":
		omu.Lock()
		os.Stdout.Write([]byte(`{"jsonrpc":"2.0","method":"session/update","params":{"x":"` + strings.Repeat("a", 33<<20) + `"}}` + "\n"))
		omu.Unlock()
		time.Sleep(5 * time.Second)
	case "deaf":
		deaf.Store(true)
		time.Sleep(60 * time.Second)
	case "slow":
		for i := 0; i < 200; i++ {
			select {
			case <-cancelled:
				return "cancelled"
			case <-time.After(50 * time.Millisecond):
			}
			say("tick ")
		}
	case "plan":
		update(sid, map[string]any{"sessionUpdate": "plan", "entries": []any{
			map[string]any{"content": "Look around", "priority": "high", "status": "completed"},
			map[string]any{"content": "Do the thing", "priority": "medium", "status": "pending"}}})
		say("planned")
	case "crash":
		fmt.Fprintln(os.Stderr, "boom: token=sk-abcdefghijklmnop")
		os.Exit(3)
	case "echo":
		say(text)
	case "history":
		say(fmt.Sprintf("history: %d", len(before)))
	default:
		say("ok")
	}
	return "end_turn"
}

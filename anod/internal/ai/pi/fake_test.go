package pi

// A fake `pi` for the tests: the test binary itself, run with FAKE_PI=1. It
// speaks pi's RPC by replaying the recorded fixtures in testdata (see
// docs/superpowers/notes/pi-rpc-shapes.md) and keeps session files the way pi
// does (header + entries with id/parentId), so History, Sessions and fork read
// what they would read from pi. It never calls a model.
//
// Env: FAKE_PI_DATA (testdata dir), FAKE_PI_LOG (append: argv, cwd, pid, every
// stdin record), FAKE_PI_START_FAIL=1 (exit at start with a model error).

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestMain(m *testing.M) {
	if os.Getenv("FAKE_PI") == "1" {
		os.Exit(fakePi(os.Args[1:]))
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
	f.logf(map[string]any{"argv": args, "cwd": f.cwd, "pid": os.Getpid()})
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

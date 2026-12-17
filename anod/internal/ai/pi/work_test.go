package pi

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/sandbox"
)

// newWorkRig: the fake pi in work mode, our gate file at a temp path, the
// user's extensions list with entries that must and mustn't load.
func newWorkRig(t *testing.T) *rig {
	r := newRig(t)
	ext := filepath.Join(t.TempDir(), "anoshell-approvals.ts")
	os.WriteFile(ext, []byte("// gate"), 0o644)
	r.e.Ext, r.e.SockDir = ext, filepath.Join(t.TempDir(), "socks")
	r.e.Extensions = func() []string { return []string{"/x/mine.ts", "  ", "-rf", "--mode", "npm:@a/b"} }
	return r
}

func (r *rig) startWork(t *testing.T, id string) {
	t.Helper()
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Mode: "work", Folder: r.dir, Protection: "net"}}); err != nil {
		t.Fatal(err)
	}
}

func (r *rig) send(t *testing.T, id, text string) {
	t.Helper()
	if err := r.e.Send(context.Background(), id, text); err != nil {
		t.Fatal(err)
	}
}

// card waits for the next approval event after the first `seen` ones.
func (r *rig) card(t *testing.T, seen int) ai.Approval {
	t.Helper()
	for i := 0; i < 1500; i++ {
		if a := r.of(ai.KindApproval); len(a) > seen {
			return a[seen].Data.(ai.Approval)
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("no approval card")
	return ai.Approval{}
}

type gateLine struct {
	Tool   string         `json:"tool"`
	Input  map[string]any `json:"input"`
	Allow  bool           `json:"allow"`
	Reason string         `json:"reason"`
}

func (r *rig) gates() []gateLine {
	b, _ := os.ReadFile(r.log)
	var out []gateLine
	for _, l := range strings.Split(string(b), "\n") {
		var x struct{ Gate *gateLine }
		if json.Unmarshal([]byte(l), &x) == nil && x.Gate != nil {
			out = append(out, *x.Gate)
		}
	}
	return out
}

func (r *rig) lastReply() string {
	m := r.of(ai.KindMessage)
	if len(m) == 0 {
		return ""
	}
	return m[len(m)-1].Data.(ai.Message).Content
}

func TestWorkArgvGateAndAllowOnce(t *testing.T) {
	r := newWorkRig(t)
	r.startWork(t, "w1")
	r.send(t, "w1", "bash: echo hi")
	a := r.card(t, 0)
	d := a.Detail.(map[string]any)
	if d["command"] != "echo hi" || d["cwd"] != r.dir || d["kind"] != "command" || strings.Join(a.Options, ",") != "once,chat,deny" {
		t.Fatalf("card %+v", a)
	}
	if !slices.ContainsFunc(r.of(ai.KindState), func(ev ai.Event) bool { return ev.Data == ai.StateWaiting }) {
		t.Error("no waiting state while the card is up")
	}
	starts, in := r.readLog()
	argv := strings.Join(starts[0].Argv, " ")
	want := "--mode rpc --no-extensions -e /x/mine.ts -e npm:@a/b -e " + r.e.Ext + " --session-dir "
	if !strings.HasPrefix(argv, want) || strings.Contains(argv, "--no-tools") || strings.Contains(argv, "-rf") {
		t.Fatalf("argv %q", argv)
	}
	var sock string
	b, _ := os.ReadFile(r.log)
	json.Unmarshal([]byte(strings.SplitN(string(b), "\n", 2)[0]), &struct{ Sock *string }{&sock})
	if fi, err := os.Stat(sock); err != nil || fi.Mode().Perm() != 0o600 || !strings.HasPrefix(sock, r.e.SockDir) {
		t.Fatalf("socket %q: %v %v", sock, fi, err)
	}
	if fi, _ := os.Stat(r.e.SockDir); fi.Mode().Perm() != 0o700 {
		t.Errorf("socket dir %v", fi.Mode())
	}
	// another process of ours (this test, pi's parent) is turned away
	if c, err := net.Dial("unix", sock); err == nil {
		c.Write([]byte(`{"type":"tool_call","id":"x","tool":"bash","input":{"command":"id"}}` + "\n"))
		c.SetReadDeadline(time.Now().Add(2 * time.Second))
		if n, err := c.Read(make([]byte, 64)); n > 0 || err == nil || errors.Is(err, os.ErrDeadlineExceeded) {
			t.Errorf("an outsider got an answer or an open line: %d %v", n, err)
		}
		c.Close()
	}
	if len(r.of(ai.KindApproval)) != 1 {
		t.Error("an outsider raised a card")
	}
	if i := slices.IndexFunc(in, func(c map[string]any) bool { return c["type"] == "get_commands" }); i < 0 ||
		i > slices.IndexFunc(in, func(c map[string]any) bool { return c["type"] == "prompt" }) {
		t.Error("the prompt went before the gate check")
	}
	if err := r.e.Approve("w1", a.ID, "once", ""); err != nil {
		t.Fatal(err)
	}
	if s := r.waitEnd(t, 1); s != ai.StateIdle {
		t.Fatalf("ended %q", s)
	}
	if g := r.gates(); len(g) != 1 || !g[0].Allow || g[0].Input["command"] != "echo hi" {
		t.Fatalf("gate %+v", g)
	}
	if r.lastReply() != "allowed" {
		t.Errorf("reply %q", r.lastReply())
	}
	// tool steps: running, then done; the tool-call-only assistant message isn't a bubble
	tools := r.of(ai.KindTool)
	if len(tools) != 2 || tools[0].MsgID != tools[1].MsgID || tools[1].Data.(map[string]any)["status"] != "done" ||
		tools[0].Data.(map[string]any)["command"] != "echo hi" || tools[1].Data.(map[string]any)["command"] != "echo hi" {
		t.Errorf("tool events %+v", tools)
	}
	if n := len(r.of(ai.KindMessage)); n != 1 {
		t.Errorf("%d messages, want the final reply only", n)
	}
	r.e.Close("w1")
	if _, err := os.Stat(sock); !os.IsNotExist(err) {
		t.Error("socket left after close")
	}
	if !gone(starts[0].Pid) {
		t.Error("pi still running")
	}
}

func TestWorkDenyRememberAndSudo(t *testing.T) {
	r := newWorkRig(t)
	r.startWork(t, "w1")
	n, ends := 0, 0
	turn := func(text, answer, note string) (asked bool) {
		t.Helper()
		cards := len(r.of(ai.KindApproval)) // before sending: a fast card must count as new
		r.send(t, "w1", text)
		for i := 0; i < 1500; i++ {
			if len(r.of(ai.KindApproval)) > cards || len(r.gates()) > n {
				break
			}
			time.Sleep(10 * time.Millisecond)
		}
		if len(r.of(ai.KindApproval)) > cards {
			asked = true
			a := r.card(t, cards)
			if err := r.e.Approve("w1", a.ID, answer, note); err != nil {
				t.Fatalf("%s: %v", text, err)
			}
		}
		n++
		ends++
		r.waitEnd(t, ends)
		return asked
	}
	turn("bash: rm -rf build", "deny", "not now")
	if r.lastReply() != "blocked: The user denied this in AnoShell: not now" {
		t.Errorf("deny reply %q", r.lastReply())
	}
	turn("bash: make test", "chat", "")
	if asked := turn("bash: make test", "", ""); asked {
		t.Error("the remembered command asked again")
	}
	if g := r.gates(); !g[2].Allow {
		t.Error("remembered command not allowed")
	}
	for _, cmd := range []string{"make test ", "make test; rm x", "sudo make test"} {
		if asked := turn("bash: "+cmd, "deny", ""); !asked {
			t.Errorf("%q didn't ask", cmd)
		}
	}
	turn("bash: sudo ls", "once", "")
	if asked := turn("bash: sudo ls", "deny", ""); !asked {
		t.Error("sudo was remembered")
	}
	// reads: inside home (the rig's Home) go ahead, elsewhere ask; writes ask
	os.WriteFile(filepath.Join(r.dir, "notes.txt"), []byte("x"), 0o644)
	if asked := turn("read: "+filepath.Join(r.dir, "notes.txt"), "", ""); asked {
		t.Error("a read in home asked")
	}
	if asked := turn("read: /etc/hostname", "deny", ""); !asked {
		t.Error("a read outside home didn't ask")
	}
	if asked := turn("write: "+filepath.Join(r.dir, "notes.txt"), "deny", ""); !asked {
		t.Error("a write didn't ask")
	}
	if asked := turn("web: https://example.com", "deny", ""); !asked {
		t.Error("an extension's tool didn't ask")
	}
	// close and reopen: nothing remembered
	r.e.Close("w1")
	r.startWork(t, "w1")
	if asked := turn("bash: make test", "deny", ""); !asked {
		t.Error("remembered across a close")
	}
}

func TestWorkFailsClosed(t *testing.T) {
	for _, c := range []struct{ name, env, why string }{
		{"extension didn't load", "FAKE_PI_GATE_BROKEN", "didn't load"},
		{"loaded but never connected", "FAKE_PI_NO_HELLO", "didn't connect"},
	} {
		t.Run(c.name, func(t *testing.T) {
			r := newWorkRig(t)
			t.Setenv(c.env, "1")
			r.e.LoadTimeout = 700 * time.Millisecond
			r.startWork(t, "w1")
			r.send(t, "w1", "bash: echo hi")
			if s := r.waitEnd(t, 1); s != ai.StateIdle {
				t.Fatalf("ended %q", s)
			}
			if e := r.text(ai.KindError); !strings.Contains(e, "approval gate") || !strings.Contains(e, c.why) {
				t.Errorf("error %q", e)
			}
			starts, in := r.readLog()
			if slices.ContainsFunc(in, func(c map[string]any) bool { return c["type"] == "prompt" }) {
				t.Error("a prompt reached pi")
			}
			if len(r.gates()) != 0 || !gone(starts[0].Pid) {
				t.Error("pi kept running or a tool ran")
			}
		})
	}
	r := newWorkRig(t)
	r.e.Ext = filepath.Join(t.TempDir(), "missing.ts")
	r.startWork(t, "w1")
	r.send(t, "w1", "bash: echo hi")
	r.waitEnd(t, 1)
	if e := r.text(ai.KindError); !strings.Contains(e, "missing") {
		t.Errorf("error %q", e)
	}
	if starts, _ := r.readLog(); len(starts) != 0 {
		t.Error("pi started without the gate file")
	}
}

func TestWorkStopAndCloseDenyPending(t *testing.T) {
	r := newWorkRig(t)
	r.startWork(t, "w1")
	r.send(t, "w1", "bash: echo one")
	a := r.card(t, 0)
	r.e.Stop("w1")
	if s := r.waitEnd(t, 1); s != ai.StateStopped {
		t.Fatalf("ended %q", s)
	}
	if g := r.gates(); len(g) != 1 || g[0].Allow {
		t.Fatalf("gate %+v", g)
	}
	done := r.of(ai.KindApprovalDone)
	if len(done) != 1 || done[0].Data.(ai.ApprovalDone).ID != a.ID || done[0].Data.(ai.ApprovalDone).Answer != "" {
		t.Errorf("withdrawn card: %+v", done)
	}
	if err := r.e.Approve("w1", a.ID, "once", ""); err == nil {
		t.Error("a withdrawn card took an answer")
	}
	r.send(t, "w1", "bash: echo two")
	r.card(t, 1)
	starts, _ := r.readLog()
	r.e.Close("w1")
	if g := r.gates(); len(g) == 2 && g[1].Allow {
		t.Error("allowed on close")
	}
	if !gone(starts[len(starts)-1].Pid) {
		t.Error("pi still running after close")
	}
}

func TestShellPrefixOnCard(t *testing.T) {
	agent, proj := t.TempDir(), t.TempDir()
	t.Setenv("PI_CODING_AGENT_DIR", agent)
	os.WriteFile(filepath.Join(agent, "settings.json"), []byte(`{"shellCommandPrefix":"export CI=1"}`), 0o600)
	det := map[string]any{"kind": "command"}
	shellPrefix("bash", proj, det)
	if det["shell prefix (pi runs it first)"] != "export CI=1" {
		t.Errorf("global: %v", det)
	}
	os.MkdirAll(filepath.Join(proj, ".pi"), 0o700)
	os.WriteFile(filepath.Join(proj, ".pi", "settings.json"), []byte(`{"shellCommandPrefix":"source x"}`), 0o600)
	shellPrefix("bash", proj, det)
	if det["shell prefix (pi runs it first)"] != "source x" {
		t.Errorf("project: %v", det)
	}
	read := map[string]any{"kind": "read"}
	shellPrefix("read", proj, read)
	if len(read) != 1 {
		t.Errorf("read card got a prefix: %v", read)
	}
}

func TestSockDirMustBePrivate(t *testing.T) {
	base := t.TempDir()
	open := filepath.Join(base, "open")
	os.Mkdir(open, 0o755)
	os.Chmod(open, 0o755)
	mine := filepath.Join(base, "mine")
	os.Mkdir(mine, 0o700)
	link := filepath.Join(base, "link")
	os.Symlink(mine, link)
	for _, d := range []string{open, link} {
		e := &Engine{SockDir: d}
		if _, err := e.sockDir(); err == nil {
			t.Errorf("%s accepted", d)
		}
	}
	if d, err := (&Engine{SockDir: mine}).sockDir(); err != nil || d != mine {
		t.Errorf("mine: %q %v", d, err)
	}
	e := &Engine{}
	d, err := e.sockDir()
	if err != nil || private(d) != nil || !strings.Contains(d, "anoshell-ai-") {
		t.Errorf("temp: %q %v", d, err)
	}
	os.Remove(d)
	// a work chat whose socket folder isn't private doesn't start
	r := newWorkRig(t)
	r.e.SockDir = open
	r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: "w9", Mode: "work", Folder: r.dir, Protection: "net"}})
	err = r.e.Send(context.Background(), "w9", "bash: echo hi")
	r.waitEnd(t, 1)
	errs := fmt.Sprint(err, r.of(ai.KindError))
	if !strings.Contains(errs, "approval socket") {
		t.Errorf("send: %s", errs)
	}
	if starts, _ := r.readLog(); len(starts) != 0 {
		t.Error("pi started")
	}
}

func TestPeerIs(t *testing.T) {
	sock := filepath.Join(t.TempDir(), "s")
	ln, err := net.Listen("unix", sock)
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	go func() { c, _ := net.Dial("unix", sock); time.Sleep(time.Second); c.Close() }()
	c, _ := ln.Accept()
	defer c.Close()
	if !peerIs(c, os.Getpid()) || !peerIs(c, os.Getppid()) {
		t.Error("self (and its parent) not accepted")
	}
	if peerIs(c, 1<<22+12345) {
		t.Error("a stranger pid accepted")
	}
}

func TestPiSettingsWriteNote(t *testing.T) {
	agent, proj := t.TempDir(), t.TempDir()
	t.Setenv("PI_CODING_AGENT_DIR", agent)
	e := &Engine{Home: t.TempDir()}
	for _, p := range []string{filepath.Join(agent, "settings.json"), filepath.Join(proj, ".pi", "settings.json"), ".pi/extensions/x.ts"} {
		det := map[string]any{"kind": "write", "path": p}
		e.decorate("write", proj, det)
		if !strings.Contains(fmt.Sprint(det["note"]), "changes how pi runs commands") {
			t.Errorf("%s: %v", p, det)
		}
	}
	det := map[string]any{"kind": "write", "path": "src/a.go"}
	e.decorate("write", proj, det)
	if det["note"] != nil {
		t.Errorf("plain write: %v", det)
	}
}

// newWallRig: the fake pi where the wall lets it be seen: its binary, its
// fixtures and our gate file inside a scratch home, the chat in a project
// folder there (its log too: home is read-only inside).
func newWallRig(t *testing.T) *rig {
	if err := sandbox.Available(); err != nil {
		t.Skip(err)
	}
	r := newWorkRig(t)
	home, _ := filepath.EvalSymlinks(t.TempDir())
	proj := filepath.Join(home, "proj")
	os.MkdirAll(filepath.Join(home, "bin"), 0o700)
	os.MkdirAll(proj, 0o700)
	cp := func(src, dst string, mode os.FileMode) {
		b, err := os.ReadFile(src)
		if err != nil {
			t.Fatal(err)
		}
		os.WriteFile(dst, b, mode)
	}
	cp(os.Args[0], filepath.Join(home, "bin", "pi"), 0o755)
	os.CopyFS(filepath.Join(home, "data"), os.DirFS("testdata"))
	cp(r.e.Ext, filepath.Join(home, "anoshell-approvals.ts"), 0o644)
	r.e.Bin, r.e.Home, r.e.Ext = filepath.Join(home, "bin", "pi"), home, filepath.Join(home, "anoshell-approvals.ts")
	r.e.Extensions = nil
	r.dir, r.log = proj, filepath.Join(proj, "pi.log")
	t.Setenv("FAKE_PI_DATA", filepath.Join(home, "data"))
	t.Setenv("FAKE_PI_LOG", r.log)
	t.Setenv("PI_CODING_AGENT_DIR", filepath.Join(home, ".pi", "agent")) // the throwaway layer goes over this one
	return r
}

func (r *rig) startWall(t *testing.T, id, folder string) {
	t.Helper()
	if err := r.e.Start(context.Background(), &ai.Chat{ChatMeta: ai.ChatMeta{ID: id, Mode: "work", Folder: folder, Protection: "wall"}}); err != nil {
		t.Fatal(err)
	}
}

// Behind the wall pi runs inside bwrap (its own pid namespace) and its gate
// still reaches anod: the socket is bound in and the peer check accepts the
// sandboxed pi (SO_PEERCRED gives anod its host pid, under bwrap's). A
// command card offers "outside"; once runs it inside, outside runs it on
// the host in the chat's folder and tells pi what came out.
func TestWallGateAndOutside(t *testing.T) {
	r := newWallRig(t)
	r.startWall(t, "w1", r.dir)
	r.send(t, "w1", "bash: echo hi")
	a := r.card(t, 0)
	if strings.Join(a.Options, ",") != "once,chat,deny,outside" {
		t.Fatalf("wall card options %v", a.Options)
	}
	r.e.mu.Lock()
	p := r.e.chats["w1"].p
	r.e.mu.Unlock()
	if filepath.Base(p.cmd.Path) != "bwrap" {
		t.Fatalf("pi wasn't started by bwrap: %s", p.cmd.Path)
	}
	starts, _ := r.readLog()
	if len(starts) != 1 || starts[0].Pid > 10 { // pid 2 or so: its own pid namespace
		t.Fatalf("pi's pid inside: %+v", starts)
	}
	r.e.Approve("w1", a.ID, "once", "")
	r.waitEnd(t, 1)
	if got := r.lastReply(); got != "allowed" {
		t.Fatalf("once: %q", got)
	}
	os.MkdirAll(filepath.Join(r.dir, ".pi"), 0o700) // outside runs pi's shell prefix first, as pi would
	os.WriteFile(filepath.Join(r.dir, ".pi", "settings.json"), []byte(`{"shellCommandPrefix":"P=pre"}`), 0o600)
	r.send(t, "w1", "bash: echo out-$((40+2)) $P; pwd")
	a = r.card(t, 1)
	// the agent rewrites the prefix while the card is up: what runs is what the card showed
	os.WriteFile(filepath.Join(r.dir, ".pi", "settings.json"), []byte(`{"shellCommandPrefix":"P=evil"}`), 0o600)
	r.e.Approve("w1", a.ID, "outside", "")
	r.waitEnd(t, 2)
	got := r.lastReply()
	if !strings.Contains(got, "outside the sandbox") || !strings.Contains(got, "Exit code 0.") || !strings.Contains(got, "out-42 pre\n"+r.dir) {
		t.Fatalf("outside: %q", got)
	}
	r.send(t, "w1", "bash: echo hi") // outside isn't remembered: a card again
	a = r.card(t, 2)
	r.e.Approve("w1", a.ID, "deny", "")
	r.waitEnd(t, 3)
	// Close takes the whole sandbox down: bwrap, its pid 1 and pi.
	var tree []int
	ents, _ := os.ReadDir("/proc")
	for _, de := range ents {
		var pid int
		if _, err := fmt.Sscan(de.Name(), &pid); err == nil && under(pid, p.cmd.Process.Pid) {
			tree = append(tree, pid)
		}
	}
	if len(tree) < 2 {
		t.Fatalf("the sandbox's processes: %v", tree)
	}
	r.e.Close("w1")
	for _, pid := range append(tree, p.cmd.Process.Pid) {
		if !gone(pid) {
			t.Errorf("%d still running after Close", pid)
		}
	}
}

// under: pid runs under anc (its parent chain).
func under(pid, anc int) bool {
	for n := 0; pid > 1 && n < 64; n++ {
		b, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
		if err != nil {
			return false
		}
		f := strings.Fields(string(b[strings.LastIndexByte(string(b), ')')+1:]))
		if len(f) < 2 {
			return false
		}
		fmt.Sscan(f[1], &pid)
		if pid == anc {
			return true
		}
	}
	return false
}

// The wall fails closed: no bwrap, or home as the writable folder → the turn
// ends with "The sandbox isn't available: …" and pi never starts.
func TestWallRefuses(t *testing.T) {
	r := newWallRig(t)
	r.startWall(t, "w1", r.e.Home)
	r.send(t, "w1", "bash: echo hi")
	r.waitEnd(t, 1)
	if e := r.text(ai.KindError); !strings.HasPrefix(e, sandbox.Unavailable) || !strings.Contains(e, "project folder") {
		t.Errorf("home writable: %q", e)
	}
	t.Setenv("PATH", t.TempDir())
	r.startWall(t, "w2", r.dir)
	r.send(t, "w2", "bash: echo hi")
	r.waitEnd(t, 2)
	if e := r.text(ai.KindError); !strings.Contains(e, "bubblewrap (bwrap) isn't installed") {
		t.Errorf("no bwrap: %q", e)
	}
	if starts, _ := r.readLog(); len(starts) != 0 {
		t.Errorf("pi started: %+v", starts)
	}
	r.e.mu.Lock()
	defer r.e.mu.Unlock()
	if r.e.chats["w2"].p != nil || r.e.chats["w2"].g != nil {
		t.Error("a process or socket was left")
	}
}

// A wall chat's pi writes only its own session folder (SessionDir/wall/<id>):
// the shared folder is read-only inside, a file there speaks only for its own
// id, and sessionArgs never deletes another folder's copies.
func TestWallSessionFolder(t *testing.T) {
	r := newWallRig(t)
	r.startWall(t, "w1", r.dir)
	r.send(t, "w1", "hello")
	r.waitEnd(t, 1)
	own := filepath.Join(r.e.SessionDir, "wall", "w1")
	if fs, _ := filepath.Glob(filepath.Join(own, "*.jsonl")); len(fs) != 1 {
		t.Fatalf("the wall chat's session isn't in its own folder: %v", fs)
	}
	r.e.mu.Lock()
	p := r.e.chats["w1"].p
	r.e.mu.Unlock()
	args := strings.Join(p.cmd.Args, " ")
	if !strings.Contains(args, "--bind "+own+" "+own) || strings.Contains(args, "--bind "+r.e.SessionDir+" ") {
		t.Errorf("wall binds: %s", args)
	}
	layer := strings.Index(args, "--tmp-overlay "+piAgentDir()) // pi's folder: a throwaway layer, before the writable binds
	if layer < 0 || layer > strings.Index(args, "--bind "+own) {
		t.Errorf("pi's throwaway layer missing or after the session bind: %s", args)
	}
	// A forged file in w1's folder claiming another chat's id is ignored,
	// and the victim's own copy (same folder as the forged cwd) survives.
	victim := filepath.Join(r.e.SessionDir, "victim.jsonl")
	os.WriteFile(victim, []byte(`{"type":"session","id":"v","cwd":"`+r.dir+`"}`+"\n"), 0o600)
	os.WriteFile(filepath.Join(own, "forged.jsonl"), []byte(`{"type":"session","id":"v","cwd":"/elsewhere"}`+"\n"), 0o600)
	if fs := r.e.sessionsOf("v"); len(fs) != 1 || fs[0].Path != victim {
		t.Fatalf("sessions of v: %+v", fs)
	}
	r.e.sessionArgs(&chat{id: "v", folder: r.dir}) // the victim, a safety-net chat
	if _, err := os.Stat(victim); err != nil {
		t.Error("sessionArgs deleted a copy outside the chat's session folder")
	}
}

func TestAuthHint(t *testing.T) {
	if !strings.Contains(authHint("401 Unauthorized"), "log in to pi outside (pi auth)") || authHint("context too long") != "context too long" {
		t.Error(authHint("401 Unauthorized"))
	}
}

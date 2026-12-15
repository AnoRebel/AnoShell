package acp

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"sync"
	"syscall"
	"time"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/sandbox"
)

// rpcError is a JSON-RPC 2.0 error object.
type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

func (e *rpcError) Error() string { return e.Message }

// wire is one JSON-RPC 2.0 message (request, notification or response).
type wire struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id,omitempty"`
	Method  string          `json:"method,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
	Result  json.RawMessage `json:"result,omitempty"`
	Error   *rpcError       `json:"error,omitempty"`
}

var errStopped = errors.New("the agent stopped")

// maxLine: a message longer than this ends the agent (a runaway line must not
// eat memory).
const maxLine = 32 << 20

// conn is one ACP agent process: newline-delimited JSON-RPC on stdin/stdout,
// stderr kept in a bounded tail for error text. It runs in its own process
// group; kill takes the whole group down and waits for it (no zombie).
type conn struct {
	cmd     *exec.Cmd
	stdin   io.WriteCloser
	stdout  io.Closer  // closed on kill: a setsid'd descendant may hold the pipe open
	wmu     sync.Mutex // one message at a time on stdin
	sigMu   sync.Mutex
	reaped  bool
	mu      sync.Mutex
	next    int64
	pending map[int64]chan wire
	killed  bool
	broken  string        // why AnoShell ended it (a bad message), shown instead of its stderr
	slots   chan struct{} // bounds the agent's requests running at once
	stderr  *tail
	done    chan struct{} // closed once the process has been waited for
	err     error
}

// handlers: notifications arrive in order on the reader goroutine; each
// request from the agent runs in its own goroutine (a permission waits for
// the user) and its result or error is sent back.
type handlers struct {
	notify  func(c *conn, method string, params json.RawMessage)
	request func(c *conn, method string, params json.RawMessage) (any, error)
	exit    func(c *conn)
}

// start runs argv in dir (argv only, never a shell). ctx ending (anod
// shutting down) kills it.
func start(ctx context.Context, argv []string, dir string, env []string, h handlers) (*conn, error) {
	cmd := exec.Command(argv[0], argv[1:]...)
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), env...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGTERM}
	cmd.WaitDelay = 2 * time.Second // a descendant holding stderr can't stall Wait
	c := &conn{cmd: cmd, pending: map[int64]chan wire{}, stderr: &tail{max: 8 << 10}, done: make(chan struct{}),
		slots: make(chan struct{}, maxRequests)}
	cmd.Stderr = c.stderr
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	c.stdin = stdin
	c.stdout = stdout
	go func() {
		r := bufio.NewReaderSize(stdout, 64<<10)
		for {
			line, err := readLine(r)
			if len(line) > 0 && !c.safely(func() { c.dispatch(line, h) }) {
				break
			}
			if errors.Is(err, errTooLong) {
				c.setBroken("sent a message over 32 MB")
			}
			if err != nil {
				break
			}
		}
		c.signal(syscall.SIGKILL) // stdout gone (or a runaway line): nothing more to read
		c.sigMu.Lock()
		c.reaped = true
		c.sigMu.Unlock()
		c.err = cmd.Wait()
		c.mu.Lock()
		pend := c.pending
		c.pending = map[int64]chan wire{}
		c.mu.Unlock()
		for _, ch := range pend {
			close(ch)
		}
		close(c.done)
		h.exit(c)
	}()
	go func() {
		select {
		case <-ctx.Done():
			c.kill()
		case <-c.done:
		}
	}()
	return c, nil
}

// maxRequests: the agent's requests handled at once; more are refused.
const maxRequests = 8

var errTooLong = errors.New("message too long")

// safely runs f; a panic (agent input AnoShell didn't expect) marks the
// agent broken instead of taking anod down. false: it panicked.
func (c *conn) safely(f func()) (ok bool) {
	defer func() {
		if r := recover(); r != nil {
			c.setBroken(fmt.Sprintf("sent something AnoShell couldn't handle (%v)", r))
			ok = false
		}
	}()
	f()
	return true
}

func (c *conn) setBroken(why string) {
	c.mu.Lock()
	if c.broken == "" {
		c.broken = why
	}
	c.mu.Unlock()
}

func (c *conn) brokenText() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.broken
}

func readLine(r *bufio.Reader) ([]byte, error) {
	var buf []byte
	for {
		chunk, err := r.ReadSlice('\n')
		if len(buf)+len(chunk) > maxLine {
			return nil, errTooLong
		}
		buf = append(buf, chunk...)
		if err == bufio.ErrBufferFull {
			continue
		}
		return []byte(strings.TrimRight(string(buf), "\r\n")), err
	}
}

func (c *conn) dispatch(line []byte, h handlers) {
	var m wire
	if json.Unmarshal(line, &m) != nil {
		return // not JSON-RPC (an agent's stray log line): ignored
	}
	switch {
	case m.Method != "" && len(m.ID) > 0:
		select {
		case c.slots <- struct{}{}:
		default:
			c.write(wire{ID: m.ID, Error: &rpcError{Code: -32000, Message: "too many requests at once"}})
			return
		}
		go func() {
			defer func() { <-c.slots }()
			var res any
			var err error
			func() {
				defer func() { // never let a request take anod down
					if r := recover(); r != nil {
						err = &rpcError{Code: -32603, Message: "internal error"}
					}
				}()
				res, err = h.request(c, m.Method, m.Params)
			}()
			out := wire{JSONRPC: "2.0", ID: m.ID}
			if err != nil {
				var re *rpcError
				if !errors.As(err, &re) {
					re = &rpcError{Code: -32603, Message: err.Error()}
				}
				out.Error = re
			} else {
				b, _ := json.Marshal(res)
				out.Result = b
			}
			c.write(out)
		}()
	case m.Method != "":
		h.notify(c, m.Method, m.Params)
	default:
		var id int64
		if json.Unmarshal(m.ID, &id) != nil {
			return
		}
		c.mu.Lock()
		ch := c.pending[id]
		delete(c.pending, id)
		c.mu.Unlock()
		if ch != nil {
			ch <- m
		}
	}
}

func (c *conn) write(m wire) error {
	m.JSONRPC = "2.0"
	b, err := json.Marshal(m)
	if err != nil {
		return err
	}
	c.wmu.Lock()
	defer c.wmu.Unlock()
	_, err = c.stdin.Write(append(b, '\n'))
	return err
}

// call sends a request and waits for its result; ctx ending gives up
// waiting (the agent may still answer later: dropped).
func (c *conn) call(ctx context.Context, method string, params any) (json.RawMessage, error) {
	c.mu.Lock()
	select {
	case <-c.done:
		c.mu.Unlock()
		return nil, errStopped
	default:
	}
	c.next++
	id := c.next
	ch := make(chan wire, 1)
	c.pending[id] = ch
	c.mu.Unlock()
	p, _ := json.Marshal(params)
	idb, _ := json.Marshal(id)
	if err := c.write(wire{ID: idb, Method: method, Params: p}); err != nil {
		c.mu.Lock()
		delete(c.pending, id)
		c.mu.Unlock()
		return nil, errStopped
	}
	select {
	case m, ok := <-ch:
		if !ok {
			return nil, errStopped
		}
		if m.Error != nil {
			return nil, m.Error
		}
		return m.Result, nil
	case <-ctx.Done():
		c.mu.Lock()
		delete(c.pending, id)
		c.mu.Unlock()
		return nil, ctx.Err()
	}
}

func (c *conn) notify(method string, params any) error {
	p, _ := json.Marshal(params)
	return c.write(wire{Method: method, Params: p})
}

func (c *conn) signal(sig syscall.Signal) {
	c.sigMu.Lock()
	defer c.sigMu.Unlock()
	if c.cmd.Process != nil && !c.reaped {
		syscall.Kill(-c.cmd.Process.Pid, sig) // the group: the agent and anything it started
	}
}

// kill ends the agent: stdin closed and SIGTERM to its group, SIGKILL after
// 3 s; returns once it has been waited for.
func (c *conn) kill() {
	select {
	case <-c.done:
		return
	default:
	}
	c.mu.Lock()
	c.killed = true
	c.mu.Unlock()
	c.stdin.Close()
	c.signal(syscall.SIGTERM)
	select {
	case <-c.done:
		return
	case <-time.After(3 * time.Second):
	}
	c.signal(syscall.SIGKILL)
	select {
	case <-c.done:
		return
	case <-time.After(2 * time.Second):
	}
	c.stdout.Close() // unblock the reader even if a descendant kept stdout open
	<-c.done
}

func (c *conn) wasKilled() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.killed
}

// exitText says why the agent ended: its last stderr lines (credentials
// scrubbed) or the exit status.
func (c *conn) exitText(name string) string {
	<-c.done
	if b := c.brokenText(); b != "" {
		return fmt.Sprintf("%s %s, so AnoShell stopped it", name, b)
	}
	if s := strings.TrimSpace(c.stderr.String()); s != "" {
		lines := strings.Split(s, "\n")
		if len(lines) > 6 {
			lines = lines[len(lines)-6:]
		}
		return sandbox.Hint(fmt.Sprintf("%s stopped: %s", name, ai.Scrub(strings.Join(lines, "\n"))))
	}
	if c.err != nil {
		return fmt.Sprintf("%s stopped (%v)", name, c.err)
	}
	return name + " stopped"
}

// tail keeps the last max bytes written.
type tail struct {
	mu  sync.Mutex
	max int
	b   []byte
}

func (t *tail) Write(p []byte) (int, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.b = append(t.b, p...)
	if len(t.b) > t.max {
		t.b = append([]byte(nil), t.b[len(t.b)-t.max:]...)
	}
	return len(p), nil
}

func (t *tail) String() string {
	t.mu.Lock()
	defer t.mu.Unlock()
	return string(t.b)
}

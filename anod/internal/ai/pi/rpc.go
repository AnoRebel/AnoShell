package pi

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"regexp"
	"slices"
	"strings"
	"sync"
	"syscall"
	"time"
)

// proc is one `pi --mode rpc` process: JSONL commands on stdin, responses and
// events on stdout (split on LF only), stderr kept in a bounded tail for error
// text. It runs in its own process group; kill takes the whole group down and
// waits for it (no zombie).
type proc struct {
	cmd     *exec.Cmd
	stdin   io.WriteCloser
	wmu     sync.Mutex // one record at a time on stdin
	sigMu   sync.Mutex // signal vs reap
	reaped  bool       // waited for (or about to be): its pid is no longer ours
	mu      sync.Mutex
	pending map[string]func(response)
	n       int
	killed  bool
	stderr  *tail
	done    chan struct{} // closed once the process has been waited for
	err     error         // its exit error (after done)
}

type response struct {
	ID      string          `json:"id"`
	Command string          `json:"command"`
	Success bool            `json:"success"`
	Error   string          `json:"error"`
	Data    json.RawMessage `json:"data"`
}

// maxLine: a record longer than this ends the process (pi's own lines are far
// smaller; a runaway line must not eat memory).
const maxLine = 32 << 20

// spawn starts bin with args in dir. onEvent gets every stdout record that
// isn't a response (in order, on the reader goroutine); onExit runs once after
// the process is gone. ctx ending (anod shutting down) kills it.
func spawn(ctx context.Context, bin string, args []string, dir string, env []string,
	onEvent func(p *proc, typ string, line []byte), onExit func(p *proc)) (*proc, error) {
	cmd := exec.Command(bin, args...) // argv only, never a shell string
	cmd.Dir = dir
	if env != nil {
		cmd.Env = append(os.Environ(), env...)
	}
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGTERM}
	p := &proc{cmd: cmd, pending: map[string]func(response){}, stderr: &tail{max: 8 << 10}, done: make(chan struct{})}
	cmd.Stderr = p.stderr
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
	p.stdin = stdin
	go func() {
		r := bufio.NewReaderSize(stdout, 64<<10)
		for {
			line, err := readLine(r)
			if len(line) > 0 {
				p.dispatch(line, onEvent)
			}
			if err != nil {
				break
			}
		}
		p.signal(syscall.SIGKILL) // stdout gone (or a runaway line): nothing more to read
		p.sigMu.Lock()            // no signal from here on: the pid may be reused once reaped
		p.reaped = true
		p.sigMu.Unlock()
		p.err = cmd.Wait()
		p.mu.Lock()
		pend := p.pending
		p.pending = map[string]func(response){}
		p.mu.Unlock()
		for _, cb := range pend {
			cb(response{Error: "pi stopped"})
		}
		close(p.done)
		onExit(p)
	}()
	go func() {
		select {
		case <-ctx.Done():
			p.kill()
		case <-p.done:
		}
	}()
	return p, nil
}

// readLine reads one LF-terminated record (CR stripped), refusing overlong ones.
func readLine(r *bufio.Reader) ([]byte, error) {
	var buf []byte
	for {
		chunk, err := r.ReadSlice('\n')
		if len(buf)+len(chunk) > maxLine {
			return nil, errors.New("record too long")
		}
		buf = append(buf, chunk...)
		if err == bufio.ErrBufferFull {
			continue
		}
		buf = []byte(strings.TrimRight(string(buf), "\r\n"))
		return buf, err
	}
}

func (p *proc) dispatch(line []byte, onEvent func(*proc, string, []byte)) {
	var head struct {
		Type string `json:"type"`
		ID   string `json:"id"`
	}
	if json.Unmarshal(line, &head) != nil {
		return // not a record (pi keeps stdout for JSONL; ignore anything else)
	}
	if head.Type == "response" {
		var r response
		json.Unmarshal(line, &r)
		p.mu.Lock()
		cb := p.pending[r.ID]
		delete(p.pending, r.ID)
		p.mu.Unlock()
		if cb != nil {
			cb(r)
		}
		return
	}
	onEvent(p, head.Type, line)
}

// send writes one record.
func (p *proc) send(rec map[string]any) error {
	b, err := json.Marshal(rec)
	if err != nil {
		return err
	}
	p.wmu.Lock()
	defer p.wmu.Unlock()
	_, err = p.stdin.Write(append(b, '\n'))
	return err
}

// call sends a command with a fresh id; cb (may be nil) gets its response, or
// a failed one if pi stops first.
func (p *proc) call(cmd map[string]any, cb func(response)) error {
	p.mu.Lock()
	select {
	case <-p.done:
		p.mu.Unlock()
		return errors.New("pi stopped")
	default:
	}
	p.n++
	id := fmt.Sprintf("a%d", p.n)
	if cb == nil {
		cb = func(response) {}
	}
	p.pending[id] = cb
	p.mu.Unlock()
	cmd["id"] = id
	if err := p.send(cmd); err != nil {
		p.mu.Lock()
		delete(p.pending, id)
		p.mu.Unlock()
		return err
	}
	return nil
}

// callWait is call with a deadline; an unsuccessful response is an error.
func (p *proc) callWait(cmd map[string]any, d time.Duration) (response, error) {
	ch := make(chan response, 1)
	if err := p.call(cmd, func(r response) { ch <- r }); err != nil {
		return response{}, err
	}
	select {
	case r := <-ch:
		if !r.Success {
			return r, errors.New(scrub(r.Error))
		}
		return r, nil
	case <-time.After(d):
		return response{}, fmt.Errorf("pi didn't answer %v in %v", cmd["type"], d)
	}
}

func (p *proc) signal(sig syscall.Signal) {
	p.sigMu.Lock()
	defer p.sigMu.Unlock()
	if p.cmd.Process != nil && !p.reaped {
		syscall.Kill(-p.cmd.Process.Pid, sig) // the group: pi and anything it started
	}
}

// kill ends pi: stdin closed (pi's orderly shutdown) and SIGTERM to its group,
// SIGKILL after 3 s; returns once it has been waited for.
func (p *proc) kill() {
	select {
	case <-p.done:
		return
	default:
	}
	p.mu.Lock()
	p.killed = true
	p.mu.Unlock()
	p.stdin.Close()
	p.signal(syscall.SIGTERM)
	select {
	case <-p.done:
		return
	case <-time.After(3 * time.Second):
	}
	p.signal(syscall.SIGKILL)
	<-p.done
}

func (p *proc) wasKilled() bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.killed
}

// exitText says why pi ended: its last stderr lines (credentials scrubbed) or
// the exit status.
func (p *proc) exitText() string {
	if s := strings.TrimSpace(p.stderr.String()); s != "" {
		lines := slices.DeleteFunc(strings.Split(s, "\n"), func(l string) bool {
			return strings.HasPrefix(l, "Warning: No project session found") // pi's note when a chat's session starts
		})
		if len(lines) > 6 {
			lines = lines[len(lines)-6:]
		}
		return "pi stopped: " + scrub(strings.Join(lines, "\n"))
	}
	if p.err != nil {
		return "pi stopped (" + p.err.Error() + ")"
	}
	return "pi stopped"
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

// Credential shapes scrubbed from pi's error text before it is shown or
// stored (the Manager also redacts AnoShell's own stored keys).
var secretRes = []struct {
	re   *regexp.Regexp
	with string
}{
	{regexp.MustCompile(`(?i)\bbearer\s+[A-Za-z0-9._~+/=-]+`), "Bearer [redacted]"},
	{regexp.MustCompile(`(?i)((?:api[-_ ]?key|access[-_]?token|refresh[-_]?token|token|secret|password|authorization|x-api-key|x-goog-api-key)["']?\s*[:=]\s*["']?)[^\s"',;}]+`), "${1}[redacted]"},
	{regexp.MustCompile(`([?&](?:key|token|api_key|access_token)=)[^&\s"']+`), "${1}[redacted]"},
	{regexp.MustCompile(`\b(?:sk|pk|rk|gsk|xai|sess)-[A-Za-z0-9_-]{8,}`), "[redacted]"},
	{regexp.MustCompile(`\bAIza[0-9A-Za-z_-]{20,}`), "[redacted]"},
	{regexp.MustCompile(`\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+`), "[redacted]"}, // JWT
}

func scrub(s string) string {
	for _, r := range secretRes {
		s = r.re.ReplaceAllString(s, r.with)
	}
	return s
}

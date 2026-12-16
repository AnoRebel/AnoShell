package sandbox

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"sync"
	"syscall"
	"time"
)

// Hint adds why an agent failed inside the wall when its error says it
// couldn't write a read-only file (a login or setting it tried to update).
func Hint(text string) string {
	if l := strings.ToLower(text); !strings.Contains(l, "read-only file system") && !strings.Contains(l, "erofs") {
		return text
	}
	return text + "\n(Inside the sandbox its settings and login files are read-only. If it was refreshing a login, log in again outside the sandbox, e.g. in a terminal or a safety-net chat, then retry.)"
}

// maxOut: how much of a host run's output the agent gets back (the end of it).
const maxOut = 50 << 10

// HostRun runs a command the user chose to run outside the sandbox (once):
// bash -c command in dir, on the desktop with the user's full rights and
// environment, until it ends, timeout passes (0 = no limit) or ctx ends (the
// turn stopped). It returns what the agent is told: that it ran outside,
// its exit status and the end of its output.
func HostRun(ctx context.Context, command, dir string, timeout time.Duration) string {
	if timeout > 0 {
		var cancel func()
		ctx, cancel = context.WithTimeout(ctx, timeout)
		defer cancel()
	}
	cmd := exec.Command("/bin/bash", "-c", command) // the line the user read on the card
	cmd.Dir = dir
	cmd.Env = os.Environ()
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGKILL}
	cmd.WaitDelay = 2 * time.Second
	out := &lastBytes{}
	cmd.Stdout, cmd.Stderr = out, out
	head := "The user ran this outside the sandbox, once, on their desktop."
	if err := cmd.Start(); err != nil {
		return head + " It couldn't start: " + err.Error()
	}
	done := make(chan struct{})
	go func() {
		select {
		case <-ctx.Done():
			syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) // the command and what it started
		case <-done:
		}
	}()
	err := cmd.Wait()
	close(done)
	status := "Exit code 0."
	switch {
	case ctx.Err() == context.DeadlineExceeded:
		status = fmt.Sprintf("It was stopped after %v.", timeout)
	case ctx.Err() != nil:
		status = "It was stopped."
	case err != nil && cmd.ProcessState != nil:
		status = fmt.Sprintf("Exit code %d.", cmd.ProcessState.ExitCode())
	case err != nil:
		status = "It failed: " + err.Error()
	}
	text := out.String()
	if out.cut {
		text = "[earlier output cut]\n" + text
	}
	return head + " " + status + " Output:\n" + strings.TrimRight(text, "\n")
}

type lastBytes struct {
	mu  sync.Mutex
	b   []byte
	cut bool
}

func (l *lastBytes) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.b = append(l.b, p...)
	if len(l.b) > maxOut {
		l.b, l.cut = append([]byte(nil), l.b[len(l.b)-maxOut:]...), true
	}
	return len(p), nil
}

func (l *lastBytes) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return string(l.b)
}

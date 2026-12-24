package supervisor

import (
	"bytes"
	"context"
	"log"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// An exit is logged with the shell's last output, colours stripped, and the
// log starts over with each run.
func TestExitIsLoggedWithLastOutput(t *testing.T) {
	var buf bytes.Buffer
	log.SetOutput(&buf)
	defer log.SetOutput(os.Stderr)
	p := filepath.Join(t.TempDir(), "shell.log")
	os.WriteFile(p, []byte("from an earlier run\n"), 0o600)
	s := fast("sh", "-c", `i=0; while [ $i -lt 30 ]; do echo line $i; i=$((i+1)); done; printf '\033[31mprotocol error\033[0m\n' >&2; exit 1`)
	s.ShellLog, s.MaxCrashes = p, 1
	s.Run(context.Background())
	got := buf.String()
	if !strings.Contains(got, "exit status 1; its last output:") || !strings.Contains(got, "    protocol error\n") {
		t.Errorf("log = %q", got)
	}
	if strings.Contains(got, "line 5\n") || !strings.Contains(got, "line 29\n") || strings.Contains(got, "earlier run") {
		t.Errorf("wrong tail: %q", got)
	}
}

func TestCapShellLog(t *testing.T) {
	f, err := os.OpenFile(filepath.Join(t.TempDir(), "l"), os.O_CREATE|os.O_RDWR|os.O_APPEND, 0o600)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	f.Truncate(9 << 20)
	capShellLog(f)
	f.WriteString("on")
	if fi, _ := f.Stat(); fi.Size() != 2 {
		t.Errorf("size = %d, want 2", fi.Size())
	}
}

package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestPillGoesThereAndBack(t *testing.T) {
	want := []int{0, 1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1, 0, 1}
	for i, w := range want {
		if got := pillAt(i); got != w {
			t.Errorf("frame %d: dot at %d, want %d", i, got, w)
		}
	}
}

func TestLeaveGreeting(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", d)
	leaveGreeting("back")
	if b, _ := os.ReadFile(filepath.Join(d, "anoshell-greeting")); string(b) != "back\n" {
		t.Errorf("note = %q", b)
	}
}

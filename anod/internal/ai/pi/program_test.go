package pi

import (
	"os"
	"path/filepath"
	"testing"
)

func TestBinUsesProgram(t *testing.T) {
	dir := t.TempDir()
	for _, n := range []string{"pi", "pi-bolt"} {
		if err := os.WriteFile(filepath.Join(dir, n), []byte("#!/bin/sh\n"), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("PATH", dir)
	t.Setenv("HOME", t.TempDir())
	cases := map[string]string{"": "pi", "pi-bolt": "pi-bolt", filepath.Join(dir, "pi-bolt"): "pi-bolt"}
	for prog, want := range cases {
		e := &Engine{Program: func() string { return prog }}
		got, err := e.bin()
		if err != nil || filepath.Base(got) != want {
			t.Errorf("Program %q: got %q, %v; want %s", prog, got, err, want)
		}
	}
	e := &Engine{Program: func() string { return "pi-missing" }}
	if _, err := e.bin(); err == nil {
		t.Error("a missing program should fail")
	}
}

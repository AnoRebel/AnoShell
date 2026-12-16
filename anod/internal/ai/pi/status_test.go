package pi

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestStatusForSettings(t *testing.T) {
	agent := t.TempDir()
	t.Setenv("PI_CODING_AGENT_DIR", agent)
	bin := filepath.Join(t.TempDir(), "pi")
	os.WriteFile(bin, []byte("#!/bin/sh\n[ \"$1\" = --version ] && echo 9.8.7\n"), 0o755)
	e := &Engine{Bin: bin}

	s := e.Status(context.Background())
	if !s.Found || s.Version != "9.8.7" || s.Skill || len(s.Extensions) != 0 {
		t.Fatalf("%+v", s)
	}

	os.MkdirAll(filepath.Join(agent, "skills"), 0o755)
	skill := t.TempDir()
	os.Symlink(skill, filepath.Join(agent, "skills", "anoshell"))
	ext := filepath.Join(agent, "extensions")
	os.MkdirAll(filepath.Join(ext, "lens"), 0o755)
	os.WriteFile(filepath.Join(ext, "lens", "index.ts"), nil, 0o644)
	os.WriteFile(filepath.Join(ext, "one.ts"), nil, 0o644)
	os.WriteFile(filepath.Join(ext, "notes.md"), nil, 0o644)
	os.WriteFile(filepath.Join(agent, "settings.json"), []byte(`{"packages":["npm:@x/y@1",{"source":"git:github.com/a/b"}],"extensions":["/opt/z.ts",""]}`), 0o644)

	s = e.Status(context.Background())
	want := fmt.Sprint([]string{filepath.Join(ext, "lens"), filepath.Join(ext, "one.ts"), "npm:@x/y@1", "git:github.com/a/b", "/opt/z.ts"})
	if !s.Skill || fmt.Sprint(s.Extensions) != want {
		t.Fatalf("%+v\nwant %s", s, want)
	}

	e.Bin = filepath.Join(t.TempDir(), "missing")
	if s := e.Status(context.Background()); s.Found || s.Version != "" {
		t.Fatalf("missing pi: %+v", s)
	}
}

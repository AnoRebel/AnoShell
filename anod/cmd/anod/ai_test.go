package main

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	aipi "ano/anod/internal/ai/pi"
)

func TestHTTPSettingsFromConfig(t *testing.T) {
	root := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", root)
	t.Setenv("ANO_SHELL_DIR", filepath.Join(root, "shell")) // no bundled config
	os.MkdirAll(filepath.Join(root, "anoshell"), 0o700)
	os.WriteFile(filepath.Join(root, "anoshell", "config.json"), []byte(`{"ai":{"temperature":0.7,"systemPrompt":"Hi.",
		"providers":[{"id":"work","type":"openai","name":"Work","baseUrl":"https://llm.example/v1"}]}}`), 0o600)
	s := httpSettings()
	if s.Temperature == nil || *s.Temperature != 0.7 || s.SystemPrompt != "Hi." || len(s.Providers) != 1 ||
		s.Providers[0].ID != "work" || s.Providers[0].BaseURL != "https://llm.example/v1" {
		t.Fatalf("%+v", s)
	}
}

func TestAIStatusShape(t *testing.T) {
	agent := t.TempDir()
	t.Setenv("PI_CODING_AGENT_DIR", agent)
	st := aiStatus(context.Background(), &aipi.Engine{Bin: filepath.Join(t.TempDir(), "no-pi")})
	if p := st["pi"].(aipi.Status); p.Found || p.Extensions == nil {
		t.Fatalf("pi: %+v", p)
	}
	sb := st["sandbox"].(map[string]any)
	if ok, problem := sb["available"].(bool), sb["problem"].(string); ok == (problem != "") {
		t.Fatalf("sandbox: %+v", sb)
	}
	if _, isInt := sb["landlockAbi"].(int); !isInt {
		t.Fatalf("sandbox: %+v", sb)
	}
}

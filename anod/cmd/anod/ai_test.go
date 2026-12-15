package main

import (
	"os"
	"path/filepath"
	"testing"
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

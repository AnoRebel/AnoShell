package ai

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"

	"ano/anod/internal/secrets"
)

// Preset is a provider offered when adding one (base URL pre-filled).
type Preset struct {
	ID      string `json:"id"`
	Type    string `json:"type"` // openai (compatible) | anthropic | gemini
	Name    string `json:"name"`
	BaseURL string `json:"baseUrl"`
	NoKey   bool   `json:"noKey,omitempty"` // local servers
}

var Presets = []Preset{
	{"openai", "openai", "OpenAI", "https://api.openai.com/v1", false},
	{"anthropic", "anthropic", "Anthropic", "https://api.anthropic.com", false},
	{"gemini", "gemini", "Gemini", "https://generativelanguage.googleapis.com", false},
	{"openrouter", "openai", "OpenRouter", "https://openrouter.ai/api/v1", false},
	{"groq", "openai", "Groq", "https://api.groq.com/openai/v1", false},
	{"mistral", "openai", "Mistral", "https://api.mistral.ai/v1", false},
	{"deepseek", "openai", "DeepSeek", "https://api.deepseek.com/v1", false},
	{"xai", "openai", "xAI", "https://api.x.ai/v1", false},
	{"ollama", "openai", "Ollama", "http://localhost:11434/v1", true},
	{"lmstudio", "openai", "LM Studio", "http://localhost:1234/v1", true},
}

// oldKeyIDs maps the old client's key_id (services/Ai.qml) to a preset id.
var oldKeyIDs = map[string]string{
	"openai": "openai", "anthropic": "anthropic", "google_gemini": "gemini",
	"mistral": "mistral", "openrouter": "openrouter",
}

func keyName(provider string) (string, error) {
	name := "ai-" + provider
	if len(provider) == 0 || len(provider) > 64 {
		return "", errors.New("bad provider id")
	}
	if _, err := secrets.Path(name); err != nil {
		return "", errors.New("bad provider id (want [a-z0-9_-]+)") // never echo input: it may be a key
	}
	return name, nil
}

// SetKey stores a provider's key in secrets/ai-<provider> (0600); "" removes it.
func SetKey(provider, key string) error {
	name, err := keyName(provider)
	if err != nil {
		return err
	}
	return secrets.Set(name, key)
}

// Key reads a provider's key ("" when unset).
func Key(provider string) (string, error) {
	name, err := keyName(provider)
	if err != nil {
		return "", err
	}
	return secrets.Get(name)
}

// oldKeyFiles: the old client's {key_id: key} map, then its older location.
func oldKeyFiles() []string {
	cfg := os.Getenv("XDG_CONFIG_HOME")
	if cfg == "" {
		home, _ := os.UserHomeDir()
		cfg = filepath.Join(home, ".config")
	}
	return []string{
		filepath.Join(secrets.Dir(), "ai-keys.json"),
		filepath.Join(cfg, "quickshell", "ano", "api_keys.json"),
	}
}

// migrateKeys copies keys from the old keys files into per-preset secrets,
// never overwriting one already set (so the first file wins a key both have).
// The old files are left alone. A read error is returned (retried next start);
// a malformed file is logged and skipped (not retried).
func migrateKeys(logf func(string, ...any)) error {
	for _, f := range oldKeyFiles() {
		b, err := os.ReadFile(f)
		if errors.Is(err, os.ErrNotExist) {
			continue
		}
		if err != nil {
			return err
		}
		var old map[string]any
		if err := json.Unmarshal(b, &old); err != nil {
			logf("ai: old keys file %s isn't a JSON object; skipped", filepath.Base(f))
			continue
		}
		for oldID, v := range old {
			key, _ := v.(string)
			id, ok := oldKeyIDs[oldID]
			if !ok || key == "" {
				continue
			}
			if cur, err := Key(id); err != nil || cur != "" {
				continue
			}
			if err := SetKey(id, key); err != nil {
				return err
			}
		}
	}
	return nil
}

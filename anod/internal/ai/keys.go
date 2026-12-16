package ai

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"

	"ano/anod/internal/secrets"
)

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
// secrets/ai-keys.json is removed once every key in it is stored as is (the
// old client's file in the config folder is left alone). A read error is
// returned (retried next start); a malformed file is logged and skipped (not
// retried).
func migrateKeys(logf func(string, ...any)) error {
	for i, f := range oldKeyFiles() {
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
		all := true // every key in the file is stored as is
		for oldID, v := range old {
			key, _ := v.(string)
			id, ok := oldKeyIDs[oldID]
			if key == "" {
				continue // not a key
			}
			if !ok {
				all = false // a key AnoShell has no place for: the file stays
				continue
			}
			cur, err := Key(id)
			if err != nil || cur != "" {
				all = all && err == nil && cur == key
				continue
			}
			if err := SetKey(id, key); err != nil {
				return err
			}
		}
		if i == 0 && all {
			if err := os.Remove(f); err == nil {
				logf("ai: moved the keys from %s to per-provider secrets; removed it", filepath.Base(f))
			}
		}
	}
	return nil
}

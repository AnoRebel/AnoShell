package ai

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// The chat index: $XDG_STATE_HOME/anoshell/ai/index.json lists every chat;
// an http chat keeps its messages in chats/<id>.json beside it. Chats saved by
// the old QML client (~/.cache/anoshell/ai_chats/<name>.json, a bare array of
// {role, content, model}) are listed too and stay in their place and format.
type indexFile struct {
	Version      int     `json:"version"`
	KeysMigrated bool    `json:"keysMigrated"`
	Chats        []entry `json:"chats"`
}

type entry struct {
	ChatMeta
	File   string `json:"file,omitempty"`   // messages (http chats)
	Legacy bool   `json:"legacy,omitempty"` // File is in the old client's format
}

func (s *Manager) indexPath() string { return filepath.Join(s.Dir, "index.json") }

func (s *Manager) loadIndex() (indexFile, error) {
	var idx indexFile
	b, err := os.ReadFile(s.indexPath())
	if errors.Is(err, os.ErrNotExist) {
		return indexFile{Version: 1}, nil
	}
	if err != nil {
		return idx, err
	}
	if err := json.Unmarshal(b, &idx); err != nil {
		return idx, fmt.Errorf("ai index: %w", err)
	}
	return idx, nil
}

func (s *Manager) saveIndex(idx indexFile) error {
	b, err := json.MarshalIndent(idx, "", " ")
	if err != nil {
		return err
	}
	return writeAtomic(s.indexPath(), b)
}

// writeAtomic writes via a temp file + rename in the same 0700 directory, 0600.
func writeAtomic(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, "."+filepath.Base(path)+".tmp-*")
	if err != nil {
		return err
	}
	tmp := f.Name()
	defer os.Remove(tmp) // no-op after the rename
	if _, err := f.Write(data); err != nil {
		f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

type oldMessage struct {
	Role    string `json:"role"`
	Content string `json:"content"`
	Model   string `json:"model,omitempty"`
}

// loadMessages reads a chat file: {"messages":[…]} or the old bare array.
func loadMessages(path string) ([]Message, error) {
	b, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if t := strings.TrimSpace(string(b)); strings.HasPrefix(t, "[") {
		var old []oldMessage
		if err := json.Unmarshal(b, &old); err != nil {
			return nil, fmt.Errorf("%s: %w", filepath.Base(path), err)
		}
		msgs := make([]Message, len(old))
		for i, o := range old {
			msgs[i] = Message{ID: fmt.Sprintf("m%d", i+1), Role: o.Role, Content: o.Content, Model: o.Model}
		}
		return msgs, nil
	}
	var f struct {
		Messages []Message `json:"messages"`
	}
	if err := json.Unmarshal(b, &f); err != nil {
		return nil, fmt.Errorf("%s: %w", filepath.Base(path), err)
	}
	return f.Messages, nil
}

// saveMessages writes a chat file; a legacy file keeps the old format.
func saveMessages(path string, legacy bool, msgs []Message) error {
	var v any = struct {
		Version  int       `json:"version"`
		Messages []Message `json:"messages"`
	}{1, msgs}
	if legacy {
		old := make([]oldMessage, len(msgs))
		for i, m := range msgs {
			old[i] = oldMessage{m.Role, m.Content, m.Model}
		}
		v = old
	}
	b, err := json.MarshalIndent(v, "", " ")
	if err != nil {
		return err
	}
	return writeAtomic(path, b)
}

// importLegacy adds an entry for each old chat file the index doesn't list.
func (s *Manager) importLegacy(idx *indexFile) bool {
	if s.LegacyDir == "" {
		return false
	}
	files, _ := filepath.Glob(filepath.Join(s.LegacyDir, "*.json"))
	known := map[string]bool{}
	for _, e := range idx.Chats {
		known[e.File] = true
	}
	changed := false
	for _, f := range files {
		fi, err := os.Stat(f)
		if known[f] || err != nil || !fi.Mode().IsRegular() {
			continue
		}
		idx.Chats = append(idx.Chats, entry{ChatMeta: ChatMeta{
			ID: newID(), Title: strings.TrimSuffix(filepath.Base(f), ".json"), Engine: "http", Mode: "chat",
			Folder: s.Home, Updated: fi.ModTime().Unix(), State: StateIdle,
		}, File: f, Legacy: true})
		changed = true
	}
	return changed
}

// importOrphans lists chats/<id>.json files the index lost (a corrupt index).
func (s *Manager) importOrphans(idx *indexFile) bool {
	files, _ := filepath.Glob(filepath.Join(s.Dir, "chats", "*.json"))
	known := map[string]bool{}
	for _, e := range idx.Chats {
		known[e.File] = true
	}
	changed := false
	for _, f := range files {
		fi, err := os.Stat(f)
		if known[f] || err != nil || !fi.Mode().IsRegular() {
			continue
		}
		idx.Chats = append(idx.Chats, entry{ChatMeta: ChatMeta{
			ID: strings.TrimSuffix(filepath.Base(f), ".json"), Title: "Recovered chat", Engine: "http", Mode: "chat",
			Folder: s.Home, Updated: fi.ModTime().Unix(), State: StateIdle,
		}, File: f})
		changed = true
	}
	return changed
}

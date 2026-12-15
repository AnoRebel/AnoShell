package main

import (
	"context"
	"encoding/json"
	"log"
	"os"
	"path/filepath"

	"ano/anod/internal/ai"
	aihttp "ano/anod/internal/ai/http"
	aipi "ano/anod/internal/ai/pi"
	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
)

// registerAI serves the AI sidebar (ai.*, internal/ai) with its engines
// (http, pi; acp adds itself here).
func registerAI(ctx context.Context, srv *ipc.Server) *ai.Manager {
	home, _ := os.UserHomeDir()
	m := &ai.Manager{
		Dir:       filepath.Join(xdgState(), "anoshell", "ai"),
		LegacyDir: filepath.Join(xdgCache(), "anoshell", "ai_chats"),
		Home:      home,
		Broadcast: srv.Broadcast,
		Logf:      log.Printf,
		Defaults: func() ai.Defaults {
			c, err := config.Effective()
			if err != nil {
				c = map[string]any{}
			}
			return ai.Defaults{
				Engine:     config.String(c, "ai.defaultEngine", "http"),
				Mode:       config.String(c, "ai.defaultMode", "chat"),
				Model:      config.String(c, "ai.defaultModel", ""),
				Protection: config.String(c, "ai.protection", "net"),
			}
		},
	}
	m.AddEngine("http", &aihttp.Engine{
		Emit:     m.Emit,
		Key:      ai.Key,
		CacheDir: filepath.Join(xdgCache(), "anoshell", "ai"),
		Settings: httpSettings,
	})
	m.AddEngine("pi", &aipi.Engine{
		Emit:       m.Emit,
		SessionDir: filepath.Join(xdgState(), "anoshell", "ai", "pi-sessions"),
		Home:       home,
		Shown:      m.Shown,
		ChatExtensions: func() bool {
			c, err := config.Effective()
			return err == nil && config.Bool(c, "ai.piChatExtensions", false)
		},
	})
	if err := m.Load(ctx); err != nil {
		log.Printf("ai: %v", err)
	}
	m.Serve(srv)
	return m
}

// httpSettings reads ai.providers, ai.temperature and ai.systemPrompt (each turn).
func httpSettings() aihttp.Settings {
	c, err := config.Effective()
	if err != nil {
		c = map[string]any{}
	}
	s := aihttp.Settings{SystemPrompt: config.String(c, "ai.systemPrompt", "")}
	if v, ok := config.Get(c, "ai.temperature"); ok {
		if n, ok := v.(json.Number); ok {
			if f, err := n.Float64(); err == nil {
				s.Temperature = &f
			}
		}
	}
	if v, ok := config.Get(c, "ai.providers"); ok {
		if b, err := json.Marshal(v); err == nil {
			json.Unmarshal(b, &s.Providers) // a malformed list reads as none
		}
	}
	return s
}

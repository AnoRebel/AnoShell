package main

import (
	"context"
	"log"
	"os"
	"path/filepath"

	"ano/anod/internal/ai"
	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
)

// registerAI serves the AI sidebar (ai.*, internal/ai). No engine is
// registered yet: the http, pi and acp engines add themselves here.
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
	if err := m.Load(ctx); err != nil {
		log.Printf("ai: %v", err)
	}
	m.Serve(srv)
	return m
}

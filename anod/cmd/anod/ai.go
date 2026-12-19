package main

import (
	"context"
	"encoding/json"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"

	"ano/anod/internal/ai"
	"ano/anod/internal/ai/acp"
	"ano/anod/internal/ai/approve"
	aihttp "ano/anod/internal/ai/http"
	aipi "ano/anod/internal/ai/pi"
	"ano/anod/internal/ai/sandbox"
	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
)

// registerAI serves the AI sidebar (ai.*, internal/ai) with its engines
// (http, pi, acp).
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
	he := &aihttp.Engine{
		Emit:     m.Emit,
		Key:      ai.Key,
		CacheDir: filepath.Join(xdgCache(), "anoshell", "ai"),
		Settings: httpSettings,
	}
	m.AddEngine("http", he)
	pe := &aipi.Engine{
		Emit:       m.Emit,
		SessionDir: filepath.Join(xdgState(), "anoshell", "ai", "pi-sessions"),
		Home:       home,
		Shown:      m.Shown,
		Program: func() string {
			c, err := config.Effective()
			if err != nil {
				return ""
			}
			return config.String(c, "ai.piProgram", "pi")
		},
		ChatExtensions: func() bool {
			c, err := config.Effective()
			return err == nil && config.Bool(c, "ai.piChatExtensions", false)
		},
		Ext:        filepath.Join(config.ShellDir(), "ai", "pi", "anoshell-approvals.ts"),
		Sensitive:  sensitivePaths,
		WriteGuard: []string{config.ShellDir(), filepath.Dir(config.UserPath())},
		Extensions: piExtensions,
		SockDir:    runtimeSub("ano", "ai"),
	}
	m.AddEngine("pi", pe)
	m.AddEngine("acp", &acp.Engine{
		Emit:       m.Emit,
		Home:       home,
		Dir:        filepath.Join(xdgState(), "anoshell", "ai"),
		Configured: harnesses,
		Secret:     ai.Key,
		Shown:      m.Shown,
		Sensitive:  sensitivePaths,
		WriteGuard: []string{config.ShellDir(), filepath.Dir(config.UserPath())},
	})
	if err := m.Load(ctx); err != nil {
		log.Printf("ai: %v", err)
	}
	m.Serve(srv)
	// Settings → Services → AI: providers (key set or not, never the key; cached model
	// lists: ai.models with refresh fetches and tests one), pi and the wall.
	srv.Handle("ai.providers", func(json.RawMessage) (any, error) { return he.ProviderList(), nil })
	srv.HandleSlow("ai.status", func(json.RawMessage) (any, error) { return aiStatus(ctx, pe), nil })
	return m
}

// aiStatus is ai.status: pi (found, version, skill, extensions) and whether
// the security wall can go up here (the same probe as anos doctor).
func aiStatus(ctx context.Context, pe *aipi.Engine) map[string]any {
	sb := map[string]any{"available": true, "problem": "", "landlockAbi": sandbox.ABI(), "minAbi": sandbox.MinABI}
	_, err := exec.LookPath("bwrap")
	sb["bwrap"] = err == nil
	if err := sandbox.Available(); err != nil {
		sb["available"], sb["problem"] = false, strings.TrimPrefix(err.Error(), sandbox.Unavailable)
	}
	return map[string]any{"pi": pe.Status(ctx), "sandbox": sb}
}

// runtimeSub is a folder under $XDG_RUNTIME_DIR ("" when that isn't set: the
// engine picks a private temp folder).
func runtimeSub(elem ...string) string {
	rt := os.Getenv("XDG_RUNTIME_DIR")
	if rt == "" {
		return ""
	}
	return filepath.Join(append([]string{rt}, elem...)...)
}

var sensitiveWarn sync.Once

// sensitivePaths reads ai.sensitivePaths (unset: approve.DefaultSensitive),
// plus AnoShell's secrets folder and pi's auth files wherever they are: reads
// there always ask.
func sensitivePaths() []string {
	list := approve.DefaultSensitive
	if c, err := config.Effective(); err == nil {
		if v, ok := config.Get(c, "ai.sensitivePaths"); ok {
			if l, isList := v.([]any); isList {
				list = nil
				for _, x := range l {
					if s, ok := x.(string); ok {
						list = append(list, s)
					}
				}
			} else {
				sensitiveWarn.Do(func() { log.Printf("ai: ai.sensitivePaths isn't a list; using the default sensitive paths") })
			}
		}
	}
	list = append(slices.Clone(list), filepath.Join(xdgData(), "anoshell", "secrets"))
	if d := os.Getenv("PI_CODING_AGENT_DIR"); filepath.IsAbs(d) {
		list = append(list, filepath.Join(d, "auth*"))
	}
	return list
}

// piExtensions reads ai.piExtensions: the user's pi extensions enabled for
// work mode (each a pi extension source; anything not a string is skipped).
func piExtensions() []string {
	c, err := config.Effective()
	if err != nil {
		return nil
	}
	v, _ := config.Get(c, "ai.piExtensions")
	list, _ := v.([]any)
	var out []string
	for _, x := range list {
		if s, ok := x.(string); ok {
			out = append(out, s)
		}
	}
	return out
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

// harnesses reads ai.harnesses: the ACP agents set up in Settings (presets
// found on PATH are added by the engine).
func harnesses() []acp.Agent {
	c, err := config.Effective()
	if err != nil {
		return nil
	}
	v, _ := config.Get(c, "ai.harnesses")
	return acp.ParseAgents(v)
}

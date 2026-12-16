package main

import (
	"context"
	"encoding/json"
	"path/filepath"

	"ano/anod/internal/ipc"
	"ano/anod/internal/press"
)

// registerPrint serves the Broadsheet desktop theme's print of the wallpaper:
//
//	theme.print {theme: "broadsheet", wallpaper, width, height, scale?} → path
//
// width and height are the screen's logical size, scale its device pixel
// ratio (1 when left out). Cached in $XDG_CACHE_HOME/anoshell/prints, the few
// most recently used kept.
func registerPrint(ctx context.Context, srv *ipc.Server) {
	pr := &press.Printer{Dir: filepath.Join(xdgCache(), "anoshell", "prints")}
	srv.HandleSlow("theme.print", func(p json.RawMessage) (any, error) {
		var req struct {
			Theme     string  `json:"theme"`
			Wallpaper string  `json:"wallpaper"`
			Width     int     `json:"width"`
			Height    int     `json:"height"`
			Scale     float64 `json:"scale"`
		}
		if err := json.Unmarshal(p, &req); err != nil || req.Theme != "broadsheet" || req.Wallpaper == "" {
			return nil, ipc.Errorf(ipc.CodeBadInput, "want {theme: \"broadsheet\", wallpaper, width, height, scale?}")
		}
		if req.Scale == 0 {
			req.Scale = 1
		}
		path, err := pr.Print(ctx, expandHome(req.Wallpaper), req.Width, req.Height, req.Scale)
		if err != nil {
			return nil, err
		}
		return path, nil
	})
}

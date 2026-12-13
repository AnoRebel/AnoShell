package display

import (
	"fmt"
	"os"
	"strings"
)

// Pointer warping (Hyprland cursor:no_warps) and niri's xray, written into the
// managed file. Both default to the compositor's own behaviour, which writes nothing.

// Effects is what the managed file needs from cursor.warp and niri.xray.
type Effects struct {
	Warp bool // cursor.warp: the pointer moves with keyboard focus (Hyprland's default)
	Xray bool // niri.xray: translucent surfaces show only the wallpaper (niri/ano.kdl's choice)
	// appearance.radius.levels.windows (0 with appearance.radius.enable off):
	// app window corners in px; nil leaves the compositor config's own.
	Rounding *int
	// The desktop theme's window styling (desktopTheme.*, its Windows part); nil: none.
	Theme *WindowTheme
}

func (e *Effects) rounding() int {
	if e != nil && e.Theme != nil && e.Theme.Rounding != nil {
		return *e.Theme.Rounding
	}
	if e == nil || e.Rounding == nil {
		return -1
	}
	return *e.Rounding
}

func hyprEffects(e *Effects) string {
	out := ""
	if e != nil && !e.Warp {
		out += "hl.config({ cursor = { no_warps = true } }) -- cursor.warp off\n"
	}
	if r := e.rounding(); r >= 0 {
		out += fmt.Sprintf("hl.config({ decoration = { rounding = %d } }) -- appearance.radius windows\n", r)
	}
	if e != nil {
		out += hyprTheme(e.Theme)
	}
	return out
}

// hyprWarpLive is what a config reload would set, in both directions.
func hyprWarpLive(e *Effects) string {
	if e == nil {
		return ""
	}
	if e.Warp {
		return "hl.config({ cursor = { no_warps = false } })\n" + hyprEffects(e)
	}
	return hyprEffects(e)
}

// niriEffects: later rules override ano.kdl's xray, the blur they set stays
// (a rule changes only the properties it names).
func niriEffects(e *Effects) string {
	out := ""
	if r := e.rounding(); r >= 0 {
		out += fmt.Sprintf("window-rule { // appearance.radius windows\n    geometry-corner-radius %d\n    clip-to-geometry true\n}\n", r)
	}
	if e != nil {
		out += niriTheme(e.Theme)
	}
	if e == nil || e.Xray {
		return out
	}
	return out + "window-rule { // niri.xray off\n    background-effect {\n        xray false\n    }\n    popups {\n        background-effect {\n            xray false\n        }\n    }\n}\n" +
		"layer-rule { // niri.xray off\n    match namespace=r#\"^quickshell\"#\n    background-effect {\n        xray false\n    }\n}\n"
}

// RefreshEffects rewrites the managed file (niri reloads it itself) and sets
// it live: on Hyprland cursor:no_warps, rounding and the desktop theme's window
// styling (what it had before the theme first, see hyprThemeBase); on sway the
// theme's border colours.
func (s *Service) RefreshEffects() error {
	if err := s.Refresh(); err != nil {
		return err
	}
	if s.Effects == nil {
		return nil
	}
	// One at a time (IPC, a new palette, the start): a theme's snapshot must
	// not catch another refresh's theme half applied.
	s.liveMu.Lock()
	defer s.liveMu.Unlock()
	e := s.Effects()
	switch s.Backend.Name() {
	case "hyprland":
		var theme *WindowTheme
		if e != nil {
			theme = e.Theme
		}
		base := s.hyprThemeBase(theme != nil)
		lua := base + hyprWarpLive(e)
		if lua == "" {
			return nil
		}
		if err := s.exec("hyprctl", "eval", lua); err != nil {
			return err
		}
		if theme == nil && base != "" {
			os.Remove(s.ThemeBase)
		}
	case "sway":
		var lines string
		if e != nil {
			lines = swayTheme(e.Theme)
		}
		themed := lines != ""
		if !themed { // no theme: put back the config's colours, once
			if !s.swayThemed {
				return nil
			}
			lines = s.swayBase()
		}
		s.swayThemed = themed
		return s.exec("swaymsg", strings.ReplaceAll(strings.TrimSpace(lines), "\n", "; "))
	}
	return nil
}

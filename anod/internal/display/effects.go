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
	// Themed: a desktop theme changes what the compositor shows (its Windows
	// or Corners part is on), so what it had before is kept to put back.
	Themed bool
}

func (e *Effects) rounding() int {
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
// styling, on sway and Umbriel the theme's. What Hyprland and sway had before a
// theme is kept (themeBase) and put back when it goes or another comes.
func (s *Service) RefreshEffects() error { return s.refreshEffects(false) }

// StartEffects is RefreshEffects at anod's start: the file from the settings,
// and live only what a theme changes or left behind (cursor:no_warps and the
// rounding are the compositor config's own until the user changes them).
func (s *Service) StartEffects() error { return s.refreshEffects(true) }

func (s *Service) refreshEffects(start bool) error {
	// One at a time (IPC, a new palette, the start): the file and the live
	// state from the same settings, and a snapshot never of a theme half applied.
	s.liveMu.Lock()
	defer s.liveMu.Unlock()
	if s.Backend.Name() != "umbriel" { // no managed file there
		if err := s.Refresh(); err != nil {
			return err
		}
	}
	if s.Effects == nil {
		return nil
	}
	e := s.Effects()
	themed := e != nil && e.Themed
	switch s.Backend.Name() {
	case "hyprland":
		base := s.themeBase(themed, s.hyprSnapshot)
		live := hyprWarpLive(e)
		switch {
		case themed && base == "": // couldn't keep what to put back: the theme waits for the next reload (the file has it)
			s.logf("theme: not applied live (no snapshot to undo it); it applies on the next config reload")
			if start || e == nil {
				return nil
			}
			live = hyprWarpLive(&Effects{Warp: e.Warp, Xray: e.Xray})
		case start && !themed && base == "":
			return nil
		case start:
			live = hyprEffects(e)
		}
		if base+live == "" {
			return nil
		}
		if err := s.exec("hyprctl", "eval", base+live); err != nil {
			return err
		}
		if !themed && base != "" {
			os.Remove(s.ThemeBase)
		}
	case "sway":
		var lines string
		if e != nil {
			lines = swayTheme(e.Theme)
		}
		base := s.themeBase(lines != "", s.swayBase)
		if lines == "" { // no theme: the config's colours back, once
			if base == "" {
				return nil
			}
			lines = base
		}
		if err := s.exec("swaymsg", strings.ReplaceAll(strings.TrimSpace(lines), "\n", "; ")); err != nil {
			return err
		}
		if lines == base {
			os.Remove(s.ThemeBase)
		}
	case "umbriel":
		// Runtime overrides: set what the theme sets, unset the rest (the
		// config's own values again). They end with umbriel; anod sets them at its start.
		for _, kv := range umbrielTheme(e) {
			if kv[1] != "" {
				if err := s.exec("umbriel", "config", "set", kv[0], kv[1]); err != nil {
					return err
				}
			} else {
				s.exec("umbriel", "config", "unset", kv[0]) // not overridden: nothing to drop
			}
		}
	}
	return nil
}

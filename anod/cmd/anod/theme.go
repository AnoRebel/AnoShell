package main

import (
	"encoding/json"
	"fmt"
	"os"
	"sync"

	"ano/anod/internal/config"
	"ano/anod/internal/desktoptheme"
	"ano/anod/internal/display"
)

// effectsFrom is what the managed file needs from the settings m: cursor.warp,
// niri.xray, the window rounding (with the desktop theme's Corners part over
// it, as the shell resolves it) and the theme's window styling with its
// colour roles from the palette pal. A missing or invalid theme is logged
// and counts as none.
func effectsFrom(m map[string]any, dirs []string, pal map[string]string, logf func(string, ...any)) *display.Effects {
	theme, err := desktoptheme.Active(m, dirs)
	if err != nil && logf != nil {
		logf("desktop theme: %v; no theme", err)
	}
	if theme != nil {
		if theme.WindowErr != nil && logf != nil {
			logf("desktop theme: %v; no window styling", theme.WindowErr)
		}
		m = config.Merge(m, map[string]any{}) // a copy: Apply writes into it
		theme.Apply(m)
	}
	r := config.Int(m, "appearance.radius.levels.windows", -1)
	if !config.Bool(m, "appearance.radius.enable", true) {
		r = 0
	}
	e := &display.Effects{Warp: config.Bool(m, "cursor.warp", true), Xray: config.Bool(m, "niri.xray", true),
		Theme: theme.WindowTheme(m, pal), Themed: theme.Reaches(m), ThemeCorners: theme.SetsWindowCorners(m)}
	if r >= 0 {
		e.Rounding = &r
	}
	return e
}

// colorsFile reads colors.json ({role: "#rrggbb", …}).
func colorsFile(path string) map[string]string {
	pal := map[string]string{}
	b, err := os.ReadFile(path)
	if err != nil {
		return pal
	}
	var raw map[string]any
	json.Unmarshal(b, &raw)
	for k, v := range raw {
		if s, ok := v.(string); ok {
			pal[k] = s
		}
	}
	return pal
}

// onceLog logs each distinct message once in a row (Effects runs on every
// managed-file write).
func onceLog(logf func(string, ...any)) func(string, ...any) {
	var mu sync.Mutex
	last := ""
	return func(f string, a ...any) {
		mu.Lock()
		defer mu.Unlock()
		if msg := fmt.Sprintf(f, a...); msg != last {
			last = msg
			logf("%s", msg)
		}
	}
}

// recolorWindows: new colours redo a desktop theme's window colours (refresh),
// only while its window styling is on.
func recolorWindows(effects func() *display.Effects, refresh func() error, logf func(string, ...any)) {
	if e := effects(); refresh != nil && e != nil && e.Theme != nil {
		if err := refresh(); err != nil {
			logf("desktop theme: window colours: %v", err)
		}
	}
}

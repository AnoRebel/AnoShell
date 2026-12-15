package display

// A desktop theme's window styling (theme.json `window`, docs/desktop-themes.md)
// in each compositor's managed file. Ported from dhrruvsharma's DesktopTheme._lua
// (services/DesktopTheme.qml, https://github.com/dhrruvsharma, GPL-3.0), which set
// it live on Hyprland only; here it lives in the managed file of every
// compositor that has the settings, so a config reload keeps it.

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"strconv"
	"strings"
)

// WindowTheme is the theme's window block with its colour roles resolved
// (colours "rrggbbaa"; "" or empty: not set).
type WindowTheme struct {
	ID       string
	Shadow   string  // the focused window's shadow (glow)
	Range    int     // shadow size, px
	Power    int     // Hyprland's render_power (1–4)
	Inactive string  // the other windows' shadow
	Offset   []int   // the shadow's offset [x, y] px (Broadsheet's hard shadow); nil: none
	Sharp    bool    // Hyprland's shadow:sharp (no blur)
	Dim      float64 // dim of unfocused windows (0..1)
	Active   []string
	Angle    int    // of the active border gradient, degrees
	TitleBg  string // sway's title bars: background and text ("rrggbb")
	TitleFg  string
	// InactiveBorder is the unfocused windows' border.
	InactiveBorder string
}

func (t *WindowTheme) tag() string { return "desktop theme " + t.ID + ": windows" }

func hyprGradient(stops []string, angle int) string {
	q := make([]string, len(stops))
	for i, c := range stops {
		q[i] = `"rgba(` + c + `)"`
	}
	if len(q) == 1 { // as hyprland.lua writes a gradient: two stops, even for one colour
		q = append(q, q[0])
	}
	return fmt.Sprintf("{ colors = { %s }, angle = %d }", strings.Join(q, ", "), angle)
}

func hyprTheme(t *WindowTheme) string {
	if t == nil {
		return ""
	}
	var deco, col []string
	if t.Shadow != "" {
		sh := fmt.Sprintf(`shadow = { enabled = true, range = %d, render_power = %d, color = "rgba(%s)"`, t.Range, t.Power, t.Shadow)
		if t.Inactive != "" {
			sh += `, color_inactive = "rgba(` + t.Inactive + `)"`
		}
		if len(t.Offset) == 2 {
			sh += fmt.Sprintf(", offset = { %d, %d }", t.Offset[0], t.Offset[1])
		}
		if t.Sharp {
			sh += ", sharp = true"
		}
		deco = append(deco, sh+" }")
	}
	if t.Dim > 0 {
		deco = append(deco, "dim_inactive = true, dim_strength = "+num(t.Dim))
	}
	if len(t.Active) > 0 {
		col = append(col, "active_border = "+hyprGradient(t.Active, t.Angle))
	}
	if t.InactiveBorder != "" {
		col = append(col, "inactive_border = "+hyprGradient([]string{t.InactiveBorder}, t.Angle))
	}
	var parts []string
	if len(deco) > 0 {
		parts = append(parts, "decoration = { "+strings.Join(deco, ", ")+" }")
	}
	if len(col) > 0 {
		parts = append(parts, "general = { col = { "+strings.Join(col, ", ")+" } }")
	}
	if len(parts) == 0 {
		return ""
	}
	return "hl.config({ " + strings.Join(parts, ", ") + " }) -- " + t.tag() + "\n"
}

// niri: the glow is the shadow of the focused window (inactive-color for the
// rest); the border and the focus ring both take the colours, so whichever the
// user has on shows them (neither is switched on). niri can't dim windows.
func niriTheme(t *WindowTheme) string {
	if t == nil {
		return ""
	}
	var b strings.Builder
	if t.Shadow != "" {
		fmt.Fprintf(&b, "    shadow {\n        on\n        softness %d\n        color \"#%s\"\n", t.Range, t.Shadow)
		if t.Inactive != "" {
			fmt.Fprintf(&b, "        inactive-color \"#%s\"\n", t.Inactive)
		}
		if len(t.Offset) == 2 {
			fmt.Fprintf(&b, "        offset x=%d y=%d\n", t.Offset[0], t.Offset[1])
		}
		b.WriteString("    }\n")
	}
	var ring string
	switch {
	case len(t.Active) == 1:
		ring += "        active-color \"#" + t.Active[0] + "\"\n"
	case len(t.Active) > 1: // niri's gradients have two stops: the first and the last
		ring += fmt.Sprintf("        active-gradient from=\"#%s\" to=\"#%s\" angle=%d\n", t.Active[0], t.Active[len(t.Active)-1], t.Angle)
	}
	if t.InactiveBorder != "" {
		ring += "        inactive-color \"#" + t.InactiveBorder + "\"\n"
	}
	if ring != "" {
		b.WriteString("    focus-ring {\n" + ring + "    }\n    border {\n" + ring + "    }\n")
	}
	if b.Len() == 0 {
		return ""
	}
	return "window-rule { // " + t.tag() + "\n" + b.String() + "}\n"
}

// sway: border colours only (no shadows or dimming); title bars keep the
// palette's background and text. A gradient's first stop.
func swayTheme(t *WindowTheme) string {
	if t == nil || len(t.Active) == 0 || t.InactiveBorder == "" {
		return ""
	}
	bg, fg := "#"+t.TitleBg, "#"+t.TitleFg
	if t.TitleBg == "" || t.TitleFg == "" {
		bg, fg = "#222222", "#ffffff"
	}
	a, i := "#"+t.Active[0], "#"+t.InactiveBorder
	return fmt.Sprintf("client.focused %s %s %s %s %s\nclient.unfocused %s %s %s %s %s\n", a, bg, fg, a, a, i, bg, fg, i, i)
}

// MangoTheme: mango's settings for the theme (its managed file, after the
// scrolling lines): the Corners part's rounding and the window styling. mango
// shadows every window alike, in the glow's colour.
func MangoTheme(e *Effects) string {
	if e == nil || !e.Themed {
		return ""
	}
	var b strings.Builder
	b.WriteString("# desktop theme\n")
	if r := e.rounding(); r >= 0 && e.ThemeCorners {
		fmt.Fprintf(&b, "border_radius=%d\n", r)
	}
	t := e.Theme
	if t == nil {
		return b.String()
	}
	if t.Shadow != "" {
		fmt.Fprintf(&b, "shadows=1\nshadow_only_floating=0\nshadows_size=0\nshadows_blur=%d\nshadows_color=0x%s\n", t.Range, t.Shadow)
		if len(t.Offset) == 2 { // key names as mango's own config parser has them (strings in /usr/bin/mango)
			fmt.Fprintf(&b, "shadows_position_x=%d\nshadows_position_y=%d\n", t.Offset[0], t.Offset[1])
		}
	}
	if len(t.Active) > 0 {
		b.WriteString("focus_color=0x" + t.Active[0] + "\n")
	}
	if t.InactiveBorder != "" {
		b.WriteString("border_color=0x" + t.InactiveBorder + "\n")
	}
	if t.Dim > 0 {
		fmt.Fprintf(&b, "dim_enable=1\ndim_focused_color=0x00000000\ndim_unfocused_color=0x000000%02x\n", int(t.Dim*255+0.5))
	}
	return b.String()
}

// umbrielTheme: Umbriel's runtime overrides for the theme, key and TOML value
// ("" = unset). Umbriel has a focused and an unfocused border colour, one
// shadow colour for every window and no dimming (docs/compositors.md).
func umbrielTheme(e *Effects) [][2]string {
	out := [][2]string{{"colors.border.focused", ""}, {"colors.border.unfocused", ""}, {"colors.shadow", ""},
		{"appearance.shadow.enabled", ""}, {"appearance.shadow.softness", ""}, {"appearance.corner_radius", ""}}
	if e == nil || !e.Themed {
		return out
	}
	if r := e.rounding(); r >= 0 && e.ThemeCorners {
		out[5][1] = strconv.Itoa(r)
	}
	if t := e.Theme; t != nil {
		if len(t.Active) > 0 {
			out[0][1] = `"#` + t.Active[0] + `"`
		}
		if t.InactiveBorder != "" {
			out[1][1] = `"#` + t.InactiveBorder + `"`
		}
		if t.Shadow != "" {
			out[2][1], out[3][1] = `"#`+t.Shadow+`"`, "true"
			out[4][1] = strconv.Itoa(min(max(t.Range, 0), 200))
		}
	}
	return out
}

// Hyprland options a theme sets, put back when it goes.
var hyprThemeOptions = []string{
	"decoration:rounding", "decoration:shadow:enabled", "decoration:shadow:range", "decoration:shadow:render_power",
	"decoration:shadow:color", "decoration:shadow:color_inactive", "decoration:dim_inactive", "decoration:dim_strength",
	"general:col:active_border", "general:col:inactive_border",
	"decoration:shadow:offset", "decoration:shadow:sharp",
}

// Options a Hyprland may not report in a form read here (vec2 before its JSON had one), and
// that a snapshot taken before they were themed doesn't have: put back as Hyprland's defaults
// (hyprBaseDefaults) rather than failing the snapshot or leaving the theme's value behind.
var hyprOptionalOptions = map[string]string{
	"decoration:shadow:offset": "hl.config({ decoration = { shadow = { offset = { 0, 0 } } } })\n",
	"decoration:shadow:sharp":  "hl.config({ decoration = { shadow = { sharp = false } } })\n",
}

// hyprBaseDefaults adds to a snapshot the defaults of the optional options it lacks.
func hyprBaseDefaults(base string) string {
	if base == "" {
		return ""
	}
	for _, opt := range []string{"decoration:shadow:offset", "decoration:shadow:sharp"} {
		keys := strings.Split(opt, ":")
		if !strings.Contains(base, keys[len(keys)-1]+" = ") {
			base += hyprOptionalOptions[opt]
		}
	}
	return base
}

// themeBase is what puts back what the compositor had before the theme
// (s.ThemeBase): Hyprland and sway can only be told values, not "back to the
// config", and a reload would drop what the shell set live (gaps, layer rules,
// the screen filter). So it is read once, when a theme first reaches the
// compositor (snap), and kept on disk: anod restarting with a theme on doesn't
// read the theme's own values, and a theme turned off while anod was down is
// still undone at its start. "" when there is none and on is false, or the
// snapshot failed.
// ponytail: an edit to the compositor config's shadow/border while a theme is
// on comes back only on its next reload; re-read on configreloaded if that matters.
func (s *Service) themeBase(on bool, snap func() (string, error)) string {
	if s.ThemeBase == "" {
		return ""
	}
	if b, err := os.ReadFile(s.ThemeBase); err == nil {
		return string(b)
	}
	if !on {
		return ""
	}
	base, err := snap()
	if err != nil {
		s.logf("theme: %v", err)
		return ""
	}
	if err := writeAtomic(s.ThemeBase, base); err != nil {
		s.logf("theme: %v", err)
		return ""
	}
	return base
}

// hyprSnapshot reads the options a theme sets (getoption) as Lua.
func (s *Service) hyprSnapshot() (string, error) {
	h, ok := s.Backend.(Hyprland)
	if !ok {
		return "", errors.New("no Hyprland to read options from")
	}
	var b strings.Builder
	shadow := ""
	for _, opt := range hyprThemeOptions {
		_, optional := hyprOptionalOptions[opt]
		out, err := h.run("-j", "getoption", opt)
		if err != nil && optional {
			continue // hyprBaseDefaults puts its default
		}
		if err != nil {
			return "", fmt.Errorf("getoption %s: %v", opt, err)
		}
		v, ok := hyprOptionLua(out)
		if !ok && optional {
			continue
		}
		if !ok {
			return "", fmt.Errorf("getoption %s: %s", opt, out)
		}
		switch {
		case opt == "decoration:shadow:color":
			shadow = v
		// Unset, it follows color (getoption shows a sentinel white for it).
		case opt == "decoration:shadow:color_inactive" && !strings.Contains(string(out), `"set": true`):
			v = shadow
		}
		keys := strings.Split(opt, ":")
		lua := keys[len(keys)-1] + " = " + v
		for i := len(keys) - 2; i >= 0; i-- {
			lua = keys[i] + " = { " + lua + " }"
		}
		b.WriteString("hl.config({ " + lua + " })\n")
	}
	return b.String(), nil
}

// hyprOptionLua turns `hyprctl -j getoption` into a Lua value.
func hyprOptionLua(out []byte) (string, bool) {
	var v struct {
		Int      *int64    `json:"int"`
		Float    *float64  `json:"float"`
		Bool     *bool     `json:"bool"`
		Gradient *string   `json:"gradient"`
		Vec2     []float64 `json:"vec2"`
	}
	if json.Unmarshal(out, &v) != nil {
		return "", false
	}
	switch {
	case v.Int != nil:
		return strconv.FormatInt(*v.Int, 10), true
	case v.Float != nil:
		return num(*v.Float), true
	case v.Bool != nil:
		return strconv.FormatBool(*v.Bool), true
	case len(v.Vec2) == 2:
		return "{ " + num(v.Vec2[0]) + ", " + num(v.Vec2[1]) + " }", true
	case v.Gradient != nil: // "aarrggbb aarrggbb 45deg"
		f := strings.Fields(*v.Gradient)
		if len(f) < 2 || !strings.HasSuffix(f[len(f)-1], "deg") {
			return "", false
		}
		angle, err := strconv.Atoi(strings.TrimSuffix(f[len(f)-1], "deg"))
		var stops []string
		for _, c := range f[:len(f)-1] {
			if len(c) != 8 || err != nil {
				return "", false
			}
			stops = append(stops, c[2:]+c[:2])
		}
		if len(stops) == 1 {
			return `"rgba(` + stops[0] + `)"`, true
		}
		return hyprGradient(stops, angle), true
	}
	return "", false
}

// swayBase: the client colours sway's config sets (sway's own defaults if
// none). Only the main config file is read (sway's get_config); ponytail: an
// include's client.* lines come back on sway's next reload.
func (s *Service) swayBase() (string, error) {
	lines := map[string]string{
		"client.focused":   "client.focused #4c7899 #285577 #ffffff #2e9ef4 #285577",
		"client.unfocused": "client.unfocused #333333 #222222 #888888 #292d2e #222222",
	}
	if sw, ok := s.Backend.(Sway); ok {
		out, err := sw.run("-t", "get_config")
		if err != nil {
			return "", fmt.Errorf("sway get_config: %v", err)
		}
		var c struct{ Config string }
		json.Unmarshal(out, &c)
		for _, l := range strings.Split(c.Config, "\n") {
			f := strings.Fields(l)
			if len(f) > 0 && lines[f[0]] != "" {
				lines[f[0]] = strings.Join(f, " ")
			}
		}
	}
	return lines["client.focused"] + "\n" + lines["client.unfocused"] + "\n", nil
}

package keybinds

import (
	"slices"
	"strings"
)

// sway and mango spellings of the neutral actions; nil/absent = not available
// there (the bind is left out of that file). Kept apart from Catalogue so the
// Hyprland/niri entries stay as they are.

var swayActs = map[string]func([]string) string{
	"exec":                nil, // rendered in SwayConf / MangoConf
	"shell":               nil,
	"window.close":        lit("kill"),
	"window.fullscreen":   lit("fullscreen toggle"),
	"window.float":        lit("floating toggle"),
	"window.center":       lit("move position center"),
	"window.tabs":         lit("layout toggle tabbed split"),
	"window.resize.left":  lit("resize shrink width 40px"),
	"window.resize.right": lit("resize grow width 40px"),
	"window.resize.up":    lit("resize shrink height 40px"),
	"window.resize.down":  lit("resize grow height 40px"),
	"session.quit":        lit("exit"),
	"workspace.focus":     func(a []string) string { return "workspace number " + arg(a, 0) },
	"workspace.relative": func(a []string) string {
		if strings.Contains(arg(a, 0), "-") {
			return "workspace prev_on_output"
		}
		return "workspace next_on_output"
	},
	"window.toWorkspace": func(a []string) string {
		return "move container to workspace number " + arg(a, 0) + "; workspace number " + arg(a, 0)
	},
	"window.toWorkspaceSilent": func(a []string) string { return "move container to workspace number " + arg(a, 0) },
}

var mangoActs = map[string]func([]string) string{
	"exec":                nil, // rendered in SwayConf / MangoConf
	"shell":               nil,
	"window.close":        lit("killclient,"),
	"window.fullscreen":   lit("togglefullscreen,"),
	"window.float":        lit("togglefloating,"),
	"window.maximize":     lit("togglemaximizescreen,"),
	"window.center":       lit("centerwin,"),
	"column.presetWidth":  lit("switch_proportion_preset,"), // the scroller layout's widths
	"window.resize.left":  lit("resizewin,-40,+0"),
	"window.resize.right": lit("resizewin,+40,+0"),
	"window.resize.up":    lit("resizewin,+0,-40"),
	"window.resize.down":  lit("resizewin,+0,+40"),
	"session.quit":        lit("quit"),
	"workspace.focus":     func(a []string) string { return "view," + arg(a, 0) + ",0" },
	"workspace.relative": func(a []string) string {
		if strings.Contains(arg(a, 0), "-") {
			return "viewtoleft,0"
		}
		return "viewtoright,0"
	},
	// mango's tag moves the window and follows it; tagsilent stays.
	"window.toWorkspace":       func(a []string) string { return "tag," + arg(a, 0) + ",0" },
	"window.toWorkspaceSilent": func(a []string) string { return "tagsilent," + arg(a, 0) },
}

func init() {
	for _, d := range []string{"left", "right", "up", "down"} {
		swayActs["focus."+d] = lit("focus " + d)
		swayActs["window.move."+d] = lit("move " + d)
		mangoActs["focus."+d] = lit("focusdir," + d)
		mangoActs["window.move."+d] = lit("exchange_client," + d)
	}
}

// xkbKey spells a canonical key as its xkb keysym name (sway and mango look
// keysyms up by that name): letters and punctuation lower-case.
func xkbKey(k string) (string, bool) {
	if strings.HasPrefix(k, "Wheel") || strings.HasPrefix(k, "mouse") {
		return "", false // pointer binds differ too much; left to each config
	}
	switch k {
	case "Comma", "Period", "Slash", "Grave", "Minus", "Equal", "Apostrophe", "Semicolon", "Backslash", "BracketLeft", "BracketRight", "Space":
		return strings.ToLower(k[:1]) + k[1:], true
	}
	if len(k) == 1 {
		return strings.ToLower(k), true
	}
	return k, true
}

// tilingChord splits a canonical chord into modifiers and an xkb key; a
// pointer bind, or a bare modifier key (Super_L tap, Caps_Lock), is not rendered.
// Bare keys such as Print and the XF86 media keys are.
func tilingChord(c string) (mods []string, key string, ok bool) {
	parts := strings.Split(c, "+")
	key, ok = xkbKey(parts[len(parts)-1])
	if len(parts) == 1 && (key == "catchall" || strings.HasSuffix(key, "_L") || strings.HasSuffix(key, "_R") || strings.HasSuffix(key, "_Lock")) {
		ok = false
	}
	return parts[:len(parts)-1], key, ok
}

func swayChord(c string) (string, bool) {
	mods, key, ok := tilingChord(c)
	if !ok {
		return "", false
	}
	names := map[string]string{"Super": "Mod4", "Ctrl": "Ctrl", "Alt": "Mod1", "Shift": "Shift"}
	out := make([]string, 0, len(mods)+1)
	for _, m := range mods {
		out = append(out, names[m])
	}
	return strings.Join(append(out, key), "+"), true
}

func mangoChord(c string) (string, string, bool) {
	mods, key, ok := tilingChord(c)
	if len(mods) == 0 {
		return "NONE", key, ok
	}
	return strings.ToUpper(strings.Join(mods, "+")), key, ok
}

// tilingOn reports whether b renders for sway or mango.
func tilingOn(b Bind, comp string) bool {
	if b.Submap != "" || b.Action == "hyprland" || b.Action == "niri" || (b.Only != "" && b.Only != comp) {
		return false
	}
	acts := swayActs
	if comp == "mango" {
		acts = mangoActs
	}
	_, ok := acts[b.Action]
	return ok
}

// swayQuote quotes a command for sway's parser (which splits on , and ;).
func swayQuote(s string) string {
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s) + `"`
}

// SwayConf renders the binds as a sway config fragment.
func SwayConf(binds []Bind) string {
	var b strings.Builder
	b.WriteString("# Generated by anod from your keybinds (anos keybinds). Do not edit: change\n# them in Settings → Keybinds or ~/.config/anoshell/keybinds.json.\n")
	seen := map[string]bool{}
	for _, x := range binds {
		chord, ok := swayChord(x.Chord)
		if !ok || !tilingOn(x, "sway") || seen[chord] {
			continue
		}
		seen[chord] = true
		var act string
		switch x.Action {
		case "exec":
			act = "exec " + swayQuote(arg(x.Args, 0))
		case "shell":
			act = "exec " + swayQuote(qsIPC(x.Args))
		default:
			act = swayActs[x.Action](x.Args)
		}
		flag := ""
		if x.Locked {
			flag = "--locked "
		}
		b.WriteString("bindsym " + flag + chord + " " + act + "\n")
	}
	return b.String()
}

// MangoConf renders the binds as mango config lines.
func MangoConf(binds []Bind) string {
	var b strings.Builder
	b.WriteString("# Generated by anod from your keybinds (anos keybinds). Do not edit: change\n# them in Settings → Keybinds or ~/.config/anoshell/keybinds.json.\n")
	seen := map[string]bool{}
	// mango binds by keycode: XF86AudioPause is XF86AudioPlay's second level on
	// the same key, so a Pause bind doing what Play does on those modifiers is
	// that bind already; one doing something else can't be had.
	play := map[string]Bind{}
	for _, x := range binds {
		if mods, key, ok := mangoChord(x.Chord); ok && key == "XF86AudioPlay" && tilingOn(x, "mango") {
			play[mods] = x
		}
	}
	for _, x := range binds {
		mods, key, ok := mangoChord(x.Chord)
		if !ok || !tilingOn(x, "mango") || seen[mods+","+key] {
			continue
		}
		if p, has := play[mods]; key == "XF86AudioPause" && has {
			if p.Action != x.Action || !slices.Equal(p.Args, x.Args) {
				b.WriteString("# skipped " + x.Chord + ": mango binds by keycode, and XF86AudioPlay on that key does something else\n")
			}
			continue
		}
		var act string
		switch x.Action {
		case "exec", "shell":
			cmd := arg(x.Args, 0)
			if x.Action == "shell" {
				cmd = qsIPC(x.Args)
			}
			if strings.ContainsAny(cmd, ",\n") { // mango splits a line on commas
				b.WriteString("# skipped " + x.Chord + ": mango can't take a comma in a command\n")
				continue
			}
			act = "spawn_shell," + cmd
		default:
			act = mangoActs[x.Action](x.Args)
		}
		seen[mods+","+key] = true
		kind := "bind"
		if x.Locked {
			kind = "bindl"
		}
		b.WriteString(kind + "=" + mods + "," + key + "," + act + "\n")
	}
	return b.String()
}

var umbrielActs = map[string]func([]string) string{
	"exec":                       nil,
	"shell":                      nil,
	"window.close":               lit("window-close"),
	"window.fullscreen":          lit("window-toggle-fullscreen"),
	"window.float":               lit("window-toggle-floating"),
	"window.center":              lit("column-center"),
	"window.maximize":            lit("window-toggle-maximize"),
	"window.tabs":                lit("column-toggle-tabbed"),
	"column.consumeOrExpelLeft":  lit("window-consume-or-expel-left"),
	"column.consumeOrExpelRight": lit("window-consume-or-expel-right"),
	"column.presetWidth":         lit("window-cycle-primary-extent"),
	"window.resize.left":         lit("window-modify-primary-extent -0.1"),
	"window.resize.right":        lit("window-modify-primary-extent +0.1"),
	"window.resize.up":           lit("window-modify-secondary-extent -0.1"),
	"window.resize.down":         lit("window-modify-secondary-extent +0.1"),
	"session.quit":               lit("session-quit"),
	// umbriel 1.1 reads a bare number as a workspace name: numbers go with --index.
	"workspace.focus": func(a []string) string { return "workspace-switch --index " + arg(a, 0) },
	"workspace.relative": func(a []string) string {
		if strings.Contains(arg(a, 0), "-") {
			return "workspace-previous"
		}
		return "workspace-next"
	},
	"window.toWorkspace":       func(a []string) string { return "window-move-to-workspace --index " + arg(a, 0) },
	"window.toWorkspaceSilent": func(a []string) string { return "window-move-to-workspace-silent --index " + arg(a, 0) },
	"focus.left":               lit("window-focus-left"),
	"focus.right":              lit("window-focus-right"),
	"focus.up":                 lit("window-focus-or-workspace-up"),
	"focus.down":               lit("window-focus-or-workspace-down"),
	"window.move.left":         lit("column-move-left"),
	"window.move.right":        lit("column-move-right"),
	"window.move.up":           lit("window-move-or-workspace-up"),
	"window.move.down":         lit("window-move-or-workspace-down"),
}

// tomlStr is a TOML basic string ("" when s has a control character TOML
// can't hold unescaped and we don't expect in a bind).
func tomlStr(s string) (string, bool) {
	for _, r := range s {
		if r < 0x20 || r == 0x7f {
			return "", false
		}
	}
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s) + `"`, true
}

// UmbrielTOML renders the binds as an Umbriel [keybinds] table.
func UmbrielTOML(binds []Bind) string {
	var b strings.Builder
	b.WriteString("# Generated by anod from your keybinds (anos keybinds). Do not edit: change\n# them in Settings → Keybinds or ~/.config/anoshell/keybinds.json.\n[keybinds]\n")
	seen := map[string]bool{}
	for _, x := range binds {
		_, _, ok := tilingChord(x.Chord)
		if !ok || seen[x.Chord] || x.Submap != "" || x.Action == "hyprland" || x.Action == "niri" || (x.Only != "" && x.Only != "umbriel") {
			continue
		}
		fn, known := umbrielActs[x.Action]
		if !known {
			continue
		}
		act := ""
		switch x.Action {
		case "exec":
			act = "spawn " + arg(x.Args, 0)
		case "shell":
			act = "spawn " + qsIPC(x.Args)
		default:
			act = fn(x.Args)
		}
		key, ok1 := tomlStr(niriChord(x.Chord))
		val, ok2 := tomlStr(act)
		if !ok1 || !ok2 {
			continue
		}
		seen[x.Chord] = true
		extra := ""
		if x.Locked {
			extra = ", allow_when_locked = true"
		}
		if r, _ := x.Hypr["repeating"].(bool); !r { // volume and brightness repeat while held
			extra = ", repeat = false" + extra
		}
		b.WriteString(key + " = { action = " + val + extra + " }\n")
	}
	return b.String()
}

// labwc (a stacking compositor: no directional focus or columns). Its rc.xml
// can't include another file, so only the bundled config gets these, from the
// defaults (TestBundledTilingBinds keeps its marked block current).
var labwcActs = map[string]func([]string) string{
	"exec":                nil,
	"shell":               nil,
	"window.close":        lit(`<action name="Close" />`),
	"window.fullscreen":   lit(`<action name="ToggleFullscreen" />`),
	"window.maximize":     lit(`<action name="ToggleMaximize" />`),
	"window.resize.left":  lit(`<action name="ResizeRelative" right="-40" />`),
	"window.resize.right": lit(`<action name="ResizeRelative" right="40" />`),
	"window.resize.up":    lit(`<action name="ResizeRelative" bottom="-40" />`),
	"window.resize.down":  lit(`<action name="ResizeRelative" bottom="40" />`),
	"session.quit":        lit(`<action name="Exit" />`),
	"workspace.focus":     func(a []string) string { return `<action name="GoToDesktop" to="` + xmlAttr(arg(a, 0)) + `" />` },
	"workspace.relative": func(a []string) string {
		if strings.Contains(arg(a, 0), "-") {
			return `<action name="GoToDesktop" to="left" />`
		}
		return `<action name="GoToDesktop" to="right" />`
	},
	"window.toWorkspace": func(a []string) string {
		return `<action name="SendToDesktop" to="` + xmlAttr(arg(a, 0)) + `" follow="yes" />`
	},
	"window.toWorkspaceSilent": func(a []string) string {
		return `<action name="SendToDesktop" to="` + xmlAttr(arg(a, 0)) + `" follow="no" />`
	},
	"window.move.left":  lit(`<action name="SnapToEdge" direction="left" />`),
	"window.move.right": lit(`<action name="SnapToEdge" direction="right" />`),
	"window.move.up":    lit(`<action name="SnapToEdge" direction="up" />`),
	"window.move.down":  lit(`<action name="SnapToEdge" direction="down" />`),
}

func xmlAttr(s string) string {
	return strings.NewReplacer(`&`, "&amp;", `"`, "&quot;", `<`, "&lt;", `>`, "&gt;").Replace(s)
}

// LabwcXML renders the binds as rc.xml <keybind> lines (indented for <keyboard>).
func LabwcXML(binds []Bind) string {
	var b strings.Builder
	seen := map[string]bool{}
	letters := map[string]string{"Super": "W", "Ctrl": "C", "Alt": "A", "Shift": "S"}
	for _, x := range binds {
		mods, key, ok := tilingChord(x.Chord)
		if !ok || x.Submap != "" || x.Action == "hyprland" || x.Action == "niri" || (x.Only != "" && x.Only != "labwc") {
			continue
		}
		fn, known := labwcActs[x.Action]
		if !known {
			continue
		}
		parts := []string{}
		for _, m := range mods {
			parts = append(parts, letters[m])
		}
		chord := strings.Join(append(parts, key), "-")
		if seen[chord] {
			continue
		}
		seen[chord] = true
		act := ""
		switch x.Action {
		case "exec", "shell":
			cmd := arg(x.Args, 0)
			if x.Action == "shell" {
				cmd = qsIPC(x.Args)
			}
			// labwc runs Execute without a shell.
			act = `<action name="Execute" command="` + xmlAttr("sh -c '"+strings.ReplaceAll(cmd, "'", `'\''`)+"'") + `" />`
		default:
			act = fn(x.Args)
		}
		locked := ""
		if x.Locked {
			locked = ` allowWhenLocked="yes"`
		}
		b.WriteString(`    <keybind key="` + xmlAttr(chord) + `"` + locked + `>` + act + "</keybind>\n")
	}
	return b.String()
}

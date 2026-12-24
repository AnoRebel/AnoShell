package keybinds

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

// Touchpad gestures (Settings → Gestures): the user's own, one list for every
// compositor that can bind them (Hyprland, sway, mango; Umbriel takes a fixed
// few). niri's are fixed and labwc has none. They live in
// ~/.config/anoshell/gestures.json and go to files loaded after the user's own
// config, so a gesture set in Settings wins; whatever isn't set there stays as
// the compositor config has it.

// Gesture is one touchpad gesture → action.
type Gesture struct {
	Fingers   int      `json:"fingers"`
	Direction string   `json:"direction"` // left right up down horizontal vertical any in out
	Action    string   `json:"action"`    // a gesture action, a Catalogue id, or "none"
	Args      []string `json:"args,omitempty"`
}

// gestureParts splits a direction into the single movements it covers.
var gestureParts = map[string][]string{
	"left": {"left"}, "right": {"right"}, "up": {"up"}, "down": {"down"},
	"horizontal": {"left", "right"}, "vertical": {"up", "down"}, "any": {"left", "right", "up", "down"},
	"in": {"in"}, "out": {"out"}, "pinch": {"in", "out"},
}

// Overlaps reports whether two gestures can't both be had.
func (g Gesture) Overlaps(o Gesture) bool {
	return g.Fingers == o.Fingers && slices.ContainsFunc(gestureParts[g.Direction], func(p string) bool { return slices.Contains(gestureParts[o.Direction], p) })
}

func (g Gesture) same(o Gesture) bool { return g.Fingers == o.Fingers && g.Direction == o.Direction }

// GestureComps are the compositors whose gestures Settings can set.
var GestureComps = []string{"hyprland", "sway", "mango", "umbriel"}

// GestureFingers is how many fingers a gesture may have there.
func GestureFingers(comp string) []int {
	if comp == "hyprland" || comp == "sway" {
		return []int{3, 4, 5}
	}
	return []int{3, 4}
}

// GestureDirections are the directions a compositor tells apart.
func GestureDirections(comp string) []string {
	d := []string{"left", "right", "up", "down", "horizontal", "vertical"}
	switch comp {
	case "hyprland":
		return append(d, "any", "in", "out")
	case "umbriel":
		return d
	}
	return append(d, "in", "out")
}

// GestureAction is one choice in Settings.
type GestureAction struct {
	Action string   `json:"action"`
	Args   []string `json:"args,omitempty"`
	Label  string   `json:"label"`
	Arg    string   `json:"arg,omitempty"`  // what to type ("" = nothing)
	Dirs   []string `json:"dirs,omitempty"` // only for these directions
}

var gestureActions = []GestureAction{
	{Action: "gesture.workspaces", Label: "Switch workspaces, following your fingers", Dirs: []string{"horizontal", "vertical"}},
	{Action: "gesture.overview", Label: "Overview"},
	{Action: "gesture.windows", Label: "Windows of this workspace"},
	{Action: "gesture.move", Label: "Move the window with your fingers", Dirs: []string{"any"}},
	{Action: "gesture.resize", Label: "Resize the window with your fingers", Dirs: []string{"any"}},
	{Action: "exec", Label: "Run a command", Arg: "command line"},
	{Action: "workspace.relative", Args: []string{"e+1"}, Label: "Next workspace"},
	{Action: "workspace.relative", Args: []string{"e-1"}, Label: "Previous workspace"},
	{Action: "shell", Args: []string{"compositor", "previousWorkspace"}, Label: "Last used workspace"},
	{Action: "shell", Args: []string{"search", "toggle"}, Label: "App launcher"},
	{Action: "shell", Args: []string{"sidebarLeft", "toggle"}, Label: "Left sidebar"},
	{Action: "shell", Args: []string{"sidebarRight", "toggle"}, Label: "Right sidebar"},
	{Action: "shell", Args: []string{"clipboard", "toggle"}, Label: "Clipboard"},
	{Action: "shell", Args: []string{"mediaControls", "toggle"}, Label: "Media controls"},
	{Action: "shell", Args: []string{"dropTerminal", "toggle"}, Label: "Drop-down terminal"},
	{Action: "shell", Args: []string{"scratchpad", "toggle"}, Label: "Scratchpad"},
	{Action: "shell", Args: []string{"wallpaperSelector", "toggle"}, Label: "Wallpapers"},
	{Action: "shell", Args: []string{"cheatsheet", "toggle"}, Label: "Keybind cheatsheet"},
	{Action: "shell", Args: []string{"settings", "toggle"}, Label: "Settings"},
	{Action: "shell", Args: []string{"session", "toggle"}, Label: "Power menu"},
	{Action: "window.close", Label: "Close window"},
	{Action: "window.fullscreen", Label: "Fullscreen"},
	{Action: "window.maximize", Label: "Maximize"},
	{Action: "window.float", Label: "Toggle floating"},
	{Action: "focus.left", Label: "Focus left"},
	{Action: "focus.right", Label: "Focus right"},
	{Action: "focus.up", Label: "Focus up"},
	{Action: "focus.down", Label: "Focus down"},
	{Action: "window.move.left", Label: "Move window left"},
	{Action: "window.move.right", Label: "Move window right"},
	{Action: "none", Label: "Nothing"},
}

// GestureActions are the choices that work on comp.
func GestureActions(comp string) []GestureAction {
	var out []GestureAction
	for _, a := range gestureActions {
		if gestureText(comp, a.Action, a.Args, "left") != "" {
			out = append(out, a)
		}
	}
	return out
}

// Label is the action in words, for the list.
func (g Gesture) Label() string {
	for _, a := range gestureActions {
		if a.Action == g.Action && a.Arg == "" && slices.Equal(a.Args, g.Args) {
			return a.Label
		}
	}
	if g.Action == "exec" {
		return "Run: " + arg(g.Args, 0)
	}
	return (Bind{Action: g.Action, Args: g.Args}).Describe()
}

// gestureText is the compositor's own text for an action on one movement
// ("" = not available there).
func gestureText(comp, action string, args []string, part string) string {
	switch action { // the shell draws these two everywhere but on Umbriel
	case "gesture.overview", "gesture.windows":
		if comp != "umbriel" {
			action, args = "shell", map[string][]string{"gesture.overview": {"anoview", "toggle"}, "gesture.windows": {"taskView", "toggle"}}[action]
		}
	}
	back := part == "right" || part == "down" // the content follows the fingers
	switch comp {
	case "hyprland":
		switch action {
		case "none":
			return "none"
		case "gesture.workspaces":
			return `"workspace"`
		case "gesture.move":
			return `"move"`
		case "gesture.resize":
			return `"resize"`
		}
		a, ok := Catalogue[action]
		if !ok || a.Hypr == nil {
			return ""
		}
		expr := a.Hypr(args)
		if strings.HasPrefix(expr, "layout_bind(") { // a function of its own
			return "function() " + expr + "() end"
		}
		return "function() hl.dispatch(" + expr + ") end"
	case "sway":
		switch action {
		case "none":
			return "nop"
		case "gesture.workspaces":
			if back {
				return "workspace prev_on_output"
			}
			return "workspace next_on_output"
		case "exec":
			return "exec " + swayQuote(arg(args, 0))
		case "shell":
			return "exec " + swayQuote(qsIPC(args))
		}
		if f := swayActs[action]; f != nil {
			return f(args)
		}
	case "mango":
		switch action {
		case "none":
			return "none" // left out: nothing else is bound there
		case "gesture.workspaces":
			if back {
				return "viewprev_have_client"
			}
			return "viewnext_have_client"
		case "exec":
			return "spawn_shell," + arg(args, 0)
		case "shell":
			return "spawn_shell," + qsIPC(args)
		}
		if f := mangoActs[action]; f != nil {
			return f(args)
		}
	case "umbriel": // a fixed few
		return map[string]string{"none": "none", "gesture.workspaces": "workspaces", "gesture.overview": "overview", "gesture.windows": "overview_spread"}[action]
	}
	return ""
}

// GestureOn reports whether g works on comp.
func GestureOn(comp string, g Gesture) bool {
	return slices.Contains(GestureFingers(comp), g.Fingers) && slices.Contains(GestureDirections(comp), g.Direction) &&
		gestureText(comp, g.Action, g.Args, "left") != "" &&
		!(comp == "mango" && strings.Contains(strings.Join(g.Args, " "), ",")) // mango splits a line on commas
}

// CheckGesture refuses what the renderers can't write safely.
func CheckGesture(g Gesture) error {
	if g.Fingers < 3 || g.Fingers > 5 {
		return fmt.Errorf("want 3, 4 or 5 fingers")
	}
	if gestureParts[g.Direction] == nil || g.Direction == "pinch" {
		return fmt.Errorf("unknown direction %q", g.Direction)
	}
	i := slices.IndexFunc(gestureActions, func(a GestureAction) bool { return a.Action == g.Action })
	if i < 0 {
		return fmt.Errorf("unknown gesture action %q", g.Action)
	}
	if d := gestureActions[i].Dirs; d != nil && !slices.Contains(d, g.Direction) {
		return fmt.Errorf("%q needs the direction %s", gestureActions[i].Label, strings.Join(d, " or "))
	}
	return checkArgs(Bind{Action: g.Action, Args: g.Args})
}

func LoadGestures(path string) ([]Gesture, error) {
	b, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) || path == "" {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var f struct {
		Gestures []Gesture `json:"gestures"`
	}
	if err := json.Unmarshal(b, &f); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	// Edited by hand: one that can't be written safely is skipped, not the rest.
	return slices.DeleteFunc(f.Gestures, func(g Gesture) bool { return CheckGesture(g) != nil }), nil
}

func SaveGestures(path string, gs []Gesture) error {
	b, err := json.MarshalIndent(map[string]any{"gestures": gs}, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return writeAtomic(path, append(b, '\n'), 0o644)
}

// SetGesture adds g, in place of old when that was being edited. One of the
// user's other gestures in the way is a *GestureConflict unless replace is set.
func SetGesture(gs []Gesture, g Gesture, old *Gesture, replace bool) ([]Gesture, error) {
	if err := CheckGesture(g); err != nil {
		return gs, err
	}
	var keep, clash []Gesture
	for _, x := range gs {
		switch {
		case x.same(g) || (old != nil && x.same(*old)):
		case x.Overlaps(g):
			clash = append(clash, x)
		default:
			keep = append(keep, x)
		}
	}
	if len(clash) > 0 && !replace {
		return gs, &GestureConflict{clash}
	}
	return append(keep, g), nil
}

type GestureConflict struct{ Existing []Gesture }

func (e *GestureConflict) Error() string {
	var s []string
	for _, g := range e.Existing {
		s = append(s, fmt.Sprintf("%d fingers %s (%s)", g.Fingers, g.Direction, g.Label()))
	}
	return "already used by " + strings.Join(s, ", ")
}

// ── Rendering ─────────────────────────────────────────────────────────

func gestureHeader(c string) string {
	return c + " Generated by anod from your gestures. Do not edit: change them in\n" + c + " Settings → Gestures or ~/.config/anoshell/gestures.json.\n"
}

var hyprDirs = map[string]string{"any": "swipe", "in": "pinchin", "out": "pinchout"}

// HyprlandGestures: Hyprland refuses a gesture an earlier one overlaps, so
// those are unset first; the bundled config notes which exist (ANO_GESTURES),
// as unsetting one that isn't there is a config error, pcall or not.
func HyprlandGestures(gs []Gesture, helpers string) string {
	var b strings.Builder
	b.WriteString(gestureHeader("--") + "\n")
	if slices.ContainsFunc(gs, func(g Gesture) bool {
		return strings.Contains(gestureText("hyprland", g.Action, g.Args, "left"), "layout_bind(")
	}) {
		b.WriteString(helpers + "\n")
	}
	b.WriteString("local function free(fingers, directions)\n\tfor _, d in ipairs(directions) do\n\t\tif (ANO_GESTURES or {})[fingers .. \" \" .. d] then\n\t\t\thl.gesture({ fingers = fingers, direction = d, action = \"unset\" })\n\t\tend\n\tend\nend\n")
	for _, g := range gs {
		if !GestureOn("hyprland", g) {
			continue
		}
		var over []string
		for _, d := range []string{"left", "right", "up", "down", "horizontal", "vertical", "any", "in", "out", "pinch"} {
			if (Gesture{Fingers: g.Fingers, Direction: d}).Overlaps(g) {
				name := d
				if n := hyprDirs[d]; n != "" {
					name = n
				}
				over = append(over, luaStr(name))
			}
		}
		fmt.Fprintf(&b, "free(%d, { %s })\n", g.Fingers, strings.Join(over, ", "))
		act := gestureText("hyprland", g.Action, g.Args, "")
		if act == "none" {
			continue
		}
		d := g.Direction
		if n := hyprDirs[d]; n != "" {
			d = n
		}
		fmt.Fprintf(&b, "hl.gesture({ fingers = %d, direction = %s, action = %s })\n", g.Fingers, luaStr(d), act)
	}
	return b.String()
}

// SwayGestures: a later bindgesture replaces an earlier one.
func SwayGestures(gs []Gesture) string {
	b := gestureHeader("#")
	for _, g := range gs {
		if !GestureOn("sway", g) {
			continue
		}
		for _, p := range gestureParts[g.Direction] {
			kind, d := "swipe", p
			if p == "in" || p == "out" {
				kind, d = "pinch", p+"ward"
			}
			b += fmt.Sprintf("bindgesture %s:%d:%s %s\n", kind, g.Fingers, d, gestureText("sway", g.Action, g.Args, p))
		}
	}
	return b
}

// mangoBundled are AnoShell's own gestures on mango. They are written here and
// not in ano.conf because mango runs every gesture that matches: one set in
// Settings has to take the bundled one's place, not join it.
var mangoBundled = []struct {
	fingers int
	part    string
	act     string
}{
	{3, "left", "focusdir,left"}, {3, "right", "focusdir,right"},
	{4, "right", "viewprev_have_client"}, {4, "left", "viewnext_have_client"},
	{4, "up", "enteroverview"}, {4, "down", "leaveoverview"},
}

func MangoGestures(gs []Gesture) string {
	b := "\n# Touchpad gestures (Settings → Gestures)\n"
	line := func(fingers int, part, act string) {
		if part == "in" || part == "out" {
			part += "ward"
		}
		b += fmt.Sprintf("gesturebind=none,%s,%d,%s\n", part, fingers, act)
	}
	for _, m := range mangoBundled {
		if !slices.ContainsFunc(gs, func(g Gesture) bool {
			return GestureOn("mango", g) && g.Overlaps(Gesture{Fingers: m.fingers, Direction: m.part})
		}) {
			line(m.fingers, m.part, m.act)
		}
	}
	for _, g := range gs {
		if !GestureOn("mango", g) || g.Action == "none" {
			continue
		}
		for _, p := range gestureParts[g.Direction] {
			line(g.Fingers, p, gestureText("mango", g.Action, g.Args, p))
		}
	}
	return b
}

func UmbrielGestures(gs []Gesture) string {
	b := gestureHeader("#")
	for _, n := range []struct {
		fingers int
		name    string
	}{{3, "three_finger"}, {4, "four_finger"}} {
		rows := ""
		for _, g := range gs {
			if g.Fingers != n.fingers || !GestureOn("umbriel", g) {
				continue
			}
			for _, p := range gestureParts[g.Direction] {
				rows += fmt.Sprintf("%s = %q\n", p, gestureText("umbriel", g.Action, g.Args, p))
			}
		}
		if rows != "" {
			b += "\n[input.touchpad.gestures." + n.name + "]\n" + rows
		}
	}
	return b
}

// EnsureGestures writes the gesture files that are missing or stale and reports
// whether any changed. A compositor without a config folder gets none, and
// none is written before the first gesture is set. (mango's are part of its
// binds file: Generate / EnsureBinds.)
func EnsureGestures(p Paths, helpers string) (bool, error) {
	gs, err := LoadGestures(p.Gestures)
	if err != nil {
		return false, err
	}
	wrote := false
	for _, f := range []struct{ path, text string }{{p.HyprGestures, HyprlandGestures(gs, helpers)}, {p.SwayGestures, SwayGestures(gs)}, {p.UmbrielGestures, UmbrielGestures(gs)}} {
		if f.path == "" {
			continue
		}
		if _, err := os.Stat(filepath.Dir(f.path)); err != nil {
			continue
		}
		old, err := os.ReadFile(f.path)
		if string(old) == f.text || (errors.Is(err, os.ErrNotExist) && len(gs) == 0) {
			continue
		}
		if err == nil && !strings.Contains(firstLine(string(old)), "Generated by anod") {
			continue // yours
		}
		if f.path == p.SwayGestures { // sway drops the whole config over one bad line
			if err := validateSway(f.text); err != nil {
				return wrote, err
			}
		}
		if err := writeAtomic(f.path, []byte(f.text), 0o644); err != nil {
			return wrote, err
		}
		wrote = true
	}
	return wrote, nil
}

// GesturesIncluded reports whether comp's config loads the generated gestures.
func GesturesIncluded(p Paths, comp string) bool {
	switch comp {
	case "hyprland":
		return fileMentions(p.HyprMain, "ano-managed-gestures.lua")
	case "sway":
		return fileMentions(p.SwayMain, "ano-managed-gestures.con")
	case "mango":
		return Included(p, "mango")
	case "umbriel":
		return fileMentions(p.UmbrielMain, "ano-managed-gestures.toml")
	}
	return false
}

// ── What the compositor config sets itself ────────────────────────────

// ConfigGesture is a gesture found in the compositor's own config, shown in
// Settings so it can be changed there.
type ConfigGesture struct {
	Gesture
	Text string `json:"text"` // the action as written, or in words
	File string `json:"file"` // "" = the compositor's own default
}

var (
	hyprGestureRE  = regexp.MustCompile(`(?s)hl\.gesture\(\{\s*fingers\s*=\s*(\d+)\s*,\s*direction\s*=\s*"(\w+)"\s*,\s*action\s*=\s*(?:"([^"\n]*)"|([^\n]*))`)
	luaCommentRE   = regexp.MustCompile(`(?m)^\s*--.*$`)
	swayGestureRE  = regexp.MustCompile(`(?m)^\s*bindgesture\s+(?:--\S+\s+)*(?:swipe|pinch):(\d+)(?::(\w+))?\s+(.+?)\s*$`)
	mangoGestureRE = regexp.MustCompile(`(?m)^\s*gesturebind\s*=\s*(?i:none)\s*,\s*(\w+)\s*,\s*(\d+)\s*,\s*(.+?)\s*$`)
	tomlLineRE     = regexp.MustCompile(`^(\w+)\s*=\s*"(\w+)"`)
	gestureNames   = map[string]string{"swipe": "any", "pinchin": "in", "pinchout": "out", "inward": "in", "outward": "out", "": "any"}
	gestureWords   = map[string]string{
		"workspace": "Switch workspaces, following your fingers", "move": "Move the window with your fingers", "resize": "Resize the window with your fingers",
		"float": "Toggle floating", "fullscreen": "Fullscreen", "close": "Close window", "workspaces": "Switch workspaces, following your fingers",
		"overview": "Overview", "overview_spread": "Windows of this workspace", "enteroverview": "Overview", "leaveoverview": "Close the overview",
		"viewprev_have_client": "Previous workspace", "viewnext_have_client": "Next workspace", "focusdir,left": "Focus left", "focusdir,right": "Focus right",
		"workspace next_on_output": "Next workspace", "workspace prev_on_output": "Previous workspace",
	}
)

// ConfigGestures reads comp's config files in the order it loads them.
func ConfigGestures(p Paths, comp string) []ConfigGesture {
	own := filepath.Join(filepath.Dir(p.Overrides), "compositors", comp)
	var out []ConfigGesture
	add := func(fingers, dir, text, file string) {
		n, _ := strconv.Atoi(fingers)
		if v, ok := gestureNames[dir]; ok {
			dir = v
		}
		g := Gesture{Fingers: n, Direction: dir}
		if gestureParts[dir] == nil {
			return
		}
		out = slices.DeleteFunc(out, func(c ConfigGesture) bool { return c.same(g) })
		if text == "unset" || text == "none" || strings.HasPrefix(text, "nop") {
			return
		}
		if w := gestureWords[text]; w != "" {
			text = w
		}
		out = append(out, ConfigGesture{g, text, file})
	}
	read := func(path string) string { b, _ := os.ReadFile(path); return string(b) }
	switch comp {
	case "hyprland":
		files := []string{p.HyprMain}
		for _, n := range []string{"env", "execs", "general", "rules", "colors", "keybinds"} {
			files = append(files, filepath.Join(own, n+".lua"))
		}
		for _, f := range files {
			for _, m := range hyprGestureRE.FindAllStringSubmatch(luaCommentRE.ReplaceAllString(read(f), ""), -1) {
				text := m[3]
				if m[4] != "" {
					text = "A Lua function"
					if _, says, ok := strings.Cut(m[4], "-- "); ok { // its comment says what it does
						text = strings.TrimSpace(says)
					}
				}
				add(m[1], m[2], text, filepath.Base(f))
			}
		}
	case "sway":
		for _, f := range []string{p.SwayMain, filepath.Join(own, "custom.conf")} {
			for _, m := range swayGestureRE.FindAllStringSubmatch(read(f), -1) {
				add(m[1], m[2], m[3], filepath.Base(f))
			}
		}
	case "mango":
		for _, m := range mangoBundled {
			add(strconv.Itoa(m.fingers), m.part, m.act, "")
		}
		for _, m := range mangoGestureRE.FindAllStringSubmatch(read(filepath.Join(own, "custom.conf")), -1) {
			add(m[2], strings.ToLower(m[1]), m[3], "custom.conf")
		}
	case "umbriel":
		for _, d := range []string{"up", "down", "left", "right"} {
			add("3", d, "workspaces", "")
		}
		add("4", "up", "overview", "")
		add("4", "down", "overview_spread", "")
		for _, f := range []string{filepath.Join(own, "custom.toml"), p.UmbrielMain} {
			fingers := ""
			for _, l := range strings.Split(read(f), "\n") {
				l = strings.TrimSpace(l)
				if strings.HasPrefix(l, "[") {
					fingers = map[string]string{"[input.touchpad.gestures.three_finger]": "3", "[input.touchpad.gestures.four_finger]": "4"}[l]
				} else if m := tomlLineRE.FindStringSubmatch(l); m != nil && fingers != "" {
					add(fingers, m[1], m[2], filepath.Base(f))
				}
			}
		}
	}
	return out
}

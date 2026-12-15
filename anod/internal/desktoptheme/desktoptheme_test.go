package desktoptheme

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"ano/anod/internal/config"
	"ano/anod/internal/display"
)

// The vectors shared with services/desktopThemes/tone.js (scripts/dev/test-desktop-theme-tone.js),
// made with Qt's own colour conversions.
func TestToneVectors(t *testing.T) {
	b, err := os.ReadFile("../../../scripts/dev/fixtures/desktop-themes/tone-vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	var vs []struct {
		Tone            string
		Palette         map[string]string
		Accent, Accent2 string
	}
	if err := json.Unmarshal(b, &vs); err != nil {
		t.Fatal(err)
	}
	if len(vs) == 0 {
		t.Fatal("no vectors")
	}
	for _, v := range vs {
		a, a2 := Tone(v.Tone, v.Palette)
		if a != v.Accent || a2 != v.Accent2 {
			t.Errorf("Tone(%q, %v) = %s %s, want %s %s", v.Tone, v.Palette, a, a2, v.Accent, v.Accent2)
		}
	}
	if a, a2 := Tone("nonsense", map[string]string{"primary": "#112233", "tertiary": "#445566"}); a != "#112233" || a2 != "#445566" {
		t.Errorf("unknown tone: %s %s", a, a2)
	}
	Tone("neon", map[string]string{}) // no palette: no panic
}

func writeTheme(t *testing.T, root, id, body string) {
	t.Helper()
	d := filepath.Join(root, id)
	if err := os.MkdirAll(d, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(d, "theme.json"), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func cfg(t *testing.T, s string) map[string]any {
	t.Helper()
	m, err := config.Parse([]byte(s))
	if err != nil {
		t.Fatal(err)
	}
	return m
}

const neonNoir = `{
  "name": "Neon Noir", "tone": "neon",
  "overrides": { "corners": { "appearance.radius.levels.windows": 0, "appearance.radius.levels.panels": 0 } },
  "window": { "rounding": 0, "range": 26, "power": 2, "glow": "accent", "glowAlpha": "80", "inactive": "000000aa", "dim": 0.12,
    "border": { "active": ["accent", "accent2"], "angle": 135, "inactive": "background", "inactiveAlpha": "cc" } }
}`

const hud = `{ "name": "HUD", "window": { "rounding": 0, "range": 22, "power": 2, "glow": "primary", "glowAlpha": "70", "inactive": "00000066" } }`

var pal = map[string]string{"primary": "#a8c8ff", "tertiary": "#dcbce0", "background": "#111318", "on_surface": "#e2e2e9"}

func TestActiveAndOverrides(t *testing.T) {
	user, bundled := t.TempDir(), t.TempDir()
	writeTheme(t, bundled, "neon-noir", neonNoir)
	writeTheme(t, user, "neon-noir", `{"name": "Mine"}`) // same id: yours wins
	writeTheme(t, bundled, "hud", hud)
	writeTheme(t, bundled, "broken", `{"name": "Broken", "overrides": {"corners": {"appearance.radius.levels.windows": "big"}}}`)
	writeTheme(t, bundled, "unknown-key", `{"name": "U", "overrides": {"corners": {"no.such.key": 1}}}`)
	writeTheme(t, bundled, "nameless", `{"overrides": {}}`)
	dirs := []string{user, bundled}

	if p, err := Active(cfg(t, `{}`), dirs); p != nil || err != nil {
		t.Fatalf("no id: %v %v", p, err)
	}
	if p, err := Active(cfg(t, `{"desktopTheme":{"id":"neon-noir"}}`), dirs); err != nil || p.Name != "Mine" {
		t.Fatalf("user package first: %+v %v", p, err)
	}
	for _, id := range []string{"broken", "unknown-key", "nameless", "missing"} {
		if p, err := Active(cfg(t, `{"desktopTheme":{"id":"`+id+`"}}`), dirs); p != nil || err == nil {
			t.Errorf("%s must count as no theme with an error: %v %v", id, p, err)
		}
	}

	p, err := Active(cfg(t, `{"desktopTheme":{"id":"neon-noir"}}`), []string{bundled})
	if err != nil {
		t.Fatal(err)
	}
	m := cfg(t, `{"desktopTheme":{"id":"neon-noir"},"appearance":{"radius":{"levels":{"windows":12}}}}`)
	p.Apply(m)
	if config.Int(m, "appearance.radius.levels.windows", -1) != 0 {
		t.Errorf("corners part on: rounding %v", config.Int(m, "appearance.radius.levels.windows", -1))
	}
	m = cfg(t, `{"desktopTheme":{"id":"neon-noir","parts":{"corners":false}},"appearance":{"radius":{"levels":{"windows":12}}}}`)
	p.Apply(m)
	if config.Int(m, "appearance.radius.levels.windows", -1) != 12 {
		t.Errorf("corners part off: the saved value stays")
	}
	// The window block's rounding is the Corners part's (overrides.corners first).
	h := load(t, hud)
	for _, c := range []struct {
		cfg  string
		want int
	}{
		{`{"desktopTheme":{"id":"x"},"appearance":{"radius":{"levels":{"windows":12}}}}`, 0},
		{`{"desktopTheme":{"id":"x","parts":{"windows":false}},"appearance":{"radius":{"levels":{"windows":12}}}}`, 0},
		{`{"desktopTheme":{"id":"x","parts":{"corners":false}},"appearance":{"radius":{"levels":{"windows":12}}}}`, 12},
	} {
		m := cfg(t, c.cfg)
		h.Apply(m)
		if got := config.Int(m, "appearance.radius.levels.windows", -1); got != c.want {
			t.Errorf("%s: window rounding %d, want %d", c.cfg, got, c.want)
		}
	}
	both := load(t, `{"name":"b","overrides":{"corners":{"appearance.radius.levels.windows":3}},"window":{"rounding":0}}`)
	m = cfg(t, `{}`)
	both.Apply(m)
	if config.Int(m, "appearance.radius.levels.windows", -1) != 3 {
		t.Errorf("overrides.corners wins over window.rounding")
	}
	if !h.Reaches(cfg(t, `{"desktopTheme":{"parts":{"windows":false}}}`)) || h.Reaches(cfg(t, `{"desktopTheme":{"parts":{"windows":false,"corners":false}}}`)) || (*Package)(nil).Reaches(cfg(t, `{}`)) {
		t.Errorf("Reaches")
	}
}

// Atelier installs into <id>~<n>/ (install.go); like the shell's
// PackageRegistry, the highest <n> in a dir wins and yours beats bundled.
func TestFindAtelierFolders(t *testing.T) {
	user, bundled := t.TempDir(), t.TempDir()
	writeTheme(t, bundled, "x", `{"name": "Bundled"}`)
	writeTheme(t, user, "x~1", `{"name": "One"}`)
	writeTheme(t, user, "x~10", `{"name": "Ten"}`)
	writeTheme(t, user, "x~2", `{"name": "Two"}`)
	writeTheme(t, user, "x~3x", `{"name": "Not a version"}`)
	writeTheme(t, user, "xy~99", `{"name": "Other id"}`)
	if err := os.MkdirAll(filepath.Join(user, "x~11"), 0o755); err != nil { // no theme.json: skipped
		t.Fatal(err)
	}
	p, err := Active(cfg(t, `{"desktopTheme":{"id":"x"}}`), []string{user, bundled})
	if err != nil || p.Name != "Ten" || p.ID != "x" || filepath.Base(p.Dir) != "x~10" {
		t.Fatalf("highest ~n: %+v %v", p, err)
	}
	if p, err := Find("x", []string{bundled}); err != nil || p.Name != "Bundled" {
		t.Fatalf("bundled: %+v %v", p, err)
	}
	writeTheme(t, user, "y~4", `{"name": "Y", "id": "z"}`)
	if p, err := Find("y", []string{user}); p != nil || err == nil {
		t.Errorf("manifest id not matching its folder must be refused (as in the shell): %v %v", p, err)
	}
}

func load(t *testing.T, body string) *Package {
	t.Helper()
	root := t.TempDir()
	writeTheme(t, root, "x", body)
	p, err := Find("x", []string{root})
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestWindowTheme(t *testing.T) {
	on := cfg(t, `{"desktopTheme":{"id":"x"}}`)
	got := load(t, neonNoir).WindowTheme(on, pal)
	// neon tone of #a8c8ff / #dcbce0 on a dark background (tone-vectors.json).
	acc, acc2 := Tone("neon", pal)
	want := &display.WindowTheme{ID: "x", Shadow: acc[1:] + "80", Range: 26, Power: 2, Inactive: "000000aa", Dim: 0.12,
		Active: []string{acc[1:] + "ff", acc2[1:] + "ff"}, Angle: 135, InactiveBorder: "111318cc", TitleBg: "111318", TitleFg: "e2e2e9"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("neon noir:\n got %+v\nwant %+v", got, want)
	}

	// Colours part off: the palette's accents as they are.
	off := cfg(t, `{"desktopTheme":{"id":"x","parts":{"colours":false}}}`)
	if got := load(t, neonNoir).WindowTheme(off, pal); got.Shadow != "a8c8ff80" || got.Active[1] != "dcbce0ff" {
		t.Errorf("colours off: %+v", got)
	}
	// Windows part off: nothing.
	if got := load(t, neonNoir).WindowTheme(cfg(t, `{"desktopTheme":{"id":"x","parts":{"windows":false}}}`), pal); got != nil {
		t.Errorf("windows off: %+v", got)
	}
	// No window block: nothing.
	if got := load(t, `{"name":"n"}`).WindowTheme(on, pal); got != nil {
		t.Errorf("no window block: %+v", got)
	}
	// A new palette: new colours.
	pal2 := map[string]string{"primary": "#ffb4ab", "tertiary": "#ffb4a8", "background": "#1a1110"}
	if got := load(t, hud).WindowTheme(on, pal2); got.Shadow != "ffb4ab70" || got.Inactive != "00000066" {
		t.Errorf("hud, new palette: %+v", got)
	}
	// Unknown roles and bad hex are skipped, not a crash.
	odd := load(t, `{"name":"o","window":{"range":5,"power":1,"glow":"nope","glowAlpha":"70","inactive":"zz",
		"border":{"active":["nope","primary"],"inactive":"nope"}}}`).WindowTheme(on, pal)
	if odd.Shadow != "" || odd.Inactive != "" || !reflect.DeepEqual(odd.Active, []string{"a8c8ffff"}) || odd.InactiveBorder != "" || odd.Angle != 45 {
		t.Errorf("odd roles: %+v", odd)
	}
	// A fixed shadow colour (his `shadow`) instead of a glow.
	if got := load(t, `{"name":"s","window":{"range":5,"power":1,"shadow":"0000003a"}}`).WindowTheme(on, pal); got.Shadow != "0000003a" {
		t.Errorf("fixed shadow: %+v", got)
	}
}

// The bundled Neon Noir package (desktop-themes/neon-noir): its window glow and duotone border are
// the neon tone of the palette, the osaka-jade-dark vector of tone-vectors.json.
func TestBundledNeonNoir(t *testing.T) {
	p, err := Find("neon-noir", []string{"../../../desktop-themes"})
	if err != nil {
		t.Fatal(err)
	}
	jade := map[string]string{"primary": "#2dd5b7", "tertiary": "#549e6a", "background": "#111c18", "on_surface": "#d8e6df"}
	got := p.WindowTheme(cfg(t, `{"desktopTheme":{"id":"neon-noir"}}`), jade)
	want := &display.WindowTheme{ID: "neon-noir", Shadow: "3dffdc80", Range: 26, Power: 2, Inactive: "000000aa", Dim: 0.12,
		Active: []string{"3dffdcff", "ff3dbdff"}, Angle: 135, InactiveBorder: "111c18cc", TitleBg: "111c18", TitleFg: "d8e6df"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("neon-noir:\n got %+v\nwant %+v", got, want)
	}
}

// The bundled Broadsheet package: a hard black offset shadow, the print tone's ink border
// (the material-ocean vector of tone-vectors.json is dark: newsprint).
func TestBundledBroadsheet(t *testing.T) {
	p, err := Find("broadsheet", []string{"../../../desktop-themes"})
	if err != nil {
		t.Fatal(err)
	}
	pal := map[string]string{"primary": "#a8c8ff", "tertiary": "#dcbce0", "background": "#111318", "outline": "#8e9099", "on_surface": "#e2e2e9"}
	got := p.WindowTheme(cfg(t, `{"desktopTheme":{"id":"broadsheet"}}`), pal)
	want := &display.WindowTheme{ID: "broadsheet", Shadow: "000000a0", Range: 2, Power: 1, Inactive: "00000070", Offset: []int{7, 7}, Sharp: true,
		Active: []string{"ece6d6ff"}, Angle: 45, InactiveBorder: "8e9099aa", TitleBg: "111318", TitleFg: "e2e2e9"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("broadsheet:\n got %+v\nwant %+v", got, want)
	}
}

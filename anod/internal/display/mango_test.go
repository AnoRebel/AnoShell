package display

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// testEDID: "BOE", serial 1234, 30×20 cm, a 1920×1200 detailed timing,
// the name "Panel" and a standard 1280×1024@60 timing.
func testEDID() []byte {
	b := make([]byte, 128)
	copy(b, edidHeader)
	id := uint16('B'-'@')<<10 | uint16('O'-'@')<<5 | uint16('E'-'@')
	b[8], b[9] = byte(id>>8), byte(id)
	b[12] = 0xd2 // 1234
	b[13] = 0x04
	b[21], b[22] = 30, 20
	for i := 38; i < 54; i++ {
		b[i] = 1
	}
	b[38], b[39] = 1280/8-31, 0x80 // 5:4, 60 Hz
	d := b[54:72]
	d[0], d[1] = byte(15413&0xff), byte(15413>>8) // 154.13 MHz
	d[2], d[3], d[4] = 1920&0xff, 160, (1920>>8)<<4
	d[5], d[6], d[7] = 1200&0xff, 35, (1200>>8)<<4
	n := b[72:90]
	n[3] = 0xfc
	copy(n[5:], "Panel\n     ")
	return b
}

func TestParseEDID(t *testing.T) {
	mk, model, serial, w, h, modes := parseEDID(testEDID())
	if mk != "BOE" || model != "Panel" || serial != "1234" || w != 300 || h != 200 ||
		!slices.Equal(modes, []string{"1920x1200@60.001", "1280x1024@60.000"}) {
		t.Fatal(mk, model, serial, w, h, modes)
	}
	if mk, _, _, _, _, modes := parseEDID([]byte("junk")); mk != "" || modes != nil {
		t.Fatal("junk parsed")
	}
}

func TestMango(t *testing.T) {
	dir := t.TempDir()
	drm := filepath.Join(dir, "drm", "card1-eDP-1")
	os.MkdirAll(drm, 0o755)
	os.WriteFile(filepath.Join(drm, "edid"), testEDID(), 0o644)
	os.WriteFile(filepath.Join(drm, "enabled"), []byte("enabled\n"), 0o644)
	os.WriteFile(filepath.Join(drm, "modes"), []byte("1920x1200\n1280x720\n"), 0o644)
	sample, err := os.ReadFile("testdata/mango_monitors.json")
	if err != nil {
		t.Fatal(err)
	}
	custom := filepath.Join(dir, "custom.conf")
	os.WriteFile(custom, []byte("# mine\nmonitor_rule=name:^HDMI-A-1$,scale:1\n"), 0o644)
	var checked string
	reloads := 0
	m := Mango{
		Run:    func(args ...string) ([]byte, error) { return sample, nil },
		File:   filepath.Join(dir, "mango", "ano-managed-outputs.conf"),
		Custom: custom,
		DRM:    filepath.Join(dir, "drm"),
		Reload: func() error { reloads++; return nil },
		Check: func(p string) error {
			b, _ := os.ReadFile(p)
			checked = string(b)
			return nil
		},
	}
	outs, err := m.Current()
	if err != nil || len(outs) != 2 {
		t.Fatal(outs, err)
	}
	e := outs[1] // sorted: HDMI-A-1, eDP-1
	if e.Name != "eDP-1" || e.Width != 1920 || e.Height != 1200 || e.Scale != 1.25 || e.Refresh != 60.001 ||
		e.Make != "BOE" || e.Serial != "1234" || !e.Enabled || !slices.Contains(e.Modes, "1280x720@60.000") {
		t.Fatalf("%+v", e)
	}
	if h := outs[0]; h.Width != 1920 || h.Height != 1080 || h.X != 1536 || h.Refresh != 0 || h.Make != "" {
		t.Fatalf("no sysfs: %+v", h)
	}

	e.Scale, e.Transform, e.VRR = 1.5, 1, true
	if err := m.Apply([]Output{e}); err != nil || reloads != 1 {
		t.Fatal(err, reloads)
	}
	want := "monitor_rule=name:^eDP-1$,width:1920,height:1200,refresh:60.001,x:0,y:0,scale:1.5,rr:1,vrr:1\n"
	got, _ := os.ReadFile(m.File)
	if string(got) != checked || !strings.Contains(checked, want) || !strings.Contains(checked, "# HDMI-A-1: its rule is in your custom.conf (Settings edits it there)\n") {
		t.Fatalf("%q", got)
	}
	if line, _ := mangoRule(Output{Name: "DP-2"}); line != "monitor_rule=name:^DP-2$,disable:1" {
		t.Fatal(line)
	}
	if _, err := mangoRule(Output{Name: "x,scale:9", Enabled: true, Scale: 1}); err == nil {
		t.Fatal("bad name accepted")
	}

	// custom.conf's monitor: its line there is rewritten, the rest kept.
	h := outs[0]
	h.Scale = 2
	if err := m.Apply([]Output{h}); err != nil || reloads != 2 {
		t.Fatal(err, reloads)
	}
	if got, _ := os.ReadFile(custom); !strings.HasPrefix(string(got), "# mine\nmonitor_rule=name:^HDMI-A-1$,") || !strings.Contains(string(got), ",scale:2,") {
		t.Fatalf("custom.conf not edited in place: %q", got)
	}
	// mango refuses the file: not written live.
	m.Check = func(string) error { return errors.New("Unknown keyword") }
	os.Remove(m.File)
	if err := m.Apply([]Output{e}); err == nil {
		t.Fatal("refusal ignored")
	}
	if _, err := os.Stat(m.File); err == nil {
		t.Fatal("refused file written")
	}
}

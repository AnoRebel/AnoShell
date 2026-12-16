package display

import (
	"errors"
	"os"
	"strings"
	"testing"
)

// fakeUmbriel answers `outputs --json` from testdata and records config calls,
// refusing any `config set` whose key and value match refuse.
func fakeUmbriel(t *testing.T, refuse string) (Umbriel, *[]string) {
	b, err := os.ReadFile("testdata/umbriel_outputs.json")
	if err != nil {
		t.Fatal(err)
	}
	var calls []string
	return Umbriel{Run: func(args ...string) ([]byte, error) {
		if args[0] == "outputs" {
			return b, nil
		}
		if args[1] == "get" { // WL-1 has a VRR policy, stream has no section
			if args[3] == `output."WL-1".vrr` {
				return []byte(`{"override":false,"value":"fullscreen"}`), nil
			}
			return nil, errors.New("error: unknown config key: " + args[3])
		}
		c := strings.Join(args, " ")
		calls = append(calls, c)
		if refuse != "" && c == "config set "+refuse {
			return nil, errors.New("error: out of range")
		}
		return nil, nil
	}}, &calls
}

func TestUmbrielCurrent(t *testing.T) {
	u, _ := fakeUmbriel(t, "")
	outs, err := u.Current()
	if err != nil || len(outs) != 2 {
		t.Fatal(outs, err)
	}
	wl, st := outs[0], outs[1]
	if wl.Name != "WL-1" || wl.Width != 1266 || wl.Height != 740 || wl.Refresh != 0 || wl.X != 2266 || !wl.VRR || !wl.Enabled || wl.Scale != 1 {
		t.Fatalf("%+v", wl)
	}
	if st.Name != "stream" || st.Refresh != 30 || st.VRR || st.Modes[0] != "1000x700@30.000" || st.X != 1266 {
		t.Fatalf("%+v", st)
	}
}

func TestUmbrielApply(t *testing.T) {
	u, calls := fakeUmbriel(t, "")
	outs, _ := u.Current()
	if err := u.Apply(outs); err != nil || strings.Join(*calls, "\n") != `config set output."WL-1".position [2266, 0]`+"\n"+`config set output."stream".position [1266, 0]` {
		t.Fatalf("unchanged sets only the positions: %q %v", *calls, err)
	}
	*calls = nil
	st := outs[1]
	st.Width, st.Height, st.Refresh, st.Scale, st.Transform, st.X, st.Y = 1920, 1080, 59.94, 1.25, 5, 0, -1080
	wl := outs[0]
	wl.Enabled = false
	if err := u.Apply([]Output{st, wl}); err != nil {
		t.Fatal(err)
	}
	want := []string{
		`config set output."stream".mode "1920x1080@59.940"`,
		`config set output."stream".scale 1.25`,
		`config set output."stream".transform "flipped-90"`,
		`config set output."stream".position [0, -1080]`,
		`config set output."WL-1".enabled false`,
	}
	if strings.Join(*calls, "\n") != strings.Join(want, "\n") {
		t.Fatalf("got\n%s", strings.Join(*calls, "\n"))
	}
	// A virtual output's mode has no refresh; VRR on is "always".
	*calls = nil
	wl = outs[0]
	wl.Width, wl.VRR = 1280, false
	u.Apply([]Output{wl})
	if strings.Join(*calls, "\n") != `config set output."WL-1".mode "1280x740"`+"\n"+`config set output."WL-1".position [2266, 0]`+"\n"+`config set output."WL-1".vrr "disabled"` {
		t.Fatalf("%q", *calls)
	}
}

func TestUmbrielValidatesFirst(t *testing.T) {
	u, calls := fakeUmbriel(t, "")
	outs, _ := u.Current()
	bad := outs[1]
	bad.Scale = 5
	ok := outs[0]
	ok.Scale = 2
	for _, o := range []Output{bad, {Name: `x".scale`, Enabled: true, Width: 1, Height: 1, Scale: 1}} {
		if err := u.Apply([]Output{ok, o}); err == nil || len(*calls) != 0 {
			t.Fatalf("%+v: %v %q", o, err, *calls)
		}
	}
}

func TestUmbrielRefusalRollsBack(t *testing.T) {
	u, calls := fakeUmbriel(t, `output."stream".position [5, 5]`)
	outs, _ := u.Current()
	st := outs[1]
	st.Scale, st.X, st.Y = 2, 5, 5
	wl := outs[0]
	wl.Scale = 1.5
	nw := Output{Name: "HDMI-A-1", Enabled: true, Width: 1920, Height: 1080, Refresh: 60, Scale: 1}
	err := u.Apply([]Output{wl, nw, st})
	var rb rolledBack
	if err == nil || !errors.As(err, &rb) {
		t.Fatalf("want a rolled-back error, got %v", err)
	}
	got := strings.Join(*calls, "\n")
	// The new output (unknown to umbriel) is unset; the others get their old values.
	for _, w := range []string{
		`config set output."stream".position [5, 5]` + "\n" +
			`config set output."stream".scale 1` + "\n" +
			`config unset output."HDMI-A-1".vrr`,
		`config unset output."HDMI-A-1".enabled` + "\n" + `config set output."WL-1".position [2266, 0]` + "\n" + `config set output."WL-1".scale 1`,
	} {
		if !strings.Contains(got, w) {
			t.Fatalf("missing\n%s\nin\n%s", w, got)
		}
	}
	if !strings.HasSuffix(got, `config set output."WL-1".scale 1`) {
		t.Fatalf("rollback order:\n%s", got)
	}
}

// Service: a refusal the backend undid isn't re-applied over.
func TestServiceUmbrielRefusal(t *testing.T) {
	u, calls := fakeUmbriel(t, `output."stream".scale 3`)
	s := &Service{Backend: u, Profiles: t.TempDir() + "/p.json"}
	outs, _ := u.Current()
	st := outs[1]
	st.Scale = 3
	if _, err := s.Apply([]Output{st}); err == nil {
		t.Fatal("refusal not reported")
	}
	if len(*calls) != 1 {
		t.Fatalf("Service re-applied after a rollback: %q", *calls)
	}
}

// The cursor: umbriel config set (live; overrides end with umbriel, so anod
// puts the configured one back when it starts).
func TestUmbrielCursor(t *testing.T) {
	u, _ := fakeUmbriel(t, "")
	var ran []string
	s := &Service{Backend: u, Profiles: t.TempDir() + "/p.json",
		Exec: func(n string, a ...string) error { ran = append(ran, n+" "+strings.Join(a, " ")); return nil }}
	if err := s.SetCursor(Cursor{Theme: "Adwaita", Size: 36}); err != nil {
		t.Fatal(err)
	}
	got := strings.Join(ran, "\n")
	for _, want := range []string{`umbriel config set input.cursor.theme "Adwaita"`, "umbriel config set input.cursor.size 36"} {
		if !strings.Contains(got, want) {
			t.Errorf("missing %q in:\n%s", want, got)
		}
	}
	ran = nil
	s = &Service{Backend: u, Cursor: func() *Cursor { return &Cursor{Theme: "Bibata", Size: 24} },
		Exec: func(n string, a ...string) error { ran = append(ran, n+" "+strings.Join(a, " ")); return nil }}
	s.RestoreCursor()
	if strings.Join(ran, "\n") != "umbriel config set input.cursor.theme \"Bibata\"\numbriel config set input.cursor.size 24" {
		t.Errorf("restore ran: %q", ran)
	}
}

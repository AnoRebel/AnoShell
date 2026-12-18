package display

import (
	"strings"
	"testing"
)

func TestGuessScale(t *testing.T) {
	for _, c := range []struct {
		w, h, wmm, hmm int
		want           float64
	}{
		{1920, 1200, 302, 189, 1.25}, // 14" laptop
		{1920, 1080, 527, 296, 1},    // 24" monitor
		{3840, 2160, 600, 340, 1.5},  // 27" 4K
		{2880, 1800, 302, 189, 1.75}, // 14" HiDPI laptop
		{1920, 1080, 16, 9, 1},       // aspect ratio, not a size
		{1920, 1080, 0, 0, 1},        // unknown
	} {
		if g := GuessScale(c.w, c.h, c.wmm, c.hmm); g != c.want {
			t.Errorf("%+v: got %g", c, g)
		}
	}
}

const umbrielTwo = `[
 {"name":"HDMI-A-1","make":"AOC","model":"24","serial":"1","enabled":true,"scale":1.0,"transform":"normal",
  "position":{"x":1920,"y":0},"physical_size":{"width_mm":527,"height_mm":296},
  "modes":[{"width":1920,"height":1080,"refresh_mhz":60000,"current":true}]},
 {"name":"eDP-1","make":"BOE","model":"x","serial":"","enabled":true,"scale":1.0,"transform":"normal",
  "position":{"x":0,"y":0},"physical_size":{"width_mm":302,"height_mm":189},
  "modes":[{"width":1920,"height":1200,"refresh_mhz":60000,"current":true}]}]`

func fakeUmbrielTwo(scaleSet bool) (Umbriel, *[]string) {
	var calls []string
	return Umbriel{Run: func(args ...string) ([]byte, error) {
		if args[0] == "outputs" {
			return []byte(umbrielTwo), nil
		}
		if len(args) > 1 && args[1] == "dump" {
			// Like umbriel: unset keys are absent from the file/override layers
			// (effective holds defaults, which must not count as set).
			if scaleSet {
				return []byte(`{"base":{"output":{"eDP-1":{"scale":1.0}}},"overrides":{},"runtime_overrides":{},"effective":{}}`), nil
			}
			return []byte(`{"base":{},"overrides":{},"runtime_overrides":{},"effective":{"output":{"eDP-1":{"scale":1.0}}}}`), nil
		}
		if args[1] == "get" {
			// umbriel prints the default for an unset key: never an error.
			return []byte(`{"override":false,"value":"1.0"}`), nil
		}
		calls = append(calls, strings.Join(args, " "))
		return nil, nil
	}}, &calls
}

func TestUmbrielAutoScale(t *testing.T) {
	u, calls := fakeUmbrielTwo(false)
	s := &Service{Backend: u, Profiles: t.TempDir() + "/p.json"}
	name, err := s.OutputsChanged()
	if err != nil || name != "automatic scale" {
		t.Fatal(name, err)
	}
	got := strings.Join(*calls, "\n")
	for _, w := range []string{`output."eDP-1".scale 1.25`, `output."eDP-1".position [0, 0]`, `output."HDMI-A-1".position [1536, 0]`} {
		if !strings.Contains(got, w) {
			t.Errorf("missing %s in\n%s", w, got)
		}
	}
	if strings.Contains(got, `"HDMI-A-1".scale`) {
		t.Errorf("the 24\" monitor stays at 1:\n%s", got)
	}

	// A scale in umbriel's config (even 1) is the user's: left alone.
	u, calls = fakeUmbrielTwo(true)
	s = &Service{Backend: u, Profiles: t.TempDir() + "/p.json"}
	if name, err := s.OutputsChanged(); err != nil || name != "" || len(*calls) != 0 {
		t.Fatal(name, err, *calls)
	}
}

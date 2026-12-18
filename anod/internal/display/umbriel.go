package display

import (
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os/exec"
	"sort"
	"strconv"
	"strings"
)

// ── Umbriel ───────────────────────────────────────────────────────────
// `umbriel outputs --json` to read; runtime overrides to apply
// (`umbriel config set 'output."NAME".scale' 1.25`, every key and value an
// argument). Overrides live until umbriel exits and are never written to its
// config, so there is no managed file: anod reapplies the saved profile at
// startup and on hotplug instead (OutputsChanged). Umbriel refuses a value
// that produces any error or warning; Apply then sets the values it already
// changed back, so a refusal never leaves a half-applied batch.

type Umbriel struct {
	Run func(args ...string) ([]byte, error)
}

func (u Umbriel) run(args ...string) ([]byte, error) {
	if u.Run != nil {
		return u.Run(args...)
	}
	b, err := exec.Command("umbriel", args...).CombinedOutput()
	if err != nil {
		if msg := strings.TrimSpace(string(b)); msg != "" {
			return b, errors.New(msg)
		}
	}
	return b, err
}

func (Umbriel) Name() string { return "umbriel" }

func (u Umbriel) Current() ([]Output, error) {
	b, err := u.run("outputs", "--json")
	if err != nil {
		return nil, err
	}
	var list []struct {
		Name, Make, Model, Serial string
		Enabled                   bool
		Scale                     float64
		Transform                 string
		Position                  struct{ X, Y int }
		PhysicalSize              struct {
			WidthMM  int `json:"width_mm"`
			HeightMM int `json:"height_mm"`
		} `json:"physical_size"`
		Modes []struct {
			Width, Height int
			RefreshMHz    int `json:"refresh_mhz"`
			Current       bool
		}
	}
	if err := json.Unmarshal(b, &list); err != nil {
		return nil, err
	}
	out := make([]Output, 0, len(list))
	for _, m := range list {
		o := Output{Name: m.Name, Make: m.Make, Model: m.Model, Serial: m.Serial, Enabled: m.Enabled,
			X: m.Position.X, Y: m.Position.Y, Scale: m.Scale, VRR: u.vrr(m.Name),
			WidthMM: m.PhysicalSize.WidthMM, HeightMM: m.PhysicalSize.HeightMM}
		if o.Scale <= 0 {
			o.Scale = 1
		}
		for i, t := range niriTransforms { // umbriel's names are niri's
			if t == m.Transform {
				o.Transform = i
			}
		}
		for _, md := range m.Modes {
			o.Modes = append(o.Modes, fmt.Sprintf("%dx%d@%.3f", md.Width, md.Height, float64(md.RefreshMHz)/1000))
			if md.Current {
				o.Width, o.Height, o.Refresh = md.Width, md.Height, float64(md.RefreshMHz)/1000
			}
		}
		out = append(out, o)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

// vrr reads the output's VRR policy: adaptive_sync in `outputs` says what the
// monitor can do, not what is asked of it. No value (no output section, or
// one by monitor identity, which this doesn't follow) is the default, off.
func (u Umbriel) vrr(name string) bool {
	b, err := u.run("config", "get", "--json", `output."`+name+`".vrr`)
	if err != nil {
		return false
	}
	var v struct{ Value string }
	return json.Unmarshal(b, &v) == nil && v.Value != "" && v.Value != "disabled"
}

// AutoScale gives monitors left at umbriel's default scale (1, no scale in
// its config and no override) the scale niri would pick, and packs a row of
// monitors left to right again so the scaled one leaves no gap.
// ponytail: re-packs only a single row (all at y=0, umbriel's own placement);
// any other layout keeps its positions.
func (u Umbriel) AutoScale(cur []Output) []Output {
	// `config get` prints the built-in default for an unset key, so it can't
	// tell "unset" from "set to 1": look in the dump's file and override layers.
	b, err := u.run("config", "dump")
	if err != nil {
		return nil
	}
	var dump map[string]json.RawMessage
	if json.Unmarshal(b, &dump) != nil {
		return nil
	}
	setScale := func(name string) bool {
		for _, layer := range []string{"base", "overrides", "runtime_overrides"} {
			var l struct {
				Output map[string]map[string]json.RawMessage `json:"output"`
			}
			if json.Unmarshal(dump[layer], &l) == nil {
				if _, ok := l.Output[name]["scale"]; ok {
					return true
				}
			}
		}
		return false
	}
	out := append([]Output{}, cur...)
	changed := false
	for i, o := range out {
		if !o.Enabled || o.Scale != 1 {
			continue
		}
		if setScale(o.Name) {
			continue // the config or an override sets it, even to 1
		}
		if g := GuessScale(o.Width, o.Height, o.WidthMM, o.HeightMM); g != 1 {
			out[i].Scale, changed = g, true
		}
	}
	if !changed {
		return nil
	}
	row := true
	for _, o := range out {
		row = row && (!o.Enabled || o.Y == 0)
	}
	if row {
		sort.SliceStable(out, func(i, j int) bool { return out[i].X < out[j].X })
		x := 0
		for i, o := range out {
			if o.Enabled {
				out[i].X = x
				w := o.Width
				if o.Transform%2 == 1 {
					w = o.Height
				}
				x += int(math.Round(float64(w) / o.Scale))
			}
		}
	}
	return out
}

// umbrielSet is one `config set`: the key, the new TOML value and the value
// to set back if a later one is refused ("" when the output wasn't known).
type umbrielSet struct{ key, value, old string }

func umbrielMode(o Output) string {
	if o.Refresh > 0 {
		return strconv.Quote(fmt.Sprintf("%dx%d@%.3f", o.Width, o.Height, o.Refresh))
	}
	return strconv.Quote(fmt.Sprintf("%dx%d", o.Width, o.Height)) // virtual output: umbriel keeps the pacing
}

func umbrielVRR(on bool) string {
	if on {
		return `"always"`
	}
	return `"disabled"`
}

// umbrielSets checks every output and lists the overrides that change
// something (nothing runs before all of them are valid).
func umbrielSets(outs, cur []Output) ([]umbrielSet, error) {
	byName := map[string]Output{}
	for _, c := range cur {
		byName[c.Name] = c
	}
	var sets []umbrielSet
	for _, o := range outs {
		if o.Name == "" || strings.ContainsAny(o.Name, "\"\\") || strings.IndexFunc(o.Name, func(r rune) bool { return r < 0x20 || r == 0x7f }) >= 0 {
			return nil, fmt.Errorf("bad output name %q", o.Name)
		}
		c, known := byName[o.Name]
		key := func(k string) string { return `output."` + o.Name + `".` + k }
		add := func(k, v, old string, changed bool) {
			if !known {
				old = ""
			}
			if changed || !known {
				sets = append(sets, umbrielSet{key(k), v, old})
			}
		}
		if !o.Enabled {
			add("enabled", "false", "true", c.Enabled)
			continue
		}
		if o.Width <= 0 || o.Height <= 0 || o.Refresh < 0 {
			return nil, fmt.Errorf("bad mode for %s", o.Name)
		}
		if o.Scale < 0.25 || o.Scale > 4 {
			return nil, fmt.Errorf("scale %g for %s is outside 0.25–4", o.Scale, o.Name)
		}
		if o.X < -100000 || o.X > 100000 || o.Y < -100000 || o.Y > 100000 {
			return nil, fmt.Errorf("position %d,%d for %s is out of range", o.X, o.Y, o.Name)
		}
		add("enabled", "true", "false", !c.Enabled)
		add("mode", umbrielMode(o), umbrielMode(c),
			o.Width != c.Width || o.Height != c.Height || int(o.Refresh*1000+0.5) != int(c.Refresh*1000+0.5))
		add("scale", strconv.FormatFloat(o.Scale, 'f', -1, 64), strconv.FormatFloat(c.Scale, 'f', -1, 64), o.Scale != c.Scale)
		add("transform", strconv.Quote(niriTransforms[o.Transform&7]), strconv.Quote(niriTransforms[c.Transform&7]), o.Transform&7 != c.Transform&7)
		// Always: umbriel places outputs without a position itself, so one
		// moving in this batch can shift another that already looked right.
		add("position", fmt.Sprintf("[%d, %d]", o.X, o.Y), fmt.Sprintf("[%d, %d]", c.X, c.Y), true)
		add("vrr", umbrielVRR(o.VRR), umbrielVRR(c.VRR), o.VRR != c.VRR)
	}
	return sets, nil
}

// rolledBack is a refusal Apply has already undone (Service skips its own revert).
type rolledBack struct{ error }

func (r rolledBack) Unwrap() error { return r.error }

func (u Umbriel) Apply(outs []Output) error {
	cur, err := u.Current()
	if err != nil {
		return err
	}
	sets, err := umbrielSets(outs, cur)
	if err != nil {
		return rolledBack{err} // nothing ran
	}
	for i, s := range sets {
		if _, err := u.run("config", "set", s.key, s.value); err != nil {
			// Back to where this batch started, newest first. An output
			// umbriel didn't list has no old value: its override is dropped.
			for j := i - 1; j >= 0; j-- {
				p := sets[j]
				var uerr error
				if p.old != "" {
					_, uerr = u.run("config", "set", p.key, p.old)
				} else {
					_, uerr = u.run("config", "unset", p.key)
				}
				if uerr != nil {
					return fmt.Errorf("umbriel refused %s = %s (%v); putting %s back failed too: %v", s.key, s.value, err, p.key, uerr)
				}
			}
			return rolledBack{fmt.Errorf("umbriel refused %s = %s: %v", s.key, s.value, err)}
		}
	}
	return nil
}

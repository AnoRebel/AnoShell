package display

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
)

// ── mango ─────────────────────────────────────────────────────────────
// mango has no output IPC: `mmsg get all-monitors` reads names, position,
// logical size, scale, rotation and VRR; the DRM connector's EDID in sysfs adds
// make, model, serial, physical size and the modes (mmsg lists none). Apply
// writes `monitor_rule=` lines to ~/.config/mango/ano-managed-outputs.conf
// (checked with `mango -p -c` first) and reloads mango, which re-applies the
// rules to every monitor. That file is source_optional'd before the user's
// custom.conf; a monitor custom.conf has a rule for is left to it (mango takes
// the first matching rule at startup but the last on reload, so both can't win).

type Mango struct {
	Run    func(args ...string) ([]byte, error) // mmsg
	File   string                               // ano-managed-outputs.conf
	Custom string                               // the user's custom.conf
	DRM    string                               // /sys/class/drm
	Reload func() error                         // dispatch reload_config
	Check  func(path string) error              // mango -p -c
}

func (m Mango) run(args ...string) ([]byte, error) {
	if m.Run != nil {
		return m.Run(args...)
	}
	return exec.Command("mmsg", args...).Output()
}

func (Mango) Name() string { return "mango" }

func (m Mango) Current() ([]Output, error) {
	b, err := m.run("get", "all-monitors")
	if err != nil {
		return nil, err
	}
	var v struct {
		Monitors []struct {
			Name                string
			X, Y, Width, Height int
			Scale               float64
			Transform           string
			VRR                 bool `json:"is_vrr"`
		}
	}
	if err := json.Unmarshal(b, &v); err != nil {
		return nil, err
	}
	own := map[string]map[string]string{} // our last rule per output: the refresh mango doesn't report
	for _, r := range mangoRules(m.File) {
		own[strings.Trim(r["name"], "^$")] = r
	}
	drm := m.DRM
	if drm == "" {
		drm = "/sys/class/drm"
	}
	var out []Output
	for _, mo := range v.Monitors {
		o := Output{Name: mo.Name, X: mo.X, Y: mo.Y, Scale: mo.Scale, VRR: mo.VRR, Enabled: true}
		if o.Scale <= 0 {
			o.Scale = 1
		}
		for i, t := range niriTransforms { // mango's names are niri's
			if t == mo.Transform {
				o.Transform = i
			}
		}
		// mmsg's size is logical: the mode is that times the scale, turned back.
		o.Width, o.Height = int(math.Round(float64(mo.Width)*o.Scale)), int(math.Round(float64(mo.Height)*o.Scale))
		if o.Transform%2 == 1 {
			o.Width, o.Height = o.Height, o.Width
		}
		drmOutput(drm, &o)
		if r := own[o.Name]; r["width"] == strconv.Itoa(o.Width) && r["height"] == strconv.Itoa(o.Height) {
			o.Refresh, _ = strconv.ParseFloat(r["refresh"], 64)
		}
		for _, md := range o.Modes { // else the first at this size: the EDID's preferred comes first
			var w, h int
			var rate float64
			if _, err := fmt.Sscanf(md, "%dx%d@%f", &w, &h, &rate); o.Refresh == 0 && err == nil && w == o.Width && h == o.Height {
				o.Refresh = rate
			}
		}
		out = append(out, o)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

func (m Mango) Apply(outs []Output) error {
	cur, err := m.Current()
	if err != nil {
		return err
	}
	user := mangoUserRule(m.Custom)
	all := merge(cur, outs)
	text, err := mangoFile(all, user)
	if err != nil {
		return rolledBack{err}
	}
	if err := m.check(text); err != nil {
		return rolledBack{err}
	}
	// A monitor custom.conf has a rule for keeps it there: that line is
	// rewritten in place (one rule per monitor, so mango's startup/reload
	// order doesn't matter), and hand edits show up here after a reload.
	custom, changed, err := mangoEditCustom(m.Custom, outs) // only the ones being set: other lines stay as written
	if err != nil {
		return rolledBack{err}
	}
	if changed {
		if err := m.check(custom); err != nil {
			return rolledBack{err}
		}
	}
	if err := writeAtomic(m.File, text); err != nil {
		return err
	}
	if changed {
		if err := writeAtomic(m.Custom, custom); err != nil {
			return err
		}
	}
	if m.Reload == nil {
		return errors.New("no way to reload mango")
	}
	return m.Reload()
}

// check runs `mango -p -c` on the new file before it goes live.
func (m Mango) check(text string) error {
	f, err := os.CreateTemp("", "ano-managed-outputs-*.conf")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	f.WriteString(text)
	f.Close()
	if m.Check != nil {
		return m.Check(f.Name())
	}
	if b, err := exec.Command("mango", "-p", "-c", f.Name()).CombinedOutput(); err != nil {
		return fmt.Errorf("mango refused the monitor rules: %s", strings.TrimSpace(string(b)))
	}
	return nil
}

// mangoFile is the whole managed file; outputs user() is true for are left to custom.conf.
func mangoFile(all []Output, user func(string) bool) (string, error) {
	var b strings.Builder
	b.WriteString("# Generated by anod (Settings → Displays). Do not edit; source_optional'd from config.conf, before your custom.conf.\n")
	for _, o := range all {
		if user(o.Name) {
			b.WriteString("# " + o.Name + ": its rule is in your custom.conf (Settings edits it there)\n")
			continue
		}
		line, err := mangoRule(o)
		if err != nil {
			return "", err
		}
		b.WriteString(line + "\n")
	}
	return b.String(), nil
}

// mangoRule is one monitor_rule line (name is a PCRE2 search: anchored). A
// refresh of 0 (unknown) leaves the mode alone: mango sets one only with all three.
func mangoRule(o Output) (string, error) {
	if !swayName.MatchString(o.Name) {
		return "", fmt.Errorf("bad output name %q", o.Name)
	}
	name := "monitor_rule=name:^" + regexp.QuoteMeta(o.Name) + "$"
	if !o.Enabled {
		return name + ",disable:1", nil
	}
	if o.Scale <= 0 || o.Width < 0 || o.Height < 0 || o.Refresh < 0 {
		return "", fmt.Errorf("bad mode for %s", o.Name)
	}
	mode := ""
	if o.Width > 0 && o.Height > 0 && o.Refresh > 0 {
		mode = fmt.Sprintf(",width:%d,height:%d,refresh:%s", o.Width, o.Height, strconv.FormatFloat(o.Refresh, 'f', 3, 64))
	}
	vrr := 0
	if o.VRR {
		vrr = 1
	}
	return fmt.Sprintf("%s%s,x:%d,y:%d,scale:%s,rr:%d,vrr:%d", name, mode, o.X, o.Y,
		strconv.FormatFloat(o.Scale, 'f', -1, 64), o.Transform&7, vrr), nil
}

// mangoRules reads the monitor_rule lines of a mango config file as key → value.
func mangoRules(path string) []map[string]string {
	b, _ := os.ReadFile(path)
	var out []map[string]string
	for _, l := range strings.Split(string(b), "\n") {
		k, v, ok := strings.Cut(strings.TrimSpace(l), "=")
		if !ok || strings.TrimSpace(k) != "monitor_rule" {
			continue
		}
		r := map[string]string{}
		for _, kv := range strings.Split(v, ",") {
			if a, b, ok := strings.Cut(kv, ":"); ok {
				r[strings.TrimSpace(a)] = strings.TrimSpace(b)
			}
		}
		out = append(out, r)
	}
	return out
}

// mangoEditCustom rewrites custom.conf's monitor_rule lines for the outputs
// they name (the first matching output), keeping every other line as it is.
func mangoEditCustom(path string, all []Output) (string, bool, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return "", false, nil // no custom.conf: nothing of the user's to edit
	}
	lines := strings.Split(string(b), "\n")
	changed := false
	for i, l := range lines {
		k, v, ok := strings.Cut(strings.TrimSpace(l), "=")
		if !ok || strings.TrimSpace(k) != "monitor_rule" {
			continue
		}
		name := ""
		for _, kv := range strings.Split(v, ",") {
			if a, b, ok := strings.Cut(kv, ":"); ok && strings.TrimSpace(a) == "name" {
				name = strings.TrimSpace(b)
			}
		}
		re, err := regexp.Compile(name)
		if name == "" || err != nil {
			continue
		}
		for _, o := range all {
			if !re.MatchString(o.Name) {
				continue
			}
			nl, err := mangoRule(o)
			if err != nil {
				return "", false, err
			}
			if nl != strings.TrimSpace(l) {
				lines[i], changed = nl, true
			}
			break
		}
	}
	return strings.Join(lines, "\n"), changed, nil
}

// mangoUserRule says whether custom.conf has a monitor_rule naming an output.
// ponytail: names only (Go's RE2 for mango's PCRE2); make/model rules aren't followed.
func mangoUserRule(custom string) func(string) bool {
	var res []*regexp.Regexp
	for _, r := range mangoRules(custom) {
		if re, err := regexp.Compile(r["name"]); err == nil && r["name"] != "" {
			res = append(res, re)
		}
	}
	return func(name string) bool {
		for _, re := range res {
			if re.MatchString(name) {
				return true
			}
		}
		return false
	}
}

// drmOutput fills in what the connector's sysfs folder tells: on or off,
// make, model, serial, size, and the modes (EDID rates; the other sizes the
// kernel lists at 60, mango then takes the nearest rate it has at that size).
func drmOutput(drm string, o *Output) {
	dirs, _ := filepath.Glob(filepath.Join(drm, "card*-"+o.Name))
	if len(dirs) == 0 {
		return
	}
	d := dirs[0]
	if b, err := os.ReadFile(filepath.Join(d, "enabled")); err == nil {
		o.Enabled = strings.TrimSpace(string(b)) == "enabled"
	}
	edid, _ := os.ReadFile(filepath.Join(d, "edid"))
	o.Make, o.Model, o.Serial, o.WidthMM, o.HeightMM, o.Modes = parseEDID(edid)
	sizes, _ := os.ReadFile(filepath.Join(d, "modes"))
	for _, s := range strings.Fields(string(sizes)) {
		if !slices.ContainsFunc(o.Modes, func(m string) bool { return strings.HasPrefix(m, s+"@") }) {
			o.Modes = append(o.Modes, s+"@60.000")
		}
	}
}

var edidHeader = []byte{0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0}

// parseEDID reads an EDID: the detailed timings (base block and CTA-861
// extensions, the preferred first) and standard timings as "WxH@rate".
// ponytail: CTA short video descriptors (VIC codes) aren't decoded; their
// sizes come from sysfs at 60 instead.
func parseEDID(b []byte) (mk, model, serial string, wmm, hmm int, modes []string) {
	if len(b) < 128 || !bytes.Equal(b[:8], edidHeader) {
		return
	}
	add := func(w, h int, r float64) {
		m := fmt.Sprintf("%dx%d@%.3f", w, h, r)
		for _, x := range modes {
			if x == m {
				return
			}
		}
		modes = append(modes, m)
	}
	dtd := func(d []byte) {
		clk := float64(binary.LittleEndian.Uint16(d[0:2])) * 10000
		ha, hb := int(d[2])|int(d[4]&0xf0)<<4, int(d[3])|int(d[4]&0x0f)<<8
		va, vb := int(d[5])|int(d[7]&0xf0)<<4, int(d[6])|int(d[7]&0x0f)<<8
		if d[17]&0x80 == 0 && ha > 0 && va > 0 { // not interlaced
			add(ha, va, clk/float64((ha+hb)*(va+vb)))
		}
	}
	id := uint16(b[8])<<8 | uint16(b[9])
	mk = string([]byte{byte('@' + id>>10&31), byte('@' + id>>5&31), byte('@' + id&31)})
	if s := binary.LittleEndian.Uint32(b[12:16]); s != 0 {
		serial = strconv.FormatUint(uint64(s), 10)
	}
	wmm, hmm = int(b[21])*10, int(b[22])*10
	for i := 54; i+18 <= 126; i += 18 {
		d := b[i : i+18]
		if d[0] != 0 || d[1] != 0 {
			dtd(d)
			continue
		}
		text := strings.TrimSpace(strings.SplitN(string(d[5:18]), "\n", 2)[0])
		switch d[3] {
		case 0xfc:
			model = text
		case 0xff:
			serial = text
		}
	}
	for i := 38; i < 54; i += 2 { // standard timings
		if b[i] <= 1 {
			continue
		}
		w := (int(b[i]) + 31) * 8
		h := [4]int{w * 10 / 16, w * 3 / 4, w * 4 / 5, w * 9 / 16}[b[i+1]>>6]
		add(w, h, float64(b[i+1]&63+60))
	}
	for e := 128; e+128 <= len(b); e += 128 { // CTA-861 extensions' detailed timings
		x := b[e : e+128]
		if x[0] != 2 || x[2] < 4 {
			continue
		}
		for i := int(x[2]); i+18 <= 127 && (x[i] != 0 || x[i+1] != 0); i += 18 {
			dtd(x[i : i+18])
		}
	}
	return
}

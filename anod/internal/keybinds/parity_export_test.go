package keybinds

import (
	"fmt"
	"os"
	"strings"
	"testing"
)

// TestParityTable writes, for the default set, which compositor's generated
// file binds each chord and why not where it doesn't, as a Markdown table, to
// $ANO_PARITY_OUT (the daily-driver parity matrix).
func TestParityTable(t *testing.T) {
	out := os.Getenv("ANO_PARITY_OUT")
	if out == "" {
		t.Skip("set ANO_PARITY_OUT to a file")
	}
	d, err := LoadDefaults()
	if err != nil {
		t.Fatal(err)
	}
	comps := []string{"hyprland", "niri", "sway", "mango", "umbriel", "labwc"}
	acts := map[string]map[string]func([]string) string{"sway": swayActs, "mango": mangoActs, "umbriel": umbrielActs, "labwc": labwcActs}
	why := func(b Bind, c string) string {
		switch c {
		case "hyprland", "niri":
			if b.On(c) {
				return ""
			}
			if b.Only != "" {
				return "only " + b.Only
			}
			return "action " + b.Action
		}
		if b.Submap != "" {
			return "submap"
		}
		if b.Action == "hyprland" || b.Action == "niri" {
			return b.Action + "-only action"
		}
		if b.Only != "" && b.Only != c {
			return "only " + b.Only
		}
		if _, _, ok := tilingChord(b.Chord); !ok {
			return "pointer or bare key"
		}
		if _, ok := acts[c][b.Action]; !ok {
			return "no " + b.Action
		}
		if c == "mango" && (b.Action == "exec" || b.Action == "shell") {
			cmd := arg(b.Args, 0)
			if b.Action == "shell" {
				cmd = qsIPC(b.Args)
			}
			if strings.ContainsAny(cmd, ",\n") {
				return "comma in command"
			}
		}
		return ""
	}
	var rows []string
	diff := 0
	for _, b := range Effective(d, Overrides{}) {
		cells := []string{}
		miss := false
		for _, c := range comps {
			if w := why(b, c); w != "" {
				cells = append(cells, w)
				miss = true
			} else {
				cells = append(cells, "✓")
			}
		}
		if miss {
			diff++
		}
		sub := ""
		if b.Submap != "" {
			sub = " [" + b.Submap + "]"
		}
		rows = append(rows, fmt.Sprintf("| %s%s | %s | %s |", b.Chord, sub, strings.ReplaceAll(b.Describe(), "|", `\|`), strings.Join(cells, " | ")))
	}
	head := fmt.Sprintf("%d binds, %d not on every compositor\n\n| Chord | Action | %s |\n|---|---|%s\n", len(rows), diff, strings.Join(comps, " | "), strings.Repeat("---|", len(comps)))
	if err := os.WriteFile(out, []byte(head+strings.Join(rows, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
}

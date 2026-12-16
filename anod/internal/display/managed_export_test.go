package display

import (
	"os"
	"path/filepath"
	"testing"
)

// named is a compositor with a given name and fixed outputs.
type named struct {
	fake
	name string
}

func (n *named) Name() string { return n.name }

// TestExportManaged writes every compositor's ano-managed file, with every
// part on (cursor, layouts, terminal, scrolling, effects, a desktop theme, a
// monitor), into $ANO_MANAGED_OUT/<compositor dir>/ so a script can check
// them with the compositors' own checkers (scripts/dev/check-compositor-configs.sh).
func TestExportManaged(t *testing.T) {
	out := os.Getenv("ANO_MANAGED_OUT")
	if out == "" {
		t.Skip("set ANO_MANAGED_OUT to a config folder")
	}
	six := 6
	e := &Effects{Warp: false, Xray: false, Rounding: &six, Theme: neonNoir, Themed: true, ThemeCorners: true}
	sc := &Scrolling{Workspaces: []ScrollWorkspace{{ID: 2, Direction: "right"}}, ColumnWidth: 0.5, Apps: []ScrollApp{{App: "kitty", Width: 0.4}}}
	for _, name := range []string{"hyprland", "niri", "sway"} {
		s := &Service{
			Backend:   &named{name: name},
			HyprFile:  filepath.Join(out, "hypr", "ano-managed.lua"),
			NiriFile:  filepath.Join(out, "niri", "ano-managed.kdl"),
			SwayFile:  filepath.Join(out, "sway", "ano-managed.conf"),
			Cursor:    func() *Cursor { return &Cursor{Theme: "Adwaita", Size: 24} },
			Keyboard:  func() *Keyboard { return &Keyboard{Layouts: "us,fr", Variants: ",azerty"} },
			Terminal:  func() *TerminalLook { return &TerminalLook{Translucent: true, Blur: false} },
			Scrolling: func() *Scrolling { return sc },
			Effects:   func() *Effects { return e },
		}
		if err := s.writeManaged([]Output{edp}); err != nil {
			t.Fatal(name, err)
		}
	}
	if err := WriteFile(filepath.Join(out, "mango", "ano-managed.conf"), MangoScrolling(sc)+MangoTheme(e)); err != nil {
		t.Fatal(err)
	}
}

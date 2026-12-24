package main

import (
	"encoding/json"
	"errors"
	"slices"

	"ano/anod/internal/ipc"
	"ano/anod/internal/keybinds"
)

// registerGestures: Settings → Gestures (touchpad gestures of the running
// compositor; internal/keybinds/gestures.go).
func registerGestures(srv *ipc.Server) {
	srv.Handle("gestures.list", func(json.RawMessage) (any, error) {
		p, comp := keybinds.DefaultPaths(), keybinds.SessionCompositor()
		if !slices.Contains(keybinds.GestureComps, comp) {
			return map[string]any{"supported": false, "compositor": comp}, nil
		}
		gs, err := keybinds.LoadGestures(p.Gestures)
		if err != nil {
			return nil, err
		}
		type row struct {
			keybinds.Gesture
			Label string `json:"label"`
			Here  bool   `json:"here"`
		}
		mine := []row{}
		for _, g := range gs {
			mine = append(mine, row{g, g.Label(), keybinds.GestureOn(comp, g)})
		}
		// The config's own, less those a gesture set here replaces.
		config := slices.DeleteFunc(keybinds.ConfigGestures(p, comp), func(c keybinds.ConfigGesture) bool {
			return slices.ContainsFunc(gs, func(g keybinds.Gesture) bool { return keybinds.GestureOn(comp, g) && g.Overlaps(c.Gesture) })
		})
		if config == nil {
			config = []keybinds.ConfigGesture{}
		}
		return map[string]any{"supported": true, "compositor": comp, "included": keybinds.GesturesIncluded(p, comp),
			"gestures": mine, "config": config, "actions": keybinds.GestureActions(comp),
			"fingers": keybinds.GestureFingers(comp), "directions": keybinds.GestureDirections(comp)}, nil
	})
	apply := func(change func([]keybinds.Gesture) ([]keybinds.Gesture, error)) (any, error) {
		p := keybinds.DefaultPaths()
		unlock, err := keybinds.Lock(p)
		if err != nil {
			return nil, err
		}
		defer unlock()
		old, err := keybinds.LoadGestures(p.Gestures)
		if err != nil {
			return nil, err
		}
		gs, err := change(slices.Clone(old))
		if err != nil {
			return nil, err
		}
		if err := keybinds.SaveGestures(p.Gestures, gs); err != nil {
			return nil, err
		}
		d, err := keybinds.LoadDefaults()
		if err != nil {
			return nil, err
		}
		o, err := keybinds.LoadOverrides(p.Overrides)
		if err != nil {
			return nil, err
		}
		h := keybinds.AllHelpers(d, o)
		wrote, err := keybinds.EnsureGestures(p, h)
		if err != nil { // refused by the compositor's own check: as it was
			_ = keybinds.SaveGestures(p.Gestures, old)
			return nil, ipc.Errorf(ipc.CodeBadInput, "%v", err)
		}
		wrote2, err := keybinds.EnsureBinds(p, keybinds.Effective(d, o), h) // mango's are in its binds file
		if err == nil && (wrote || wrote2) {
			err = keybinds.Reload()
		}
		return true, err
	}
	srv.Handle("gestures.set", func(raw json.RawMessage) (any, error) {
		var req struct {
			Gesture *keybinds.Gesture `json:"gesture"`
			Old     *keybinds.Gesture `json:"old"` // the one being edited
			Replace bool              `json:"replace"`
		}
		if err := json.Unmarshal(raw, &req); err != nil || req.Gesture == nil {
			return nil, ipc.Errorf(ipc.CodeBadInput, "want {gesture: {fingers, direction, action, args?}, old?, replace?}")
		}
		return apply(func(gs []keybinds.Gesture) ([]keybinds.Gesture, error) {
			gs, err := keybinds.SetGesture(gs, *req.Gesture, req.Old, req.Replace)
			var ce *keybinds.GestureConflict
			if errors.As(err, &ce) {
				return nil, ipc.Errorf("conflict", "%v", ce)
			}
			if err != nil {
				return nil, ipc.Errorf(ipc.CodeBadInput, "%v", err)
			}
			return gs, nil
		})
	})
	srv.Handle("gestures.remove", func(raw json.RawMessage) (any, error) {
		var req keybinds.Gesture
		if err := json.Unmarshal(raw, &req); err != nil {
			return nil, ipc.Errorf(ipc.CodeBadInput, "want {fingers, direction}")
		}
		return apply(func(gs []keybinds.Gesture) ([]keybinds.Gesture, error) {
			return slices.DeleteFunc(gs, func(g keybinds.Gesture) bool {
				return g.Fingers == req.Fingers && g.Direction == req.Direction
			}), nil
		})
	})
}

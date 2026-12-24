# Gestures

Settings → **Gestures** sets what touchpad swipes and pinches do: switch
workspaces, open the overview or one of AnoShell's panels, act on a window, or
run your own command.

![Settings, Gestures page](images/settings-gestures.webp)

- **Your gestures:** the ones you set. Choose the number of fingers, the
  movement and what it does. If the movement is already used by another of your
  gestures, Settings asks before replacing it. While you choose, a small touchpad
  acts the movement out next to a screen showing what it does (still when
  animations are reduced or saving battery).
- **Already set in your compositor:** the ones from its config (AnoShell's
  bundled ones and your own files) or its built-in defaults. The pencil sets the
  same movement here instead; removing yours brings the config's back.

A gesture set here takes the place of every config gesture it overlaps. On
Hyprland, for example, "3 fingers left" replaces the bundled "3 fingers any way"
(move the window) as a whole, since Hyprland can't have both.

**Nothing** as the action switches a gesture off.

## What each compositor can do

| | Fingers | Movements | Actions |
|---|---|---|---|
| Hyprland | 3, 4, 5 | swipes, any way, pinch in and out | all; "following your fingers" ones move with the swipe |
| sway | 3, 4, 5 | swipes, pinch in and out | all but moving and resizing with the fingers and maximize; workspaces switch once per swipe |
| mango | 3, 4 | swipes, pinch in and out | as sway, plus maximize; no commas in a command |
| Umbriel | 3, 4 | swipes | workspaces, overview, windows of the workspace, nothing (its config takes no commands) |
| niri, labwc | — | — | none: niri's gestures are fixed and labwc has none, so the page isn't shown there |

Your list is shared: a gesture the running compositor can't do stays in the list,
marked as not available there.

## Files

Yours are kept in `~/.config/anoshell/gestures.json`. anod writes them, where that
compositor has a config folder, to:

- `~/.config/hypr/ano-managed-gestures.lua`
- `~/.config/sway/ano-managed-gestures.conf`
- `~/.config/umbriel/ano-managed-gestures.toml`
- `~/.config/mango/ano-managed-binds.conf` (with the keybinds)

The bundled configs load them after your own files. With a config of your own,
load the file at its end: `pcall(dofile, …)` on Hyprland, `include` on sway and
Umbriel. On mango, a `gesturebind` in your `custom.conf` for a movement also set
in Settings runs as well as it, so keep such a movement in one place.

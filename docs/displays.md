# Displays and cursor

Settings → **Displays** arranges your monitors and sets each one's mode,
scale, rotation, variable refresh rate and on/off, on Hyprland, niri, sway,
Umbriel and mango (labwc can't: see [labwc](#labwc)). It
also holds display profiles and the cursor. anod does the work
([anod.md](anod.md)), so it has to be running.

![Settings → Displays](images/settings-displays.webp)

## Changing a monitor

- Drag a monitor in the arrangement to move it. It snaps to the edges of the
  others. Click one to change its settings below.
- **Mode** is a dropdown: it shows the current resolution and refresh rate;
  click it for the others. Rates show to two decimals (60 Hz, 59.94 Hz), so
  modes that only differ there stay apart; ones that would read the same are
  listed once.
- **Scale**: the presets (1× to 2×), or type your own (for example 1.333)
  between 0.25 and 4. It goes in 1/120 steps, Wayland's fractional-scale unit.
  Hyprland also wants the scaled size whole: when your value doesn't divide
  the resolution evenly, it uses the nearest one that does, and Settings says
  which before you apply. After **Apply**, a note names any scale the
  compositor changed.
- **Apply** sends the change to the compositor straight away:
  `hl.monitor{…}` on Hyprland, `niri msg output …` on niri, `output …` on
  sway, `umbriel config set 'output."NAME".…'` on Umbriel (all values are
  checked first; if Umbriel refuses one, the ones already set go back). On
  mango, which has no command for it, anod writes `monitor_rule=` lines (see
  [mango](#mango)), checks them with `mango -p` and reloads mango.
- A change that could leave you without a usable screen asks
  **Keep these display settings?** on every monitor, with a 15 s countdown:
  a new mode, scale, rotation, or turning a monitor off. Enter keeps it and
  Esc reverts it. If you do nothing, anod puts the old settings back. The
  countdown runs in anod, so this works even if the shell has crashed.
- Moving a monitor or switching VRR applies without asking.
- anod refuses to turn every monitor off.

## Where it is saved

Kept settings go to a file anod owns. Your own compositor config is never
rewritten:

| Compositor | File |
|---|---|
| Hyprland | `~/.config/hypr/ano-managed.lua` |
| niri | `~/.config/niri/ano-managed.kdl` |
| sway | `~/.config/sway/ano-managed.conf` (monitors only) |
| mango | `~/.config/mango/ano-managed-outputs.conf` (monitors only) |
| Umbriel | none: its runtime overrides end when umbriel exits, so anod reapplies the profile saved for your monitors when it starts |

Umbriel has no automatic scale: a monitor its config doesn't scale starts at
1, which looks small on a laptop panel. When no profile covers your
monitors, anod picks a scale for each such monitor from its size and
resolution, as niri does (about 135 dpi below 20", 110 above, in quarter
steps; a 14" 1920×1200 panel gets 1.25), and lines the monitors up left to
right again. A `scale` in your Umbriel config, even 1, is left alone, and so
is any arrangement you keep from Settings.

Your config includes that file through one line at its end. You don't add it
yourself: the bundled configs already have it, the installer appends it to your
own Hyprland, niri, sway and mango configs (with a backup; the uninstaller
removes it), and `anos keybinds migrate` adds it too. The lines:

```lua
pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/ano-managed.lua")
```

```kdl
include optional=true "ano-managed.kdl"
```

### mango

mango has no way to change a monitor while it runs other than its config, so
**Apply** writes one `monitor_rule=` line per monitor to
`~/.config/mango/ano-managed-outputs.conf`, for example

```
monitor_rule=name:^eDP-1$,width:1920,height:1200,refresh:60.026,x:0,y:0,scale:1.25,rr:0,vrr:0
```

checks the file with `mango -p -c` (nothing goes live if mango rejects it) and
reloads mango, which applies the rules to every monitor. Keep or revert
works as elsewhere: reverting writes the old rules back and reloads again.
The bundled config loads the file just before your
`~/.config/anoshell/compositors/mango/custom.conf`; with your own mango
config, add `source_optional=~/.config/mango/ano-managed-outputs.conf` before
your own monitor rules (Settings and `anos doctor` say when it's missing).

A monitor that your custom.conf has a `monitor_rule` for keeps its rule
there: anod leaves it out of its own file, and Settings rewrites that line in
place when you change the monitor (the rest of custom.conf stays as you wrote
it). One rule per monitor matters because mango takes the first matching rule
when it starts but the last one on a reload. Edit the line by hand and
Settings shows the new values after mango reloads (Super+Ctrl+Shift+R). mango doesn't report modes or refresh rates, so
anod reads them from the monitor's EDID in `/sys/class/drm`; sizes the EDID
doesn't time (TV modes) are offered at 60 Hz, and mango picks the nearest
rate it has at that size.

### labwc

labwc has no display settings of its own, so Settings → Displays only says
what to use instead:

- [`wlr-randr`](https://gitlab.freedesktop.org/emersion/wlr-randr) sets a
  monitor once. Put the line in
  `~/.config/anoshell/compositors/labwc/custom-autostart` to set it at login:

  ```sh
  wlr-randr --output eDP-1 --scale 1.25
  wlr-randr --output HDMI-A-1 --mode 1920x1080@100 --pos 1536,0
  ```

  (`wlr-randr` alone lists the output names and modes.)
- [`kanshi`](https://gitlab.freedesktop.org/emersion/kanshi) keeps profiles
  and switches between them when you plug a monitor in or out. Start it from
  the same `custom-autostart` (`kanshi &`).

`anos doctor` mentions both on labwc when neither is installed.

## Profiles

Each kept arrangement is remembered as **Last used** for that set of
monitors, identified by make, model and serial rather than port. You can also
save named profiles (for example "Desk"). When you plug or unplug a monitor,
anod applies the profile saved for the monitors now connected, preferring a
named one, and a short notification names it. Profiles are kept in
`~/.config/anoshell/display-profiles.json`.

## Cursor

The **Cursor** card lists the installed cursor themes, with a preview of each
theme's arrow, and a size. Choosing one:

- applies it live (Hyprland: `hyprctl setcursor`; niri reads the managed file);
- sets GTK's `cursor-theme` and `cursor-size` (gsettings) and updates the
  cursor keys in `~/.config/gtk-3.0` and `gtk-4.0/settings.ini` where they
  already exist;
- writes `XCURSOR_THEME`/`XCURSOR_SIZE` (and `HYPRCURSOR_*`) or niri's
  `cursor {}` into the managed file, so apps started later use it.

The choice is `cursor.theme` and `cursor.size` in your config. "Leave the
cursor to my compositor config" sets the theme to `""`.

**AnoShell** and **AnoShell Cell** are cursors drawn in your wallpaper's
colours (ported from Bioma). They're listed before they exist; choosing one
builds it into `~/.local/share/icons` (`scripts/themes/cursors`, needs
`rsvg-convert` and `magick`), and every palette change rebuilds it. Apps keep
a cursor theme loaded by name, so each has two empty slots,
`anoshell-cursor.a` and `.b`, and the shell moves between them after a
rebuild; that's the name you'll see in gsettings.

Nothing changes until you pick a cursor here: the shell leaves your
desktop's cursor alone. Once you pick one, Hyprland and GTK apps switch live; niri reads it from the managed
file; XWayland and some Electron apps draw their own cursor and pick it up
when they next start.

**Move the pointer with focus** (Hyprland only, `cursor.warp`, on by default as
in Hyprland): off sets `cursor:no_warps`, so focusing a window from the
keyboard or switching workspaces leaves the pointer where it is. It applies at
once and is kept in the managed file. (Idea from minflair.)

### niri xray

**Settings → Appearance → niri blur** (`niri.xray`, on by default, niri only).
On, translucent windows, popups and the shell's surfaces show only the blurred
wallpaper, which is the cheapest; off, they blur what is really behind them
(other windows, desktop pieces) at some GPU cost. anod writes the override
into `ano-managed.kdl` and niri reloads it at once. niri applies rules in file
order, so the `include` has to come **after** your own blur rules (the end of
`config.kdl`), or yours win. (Idea from minflair.)

## Icons

The **Icons** card sets the desktop icon theme (GTK through gsettings, Qt
through `icon_theme` in qt5ct/qt6ct, which needs the qt6ct package and
`QT_QPA_PLATFORMTHEME=qt6ct`); type to find one of the installed
themes. **AnoShell** and **AnoShell Primary** draw folders and file types in
the wallpaper's colours and inherit everything else (apps first) from the
last other theme you picked (`icons.base`, default Papirus-Dark).
**AnoShell Tint** keeps that theme's own folder and place icons and turns
their colours to the palette's hue (greys and whites stay); colour variants
such as Papirus's `folder-red-*` are left out. A first build takes a few
seconds. They're rebuilt and slot-switched like the cursors. "Leave icons to my desktop
settings" sets `icons.theme` to `""`.

Nothing changes until you pick an icon theme here: the shell leaves your
desktop's icons alone. Once you pick one, GTK apps
switch live, and so do Qt apps through qt6ct/qt5ct (about 3 s later); the
shell itself reads it when it starts.

## For scripts

anod's socket: `display.get`, `display.apply` (`{"outputs": [...]}`),
`display.confirm`, `display.revert`, `display.saveProfile` (`{"name"}`),
`display.outputsChanged`, `cursor.themes` and `cursor.apply`
(`{"theme", "size"}`). Events: `display_pending`, `display_confirmed`,
`display_reverted` and `display_profile`.

To try the Settings flow without touching the screen, start anod with
`ANOD_DISPLAY_DRYRUN=1`. It reads the real monitors but only logs what it
would apply or run.

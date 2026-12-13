# Desktop themes

A desktop theme restyles the whole desktop as one thing: corners, fonts, the
bar, the lock screen and power menu, and (as the themes land) the windows, a
desktop layer, the clock and a screen effect. It is a **layer over your
settings**: while it's on its values win, but it never writes into your
config, so turning it off brings back exactly what you had. Each part can be
switched off on its own.

## Choosing one

| Setting | Values |
|---|---|
| `desktopTheme.id` | the package id; `""` (default) = no theme |
| `desktopTheme.parts.<part>` | `true` (default) / `false`, for `windows`, `bar`, `layer`, `clock`, `effect`, `colours`, `fonts`, `corners`, `lock`, `power`, `dressing` |
| `desktopTheme.screenEffect` | `subtle` (default), `strong`, `off` |

`qs -c ano ipc call desktopTheme set <id>` (empty for none) picks one;
`... desktopTheme status` prints what the shell resolves.

While a theme is on, your Look is paused (the theme alone decides how panels
look) and comes back unchanged when it's off. The order is: theme value >
your saved setting > the default. A Settings control whose value the theme
sets shows **Set by &lt;theme&gt;**; changing it still saves, and shows once the
theme or that part is off.

## Package format

A theme is a folder: bundled ones in the shell's `desktop-themes/<id>/`, yours
in `~/.config/anoshell/desktop-themes/<id>/` (the same id overrides a bundled
one). Every package's `theme.json` is read and its layer compile-checked, but only the
active theme's layer is created.

```
<id>/
  theme.json     the manifest (below)
  Layer.qml      the desktop layer (the `layer` field)
  preview.webp
  fonts/         bundled fonts and their licences
  qmldir
```

`theme.json`:

| Field | Meaning |
|---|---|
| `name` | required; shown in Settings ("Set by …") |
| `tagline`, `description`, `icon` | for the picker |
| `changes` | `[{ "icon", "text" }]`: what the theme changes, a line each, for the picker |
| `fonts` | font files to load while the theme is on, relative to its folder (a bundled theme may reuse the shell's copies, `../../lockscreens/arcade/fonts/Orbitron.ttf`), so its `overrides` and `dressing` can name their families; a file that doesn't load is logged |
| `layer` | the desktop layer's QML file (default `main.qml`): drawn on every screen while the theme and its `layer` part are on, on the Bottom layer: over any wallpaper (awww, swaybg, the shell's own) and under windows, the bar and the shell's desktop surfaces (pieces, the pet, desktop pins, which re-map above it whenever it maps). It gets `boot` (0 to 1 over 1.1 s as it appears, then 1), `now` (a date that changes on the minute), `pxScale` (1 on the desktop), `still` (false), `accent`, `accent2` (the toned accents) and `player` (`{ name, level, rank, xp }` from the game profile, fetched when it appears, when anod connects and after game events, never with the live lease; null without anod), each only if it declares it. It must sit still once booted: no running animations, timers or shader time. A layer that doesn't compile is logged and left out; the rest of the theme stays on |
| `clock` | `{ "face": "terminal" }` (a `clock-faces` face: zen, plain, terminal, cosmos, wavy) or `{ "file": "Clock.qml" }` (its own, in the folder; takes `now`), plus `"spot": { "x": 1, "y": 1, "w": 4, "h": 2 }` in piece cells (negative x/y count from the right/bottom; default 0, 0, 5 × 3). While the `clock` part is on, the `clock` and `clock-faces` pieces show it; on a screen with no clock piece (or with pieces off) the theme places it at its spot (the nearest free cell; not at all when your pieces leave no room), not draggable and not saved, with **Keep this clock** on hover, which adds a `clock-faces` piece there (switching pieces on; a theme's own clock file becomes a clock-faces face once the theme is off). Anything else is logged and there's no theme clock |
| `lockscreen` | a lock screen package id; wins over `lock.screen` while the `lock` part is on |
| `powermenu` | a power menu package id; wins over `session.powerMenu` while the `power` part is on |
| `overrides` | settings the theme sets, grouped by part: `{ "corners": { "appearance.radius.levels.panels": 0 }, "fonts": { "appearance.fonts.levels.bar": "JetBrains Mono" }, "bar": { … } }`; a part switched off drops its group |
| `tone` | how the theme's accents come from the palette |
| `screenEffect` | `{ "template": "screen.frag.in", "subtle": "<what it does>", "strong": "<what it does>" }`: a GLSL screen shader (compositors with a screen shader: Hyprland) in the theme's folder. While the theme and its `effect` part are on and `desktopTheme.screenEffect` isn't `off`, it takes the place of your screen filter, which comes back after. `@ACCENT@` and `@ACCENT2@` (the toned accents, as `r, g, b`), `@STRENGTH@` (1.0, strong 1.8), `@STRONG@` and `@SCANLINES@` (0.0, strong 1.0) are filled in and the result is written to `~/.cache/anoshell/desktop-theme-<hash>.frag` (a template that can't be read, or a bake that fails, is logged and your filter stays on) |
| `bar` | the bar dressing's hairline, as his bar looks have it: `{ "border": 1, "borderRole": "primary" \| "tertiary" \| "accent" \| "accent2" \| "secondary" \| "on_surface", "borderAlpha": 0.45 }`; absent, each dressing's own default |
| `window` | window styling |
| `dressing` | widget dressing: how the clock, media, system and lyrics pieces look (below) |
| `launcherFace` | reserved |
| `credits` | who made it, licence |

Overrides currently read: `appearance.radius.enable`, `appearance.radius.scale`,
`appearance.radius.levels.*`, `appearance.fonts.main` / `numbers` / `title`,
`appearance.fonts.levels.*`, `bar.dressing`.

## Bar dressing (`bar.dressing`)

`""` (the plain bar, unchanged) | `chamfer` (HUD: top-left and bottom-right cut, diamond workspace pips) |
`boxed` (Mainframe: a square tag with a hairline, square pips) | `neon` (Neon Noir: top-right cut,
glow, bar pips). A theme sets it under `overrides.bar` (the `bar` part); you can set it by hand
(Settings, Bar, Tag shape). Every module on the bar is a tag of its own, as in his themes (classic, left and
pill bars; in the connected frame, the modules inside it). The hairline and the cut's mark take the
theme's accents.

## Widget dressing (`dressing`)

While the theme and its **Dressing** part are on, the pieces that take it (clock, media, system
and lyrics) wear the theme's frame, meter, cover shape, type and wording, from dhrruvsharma's
desktop widgets. With none on, they look exactly as they always did (the `dressing` part off, or no
theme, is "none").

```json
"dressing": { "frame": "chamfer", "bar": "segments", "art": "chamfer",
              "font": "JetBrainsMono Nerd Font", "display": "Orbitron", "mono": "JetBrainsMono Nerd Font",
              "weight": "medium", "labelCase": "upper", "labelSpacing": 3.5, "labelRole": "primary", "pad": 18,
              "labels": { "music": "Now playing", "musicIdle": "No signal", "sysmon": "System status",
                          "cpu": "CPU", "ram": "MEM", "temp": "TEMP", "disk": "DISK" } }
```

| Field | Meaning |
|---|---|
| `frame` | the card of the media and system pieces: `chamfer` (HUD: top-left and bottom-right cut, an accent tick, its title with a `▸`), `console` (Terminal: a box with its title on a tab over the top edge) or `neon` (Neon Noir: top-right cut, lit line, a tab on the left edge); absent, your Look's card |
| `bar` | the media piece's progress and the system piece's meters: `segments` (20 blocks), `ascii` (`[####····]`) or `neon` (a lit tube with a tip in the second accent); absent, the system piece keeps its rings |
| `art` | the media piece's cover: `chamfer`, `square` (a hairline box) or `neon` (cut, with the frame twice more in each neon); the media piece then shows the cover and its own controls in the theme's style |
| `font`, `display`, `mono`, `ui` | families: titles, meters and the lyrics' lines, the clock's digits (`display`), the numbers and `[prev]` buttons (`mono`), the labels (`ui`); each falls back to `font` |
| `weight` | `light`, `normal`, `medium`, `demibold` or `bold` |
| `labelCase`, `labelSpacing`, `labelRole` | the labels' case (`upper`, `lower`, `none`), letter spacing (px) and colour role (the palette's, plus `accent` and `accent2`) |
| `pad` | the frame's inner margin (px; default 16) |
| `fillAlpha` | how opaque the frame's fill is, 0–1 (absent: the frame's own, chamfer .68, neon and console .8) |
| `labels` | wording: `music` / `musicIdle` (the media piece's title and its empty state, also the lyrics'), `sysmon`, `cpu`, `ram`, `temp`, `disk`, `uptime` (the system piece, which shows CPU, memory, temperature and disk rows and the uptime while dressed) |

The clock and lyrics pieces keep their card and take only the type. A value the dressing doesn't
know (a frame called `sparkly`) is logged once and that field is left out; the rest of the theme
and of the dressing stay on. A piece you write takes the dressing with `dressing` in its
manifest ([pieces](pieces.md)).

A `theme.json` that isn't valid JSON, has no `name`, or whose `overrides` isn't
an object of objects, or that sets a key that isn't a setting or with a value of the wrong
type, is logged (`[desktopTheme] <id>: …; no theme`) and the
theme counts as off. So is a `desktopTheme.id` with no package of that id.

## Window styling (`window`)

anod writes the theme's window styling into its managed compositor file
(`~/.config/hypr/ano-managed.lua`, `niri/ano-managed.kdl`,
`sway/ano-managed.conf`, `mango/ano-managed.conf`; Umbriel takes runtime
overrides) while the theme and its **Windows** part are on, rewrites it when
`desktopTheme.*` or the palette changes, and writes it from your settings when
it starts, so turning a theme off, a crash or a reboot leaves nothing of it
behind. The window rounding belongs to the **Corners** part.

```json
"window": { "rounding": 0, "glow": "accent", "glowAlpha": "80", "range": 26, "power": 2,
            "inactive": "000000aa", "dim": 0.12,
            "border": { "active": ["accent", "accent2"], "angle": 135, "inactive": "background", "inactiveAlpha": "cc" } }
```

| Field | Meaning |
|---|---|
| `rounding` | window corners in px, with the **Corners** part (as `appearance.radius.levels.windows`, unless `overrides.corners` sets that) |
| `glow` + `glowAlpha` | the focused window's shadow: a colour role and a hex alpha; or `shadow`, a fixed `rrggbbaa` |
| `range`, `power` | shadow size (px) and Hyprland's `render_power` |
| `inactive` | the other windows' shadow, `rrggbbaa` |
| `dim` | dim unfocused windows, 0–1 |
| `border` | `active`: roles as a gradient at `angle` (default 45); `inactive`: a role with `inactiveAlpha` |

Colour roles are the palette's (`primary`, `tertiary`, `background`,
`surface_container_high`, … as in `colors.json`) plus `accent` and `accent2`,
the theme's two accents after its `tone` (`""`: primary and tertiary as they
are; `neon`: pushed to full-saturation neon, always two distinct hues). With
the **Colours** part off the accents are the palette's own. An unknown role
is left out. On Hyprland and sway the values the compositor had before the
theme went on are kept (`~/.local/state/anoshell/theme-base.<compositor>`) and
put back when it goes or another theme comes, without a config reload, also
when the theme was turned off while anod wasn't running. What each compositor
takes is in [compositors](compositors.md); labwc takes none.

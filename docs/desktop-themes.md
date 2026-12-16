# Desktop themes

A desktop theme restyles the whole desktop as one thing: the windows, the bar, a layer over the
wallpaper, the desktop clock, a screen grade, the lock screen and the power menu change together,
and switch on with a short choreography. Four come with AnoShell, ported from
[dhrruvsharma's quickshell config](https://github.com/dhrruvsharma/shell) (GPL-3.0): **HUD**,
**Mainframe**, **Neon Noir** and **Broadsheet**.

![HUD: a dot grid and corner brackets, the stage clock, chamfered cards and bar tags, and the focused window glowing in the accent](images/theme-hud.webp)

[Watch HUD switching on (WebM)](images/theme-hud.webm)

![Mainframe: scanlines and a console frame, the shell-prompt clock, boxed cards with ASCII meters, a phosphor halo on the focused window](images/theme-mainframe.webp)

[Watch Mainframe switching on (WebM)](images/theme-mainframe.webm)

![Neon Noir: rain and a katakana neon sign, the neon-sign clock, cut-corner neon cards, the focused window in a neon glow](images/theme-neon-noir.webp)

[Watch Neon Noir switching on (WebM)](images/theme-neon-noir.webm)

![Broadsheet: the wallpaper printed in halftone on newsprint with the fold across the middle, the front-page clock top left and the byline clipping bottom right](images/theme-broadsheet.webp)

| Part | HUD | Mainframe | Neon Noir | Broadsheet |
|---|---|---|---|---|
| Windows | square, the focused window glows in the accent | square, a faint phosphor halo on the focused window | square, a two-colour neon edge, the others dimmed | square, a hard black shadow offset down and right, an ink edge on the focused window |
| Bar | chamfered tags, mono type, diamond workspace pips | boxed monospace tags with a hairline, square pips | cut-corner neon tags, condensed display type | tags ruled above (thin) and below (heavy), Old Standard type, square pips |
| Desktop layer | dot grid, corner brackets, your player level | scanlines and a console frame | noir shade, neon spill, haze, still rain, a katakana neon sign, your street cred | your wallpaper printed in four-colour halftone on newsprint, the fold across the middle, your byline clipping (anod prints it; plain newsprint with no wallpaper, a video or without anod) |
| Clock | stage clock with a day-progress meter | shell-prompt clock | glitching neon-sign clock | a front page: edition, the time as the headline, the dateline, the year so far |
| Screen effect | vignette and accent edge light (strong: CRT scanlines) | fine scanlines and a phosphor tint (strong: heavier, tube vignette) | neon split-toning, noir vignette, edge aberration (strong: film grain) | softened colour, grey paper highlights and grain (strong: black-and-white newsprint) |
| Colours | your palette's | your palette's | your wallpaper's accents pushed to neon | your wallpaper's colour as the paper's spot colour, with ink or newsprint |
| Lock screen | Pause Menu (`arcade`) | Mainframe (`terminal`) | Black ICE (`cyberpunk`) | Extra! Extra! (`newspaper`) |
| Power menu | HUD (`hud`) | Mainframe (`terminal`) | Neon Noir (`neon`) | Broadsheet (`broadsheet`) |
| Launcher face | the HUD wheel (`hud`), circuit branches | the film reel (`reel`), circuit branches | the neon sign (`neon`), circuit branches | none (your own) |
| Widget dressing | chamfer frames, segment meters | console frames, ASCII meters | neon frames and tubes | newsprint clippings taped up, ruled meters, small capitals |
| Corners | square windows and shell surfaces | same | same | same |
| Fonts | JetBrains Mono | Iosevka | Fragile Bombers on the bar, Rubik in panels | Old Standard TT on the bar |

## Choosing one

**Settings → Appearance → Desktop theme**: pick a theme (or None), then switch off any part
you don't want ("HUD, but keep my bar"). Each switch says what the part does, and what it
can't do on your compositor (below). **Screen effect strength** is Subtle, Strong or Off.

![Settings → Appearance → Desktop theme with Broadsheet on: the theme, its preview and a switch per part (two parts say so where the compositor has no support)](images/settings-desktop-theme.webp)

Or in **Settings → Atelier → Desktop themes**: **Turn on**, and **Turn off** on the theme that's
on. Settings search finds the card from "desktop theme", "HUD", "neon", "mainframe",
"cyberpunk", "terminal look", "broadsheet" or "newspaper look".

| Setting | Values |
|---|---|
| `desktopTheme.id` | the package id; `""` (default) = no theme |
| `desktopTheme.parts.<part>` | `true` (default) / `false`, for `windows`, `bar`, `layer`, `clock`, `effect`, `colours`, `fonts`, `corners`, `lock`, `power`, `dressing`, `launcher` (Settings calls it "Launcher face") |
| `desktopTheme.screenEffect` | `subtle` (default), `strong`, `off` |

From a terminal: `qs -c ano ipc call desktopTheme set <id>` (empty for none), `... desktopTheme
pick <id>` (on, or off when it's the one on, as the Atelier does), `... desktopTheme status`
(what the shell resolves, as JSON).

## Your settings stay yours

A theme is a **layer over your settings**, never a preset written into them. While it's on its
values win; it never writes into your config, so turning it off, or one of its parts, brings
back exactly what you had (your `config.json` is byte for byte the same).

- **Your Look pauses** while a theme is on: the theme alone decides how panels look (no Look
  radius scale, type or textures under it). It comes back unchanged when the theme is off. The
  order is: the theme's value, then your saved setting, then the default.
- A Settings control whose value the theme sets shows **Set by &lt;theme&gt;**. Changing it still
  saves, and shows once the theme or that part is off. Click the note for the Desktop theme
  card.
- Turning a theme off, switching straight to another, or a reboot leaves nothing of it behind:
  anod writes window styling from your settings when it starts and whenever they change. After
  a shell crash the window styling stays (the theme is still your choice) and the rest comes
  back with the shell.

## The parts on each compositor

The shell draws most of a theme itself, so it works the same everywhere. Window styling and the
screen effect depend on the compositor:

| Part | Hyprland | niri | sway | mango | Umbriel | labwc, generic |
|---|---|---|---|---|---|---|
| Windows | glow, shadows, dimming, border gradient | glow and borders, no dimming | border colours only | one shadow for every window, dimming, border colours | border colours and a shadow, no dimming or gradients | not available |
| Screen effect | yes | not available | not available | not available | not available | not available |
| Bar, layer, clock, colours, fonts, corners, dressing, lock screen, power menu, launcher face | yes | yes | yes | yes | yes | yes |

The Settings switches say the same ("Partial on niri: glow and borders, no dimming", "not
available on sway"). Details per compositor are in [compositors](compositors.md).

## Fonts

Each theme's fonts come with the shell, under licences that allow it, mostly the lock screens'
own copies: Orbitron and JetBrains Mono (HUD), Iosevka (Mainframe), Fragile Bombers (public
domain), Rubik and the Black ICE lock screen's Noto Sans JP cut (Neon Noir), Old Standard TT and
Playfair Display, the Extra! Extra! lock screen's copies (Broadsheet). Two of his Neon Noir fonts can't be included:
KogniGear (the clock digits, non-commercial licence) and Electroharmonix (the street name).
Installed, they're used; otherwise Orbitron and Fragile Bombers stand in. `anos doctor` lists
them as info (`fonts: desktop theme Neon Noir (neon-noir)`).

## Making a theme

1. Make a folder `~/.config/anoshell/desktop-themes/<id>/` (`<id>`: lowercase letters, digits
   and dashes, as catalog ids are) with a `theme.json` holding at least a `name`. It shows up in Settings and the
   Atelier at once; the same id as a bundled theme replaces it.
2. Add what the theme changes, part by part (the fields below): `overrides` for settings
   (corners, fonts, `bar.dressing`), `lockscreen` and `powermenu` (any lock screen or power
   menu package), `window` for window styling, `dressing` for the pieces, `clock`,
   `screenEffect` and `layer`. Start from a bundled one (`desktop-themes/hud/theme.json`).
3. A `layer` is plain QML on the desktop. It must sit still once drawn: no running animations,
   timers or shader time after its `boot` (it gets `boot` going 0 to 1 as it appears, and `now`
   once a minute). The theme stays on without it if it doesn't compile; the error is logged.
4. Fonts go in its `fonts/`, with their licence files, listed in `fonts`. Only fonts whose
   licence lets you share them.
5. Check it: `qs -c ano ipc call desktopTheme status` shows the errors, the overrides and what
   the shell resolves, and the shell's log has a `[desktopTheme]` line for anything it left out.
6. Add a `preview.webp` (1440×900 works well; no personal data), name it in `"preview"`, and
   share it with `anos atelier pack <folder>` ([Atelier](atelier.md)). A theme from a catalog
   is code, so installing it shows the audit first.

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
| `tagline`, `description`, `icon` | for the picker (Settings, Atelier) |
| `preview` | a picture in the folder (`preview.webp`), shown in Settings and the Atelier |
| `changes` | `[{ "icon", "text" }]`: what the theme changes, a line each, for the picker |
| `fonts` | font files to load while the theme is on, relative to its folder (a bundled theme may reuse the shell's copies, `../../lockscreens/arcade/fonts/Orbitron.ttf`), so its `overrides` and `dressing` can name their families; a file that doesn't load is logged |
| `layer` | the desktop layer's QML file (default `main.qml`): drawn on every screen while the theme and its `layer` part are on, on the Bottom layer: over any wallpaper (awww, swaybg, the shell's own) and under windows, the bar and the shell's desktop surfaces (pieces, the pet, desktop pins, which re-map above it whenever it maps). It gets `boot` (0 to 1 over 1.1 s as it appears, then 1), `now` (a date that changes on the minute), `pxScale` (1 on the desktop), `still` (false), `accent`, `accent2` (the toned accents) and `player` (`{ name, level, rank, xp }` from the game profile, fetched when it appears, when anod connects and after game events, never with the live lease; null without anod) and `wallpaper` (the path of that screen's wallpaper, `""` with none, a solid colour; a video's path as it is, so a layer that samples it should check; read-only), each only if it declares it. A layer that reads the wallpaper loads it once (an `Image` with `sourceSize`, no animation) and draws again only when it changes. Broadsheet doesn't load the wallpaper at all: anod prints it once per wallpaper and screen size (`theme.print`, its Go port of the press shader, the wallpaper cropped to the screen's shape with `ffmpeg`; cached in `$XDG_CACHE_HOME/anoshell/prints`, the six most recently used kept) and the layer shows that file as a plain image, the last print kept while the next one renders. With no wallpaper, a video, or without anod it's plain newsprint (the paper's colour, no shader). In the nested Hyprland rig it costs +33.9 MB over no theme on the mean of six rounds, about 4 MB over the 30 MB budget; only rounds 2 to 6 (+28.3 MB, without the cold first round) are under it. That is 3 to 8 MB more than Neon Noir; when the layer printed the wallpaper itself, with a still copy kept, it was 35 to 49 MB over no theme (see Memory in [testing](testing.md)). Most of what's left is what any theme costs (Neon Noir is about 26 MB over no theme). It must sit still once booted: no running animations, timers or shader time. A layer that doesn't compile is logged and left out; the rest of the theme stays on |
| `clock` | `{ "face": "terminal" }` (a `clock-faces` face: zen, plain, terminal, cosmos, wavy) or `{ "file": "Clock.qml" }` (its own, in the folder; takes `now`), plus `"spot": { "x": 1, "y": 1, "w": 4, "h": 2 }` in piece cells (negative x/y count from the right/bottom; default 0, 0, 5 × 3). While the `clock` part is on, the `clock` and `clock-faces` pieces show it; on a screen with no clock piece (or with pieces off) the theme places it at its spot (the nearest free cell; not at all when your pieces leave no room), not draggable and not saved, with **Keep this clock** on hover, which adds a `clock-faces` piece there (switching pieces on; a theme's own clock file becomes a clock-faces face once the theme is off). Anything else is logged and there's no theme clock |
| `lockscreen` | a lock screen package id; wins over `lock.screen` while the `lock` part is on |
| `powermenu` | a power menu package id; wins over `session.powerMenu` while the `power` part is on |
| `overrides` | settings the theme sets, grouped by part: `{ "corners": { "appearance.radius.levels.panels": 0 }, "fonts": { "appearance.fonts.levels.bar": "JetBrains Mono" }, "bar": { … } }`; a part switched off drops its group |
| `tone` | how the theme's accents come from the palette: `""`, `neon` or `print` (below, Window styling) |
| `screenEffect` | `{ "template": "screen.frag.in", "subtle": "<what it does>", "strong": "<what it does>" }`: a GLSL screen shader (compositors with a screen shader: Hyprland) in the theme's folder. While the theme and its `effect` part are on and `desktopTheme.screenEffect` isn't `off`, it takes the place of your screen filter, which comes back after. `@ACCENT@` and `@ACCENT2@` (the toned accents, as `r, g, b`), `@STRENGTH@` (1.0, strong 1.8), `@STRONG@` and `@SCANLINES@` (0.0, strong 1.0) are filled in and the result is written to `~/.cache/anoshell/desktop-theme-<hash>.frag` (a template that can't be read, or a bake that fails, is logged and your filter stays on) |
| `bar` | the bar dressing's hairline, as his bar looks have it: `{ "border": 1, "borderRole": "primary" \| "tertiary" \| "accent" \| "accent2" \| "secondary" \| "on_surface", "borderAlpha": 0.45 }`; absent, each dressing's own default |
| `window` | window styling |
| `dressing` | widget dressing: how the clock, media, system and lyrics pieces look (below) |
| `launcher` | `{ "face": "<id>", "branchStyle": "<style>" }`: a [launcher face](launcher.md#faces) id for the wheel and the app tree's branch style (`organic`, `circuit`, `chart`, `constellation`). While the `launcher` part ("Launcher face") is on they win over `search.face` and `search.branchStyle`, and are never saved. A branch style of "auto" follows the theme only while that part is on; with it off, "auto" is organic |
| `credits` | who made it, licence |

Overrides currently read: `appearance.radius.enable`, `appearance.radius.scale`,
`appearance.radius.levels.*`, `appearance.fonts.main` / `numbers` / `title`,
`appearance.fonts.levels.*`, `bar.dressing`.

## Bar dressing (`bar.dressing`)

`""` (the plain bar, unchanged) | `chamfer` (HUD: top-left and bottom-right cut, diamond workspace pips) |
`boxed` (Mainframe: a square tag with a hairline, square pips) | `neon` (Neon Noir: top-right cut,
glow, bar pips) | `print` (Broadsheet: a thin rule above the tag and a heavy one below, square pips;
Settings calls it Ruled). A theme sets it under `overrides.bar` (the `bar` part); you can set it by hand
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
| `frame` | the card of the media and system pieces: `chamfer` (HUD: top-left and bottom-right cut, an accent tick, its title with a `▸`), `console` (Terminal: a box with its title on a tab over the top edge), `neon` (Neon Noir: top-right cut, lit line, a tab on the left edge) or `clipping` (Broadsheet: a sheet of newsprint cut out and taped up, its title a kicker under a heavy rule; its text is printer's ink and its accent the spot colour printed dark, whatever your scheme); absent, your Look's card |
| `bar` | the media piece's progress and the system piece's meters: `segments` (20 blocks), `ascii` (`[####····]`), `neon` (a lit tube with a tip in the second accent) or `rule` (a ruled box filled in the accent, a tick every tenth); absent, the system piece keeps its rings |
| `art` | the media piece's cover: `chamfer`, `square` (a hairline box) or `neon` (cut, with the frame twice more in each neon); the media piece then shows the cover and its own controls in the theme's style |
| `font`, `display`, `mono`, `ui` | families: titles, meters and the lyrics' lines, the clock's digits (`display`), the numbers and `[prev]` buttons (`mono`), the labels (`ui`); each falls back to `font` |
| `weight` | `light`, `normal`, `medium`, `demibold` or `bold` |
| `labelCase`, `labelSpacing`, `labelRole` | the labels' case (`upper`, `lower`, `small` for small capitals, `none`), letter spacing (px) and colour role (the palette's, plus `accent` and `accent2`) |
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
| `offset`, `sharp` | the shadow moved `[x, y]` px (Hyprland, niri, mango) and drawn hard, without blur (`sharp`, Hyprland): Broadsheet's clipping shadow |
| `dim` | dim unfocused windows, 0–1 |
| `border` | `active`: roles as a gradient at `angle` (default 45); `inactive`: a role with `inactiveAlpha` |

Colour roles are the palette's (`primary`, `tertiary`, `background`,
`surface_container_high`, … as in `colors.json`) plus `accent` and `accent2`,
the theme's two accents after its `tone` (`""`: primary and tertiary as they
are; `neon`: pushed to full-saturation neon, always two distinct hues; `print`: the primary's
hue as a newspaper's spot colour, and the ink it's printed with, newsprint on a dark scheme and ink
on a light one). With
the **Colours** part off the accents are the palette's own. An unknown role
is left out. On Hyprland and sway the values the compositor had before the
theme went on are kept (`~/.local/state/anoshell/theme-base.<compositor>`) and
put back when it goes or another theme comes, without a config reload, also
when the theme was turned off while anod wasn't running. What each compositor
takes is in [compositors](compositors.md); labwc takes none.

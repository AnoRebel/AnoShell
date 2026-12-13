# Desktop themes (dhrruvsharma port, project 2) — design

Status: approved by the user 2026-12-13. Project 2 of the dhrruvsharma port (order: 1 lock
screens + power menus + game layer — merged; **2 full themes**; 3 launcher
styles; 4 workspace disc; 5 screenshot editor; 6 widgets as pieces; 7 drag
rearranging of bar and pill; 8 Style Book).

Source: `~/.config/quickshell/dhrruvsharma/quickshell` (GPL-3.0), mainly
`services/DesktopTheme.qml`, `modules/desktoptheme/`, `modules/desktopwidgets/`
(the theme clocks and `WidgetStyle.qml`), `services/StripShape.qml`,
`modules/bar/` and `shaders/*_screen.frag.in`, `shaders/desktop_neon.frag`.

## Intent

The user likes most of his 17 desktop themes but wants only three ported
whole: **HUD**, **Mainframe** (his id `terminal`) and **Neon Noir** (his id
`cyberpunk`). **Broadsheet** (his id `newspaper`) is a maybe, decided after the
first three land, once the cost of a whole theme is known. The other themes'
lock screens and power menus already shipped in project 1.

A full theme restyles the desktop as one thing: switching it on changes the
windows, the bar, the wallpaper's surroundings, the desktop clock, the screen
grade and the lock screen and power menu together, the way his do. The user
values his setup's "synergy, smoothness and seamlessness": separate parts that
change together. And, as always in this project: resource use far below his
(his session ≈ 2 GB; AnoShell idles ≈ 480 MB in the rig), smooth animation,
functional over eye candy.

## Decisions the user made

1. **A theme is a layer, not a preset.** While a theme is on, its values win;
   it never writes over the user's own settings, so turning it off brings back
   exactly what they had. Each part of a theme can be switched off on its own
   ("HUD, but keep my bar").
2. **Built as packages over a separate override layer** (approach 1 below).
3. Only HUD, Mainframe and Neon Noir now; Broadsheet later, maybe.
4. **The user's Look pauses while a theme is on.** The theme alone decides how
   panels look (no Look radius scale, typography or surface textures under
   it); the Look comes back unchanged when the theme is switched off. The
   precedence while a theme is on: theme override > user's saved setting >
   default, with the Look skipped.

## What a theme changes (his three, as he built them)

| Part | HUD | Mainframe | Neon Noir |
|---|---|---|---|
| Windows | square, focused window glows in the accent | square, faint phosphor halo on the focused window | square, neon two-colour edge (135°), others dimmed 12% |
| Bar | chamfered tags, mono type, diamond workspace pips | boxed monospace tags with a hairline, square pips | cut-corner neon tags, condensed display type |
| Desktop layer | dot grid, corner brackets, player readout (level) | scanlines and a console frame | noir shade, neon spill, haze, still rain, a katakana neon sign, street cred |
| Desktop clock | stage clock with a day-progress meter | shell-prompt clock | glitching neon-sign clock |
| Screen effect | subtle: vignette + accent edge light; strong: + CRT scanlines | subtle: fine scanlines + phosphor tint; strong: heavier + tube vignette | subtle: neon split-toning + noir vignette + edge aberration; strong: deeper + film grain |
| Colours ("tone") | as they are | as they are | wallpaper accents pushed to neon (accent + accent2) |
| Lock screen | arcade | terminal | cyberpunk |
| Power menu | hud | terminal | neon |
| Widget dressing | chamfer frames, segment bars | console frames, ASCII bars | neon frames and bars |
| Corners | windows and every shell surface square (his `radius()` / `panelRadius()` return 0 for these shapes) | same | same |
| Fonts | bar font JetBrainsMono; panel text follows the bar font | bar Iosevka; panels follow | bar Fragile Bombers; panel text Rubik (`uiFont`) |

**Corners** and **Fonts** are parts of their own, separate from Windows and
Bar: Corners covers `appearance.radius.levels.*` (windows, panels, popups,
widgets, bar, dock — his panel and control shapes), Fonts covers the bar font
and panel text (`appearance.fonts.levels.*`), as his themes do through
`DesktopTheme.radius()`, `panelRadius()` and `font`. *(Settled from his code.)*

His exact values (rounding, shadow range/power, glow alpha, fonts, sizes,
letter spacing, borders) are in `services/DesktopTheme.qml` and
`modules/desktopwidgets/WidgetStyle.qml`; port them as written.

## Goals

- The three themes, each switching all its parts together, on and off cleanly
  at any time, with a short switch-on choreography (his `boot` 0→1).
- A theme package format so a theme is a folder like lock screens and power
  menus: `themes/<id>/` with `theme.json`, `Layer.qml`, its clock, `preview.webp`,
  `fonts/` and licences, `qmldir`. Picked in Atelier like the other packages.
- A per-part switch for every part in the table (Windows, Bar, Desktop layer,
  Clock, Screen effect, Colours, Fonts, Corners, Lock screen, Power menu,
  Widget dressing). Default: all on.
- Turning a theme off, switching theme, a shell crash or a reboot never leaves
  a part of it behind (no stray window glow, shader or font).
- Works on every supported compositor, with window styling and the screen
  effect where the compositor allows (below), and a clear note where it can't.

## Non-goals

- His other 14 themes as full themes.
- The launcher faces (project 3) — but `theme.json` reserves a
  `launcherFace` field so project 3 can plug in without changing the format.
- New theme designs of our own.
- A theme editor.

## Anti-goals (a failure even if it works)

- A theme writing its values into the user's config, or a save while a theme
  is on persisting theme values.
- A theme part left behind after switching off or after a crash.
- Memory or CPU cost from themes that aren't active, or a busy desktop layer:
  the layer must sit idle once drawn (his note: "static once drawn").
- Hyprland-only themes: the bar, layer, clock, dressing, colours, fonts,
  corners, lock screen and power menu must work everywhere.
- Running `hyprctl eval`/keyword on the user's live session in tests.

## Constraints

- Multi-compositor: Hyprland, niri, sway, mango, labwc, Umbriel.
- All compositor changes go through anod's managed file (`anod/internal/display/
  effects.go` already writes window corners there for Hyprland and niri), so a
  theme can't fight anod and a config reload keeps the theme.
- The existing `Config.preview()` mechanism is **not** suitable: it mutates the
  in-memory options, so a save during a preview writes them. The override layer
  must be separate from the saved options.
- The game stats on the HUD and Neon Noir layers must not hold the live game
  lease (the final review of project 1 found exactly that bug: hours of 2 s
  sampling on the lock screen). Level and street cred change slowly; read them
  from `game.profile` when the layer appears and on game events, not live.
- Fonts bundled with licences as in project 1 (only redistributable licences;
  reuse fonts already in `lockscreens/*/fonts` by relative path; subset large
  ones). `Fragile Bombers` and `KogniGear` need a licence check; a font that
  can't be bundled falls back and the theme description says so.
- Previews taken in the rig under `TZ=UTC`, no personal data.
- Every new dependency gets a README row and an `anos doctor` entry.
- Credit: each ported file names dhrruvsharma (GPL-3.0); README credits row.

## Approaches considered

1. **Packages over a separate override layer (picked).** Theme folders, only
   the active one loaded. While on, the theme supplies override values the
   shell reads on top of the user's settings and never saves. Window styling
   through anod's managed file; the screen effect through the existing
   ScreenFilters service. Cost: the override layer touches how settings are
   read.
2. **His way** — rewrite Hyprland live with `hyprctl eval`, undo with
   `hyprctl reload`. Quick, but Hyprland-only, fights anod's managed file
   (anod's next write undoes the theme) and a reload throws away live changes.
3. **Built into the shell** like his `modules/desktoptheme/`. Simpler wiring,
   but every theme's code loaded all the time and themes can't be added
   without changing the shell.

## Design

### Where the theme lives (builder check, settled)

The active theme id, its per-part switches and its screen-effect strength are
**ordinary saved settings** (`desktopTheme.id`, `desktopTheme.parts.*`,
`desktopTheme.screenEffect`), so a theme survives a reboot like any other
choice. The shell, the separate Settings process and anod each compute the
override map from those settings plus the theme's `theme.json`; nothing lives
only in the shell's memory. "Never left behind" therefore means: once a theme
or one of its parts is switched off, every trace goes (anod rewrites the
managed file from settings on change and on start). If the shell crashes while
a theme is on, the window styling stays — it is still the user's choice — and
the rest returns when the shell restarts. *(My call.)*

User theme packages go in `~/.config/anoshell/desktop-themes/` —
`~/.config/anoshell/themes/` already holds colour themes (`ThemeRegistry.qml`).
Bundled ones in the repo's `desktop-themes/`.

### Override layer

A theme turns into a flat map of config keys → values (`appearance.fonts.levels.bar`,
`appearance.radius.levels.windows`, `bar.dressing`, …) built from its
`theme.json` minus the parts switched off. The shell's settings reads resolve
`override ?? saved`. Writes go to the saved options only; the override map is
never written. Settings shows an overridden control with a small "Set by HUD"
note and a link to that theme part's switch, so the user understands why a
change doesn't show (it does save, and shows once the part or theme is off).

### Window styling (anod)

anod's `Effects` gains the theme's window block: glow (shadow colour from a
colour role + alpha, range, render power), inactive shadow, dim of unfocused
windows, and an active/inactive border (gradient of roles + angle). anod
resolves colour roles from the current palette and rewrites the managed file
when the palette changes. Per compositor:

- **Hyprland:** all of it (decoration shadow, dim_inactive, general borders).
- **niri:** glow (window-rule shadow on the focused window), border/focus-ring
  gradient; no dimming (niri has none) — noted.
- **sway, mango, Umbriel:** whatever their config supports (border colours at
  least); verify each in its rig and record what works.
- **labwc:** none (no IPC, theme files only) — noted.

On anod start the managed file is written from the current config, so a crash
or reboot can't leave a theme's window styling behind.

### Screen effect

Through `ScreenFilters` / the backend's `setScreenShader` (Hyprland only
today). The theme's shader templates (`<id>_screen.frag.in`) are baked with the
current colours like his, written to the cache, and applied while the theme and
its part are on, taking the place of the user's filter; the user's filter comes
back when it's off. Subtle / strong / off is a theme setting. Elsewhere the part
is hidden, with a note.

### Desktop layer and clock

`Layer.qml` is drawn above the wallpaper and below windows, on every screen,
only while its theme and part are on. It draws once (boot choreography, then
idle; render to a texture where it helps) and redraws only on palette, size or
minute changes it actually shows. The clock is the theme's dressing of the
clock piece: while the theme and its Clock part are on, the user's clock piece
shows the theme face; with no clock piece placed, the theme places its own in
its default spot, removed again when off.

Clock details *(my call)*: the theme face shows in the `clock` and
`clock-faces` pieces (not the Bioma organisms, which are a style of their
own). Mainframe reuses the existing `clock-faces/TerminalFace.qml` (already a
port of his shell-prompt clock) rather than shipping a copy. When no clock
piece is placed, the theme's clock is an override-layer placement: shown in
its theme's default spot, not draggable, with a "Keep this clock" action that
adds a real clock piece at that spot to the user's own layout (that is the
user adopting it, so it's a normal saved change).

### Bar dressing

A new `bar.dressing` setting ("" | `chamfer` | `boxed` | `neon`), with the
workspace pip shape that goes with it, drawn by the bar for every bar style. A
theme sets it through the override layer; it can also be set by hand.

### Colours (tone)

The tone transform (his `accentOf` / `accent2Of`: Neon Noir's neon push) gives
the theme its two accents, used by the theme's own parts (window glow and
borders, layer, clock, bar dressing, widget dressing). The rest of the shell
keeps the user's palette. *(Builder's call; flagged for the user.)*

### Lock screen and power menu

`theme.json` names its lock screen and power menu packages from project 1;
while on (and parts on), they win over the user's picks through the override
layer.

### Widget dressing

His `WidgetStyle` per-theme frames, bars and labels applied to our matching
pieces (clock, media, system, lyrics) through a dressing property the pieces
read. Scope limited to pieces that exist today; more come with project 6.

## Testing

Rig-based, as in project 1 (`docs/testing.md`): headless sway for the shell
parts; nested Hyprland and nested niri for window styling and the Hyprland
screen effect, with anod running against a test config directory; never live
`hyprctl` changes on the user's session. Tests: switching each theme on and off
leaves the saved config byte-identical; a save while a theme is on doesn't write
theme values; per-part switches; managed file contents per compositor; anod
restart removes a stale theme; idle CPU/memory with a theme on (budget: ≤ 30 MB
over no theme, no idle redraws); previews under `TZ=UTC`.

## Left to the builder

The override layer's API and where it lives; exact `theme.json` field names;
how each compositor maps glow and borders; shader ports; render-to-texture
choices; the boot choreography timing; which pieces get dressing first; font
licensing outcomes.

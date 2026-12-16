# Looks

A **look** is AnoShell's visual identity: the shape of corners, the panel
material and texture, the typefaces and the motion. Colours are separate (see
"Colour modes" below), so any look works with any wallpaper or theme.

## Built-in looks

![The controls sidebar in Liquid, Ink, Neo-tech and Clay](images/looks.webp)

| Look | Feel |
|---|---|
| **Liquid** (default) | One fluid body: droplet pills, meniscus joins, caustic light that moves while you hover a panel. |
| **Ink** | Tighter corners, paper grain, calm motion. |
| **Neo-tech** | Crisp, small radii, mono numbers, a faint grid with a scan line on hover. |
| **Clay** | Round, soft inner light, springy motion. |

Pick one in **Settings → Appearance → Look**, or leave it on **Auto** to use
your layout's default (Ano and Hefty: Liquid; Clean: Neo-tech; Minimal: Ink).
Switching morphs every surface; nothing restarts.

**Outlines.** Every surface (bar, dock, pill, sidebars, popups, panels) has a
thin border, on by default at 1 px: Settings → Appearance → **Outlines** turns
it off and **Outline width** sets it (`appearance.border.enable`,
`appearance.border.width`). A look with a thicker stroke keeps its own. In
connected mode one outline runs around the whole frame, not around each piece.

From a terminal:

```sh
anos looks list                 # every look, with problems if any
anos looks validate my.json     # check a file (exit 1 on errors)
anos ipc call looks set clay    # switch now ("" goes back to Auto)
```

## Your own looks

Put `<id>.json` in `~/.config/anoshell/looks/`. It appears in Settings as you
save it. A look only has to set what it changes; everything else comes from
Liquid. A file with the same id as a built-in replaces that built-in.

Example, `~/.config/anoshell/looks/midnight.json`:

```json
{
  "id": "midnight",
  "name": "Midnight",
  "description": "Neo-tech's lines with softer corners and a slow scan.",
  "version": 1,
  "shape": { "radiusScale": 0.8, "stroke": 1, "connectedRadius": 14 },
  "texture": { "shader": "grid_scan", "animate": "interaction", "params": { "spacing": 32, "strength": 0.06 } },
  "typography": { "numbers": "@mono" },
  "motion": { "settle": { "spring": 6.0, "damping": 0.7 } }
}
```

If something is wrong (an unknown shader, a number out of range, an `id` that
doesn't match the file name) the look is listed with a red badge saying why and
can't be applied until it's fixed.

## Reference

| Key | Values |
|---|---|
| `id` | required; the file name without `.json` |
| `name` | required |
| `description` | shown under the name in Settings |
| `shape.radiusScale` | 0.2–3; multiplies every corner radius (pills stay pills) |
| `shape.stroke` | 0–4 px outline on panels |
| `shape.connectedRadius` | 0–48 px; the fillet of the connected frame |
| `material.kind` | `solid`, `paper` or `clay` |
| `texture.shader` | `caustics`, `paper_grain`, `grid_scan`, `clay_soft` (`ink_bleed` is accepted and drawn as paper grain for now) |
| `texture.animate` | `static`, or `interaction` (moves only while you hover) |
| `texture.params` | `strength` (or `grain` / `light`), and `spacing` px for `grid_scan` |
| `transition` | `none`, or `ink_bleed`: panels soak in like ink when they open (Ink uses it) |
| `typography.main/title/numbers/mono` | a font family, or `@main`, `@mono`, `@reading`, `@expressive` for the fonts set in Settings → Appearance → Fonts |
| `motion.liquid/settle/snappy` | `spring` 0.5–40, `damping` 0.05–1, `mass` 0.2–3 |
| `surfaces.<surface>` | the same keys again, for one surface only (`hud`, `settings`, `controlPanel`, `media`, `weather`, `cheatsheet`, `wallpaper`, `calendar`) |

Fonts you set yourself in Settings always win over a look's typography.
Textures can be switched off in Settings → Appearance → Look → Surface textures.

## Colour modes

![Settings → Appearance: the wallpaper engine, the desktop theme and the looks](images/settings-appearance.webp)

Settings → Appearance → Theme source:

- **Wallpaper + accent** (default): the palette follows your wallpaper; the
  AnoShell violet → teal signature stays fixed for brand moments.
- **Wallpaper**: the wallpaper's colours everywhere, accent included.
- **Fixed**: the AnoShell palette. Changing the wallpaper leaves the shell's and
  your apps' colours alone.

**Static** themes (the grid under Theme source) colour your apps too: picking
one sends its palette to GTK, Qt and your terminals through the same hooks a
wallpaper uses (hooks that read the wallpaper image, like pywal and cava, are
skipped). Going back to Material You redoes the wallpaper's colours.

### The bundled themes

75 static themes ship with AnoShell (`appearance.theme.source: "static"`,
`appearance.theme.name: "<name>"`). Each picture below is Settings in that
theme; the name under it is the file in `assets/themes/` without `.json`,
in lower case with dashes (`Tokyo Night Dark` is `tokyo-night-dark`).

**Crystal Neuo** comes in six materials, each dark and light: Refraction,
Tactile, Signal, Folio, Bloom and Hybrid (`crystal-neuo-<material>-<dark|light>`).

![The twelve Crystal Neuo themes](images/themes-crystal-neuo.webp)

Dark themes:

![The dark themes](images/themes-dark.webp)

Light themes:

![The light themes](images/themes-light.webp)

### Theme studio

![Settings → Appearance → Theme studio](images/settings-theme-studio.webp)

Settings → Appearance → Theme studio makes a static theme from your own
colours. Pick a primary seed (hex, or hue, saturation and lightness), and
optionally secondary and tertiary seeds, which take over those colour
families; choose dark or light and a scheme. The preview updates as you go and
nothing is applied until you save. A few roles (primary, surface, outline …)
can be overridden with an exact hex. **Save** writes
`~/.config/anoshell/themes/<name>.json`, listed with the other static themes
(and in the Atelier); **Save and apply** also makes it the static theme. Your
studio themes are listed at the bottom of the card to edit or delete; the
studio never overwrites or deletes a theme it didn't make. It needs anod and
matugen.

**Apps** sets light or dark for your applications independently of the shell
(GTK's color-scheme, and Qt apps through the desktop portal). A GTK theme you
picked yourself is never replaced; only adw-gtk3 is switched between its light
and dark variants.

## Glass

Glass works with any look (Settings → Appearance → Look → Glass). Panels become
a tint over the compositor's blur, with the wallpaper bending slightly at their
edges like a lens, and a light along the rim.

| Setting | Default | |
|---|---|---|
| `appearance.glass.enable` | `false` | |
| `appearance.glass.tint` | `0.55` | how solid the tint is (the lower limit: see below) |
| `appearance.glass.edgeLight` | `0.6` | the rim light |
| `appearance.glass.refraction` | `0.5` | the lens effect at the edges; off for video wallpapers |

Over a bright part of the wallpaper the tint thickens on its own so text keeps
at least 4.5:1 contrast. In connected mode the frame (bar, sidebars, pill) gets
the rim light; its translucency is the frame opacity setting.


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
| `layer` | the desktop layer's QML file (default `main.qml`) |
| `lockscreen` | a lock screen package id; wins over `lock.screen` while the `lock` part is on |
| `powermenu` | a power menu package id; wins over `session.powerMenu` while the `power` part is on |
| `overrides` | settings the theme sets, grouped by part: `{ "corners": { "appearance.radius.levels.panels": 0 }, "fonts": { "appearance.fonts.levels.bar": "JetBrains Mono" }, "bar": { … } }`; a part switched off drops its group |
| `tone` | how the theme's accents come from the palette |
| `window`, `screenEffect`, `clock`, `dressing` | window styling, screen shader, desktop clock and widget dressing |
| `launcherFace` | reserved |
| `credits` | who made it, licence |

Overrides currently read: `appearance.radius.enable`, `appearance.radius.scale`,
`appearance.radius.levels.*`, `appearance.fonts.main` / `numbers` / `title`,
`appearance.fonts.levels.*`.

A `theme.json` that isn't valid JSON, has no `name`, or whose `overrides` isn't
an object of objects, or that sets a key that isn't a setting or with a value of the wrong
type, is logged (`[desktopTheme] <id>: …; no theme`) and the
theme counts as off. So is a `desktopTheme.id` with no package of that id.

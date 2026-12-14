# Launcher plugins

Extra results in the launcher, beyond the built-in providers (calculator,
emoji, packages, actions, schemes, looks). A plugin is a folder with a
`plugin.json` and a QML file. Every plugin is off until you turn it on in
**Settings → Modules → App Launcher** (or with **Turn on** in **Settings → Atelier
→ Plugins**); the ones that are on are listed by id in `search.userPlugins`.
Plugins load only while the launcher is open.

| Where | |
|---|---|
| `plugins/<id>/` in the shell | bundled |
| `~/.config/anoshell/plugins/<id>/` | yours; the same id overrides a bundled one |
| `~/.config/anoshell/plugins/<id>~<n>/` | installed from a catalog (a fresh folder per version) |

Bundled:

| Plugin | Type | Does |
|---|---|---|
| Clipboard history | `cb ` | something you copied; Enter copies it again (`cliphist`) |
| Web search | `? ` | one result per engine; `? yt …`, `? w …`, `? gh …`, `? aw …` (Arch Wiki), `? aur …`, `? g …`, `? b …` keep one |
| Files | `f ` | files in your home by name, closest first; Enter opens it (`fd`; ported from Bioma) |
| Kaomoji | `km ` | by mood (joy, love, cat…); Enter copies it (`wl-copy`; the list is from dhrruvsharma's dotfiles) |
| Unicode symbols | `u ` | arrows, maths, currency, Greek, box drawing, shapes… by name; Enter copies it |
| Keybinds | `kb ` | your keybinds by key or action; Enter copies the keys (anod) |
| Windows | `! ` | open windows, most recent first; Enter focuses it (any compositor) |

Folders are watched: a plugin you add or edit is picked up without a restart.
One whose manifest is invalid or whose QML doesn't compile is listed in
Settings with its error and can't be turned on.

Plugin results show in every [launcher style](launcher.md): rows in the list, on the wheel's
rim, on a branch of the app tree and in a drawer of the card catalogue.

![The list with "km cat": the kaomoji plugin's results](images/launcher.webp)

## plugin.json

```json
{
  "id": "clipboard",
  "name": "Clipboard history",
  "description": "Shown in Settings and the Atelier",
  "author": "you",
  "version": "1.0.0",
  "entry": "main.qml",
  "prefix": "cb ",
  "minLength": 2,
  "position": "top"
}
```

| Key | |
|---|---|
| `id` | optional; must match the folder name (before any `~<n>`) |
| `name` | required |
| `entry` | the QML file in the folder (default `main.qml`) |
| `prefix` | the plugin answers only queries that start with it, and gets the rest |
| `minLength` | without a prefix: the shortest query it answers (default 2) |
| `keywords` | words that also activate it when typed first with a space (`["g"]`: `g cats`); it then gets the whole query, keyword included |
| `position` | `top` (default): above your apps; `bottom`: below them, so Enter on a plain word still opens the app |

## The QML

The root object (any `QtObject` or `Item`) can have:

| Property | Set by | |
|---|---|---|
| `active: bool` | the launcher | the query is for this plugin |
| `query: string` | the launcher | the query without the prefix; `""` while not active |
| `results: var` | the plugin | a list of results, read while active |

A result is `{ title, subtitle?, icon?, text?, run }`:

- `title` (required) and `subtitle` (defaults to the plugin's name);
- `icon`: a Material Symbols name (default `extension`), or `text`: a glyph
  shown instead (an emoji);
- `run()`: called on Enter or a click. The launcher closes after it, unless it
  returns `false`. If it throws, the launcher stays open and shows the error.

At most 20 results per plugin are shown; entries without a title are dropped.

```qml
import QtQuick
import qs.services

QtObject {
    property bool active
    property string query
    readonly property var results: active ? [{
        icon: "language", title: `Search the web for “${query}”`,
        run: () => Qt.openUrlExternally("https://duckduckgo.com/?q=" + encodeURIComponent(query))
    }] : []
}
```

A plugin can import the shell's modules (`qs.services`, `qs.modules.common`)
and run processes. **It runs with the shell's rights, unsandboxed**: install
only plugins you trust. From a catalog, the Atelier checks the files first and
asks (see [Atelier](atelier.md)).

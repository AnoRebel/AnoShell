# Launcher

The app launcher (Super, or `qs -c ano ipc call search toggle`) comes in four styles. They all
search the same way: your apps, the built-in [providers](extras.md#launcher-providers)
(calculator, emoji, packages, actions…) and the [launcher plugins](plugins.md) you've turned on.
The **list** is the card of rows over your desktop; the **wheel**, the **app tree** and the
**card catalogue** take the whole screen and darken the desktop behind them. The wheel, app tree
and card catalogue are ported from [dhrruvsharma's quickshell config](https://github.com/dhrruvsharma/shell)
(GPL-3.0), as are the wheel's faces.

Pick one in **Settings → Modules → Launcher style**, by clicking a style's name at the top of the
launcher, or with **Ctrl+Tab** while it's open (list → wheel → app tree → card catalogue → list).
The launcher remembers the last one (`search.style`). It opens on the same screen in every style.

![Settings → Modules → Launcher style: the four styles, and the wheel's face](images/settings-launcher-style.webp)

With nothing typed, every style starts from the same list: the apps you opened most recently,
then the ones you open most, then the rest A to Z.

**In every style:** type to search, **Enter** opens what's chosen (an app starts; a result does
what it does, e.g. a sum's answer is copied), **Esc** closes (on the wheel, app tree and
catalogue it first clears what you typed), a **right-click** on an app shows its actions (a new window, and the like), and
**Ctrl+Tab** switches style without losing what you typed.

## List

![The list: "ca" finds Calculator, Calendar and Camera, then emoji](images/launcher-list.webp)

A card of rows in the middle of the screen. **↑ ↓** move, **Enter** launches, **Esc** closes.

## Wheel

![The wheel: "ca" with Calculator at the pointer and emoji further round the rim](images/launcher-wheel.webp)

[Watch the wheel (WebM)](images/launcher-wheel.webm)

The results ride the rim of a dial at the left edge, and what's at the pointer is shown large
beside it. A sum's answer comes first, at the pointer; then the apps; then each provider's or
plugin's results, marked with its symbol.

| Key | Does |
|---|---|
| ↑ ↓, scroll | turn the wheel one step |
| PgUp PgDn | turn it six |
| Tab, Shift+Tab | step through the chosen app's actions |
| Enter | open |

The wheel's look is its **face** (below).

## App tree

![The app tree: "ca" branches to Calculator, Calendar and Camera, with the emoji on a bud of their own](images/launcher-trie.webp)

[Watch the app tree (WebM)](images/launcher-trie.webm)

What you type walks along a tree of your apps, a letter per fork, and the branches that no
longer match wither. Results from providers and plugins grow on buds of their own; a plugin's
prefix (`km `, `? `…) is a branch of its own from the root.

| Key | Does |
|---|---|
| Backspace | a letter back |
| ← | back to the fork above |
| Tab, → | on to the next fork |
| ↑ ↓, scroll | choose |
| Shift+Tab | the chosen app's actions |
| Enter | open |

**Branch style** (Settings, when the style is app tree; `search.branchStyle`): Organic, Circuit,
Chart or Stars (`constellation`). **Auto** (the default) is organic, or a desktop theme's style
while that theme's **Launcher face** part is on.

## Card catalogue

![The card catalogue: the C drawer open on Calculator's card, the drawers on the left](images/launcher-catalogue.webp)

[Watch the card catalogue (WebM)](images/launcher-catalogue.webm)

A cabinet of drawers and the open drawer's index cards, the front one read in full. The drawers
are **Most used**, one for each provider or plugin with results, and A to Z. Typing opens the
drawer that holds what you're looking for: a plugin's prefix opens its drawer, a sum the
calculator's card, otherwise the first letter's drawer.

| Key | Does |
|---|---|
| ↑ ↓, PgUp PgDn, scroll | flip through the cards |
| ← →, Tab | another drawer, keeping what you typed |
| Shift+Tab | the front card's "see also" (the app's actions) |
| Enter | open |

## Faces

The wheel draws a **face**: the dial, its pointer and the line to the chosen name. **Plain** is
built in; 17 more come with the shell, each the wheel of one of the ported lock screens or
desktop themes: HUD, Reel, Neon, Sonar, Orrery, Astrolabe, Ensō, Shield, Konark, Rose, Tsuba,
Summoning circle, Luopan, Rotary phone, Valve, Dry garden and Sunburst. Pick one in
**Settings → Modules → Launcher style → Wheel face** (shown when the style is wheel) or in
**Settings → Atelier → Launcher faces** (**Use**). It's saved as `search.face` (`""` is plain).

![Settings → Atelier → Launcher faces: each face with its preview](images/atelier-launcher-faces.webp)

Only the face you picked is loaded, and only while the wheel is open. A face that's missing or
doesn't load (a deleted folder, a broken file) gives way to the plain one; the shell's log says so
once.

Some faces letter Japanese or Chinese characters in the system's Noto CJK fonts: Neon (Noto Sans
CJK JP), Ensō (Noto Serif CJK JP) and Luopan (Noto Serif CJK SC). Without them another font stands
in; `anos doctor` lists them as info. The other faces' fonts come with the shell.

### With a desktop theme

A [desktop theme](desktop-themes.md) can bring its own face and branch style: HUD the HUD face,
Mainframe the reel, Neon Noir the neon sign, all with circuit branches. While the theme's
**Launcher face** part is on, they win over yours (Settings shows **Set by &lt;theme&gt;**) and are
never saved; switch that part off and yours are back.

## Making a face

A folder in `~/.config/anoshell/launcher-faces/<id>/` (or installed from a catalog through the
Atelier) with:

| File | |
|---|---|
| `face.json` | `name` (required), `description`, `credits`, and optionally `fonts`: the font files the face uses, relative to its folder |
| `Face.qml` | the face |
| `preview.webp` | a picture for the Atelier and Settings |

The id `plain` is taken by the built-in face. `Face.qml`'s root item fills the wheel and has
`required property var dial`, through which the wheel tells it everything it needs:

| `dial.` | |
|---|---|
| `cx`, `cy` | the wheel's centre (it sits partly off the left edge of the screen) |
| `radius` | the dial's radius |
| `track` | the radius the results ride on, just outside the dial |
| `turn` | how far the wheel has turned, in degrees: rotate your dial by it |
| `count` | how many results are on the rim |
| `current` | the index of the one at the pointer (-1 when there are none) |
| `app` | the result at the pointer (`null` when there's none) |
| `nameShown` | 0 to 1 as the chosen name comes in |
| `nameX`, `nameY`, `nameWidth`, `nameHeight` | where the chosen name is drawn, to run a line to it |
| `infoX`, `infoY`, `infoWidth`, `infoHeight` | the block beside the pointer (the name and what's under it) |
| `accent` | the theme's accent colour |
| `light` | a text colour that reads on the darkened stage |
| `monoFont` | the shell's monospace font |
| `themeId` | the desktop theme that's on (`""` for none) |

A face only draws. The wheel moves (`turn` changes), not the face: **no animation of its own**
that keeps running (no looping animations, timers or shader time), so the screen is still when
the wheel is. Use the shell's colours and fonts (`import qs.modules.common` for `Appearance`) so
the face follows the palette.

Things to know:

- **Fonts** are loaded by the face itself, with a `FontLoader` whose source is relative to
  `Face.qml`. List them in `face.json`'s `fonts` too. Only fonts whose licence lets them be
  shared belong in a face.
- **The bundled faces borrow** from the bundled lock screens and power menus by relative path
  (`import "../../lockscreens/wabisabi"`, fonts in `../../lockscreens/<id>/fonts/`). That only
  works for a face in the shell's own `launcher-faces/` folder: a copy in your config folder
  can't find those files, doesn't load and gives way to plain (the log says so once). Copy what
  you need into your face's folder instead.
- **The rotary phone is printed dark.** The wheel's text is light, and a face isn't told a dark
  ink colour, so the phone's dial card is printed in dark tones rather than on white paper.
- **Testing:** a new face is picked up without a restart, and so is an edited one once you save
  its `face.json` too (that makes it compile afresh); it shows the next time the wheel opens. Run the shell with `QSG_RENDER_TIMING=1` and check nothing is drawn once the wheel
  has settled.

## Memory

Only the style that's open is loaded, and it's dropped when the launcher closes; only the chosen
face is loaded. Measured in a headless test session (the shell's proportional memory, PSS; the
median of 13 rounds, each opening every style in turn with "ca" typed):

| Launcher | PSS (MB) | over closed | over the list |
|---|---|---|---|
| closed | 610 | | |
| list | 624 | +10 | |
| wheel, plain face | 633 | +21 | +9 |
| wheel, Shield face | 637 | +25 | +14 |
| app tree | 635 | +26 | +11 |
| card catalogue | 635 | +23 | +11 |

The differences are the medians of each round's own differences (one reading alone varies by
±10 MB). The test session draws in software at 1440×900, so a full-screen style's window buffers
(about 5 MB each) count in the shell's memory there; on a GPU they mostly don't. The first opening
after the shell starts costs more (what the launcher loads the first time), and the shell keeps
some of that: closed was 527 MB before the first opening and about 610 MB after.

## Settings

| Setting | Values |
|---|---|
| `search.style` | `list` (default), `wheel`, `trie` (the app tree), `catalogue` |
| `search.face` | a face id; `""` (default) is plain |
| `search.branchStyle` | `auto` (default), `organic`, `circuit`, `chart`, `constellation` |
| `search.launchCounts` | how often you opened each app (app id → count), for "most used"; written as you launch |
| `search.recentApps` | the apps you opened last (up to 10) |

From a terminal: `qs -c ano ipc call launcher style <style>`, `... launcher status` (what the
launcher holds, as JSON), `... search status` (what's on screen, as JSON).

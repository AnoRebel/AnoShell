# Launcher styles (dhrruvsharma port, project 3) — design

## Intent

The user likes dhrruvsharma's launcher and its variants (seen in his demo video
and his repo, `~/.config/quickshell/dhrruvsharma/quickshell/modules/launcher`,
GPL-3.0) and wants them ported into AnoShell **and enhanced**. His shell offers
three forms of app launcher, each a small scene with its own way of browsing:

- **Wheel (dial):** a great wheel rolls out of the left edge, the apps on its
  rim; turning it brings an app to the pointer at three o'clock, where its name,
  what it is and its actions are set large beside it. The wheel's *face* is
  drawn as an object (17 faces: astrolabe, Konark wheel, rose window, ensō,
  war shield, tsuba, summoning circle, luopan, sonar, tape reel, rotary phone,
  valve handwheel, orrery, raked garden, neon sign, sunburst, HUD selection
  wheel) chosen by his desktop theme.
- **Trie:** the apps' names grow as a tree out of the left edge, a letter to a
  branch; typing walks down it and ruled-out branches wither. Branches are drawn
  per theme (organic, circuit, chart, constellation).
- **Card catalogue:** a cabinet of small drawers, one per letter (plus a "most
  borrowed" drawer); the open drawer stands out with its index cards, the front
  one read in full.

Ctrl+Tab (or the style names at the top right) switches form while it's open.

AnoShell today has one launcher: a centred search list (`modules/search/`,
`Search.qml` 385 lines + `Providers.qml` 282 lines) that besides apps shows
provider results (calculator, emoji, packages, actions, schemes, looks) and
launcher-plugin packages (clipboard, files, kaomoji, keybinds, unicode,
websearch, windows). His three forms show apps only.

## Decisions the user made

1. **Each style shows every kind of result in its own way** ("Try to build
   according to each style") — not a hand-off to the list.
2. The playback was approved as is ("All good"):
   - **Wheel:** results ride the rim like apps, each with its own mark; a sum's
     answer sits at the pointer (Enter copies); emoji/kaomoji are glyphs on the
     rim; clipboard entries and files are slips with a preview beside the
     pointer.
   - **Trie:** a typed prefix (`>`, `:`, a plugin keyword) grows its own branch
     for that kind of result; letters after it walk that branch's results; a sum
     grows a single leaf with the answer.
   - **Card catalogue:** each kind of result gets its own drawer beside the A–Z
     app drawers (Calculator, Emoji, Clipboard, Files, Windows…); a sum is one
     card with the working shown.
   - **All 17 wheel faces** ported as packages picked in Atelier, like lock
     screens; only the chosen one loads. HUD, Mainframe and Neon Noir switch to
     their own face while on (hud → hud, mainframe → reel, neon-noir → neon), as
     a new desktop-theme part the user can switch off.
   - **The list stays** as a fourth style and the default; Ctrl+Tab switches
     styles while the launcher is open.
   - **Enhancements over his:** plugin/provider results in every style; recent
     and most-used apps first; a right-click menu with app actions; follows the
     shell's animation settings. No game-layer XP for launching apps (it would
     reward clicking).
3. **The list gets the improvements and keeps its look** (user, after the
   builder check): most-used apps rank higher; the home list is recents, then
   most-used, then A–Z; right-click opens an app's actions; a small style
   switch sits at its top right. It keeps its own centred card and does **not**
   darken the desktop (the darkened stage is for wheel, trie and catalogue).
   "Behaves the same" in the anti-goals means: same window, look, keys, plugin
   results and first-frame typing — not the same ranking.
4. **Approach: one shared core, four views** (chosen over porting his launcher
   alongside ours, and over modes inside `Search.qml`).

## Goals

- Four launcher styles — list, wheel, trie, card catalogue — over one shared
  launcher core; the user's existing list launcher keeps working as the default.
- Every result kind (apps, the six built-in providers, every launcher-plugin
  package, present and future) appears in every style without per-style code
  for that plugin.
- The wheel's 17 faces as packages (Atelier type, user-installable like lock
  screens and power menus), one loaded at a time.
- The trie's branch styles and the catalogue's card look follow the active
  desktop theme where his do (hud/mainframe/neon-noir → circuit; otherwise
  organic); the face follows the theme through a new theme part.
- Keyboard-complete in every style (his keys: ↑↓/PgUp/PgDn/scroll turn or flip,
  ←→/Tab between drawers or actions, Enter launches/runs, Backspace climbs the
  trie, Esc clears then closes, Ctrl+Tab next style) plus mouse/drag.

## Non-goals

- No new providers or plugins in this project.
- No porting of his whole desktop themes (project 2 did the three wanted).
- No game-layer XP for launches.
- No change to Super+R's `apps.launcher` custom-command option (custom still
  bypasses AnoShell's launcher entirely).

## Anti-goals (would make it a failure even if it works)

- The default list launcher behaves differently or opens slower than today.
- A plugin's results show in some styles but silently not in others.
- Closed styles or unchosen faces cost memory; or an open style keeps animating
  (redrawing) when nothing changes.
- Two copies of search/ranking/recents logic that drift apart.

## Constraints

- GPL-3.0 credit to dhrruvsharma in every ported file and in the README
  credits; reimplement where his code depends on his services (his
  `AppRegistry`, `LauncherStyle`, `ControlStyle`, `DesktopTheme`) rather than
  porting those services.
- Opening: the launcher must be interactive in the first frame after it opens
  (Search.qml already prebuilds its home list for this; keep that property for
  the list style and match it for the others — a style may animate in, but
  typing works at once).
- Memory: only the open style is loaded; it's dropped when the launcher closes
  (keeping the list style's home-list cache warm is fine). Only the chosen face
  loads. Budget: an open non-list style ≤ 25 MB over the list style; zero cost
  while closed.
- Idle: no continuous animation in any style or face once its opening
  animation ends (the wheel may coast after a fling, then stop).
- Animations use the shell's motion settings (`Appearance` animation curves,
  `animations.speed`) and honour "reduce motion"/animations off.
- Works on every compositor AnoShell supports (it's a layer-shell overlay; no
  compositor-specific calls).
- Settings: `search.style` ("list" | "wheel" | "trie" | "catalogue"),
  `search.face` (face package id, "" = plain), `search.branchStyle`
  ("auto" | "organic" | "circuit" | "chart" | "constellation"; *my call* —
  without it his chart/constellation styles are unreachable, since the themes
  that chose them aren't ported; "auto" = the theme's, else organic), plus the desktop-theme part
  `launcher` (theme's face overrides `search.face` while on). Settings search
  phrases in plain words ("launcher style", "wheel", "app tree", "card
  catalogue", "launcher face").
- Docs, README (feature line, credits), `anos doctor` (missing face fonts →
  info), screenshots of each style and a short clip per style, retaken
  `docs/images/launcher.webp` if it changes — per the user's standing request
  to update docs, demos, screenshots and videos.
- Testing per docs/testing.md: rig shells only, GSETTINGS_BACKEND=memory,
  nested compositors via `scripts/dev/lib-nested-ws.sh`, no live-session
  hyprctl eval/keyword, kill only own PIDs.

## Approaches

1. **Shared core, four views (chosen).** Move search, ranking, recents,
   providers and plugin loading out of `Search.qml` into a launcher core; list,
   wheel, trie and catalogue become views of it, loaded one at a time; faces
   are Atelier packages. A new plugin appears in all four styles automatically.
   Cost: reworking `Search.qml` first, touching the launcher in daily use.
2. **Port his launcher alongside ours.** Faster start; two copies of search,
   recents and keys that drift; every fix twice. Rejected.
3. **Styles as modes inside `Search.qml`.** Least restructuring; all designs
   and faces in memory whenever the launcher opens. Rejected (memory budget).

## The design

### Core (`services/Launcher.qml` or `modules/launcher/LauncherCore.qml`)

One object owns, for whichever view is open:

- `query` and a debounced `settledQuery` (his LauncherStage pattern: views
  search with the settled one; Enter/arrows catch it up at once).
- **Apps:** the ranked app list for the query (today's Search.qml matching and
  sort, plus a launch-count term so most-used rise), and the home list (recents,
  then most-used, then A–Z) cached while closed as today.
- **Results:** every non-app result from `Providers.qml` (it already yields one
  shape: `{ provider, icon, text, title, subtitle, run() }`), *grouped by
  provider* with each group's label, icon and the prefix/keyword that summons it
  — so the trie can grow a branch and the catalogue a drawer per group, and the
  wheel can mark a result's kind. Leading/trailing order from Providers is kept
  for the list.
- **Actions:** `launch(app)`, `run(result)`, `appActions(app)` (desktop entry
  actions for the right-click menu / his Tab-through-actions), recents and
  launch counts written as today (`search.recentApps`, plus counts).
- **Open/close/style:** `GlobalStates.searchOpen`, `search.style`, `cycleStyle()`
  for Ctrl+Tab, the existing `search` IPC (toggle/open/close) plus
  `style <id>` and `status` for tests.

Views get the core and render; they hold no search logic of their own.

### Views

- **List** — today's `Search.qml` window and look, now reading the core: same
  card, keys and plugin results, plus the core's ranking (most-used), the
  recents → most-used → A–Z home list, right-click app actions and a small
  style switch at the top right. No desktop dimming.
- **Wheel** — port of LauncherDial + DialApp; rim items are apps *and* results
  (the result's kind marked on its item). A sum's answer sits at the pointer.
  Glyph results (emoji, kaomoji, unicode) draw as glyphs; text-heavy results
  (clipboard, files, windows) as slips with a preview panel beside the pointer.
  Face drawn by the loaded face package.
- **Trie** — port of LauncherTrie + TrieNode + AppTrie.js; apps filed under
  several roots as his are; each provider group is a branch summoned by its
  prefix/keyword (and shown as a bud on the trunk when the query already yields
  its results); a sum grows one leaf. Branch styles organic/circuit/chart/
  constellation; theme picks as his map does, restricted to our themes
  (hud, mainframe, neon-noir → circuit), else organic.
- **Card catalogue** — port of LauncherCatalogue + CatalogueCard; drawers A–Z
  plus "Most used" and one per provider group that has results; a sum is a
  card with the working shown.

Shared view chrome (his LauncherStage): darkened desktop, unseen search field
(each view shows the typed text its own way), style switch at top right,
key hints. Right-click on an app (any view) opens an actions menu.

### Faces

- New Atelier type `launcher-faces` (like `lockscreens`/`powermenus`):
  `launcher-faces/<id>/face.json` + `Face.qml` + `preview.webp`, bundled and
  user dirs, `<id>~<n>` installs resolved by the shared `PackageRegistry`.
- 17 faces ported, ids matching his theme names / our lock package ids where
  they exist; plus `plain` built in. Face fonts reuse the lock packages' bundled
  fonts by relative path (licence rules as before).
- Desktop theme part `launcher`: theme.json gains `"launcher": { "face": "<id>",
  "branchStyle": "circuit" }`; DesktopThemes overrides `search.face` while that
  part is on (layer rules as in project 2: never saved; "Set by HUD" chip).

### Settings and Atelier

- Settings → Modules (where the launcher's plugin switches live today): a
  "Launcher style" card with the four styles (previews), the face picker (when
  wheel), and the existing plugin switches unchanged.
- Atelier: a "Launcher faces" tab.

## Calls made by the designer (user may override)

- **Ctrl+Tab / clicking a style name saves `search.style`**, as in his shell:
  the launcher reopens in the style last switched to. "List is the default"
  is the starting value only.
- **`search.branchStyle`** setting as above; the desktop-theme `launcher` part
  overrides `search.face` and `search.branchStyle` (circuit for our three
  themes). The catalogue's card look is not a setting: it's the theme's surface.
- **Face contract:** a face package reads the wheel's state the way his faces
  read `dial` (centre, radius, turn, the app at the pointer, whether its name
  is shown); faces that use his theme singletons are reimplemented.
- **Plugins with no prefix** (shown once the query is long enough) and the
  calculator/actions providers appear as buds (trie) and drawers (catalogue)
  when they have results.
- The launcher opens on the same monitor it does today.

## Left to the builder

- File layout and names (core as a service vs module), exact IPC verbs.
- How the wheel lays out many result kinds at once (sorting/grouping on the rim).
- The exact launch-count ranking weight.
- Which of his per-theme catalogue looks (paper on newsprint) carry over (only
  our three themes exist; default to the theme's surface).
- How many faces per batch, and their order.

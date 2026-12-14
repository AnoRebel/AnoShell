# Launcher styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give AnoShell's launcher four styles (list, wheel, trie, card catalogue) over one shared core, port dhrruvsharma's 17 wheel faces as Atelier packages, and show every result kind in every style.

**Architecture:** A `Launcher` singleton owns the query, ranking, home list, provider/plugin results grouped by kind, launching and the style setting. `Search.qml` stays the list style's window and reads the core; a second overlay window (the stage) loads exactly one of wheel/trie/catalogue while open. Faces are packages (`launcher-faces/<id>/`) loaded one at a time by the wheel; a desktop-theme part `launcher` overrides the face and branch style.

**Tech Stack:** Quickshell (QML, Qt 6), Go (anod Atelier types), node for pure-JS tests, bash rig tests.

**Spec:** `docs/superpowers/specs/2026-12-14-launcher-styles-design.md` (approved 2026-12-14)

## Global Constraints

- Settings: `search.style` ("list" | "wheel" | "trie" | "catalogue", default "list"), `search.face` (face id, "" = plain), `search.branchStyle` ("auto" | "organic" | "circuit" | "chart" | "constellation", default "auto"), `search.launchCounts` (object app id → count). Existing `search.recentApps` (10) and `search.plugins.*` unchanged. Add all to `modules/common/Config.qml` and `anod/internal/config/schema.json`.
- Ctrl+Tab and clicking a style name save `search.style`.
- Right-click on an app in any style opens `AppActionsMenu` (Task 2). Every style opens on the monitor the list opens on today.
- The list style keeps its window, centred card, keys, plugin results and first-frame typing; it never darkens the desktop. Wheel/trie/catalogue use the darkened stage.
- Home list order: recents, then most-used (by launch count), then A–Z.
- Only the open style is loaded and it is dropped on close; only the chosen face loads. An open non-list style ≤ 25 MB over the list style (PSS median, as in the themes project); zero cost while closed. No continuous animation once a style's opening ends (the wheel may coast after a fling, then stop).
- Motion follows `Appearance` animation curves and `animations.speed`; animations off/reduce motion honoured.
- Face packages: bundled `launcher-faces/<id>/`, user `~/.config/anoshell/launcher-faces/<id>[~<n>]/`, manifest `face.json` (`name`, `description`, `credits`, optional `fonts`), entry `Face.qml`, `preview.webp`. Face ids: `hud`, `reel`, `neon`, `sonar`, `orrery`, `astrolabe`, `enso`, `shield`, `konark`, `rose`, `tsuba`, `circle`, `luopan`, `phone`, `valve`, `garden`, `sunburst`; `plain` is built in (not a package).
- Face contract: `Face.qml`'s root has `required property var dial`, reading `dial.cx`, `cy`, `radius`, `turn`, `count`, `current`, `app`, `nameShown`, `nameX`, `nameY`, `nameWidth`, `nameHeight`, `infoX`, `infoY`, `infoWidth`, `infoHeight`, `accent`, `track`, `light`, `monoFont`, `themeId` (active desktop theme id or "").
- Desktop-theme part `launcher` (Settings name "Launcher face"): `theme.json` `"launcher": { "face": "<id>", "branchStyle": "<style>" }` overrides `search.face` and `search.branchStyle`; HUD → `hud`, Mainframe → `reel`, Neon Noir → `neon`, all `circuit`. Never saved.
- Port his code (`~/.config/quickshell/dhrruvsharma/quickshell/modules/launcher`, GPL-3.0) with a credit header in every ported file and a README credits row; reimplement what depends on his `AppRegistry`, `LauncherStyle`, `ControlStyle`, `DesktopTheme`.
- Fonts: faces reuse `lockscreens/*/fonts` by relative path; licence rules as before; missing face fonts → `anos doctor` info row.
- Testing per `docs/testing.md`: rig shells only, `GSETTINGS_BACKEND=memory`, absolute scratch XDG dirs, nested compositors through `scripts/dev/lib-nested-ws.sh`, no `hyprctl eval`/keyword on the live session, kill only own PIDs by PID, no `sed -i` on QML. Previews under `TZ=UTC`, no personal data.
- Docs, README, screenshots and one short clip per style are part of the work.

## Review Focus

1. A launcher-plugin package's results must appear in all four styles — pin with a fixture plugin (no prefix and with prefix) in Task 1's core test and each view task's rig check.
2. The list style must stay interactive in its first frame and keep today's keys (↑↓, Enter, Esc, "fire"+Enter launches Firefox even with emoji trailing) — pin in Task 2.
3. A broken or missing face package (bad QML, deleted folder, id saved in config) falls back to `plain`, logs once, never a blank wheel — pin in Task 6.
4. Closing a style mid-animation and reopening in another (Ctrl+Tab then Esc fast) must leave no stage window or loaded view behind — pin in Task 3.
5. An app removed while it's in recents/launch counts (stale id) is skipped, not a blank row or crash — pin in Task 1.

---

### Task 1: Launcher core

**Files:**
- Create: `modules/launcher/rank.js` (`.pragma library`), `services/Launcher.qml`, `scripts/dev/test-launcher-rank.js`, `scripts/dev/test-launcher.sh`, `scripts/dev/fixtures/plugins/test-results/` (plugin returning fixed results, one with prefix `tr `, one without)
- Modify: `modules/common/Config.qml`, `anod/internal/config/schema.json`, `modules/search/Providers.qml` (expose `groups`)

**Interfaces:**
- `rank.js`: `matchApps(apps: Array, query: string, counts: Object, limit: int) -> Array` (today's filter and prefix-first sort, then launch count as tie-break before A–Z), `homeList(apps, recentIds, counts, limit) -> Array` (recents → most-used → A–Z, stale ids skipped), `bumpCount(counts, id) -> Object` (new object).
- `Providers.groups: Array<{ id: string, label: string, icon: string, prefix: string, results: Array }>` — one per provider/plugin that has results, in today's leading order; trailing groups flagged `trailing: true`. `results`/`trailing` stay as they are for the list.
- `Launcher` (singleton): `query: string`, `settledQuery: string` (150 ms debounce; `settle()` catches up at once), `apps: var` (ranked for `settledQuery`, or home when empty), `home: var`, `groups: var`, `providers: Providers`, `style: string`, `face: string`, `branchStyle: string` (resolved: theme override, then setting, "auto" → theme's or "organic"), `launch(app)`, `run(result) -> bool`, `appActions(app) -> Array<{ name, icon, run() }>` (desktop entry actions), `cycleStyle()`, `setStyle(id)`. IPC target `launcher`: `style(id: string)`, `status(): string` (JSON: open, style, query, counts of apps and groups). Existing `search` IPC unchanged.

- [ ] **Step 1:** Write `test-launcher-rank.js`: `matchApps` keeps prefix matches first; with counts `{b: 5}` "b" outranks "a" among equal prefix matches; `homeList(["gone","x"], ...)` skips "gone"; recents first, then counts descending, then A–Z; `bumpCount` doesn't mutate its input.
- [ ] **Step 2:** `node scripts/dev/test-launcher-rank.js` → FAIL (no file).
- [ ] **Step 3:** Implement `rank.js`; Search.qml's matching moves here verbatim plus the count term.
- [ ] **Step 4:** `node scripts/dev/test-launcher-rank.js` → PASS.
- [ ] **Step 5:** Write `test-launcher.sh` (rig): with the fixture plugin enabled, `qs ipc call launcher status` after setting query via a test IPC (`launcher query <text>` — add it, test-only use is fine) shows the fixture group for `tr x` and for a no-prefix query; `launch` of a fixture app writes `search.launchCounts`; `setStyle("wheel")` saves `search.style`.
- [ ] **Step 6:** Implement `services/Launcher.qml`, `Providers.groups`, config keys. Run the rig test → PASS.
- [ ] **Step 7:** Commit.

### Task 2: List style on the core

**Files:**
- Modify: `modules/search/Search.qml`
- Create: `modules/launcher/AppActionsMenu.qml`, `modules/launcher/StyleSwitch.qml` (port of LauncherStyleSwitch; used by the list and the stage)

**Interfaces:**
- Consumes: `Launcher.*` from Task 1. Search.qml keeps its `search` IPC and window; its `query`, `filteredApps`, `launch`, recents writing and Providers instance move to `Launcher` (Search binds its field to `Launcher.query`).
- Produces: `StyleSwitch { current: string; onPicked(id) }`, `AppActionsMenu { app: var; open(x, y) }`.

- [ ] **Step 1:** Extend `test-launcher.sh`: with `search.style = "list"`, opening via `search open` shows the list window (not the stage); typing the fixture app's prefix + Enter launches it (dry: fixture `.desktop` with `Exec=true` writing a marker file); Esc closes; `query` empty after close; right-click actions menu lists the fixture's `[Desktop Action]`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Rewire Search.qml to the core; home list from `Launcher.home` (still cached while closed); add the style switch at the card's top right and the right-click menu. When `Launcher.style !== "list"`, `search open/toggle` opens the stage (Task 3) instead.
- [ ] **Step 4:** Run → PASS. Compare first-frame interactivity and open time against main with `QSG_RENDER_TIMING` (as in `docs/testing.md`); no regression beyond noise.
- [ ] **Step 5:** Commit.

### Task 3: Stage and the wheel (plain face)

**Files:**
- Create: `modules/launcher/LauncherStage.qml` (overlay window: darkened desktop, hidden field, style switch, key hints, Loader for the open style), `modules/launcher/LauncherWheel.qml` (port of LauncherDial), `modules/launcher/WheelItem.qml` (port of DialApp, apps and results), `modules/launcher/PlainFace.qml`
- Modify: `shell.qml` (stage instance), `modules/search/Search.qml` (route to stage)

**Interfaces:**
- Stage: `required property string styleId`; loads `LauncherWheel`/`LauncherTrie`/`LauncherCatalogue` with `{ launcher: Launcher }`; Ctrl+Tab → `Launcher.cycleStyle()`; Esc clears query, then closes. Stage window exists only while open (LazyLoader / `active` bound to open).
- Wheel exposes the face contract properties (Global Constraints) and `faceSource: url` (Task 6 fills it; Task 3 uses PlainFace).
- Rim items: apps then result groups, each result marked with its group's icon; calculator answer at the pointer (Enter copies via `run`); glyph results drawn as glyphs; clipboard/files/windows as slips with a preview panel beside the pointer.

- [ ] **Step 1:** Extend `test-launcher.sh`: `launcher style wheel` + `search open` → stage window mapped, `status` shows style wheel; fixture group's result is on the rim (`status` lists rim kinds); `2+2` → pointer item is the calculator; Ctrl+Tab → style trie saved (view may be a placeholder until Task 4); Esc twice closes and no stage window/loaded view remains (Review Focus 4: Ctrl+Tab then Esc within 100 ms).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement. Credit headers.
- [ ] **Step 4:** Run → PASS. Rig screenshot; idle check: no frames rendered 2 s after opening ends (QSG_RENDER_TIMING).
- [ ] **Step 5:** Commit.

### Task 4: Trie

**Files:**
- Create: `modules/launcher/appTrie.js` (port of AppTrie.js, `.pragma library`), `modules/launcher/LauncherTrie.qml`, `modules/launcher/TrieNode.qml`, `scripts/dev/test-app-trie.js`

**Interfaces:**
- `appTrie.js`: `build(apps, groups) -> Node`, `walk(root, query) -> { node, path, ruledOut }`; a group's `prefix` (trimmed) is a branch from the root; a calculator result is a single leaf.
- Branch style from `Launcher.branchStyle` (organic/circuit/chart/constellation, all four drawn).

- [ ] **Step 1:** `test-app-trie.js`: apps filed under several roots as his are; "fi" walks to Firefox's branch and rules out others; `tr ` walks into the fixture group's branch; `2+2` yields one calculator leaf.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Port. **Step 4:** Run → PASS.
- [ ] **Step 5:** Rig: `launcher style trie`, open, type `tr x` → status shows the fixture branch; Backspace climbs; each branch style renders (screenshots, `search.branchStyle` set in turn).
- [ ] **Step 6:** Commit.

### Task 5: Card catalogue

**Files:**
- Create: `modules/launcher/LauncherCatalogue.qml`, `modules/launcher/CatalogueCard.qml`

**Interfaces:**
- Drawers: A–Z, "Most used" (top launch counts), one per result group with results; a calculator result is one card with the working shown. ←→/Tab between drawers, ↑↓ through cards, Enter launches/runs. Card look = the theme's surface (no setting).

- [ ] **Step 1:** Rig test: style catalogue, open, `tr x` → a drawer for the fixture group opens with its card; `2+2` → calculator card; Enter on an app drawer card launches the fixture app.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Port. **Step 4:** Run → PASS, screenshot.
- [ ] **Step 5:** Commit.

### Task 6: Face packages, theme part, Settings and Atelier

**Files:**
- Create: `services/LauncherFaces.qml` (`PackageRegistry { kind: "launcher-faces"; manifest: "face.json" }`), `scripts/dev/fixtures/launcher-faces/{test-face,broken-face}/`
- Modify: `anod/internal/atelier/{atelier.go,install.go,pack.go}` (+ tests: type `launcher-faces`, manifest `face.json`, `plain` built in like `default` lock), `services/DesktopThemes.qml` (part `launcher`), `desktop-themes/{hud,mainframe,neon-noir}/theme.json`, `modules/launcher/LauncherWheel.qml` (load the face; fall back to Plain), the Modules settings page ("Launcher style" card: four styles with previews, face picker when wheel, branch style when trie), the Atelier page ("Launcher faces" tab), `modules/settings/settings-index.json` (phrases: launcher style, wheel, app tree, card catalogue, launcher face)

**Interfaces:**
- `LauncherFaces.list`, `.selected` (`DesktopThemes.override("search.face") ?? Config search.face ?? ""`), `.current` (entry or null), `.select(id)`.

- [ ] **Step 1:** Go tests: `launcher-faces` listed, installed and packed like `powermenus`; `plain` not installable. Rig test: `search.face = "test-face"` → wheel loads it (status reports face); `broken-face` and a missing id → plain, one log line; HUD theme on → face `hud` reported and Settings shows "Set by HUD"; config unchanged after theme on→off. `test-settings-search.js`: add the five phrases.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** Run → PASS (`go test ./...`, node tests, rig).
- [ ] **Step 5:** Commit.

### Task 7: Faces batch 1

**Files:** `launcher-faces/{hud,reel,neon,sonar,orrery,astrolabe,enso,shield}/` (face.json, Face.qml, preview.webp, fonts by relative path)

- [ ] **Step 1:** Rig loop: each face loads, no QML warnings, idle after opening, preview taken under `TZ=UTC`.
- [ ] **Step 2:** Port the eight (reimplement theme-singleton bits against the contract). **Step 3:** Loop passes. **Step 4:** Commit.

### Task 8: Faces batch 2

**Files:** `launcher-faces/{konark,rose,tsuba,circle,luopan,phone,valve,garden,sunburst}/`

- [ ] Same steps as Task 7 for the nine.

### Task 9: Docs, demos, memory

**Files:**
- Create/modify: `docs/launcher.md` (styles, keys, faces, making a face, theme part), `README.md` (feature line, credits row, config table rows), `docs/configuration.md`, `docs/desktop-themes.md` (part `launcher`), `anod/cmd/anos/doctor.go` (face fonts info), `docs/images/launcher-{list,wheel,trie,catalogue}.webp`, `docs/images/launcher-{wheel,trie,catalogue}.webm`, `docs/images/settings-launcher-style.webp`, `docs/images/atelier-launcher-faces.webp`; retake `docs/images/launcher.webp` if the list changed visibly

- [ ] **Step 1:** Memory: rig PSS median (13 rounds) closed vs list open vs each style open; record in `docs/launcher.md`; over budget → fix or report.
- [ ] **Step 2:** Write docs; shots and clips in the rig (distinct, each showing its style with results).
- [ ] **Step 3:** Run all node tests, `go test ./...`, `test-launcher.sh`, `test-desktop-themes.sh`. Commit.

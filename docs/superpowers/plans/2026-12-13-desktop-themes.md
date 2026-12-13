# Desktop themes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port dhrruvsharma's HUD, Mainframe and Neon Noir desktop themes as AnoShell theme packages that restyle the whole desktop as a layer over the user's settings, on every supported compositor.

**Architecture:** A `DesktopThemes` singleton reads the saved theme choice (`desktopTheme.*`) and the active package's `theme.json`, and exposes a small override map. The few places that resolve the affected values (Appearance rounding and fonts, Looks, LockScreens/PowerMenus selection, ScreenFilters, the bar's dressing, piece dressing) consult it; nothing writes overrides. anod reads the same settings plus `theme.json` to write window styling into its managed file. Each theme is a package folder; only the active one loads.

**Tech Stack:** Quickshell (QML, Qt 6), GLSL (qsb shaders), Go (anod), bash rig tests.

**Spec:** `docs/superpowers/specs/2026-12-13-desktop-themes-design.md` (approved 2026-12-13)

## Global Constraints

- A theme never writes into the user's config. Switching a theme on and off leaves `config.json` byte-identical; a save made while a theme is on contains no theme value.
- Theme choice is saved settings: `desktopTheme.id` (string, "" = none), `desktopTheme.parts.<part>` (bool, default true) for parts `windows`, `bar`, `layer`, `clock`, `effect`, `colours`, `fonts`, `corners`, `lock`, `power`, `dressing`; `desktopTheme.screenEffect` ("subtle" | "strong" | "off", default "subtle").
- While a theme is on, the user's Look is paused (precedence: theme override > saved setting > default; Look skipped) and comes back unchanged when off.
- Bundled packages: repo `desktop-themes/<id>/`; user packages: `~/.config/anoshell/desktop-themes/<id>/` (`themes/` is taken by colour themes). Manifest `theme.json`. Ids: `hud`, `mainframe`, `neon-noir`.
- Port his values as written (`services/DesktopTheme.qml`, `modules/desktopwidgets/WidgetStyle.qml` in `~/.config/quickshell/dhrruvsharma/quickshell`). Credit dhrruvsharma (GPL-3.0) in every ported file; README credits row.
- Lock/power packages per theme: HUD → lock `arcade`, power `hud`; Mainframe → `terminal`/`terminal`; Neon Noir → `cyberpunk`/`neon`.
- Corners part sets every `appearance.radius.levels.*` level to his shape's value (0 for all three); Fonts part sets the bar and panel text fonts.
- Theme clock shows in the `clock` and `clock-faces` pieces only; Mainframe reuses `pieces/clock-faces/TerminalFace.qml`; an auto-placed theme clock is not draggable and offers "Keep this clock".
- Game stats on layers come from `game.profile` on appear and on game events, never from the live lease.
- Desktop layer idle once drawn: no animation timers or continuous shader time after the boot choreography. Budget with a theme on: ≤ 30 MB over no theme, no idle redraws.
- Fonts bundled only under redistributable licences, with licence files; reuse `lockscreens/*/fonts` by relative path; a font that can't be bundled falls back and the description says so.
- Tests never run `hyprctl eval`/keyword on the user's live session; nested Hyprland/niri rigs only. Test shells: `GSETTINGS_BACKEND=memory`, absolute scratch XDG dirs; kill only processes you started, by PID; no `sed -i` on QML.
- Every new binary dependency: README dependency row and an `anos doctor` entry.
- Previews in the rig under `TZ=UTC`, no personal data.

## Review Focus

1. A save while a theme is on (Settings change, piece drag, any `Config.setNestedValue`) must not persist a theme value — the most likely way the "layer" promise breaks. Pin with a rig test that changes an unrelated setting with HUD on and diffs the saved JSON.
2. Switching theme A → B directly (not via off) must not leave A's parts (window glow, shader, layer, fonts). Pin in Task 1 (shell parts) and Task 2 (managed file).
3. A theme package that fails to load (broken QML, missing `theme.json` field) must fall back to "no theme" for the broken part and log it, never a blank desktop or a stuck override. Pin with a broken fixture package in Task 1.
4. Palette change (new wallpaper) while a theme is on must recolour window glow/borders (anod rewrite) and the layer without a theme switch. Pin in Task 2 (Go) and Task 7.
5. The Settings process must show the same override state as the shell (it's a separate process). Pin: Task 1 test opens Settings with HUD on and checks the "Set by HUD" note on a corner control.

---

### Task 1: Theme service, package format and override layer

**Files:**
- Create: `services/DesktopThemes.qml`, `docs/desktop-themes.md` (format section only; finished in Task 10), `scripts/dev/test-desktop-themes.sh`, `scripts/dev/fixtures/desktop-themes/{test-theme,broken-theme}/`
- Modify: `modules/common/Config.qml` and `anod/internal/config/schema.json` (the `desktopTheme.*` keys), `modules/common/Appearance.qml` (rounding `_s`/`level()`/`forSurface()`, `font.forLevel()`/`family._pick()`), `services/Looks.qml` (`current` → base look while a theme is on), `services/LockScreens.qml` and `services/PowerMenus.qml` (`selected`), the Settings controls for corners and fonts (a "Set by <theme>" note)

**Interfaces:**
- Produces: `DesktopThemes.active: string` (id or ""), `DesktopThemes.current: var` (parsed `theme.json` or null), `DesktopThemes.partOn(part: string): bool`, `DesktopThemes.override(key: string): var` (undefined when not overridden), `DesktopThemes.overriddenBy(key: string): string` (theme name or ""), `DesktopThemes.registry: PackageRegistry` (kind `desktop-themes`, manifest `theme.json`), `DesktopThemes.packageDir: string`.
- `theme.json` fields (builder may add, not rename): `name`, `tagline`, `description`, `icon`, `lockscreen`, `powermenu`, `launcherFace` (reserved), `tone`, `overrides` (config key → value, grouped by part: `{ "corners": {...}, "fonts": {...}, "bar": {...} }`), `window` (Task 2), `screenEffect` (Task 3), `layer` (QML file name), `clock` (`{ "piece": "clock-faces", "face": "terminal" }` or own file), `dressing` (Task 6), `credits`.

- [ ] **Step 1:** Write `test-desktop-themes.sh` (rig per `docs/testing.md`): with `desktopTheme.id = "test-theme"` (fixture overriding `appearance.radius.levels.panels` to 0 and `lock.screen` to `simple`): `Appearance.rounding.windowRounding == 0`, `LockScreens.selected == "simple"`, `Looks.current` has no radiusScale ≠ 1 from the user's look; parts off restores each; config file hash identical before/after on→off; with the theme on, set `bar.height` via IPC and assert the saved file has the new height and **no** overridden key changed; switching `test-theme` → `""` → back; `broken-theme` logs an error and resolves as no theme.
- [ ] **Step 2:** Run it, expect FAIL (no service).
- [ ] **Step 3:** Implement the service and hooks. Overrides are read, never written; `Config.preview()` is not used.
- [ ] **Step 4:** Settings note: overridden corner/font controls show "Set by <name>" with a link to the theme's parts (Task 10 page; until then the Appearance page).
- [ ] **Step 5:** Run the test, expect PASS; run `test-lockscreens.sh simple`, `test-powermenu.sh` (dry run) to confirm selection still works.
- [ ] **Step 6:** Commit.

### Task 2: Window styling through anod

**Files:**
- Modify: `anod/internal/display/effects.go` (+ tests), `anod/cmd/anod/main.go` (Effects func reads `desktopTheme.*` and the theme's `theme.json` `window` block), the sway/mango/Umbriel managed-file writers if they exist (add where missing), `anod/cmd/anod/doctor.go` (theme row)
- Test: `anod/internal/display/effects_test.go`, `anod/cmd/anod/theme_test.go`

**Interfaces:**
- Consumes: `theme.json` `window`: `{ "rounding": 0, "glow": "primary"|"accent"|..., "glowAlpha": "70", "range": 22, "power": 2, "inactive": "00000066", "dim": 0.12, "border": { "active": ["accent","accent2"], "angle": 135, "inactive": "background", "inactiveAlpha": "cc" } }` (his `hypr` block, renamed); palette from anod's palette package; tone for `accent`/`accent2` (same transform as Task 7's QML `tone()` — port his `accentOf`/`accent2Of` once in Go, once in JS, with a shared test vector).
- Produces: `display.Effects.Theme *display.WindowTheme`.

- [ ] **Step 1:** Golden tests: HUD window block → expected Hyprland lines (shadow range/power/colour, inactive colour, rounding 0); Neon Noir → dim_inactive + dim_strength 0.12 + active border gradient 135deg + inactive border; niri → focused-window shadow rule + border gradient, no dim; sway → `client.focused` / `client.unfocused` colours; theme part `windows` off → no theme lines; theme id "" → none; palette change → new colours; unknown role → skipped, not crash.
- [ ] **Step 2:** Run `go test ./internal/display/ ./cmd/anod/`, expect FAIL.
- [ ] **Step 3:** Implement; resolve roles from the current palette; rewrite on palette change and on `desktopTheme.*` change; on start from settings.
- [ ] **Step 4:** Verify in nested Hyprland and nested niri rigs with a test anod and test config: managed file content and `hyprctl -i <nested>` / niri msg reading back the values. Record what sway/mango/Umbriel accept in `docs/compositors.md`.
- [ ] **Step 5:** `gofmt -l`, `go vet`, `go test ./...` clean; commit.

### Task 3: Screen effect

**Files:**
- Modify: `services/ScreenFilters.qml` (theme effect takes precedence while on; user filter restored after), create `services/screenFilters/` bake helper if needed
- Test: extend `test-desktop-themes.sh` (headless: assert the chosen path and baked uniform colours in the cache file; nested Hyprland: shader applied and removed)

**Interfaces:**
- Consumes: `theme.json` `screenEffect`: `{ "template": "screen.frag.in", "subtle": "<desc>", "strong": "<desc>" }`; `desktopTheme.screenEffect`.
- Produces: `ScreenFilters.themeEffectActive: bool`.

- [ ] **Step 1:** Test: HUD on, effect subtle → backend `setScreenShader` called with the baked file whose colour defines match the palette; strong → the strong variant; off/part off → user's `screenFilter.mode` restored; unsupported compositor → part reported unavailable, nothing applied.
- [ ] **Step 2:** FAIL. **Step 3:** Implement (bake like his `_apply()`: template + current colours → `~/.cache/anoshell/desktop-theme.frag`). **Step 4:** PASS + nested Hyprland check. **Step 5:** Commit.

### Task 4: Bar dressing

**Files:**
- Modify: `modules/bar/` (module backgrounds/tags), `modules/bar/modules/WorkspacesModule.qml` (pip shapes), Config/schema `bar.dressing`
- Test: `scripts/dev/test-bar-layout.js` or a new `test-bar-dressing.js` for the geometry helpers; rig screenshot check

**Interfaces:**
- Produces: `bar.dressing` ("" | `chamfer` | `boxed` | `neon`), resolved through `DesktopThemes.override("bar.dressing") ?? saved`. Pips: chamfer → diamonds, boxed → squares, neon → cut-corner bars.

- [ ] **Step 1:** Test the shape helper (chamfer/cut corner paths for given w/h/cut) and the pip mapping.
- [ ] **Step 2:** FAIL. **Step 3:** Implement for every bar style (pill, classic, connected frame); hairline border colour/alpha from the theme. **Step 4:** PASS; rig screenshots of each dressing on top and left bars, pill and classic. **Step 5:** Commit.

### Task 5: Desktop layer host and theme clock

**Files:**
- Modify: `modules/background/ShellBackground.qml` (a Loader for the active theme's layer above the wallpaper, below windows, every screen), `pieces/clock/Clock.qml`, `pieces/clock-faces/ClockFaces.qml` (theme face while the theme's clock part is on), `services/Pieces.qml` (override-layer placement for an auto clock; "Keep this clock" adds a real piece)
- Test: extend `test-desktop-themes.sh`

**Interfaces:**
- Consumes: `theme.json` `layer`, `clock`.
- Produces for layer QML: `boot: real (0..1)`, `now: date (minute)`, `pxScale: real`, `still: bool`, `accent`, `accent2`, `player: var` (from `game.profile`: name, level, rank, xp; null when anod/game unavailable).

- [ ] **Step 1:** Test: theme on → layer loaded on each screen, `boot` reaches 1 then no running animations (check `running` of the layer's animations and a frame-count probe over 5 s idle: 0 redraws); off → unloaded; `game` lease count stays 0 with the layer shown; clock piece shows the theme face; no clock piece → auto clock visible, not draggable, "Keep this clock" adds `clock-faces` to `pieces.screens`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement with a fixture layer. **Step 4:** PASS. **Step 5:** Commit.

### Task 6: Widget dressing

**Files:**
- Modify: `pieces/clock`, `pieces/media`, `pieces/system`, `pieces/lyrics` and the shared piece frame (`modules/pieces/PieceHost.qml`): read a `dressing` object (frame, bar, art, fonts, label case/spacing/role, labels)
- Test: extend `test-desktop-themes.sh` (dressing values reach the pieces; off → none)

**Interfaces:**
- Consumes: `theme.json` `dressing` (his `WidgetStyle` entry for the theme, plus the music/musicIdle/etc. labels).
- Produces: `PieceHost.dressing: var` (null when off).

- [ ] Steps 1–5 as above (test, FAIL, implement chamfer/console/neon frames and segment/ascii/neon bars, PASS with rig screenshots, commit).

### Task 7: HUD package

**Files:**
- Create: `desktop-themes/hud/{theme.json, HudLayer.qml, HudClock face or reuse, screen.frag.in, preview.webp, fonts/ + licences, qmldir}`
- Modify: `services/DesktopThemes.qml` only if a shared tone helper is needed (`tone(id, palette) → {accent, accent2}` in JS, mirrored from Task 2)

**Interfaces:**
- Consumes everything above.

- [ ] **Step 1:** Add `hud` to `test-desktop-themes.sh` package pass: loads without warnings, all parts resolve, layer idle after boot, preview present, fonts load (Orbitron, JetBrains Mono via relative path) or fallback noted.
- [ ] **Step 2:** FAIL. **Step 3:** Port his `HudLayer.qml`, `HudClock.qml`, `hud_screen.frag.in`, the HUD widget style; player readout from `player`. **Step 4:** PASS; preview under `TZ=UTC`; frame times logged. **Step 5:** Commit.

### Task 8: Mainframe package

Same shape as Task 7 for `desktop-themes/mainframe/` (his `terminal`): `TerminalLayer.qml`, clock via `clock-faces` `terminal` face (no copy), `terminal_screen.frag.in`, Iosevka from `lockscreens/terminal/fonts` by relative path.

- [ ] Steps 1–5 as Task 7.

### Task 9: Neon Noir package

Same shape for `desktop-themes/neon-noir/` (his `cyberpunk`): `NeonLayer.qml` + `desktop_neon.frag` (drawn once, no running time), `NeonClock.qml` (glitch only during boot and on the minute, not continuously), `cyberpunk_screen.frag.in`, tone `neon`. Fonts: Fragile Bombers, KogniGear, Rubik — check licences first; fallback noted in the description where not redistributable.

- [ ] Steps 1–5 as Task 7, plus a tone test vector (same input palette → same accents in Go and JS).

### Task 10: Picker, parts page, docs

**Files:**
- Modify: Atelier (a Desktop themes section with previews and on/off), Settings → Appearance (a "Desktop theme" card: theme, each part's switch with "not available on <compositor>" where it applies, screen effect strength), `docs/desktop-themes.md`, `docs/compositors.md`, README (feature line, dependency rows, credits), `anos doctor` (missing theme fonts → info), settings search phrases ("desktop theme", "HUD", "neon", "terminal look")
- Test: `test-settings-search.js` cases; `test-desktop-themes.sh` picker IPC

- [ ] **Step 1:** Tests: search "neon theme" → the card; picker selects/deselects; Settings process shows the same parts state.
- [ ] **Step 2:** FAIL. **Step 3:** Implement; write docs (what each part does per compositor, how to make a theme package, testing notes into `docs/testing.md`). **Step 4:** PASS; docs-site build. **Step 5:** Commit. Note in the final report the Broadsheet go/no-go input: measured cost of the three themes (lines, fonts KB, memory).

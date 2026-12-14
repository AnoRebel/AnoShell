# Remaining Ports Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Finish the dhrruvsharma port: sidebars from either edge, movable sidebar panels, in-place bar/pill rearranging, workspace disc, screenshot editor, 11 clock faces + Quote piece, Style Book, Broadsheet theme; resizable sidebars, panels, bar module widths and disc.

**Architecture:** QML features on existing AnoShell services (Config, CompositorService, PanelRegistry/ConnectedSurfaceLease, Revolver corner plumbing, BarEdit.js, Screenshot service, pieces/clock-faces, Settings registry). A shared pure-JS panel model (`modules/common/panelModel.js`) with node tests. anod only for the Quote fetch.

**Tech Stack:** QML/Quickshell 0.3.2, Go (anod), node tests, the sway rig.

**Spec:** `docs/superpowers/specs/2026-12-15-remaining-ports-design.md` (+ `2026-12-14-sidebar-side-design.md`)

## Global Constraints

- Config keys: `sidebar.leftSide` = "left", `sidebar.rightSide` = "right" (left|right); `sidebar.panels` = `{left:{tabs:[{name,icon,panels:[]}],active:0}, right:{…}, shelf:[], known:[]}`; panel ids `ai notifications media translator systemButtons quickSliders quickToggles networkDetail calendar systemInfo screenTime pomodoro todo`; `workspaceDisc.*` (`enable` false, `corner` topLeft|topRight|bottomLeft|bottomRight, `skin` cog|waterwheel|gris, `expressive`, `workSpaceAmount` 3–10, `minWorkSpaceAmount`, `discRadius` 36–96, `peekOffset`, `visibility` always|auto, `hideAfter`, `revealOnSwitch`, `revealOnHover`, `openOnSwitch`); `screenshot.editor` = "builtin" (builtin|satty|swappy); `settings.style` = "pages" (pages|book). Every key in `Config.qml`, `anod/internal/config/schema.json`, settings index, Ctrl+K `configKeys`.
- Sizes: `sidebar.leftWidth`/`sidebar.rightWidth` 320–640 (default today's `Appearance.sizes.sidebarWidth`), `sidebar.panels.panelSizes {id: px}` clamped to each panel's min/max; width classes compact < 380, regular, wide > 520; resizing never re-creates panel content and keeps 60 fps in the rig's frame timing.
- Desktop-theme layer contract gains read-only `wallpaper` (current wallpaper path for that screen).
- IPC: `sidebarLeft arrange`, `sidebarRight arrange`; `screenshot edit <path|last>`; `settings book [chapter]`. Existing targets unchanged.
- Nothing loads until used (Loaders/LazyLoader; WarmKeeper for sidebars); 0 frames when idle; Appearance motion; reduced motion honoured; connected-frame aware.
- Ported files carry a GPL-3.0 credit header naming dhrruvsharma; README credits row updated.
- Every binary needed: README dependency row + `anos doctor` entry. Plain-language docs; screenshots/clips under TZ=UTC with fixture data, distinct per feature.
- Standing test rules (docs/testing.md): rig shells only, `GSETTINGS_BACKEND=memory`, absolute scratch XDG dirs, kill own PIDs only (never `pkill -f`/`pgrep -f qs`), no `sed -i` on QML, never `hyprctl eval/keyword` on the live session, nested compositors only via `scripts/dev/lib-nested-ws.sh`, no ydotool (use the rig's seat pointer, `scripts/dev/fixtures/rig-pointer.c`), never touch the user's real `~/.config/anoshell`.

## Review Focus

1. Migration of an existing user's sidebars (custom `enabledWidgets`, notifications off on the right) → nothing lost, each panel once, logged once.
2. A drag released outside any target / over a popout / with the sidebar closing → no write, nothing moved, no stuck ghost.
3. Both sidebars on the same edge → never overlap; "Move to the other sidebar" works without dragging.
4. Workspace disc in a corner already used by the Revolver or a hot corner → refused with a note, never two overlays fighting.
5. Screenshot editor closed with unsaved marks, or the file deleted underneath it → asks / says so; never writes a half-rendered file over the original.

---

### Task 1: Sidebar side

**Files:** `modules/sidebarLeft/SidebarLeft.qml`, `modules/sidebarRight/SidebarRight.qml`, new `modules/common/SidebarEdge.js` (edge maths), `Config.qml`, `schema.json`, Sidebars settings card, `settings-index.json`, `docs/configuration.md`, README config row; rig `scripts/dev/test-sidebars.sh`.

- [ ] **Step 1:** Rig tests (floating + connected): each sidebar on each edge opens at the right x, slides from its own edge, frame join on that edge; same edge → opening one closes the other; change while open → reopens on the new edge; IPC toggles unchanged; search "sidebar side" resolves.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 2: Panel model + migration

**Files:** new `modules/common/panelModel.js` (`tidy(model, allIds)`, `movePanel(model,id,side,tab,at)`, `newTab(model,id,side,at)`, `leaveOut(model,id)`, `moveTab`, `renameTab`, `setTabIcon`, `removeTab`, `migrate(enabledWidgets, features) → model`), `scripts/dev/test-panel-model.js`; `Config.qml`/schema (`sidebar.panels`, old keys still parse).

- [ ] **Step 1:** Node tests: tidy (dupes, unknown ids, empty tabs, unknown-new → shelf via `known`); every mutation keeps each panel once; migration cases from Review Focus 1 (defaults; custom order; notifications/media off on the right; screenTime/pomodoro/todo enabled).
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 3: Sidebars render panels; edit mode

**Files:** `modules/sidebarLeft/SidebarLeftContent.qml`, `modules/sidebarRight/SidebarRightContent.qml` → both use new `modules/sidebars/PanelHost.qml` (tabs + scrolling column of panel Loaders by id), `modules/sidebars/PanelRegistry.js` (id → component, name, icon), `modules/sidebars/ArrangeOverlay.qml` (handles, ✕, tab strip editing, + new tab, shelf drawer, ghost drag), Sidebars settings list editor; `qs ipc call sidebarLeft|sidebarRight arrange`.

- Also: resizing per spec "Resizing" — sidebar width handle at the inner edge in edit mode; per-panel bottom handle within registry min/max; width-class layouts for quickToggles/media/notifications/systemInfo.
- [ ] **Step 1:** Rig tests: default model renders like today (right column order, left AI/Translator tabs); only the active tab's panels are instantiated; edit mode via pencil and IPC opens both sidebars; drag a panel within a tab, to another tab, to the other sidebar, to "+ new tab", to the shelf and back (rig seat pointer); drop outside → nothing changes (Review Focus 2); same-edge → "Move to the other sidebar" menu (Review Focus 3); one config write per drop; Esc/Done exits; idle 0 frames after.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 4: Bar and pill in-place drag

**Files:** `modules/bar/BarContent.qml` (+ new `modules/bar/BarDrag.qml` overlay: 8 px threshold, ghost via grabToImage, caret, drop resolve), uses `BarEdit.moveModule/addGroup`; `scripts/dev/test-bar-drag.sh` (or extend an existing bar rig).

- [ ] **Step 1:** Rig tests on full, islands (pill) and a vertical bar: drag module into another group at a caret; into a gap → new group; drag a group to reorder; click without moving still activates the module; drop off the bar / with a popout open → nothing (Review Focus 2); one write per drop; modules with a width option resize by handle in edit mode within their limits.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 5: Workspace disc

**Files:** new `modules/workspaceDisc/{WorkspaceDisc.qml,WorkspaceDiscWindow.qml,DiscWindowsPopup.qml,skins/{Cog,Waterwheel,Gris}.qml}`, `services/WorkspaceDisc.qml` (thin, Config-backed), shell wiring via PanelGate; Settings card; ported from his `modules/workspacedisc` + `services/WorkspaceDiscService.qml`.

- [ ] **Step 1:** Rig tests: off by default (nothing created); on → sliver in the corner; hover opens; ring turns to the active workspace; click chamber switches (rig compositor); occupied chamber hover shows a window list; drag to another corner saves `corner`; auto-hide/reveal; rim drag resizes `discRadius` within 36–96; corner used by Revolver/hot corner → refused with a note (Review Focus 4); input mask only over the disc; 0 frames idle.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 6: Screenshot editor

**Files:** new `modules/screenshot/editor/{Editor.qml,Sheet.qml,Mark.qml,ToolButton.qml}` (from his EditorView/Sheet/Mark/ToolButton), `services/Screenshot.qml` (`edit(path)`, IPC `edit`), `modules/screenshot/ScreenshotPreview.qml` (Edit → editor per `screenshot.editor`); Settings row.

- [ ] **Step 1:** Rig tests with a fixture PNG: each tool adds a mark; undo/redo; crop applies; save writes a new file with marks (pixel check at a mark), original replaced only after a complete write (write to temp, then rename) (Review Focus 5); copy puts PNG on the clipboard; close with unsaved → prompt; file deleted underneath → message; `screenshot.editor = satty` still launches satty (fake binary on PATH).
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 7: Clock faces + Quote piece

**Files:** `pieces/clock-faces/{Abyss,Deco,Devaloka,Gothic,Grimoire,Observatory,Sekiro,Siege,Wabi,Wasteland,Xianxia}Face.qml` + manifest `options`; `pieces/quote/` + anod `quote.next` (HTTP fetch, cache in `$XDG_CACHE_HOME/anoshell/quote.json`, 10-min minimum interval).

- [ ] **Step 1:** Rig: each face renders with no warnings, timers only per minute/second as drawn, previews taken; Quote piece shows cached text offline; Go test for `quote.next` with httptest (rate limit, offline).
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 8: Style Book

**Files:** new `modules/settings/book/{Book.qml,Cover.qml,Spread.qml,Leaf.qml,PageTurn.qml,Riffle.qml,Contents.qml,BookStyle.qml}` + one `Spread*.qml` per chapter (spec §7), reusing existing Settings controls and previews; `settings.style` switch on the Home page and Appearance; IPC `settings book [chapter]`; Ctrl+K in book mode turns to the page.

- [ ] **Step 1:** Rig tests: `settings.style=book` opens the book; keys turn pages, Home → contents, 1–9/0 chapters, Esc closes; a control on a right page writes the same config key as its Settings page; at most two spreads instantiated; book style follows HUD/Mainframe/Neon Noir; Ctrl+K "bar height" turns to the bar chapter; switching back to pages works.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 9: Broadsheet desktop theme

**Files:** `desktop-themes/broadsheet/{theme.json,Layer.qml,Clock.qml}`, `shaders/desktop_press.frag` (+ qsb via the repo's shader build), optional `shaders/newspaper_screen.frag`, `services/desktopThemes/tone.js` (`print`), `services/desktopThemes/barDressing.js` (`print` kind), the layer host (pass `wallpaper`), piece dressing "clipping", `docs/desktop-themes.md`; ported from his BroadsheetLayer/BroadsheetClock/desktop_press/DesktopTheme entry.

- [ ] **Step 1:** Rig tests like the other themes (test-desktop-themes.sh): on/off leaves config unchanged; each part's switch; layer gets `wallpaper` and draws (pixel check), 0 frames idle; clock renders; lock/power links resolve to newspaper/broadsheet; memory within the theme budget.
- [ ] **Step 2:** RED → implement → GREEN. **Step 3:** Commit.

### Task 10: Docs, doctor, demos

**Files:** `docs/sidebars.md` (new or extend), `docs/configuration.md`, `docs/screenshots.md`/existing screenshot doc, `docs/pieces.md`, `docs/settings.md` (book), README rows + credits; `docs/images/*` (sidebar edit mode, bar drag clip, disc, editor, new faces sheet, quote piece, book cover + a spread, Broadsheet desktop, a resize clip).

- [ ] **Step 1:** Write docs; take distinct shots/clips in the rig; doctor entries if any new binary is used. Memory/idle check: each feature off → nothing created; on and idle → 0 frames.
- [ ] **Step 2:** All tests (node, `go test ./...`, all rigs). Commit.

# Remaining dhrruvsharma ports — design

Date: 2026-12-15. Source: dhrruvsharma's shell (GPL-3.0), `~/.config/quickshell/dhrruvsharma/quickshell`. The user asked (2026-12-15) to "implement the rest of the stuff we missed", plus movable sidebar panels ("move them freely") and each sidebar opening from either edge, and to see the progress when done. Earlier decisions: port and enhance the workspace disc, screenshot editor, some widgets as pieces, the Style Book as an alternative way into Settings, and drag-rearranging of the bar and pill content. Broadsheet: the user decided (2026-12-15) to port it too — §8.

Calls below are mine unless marked as the user's. Every part follows AnoShell rules: low memory (nothing loaded until used), no continuous animation when idle, Appearance motion, connected-frame aware, README dependency row and `anos doctor` entry where a binary is needed, plain-language docs, GPL credit headers on ported files.

## 1. Sidebar side (user's request)

Each sidebar opens from the left or right edge: `sidebar.leftSide` (default `left`), `sidebar.rightSide` (default `right`). Position, slide direction, connected-frame edge and insets follow the setting; IPC targets and namespaces stay `sidebarLeft`/`sidebarRight`. Both on one edge allowed: opening one closes the other on that monitor. Changing it while open reopens on the new edge. User-facing names follow the content: "AI & notifications sidebar", "Controls sidebar". (Full short design: `2026-12-14-sidebar-side-design.md`.)

## 2. Movable panels (user's choice: "move them freely", his edge-line model)

**Panels:** every sidebar section becomes a panel with an id: `ai`, `notifications`, `media`, `translator`, `systemButtons`, `quickSliders`, `quickToggles`, `networkDetail`, `calendar`, `systemInfo`, `screenTime`, `pomodoro`, `todo`. Notifications exists once (today it's in both sidebars).

**Model** (`sidebar.panels`): `{ left: { tabs: [{name, icon, panels: [ids]}], active }, right: {…}, shelf: [ids], known: [ids] }`. A sidebar is a set of tabs; a tab stacks its panels in a scrolling column; the tab strip is hidden when a sidebar has one tab. A panel appears at most once; unknown ids dropped; empty tabs removed; a panel in no tab sits on the shelf; panels not in `known` (new in a later version) are added to the shelf, not silently placed. No five-panel cap (ours scroll; his cap came from an edge layout). `tidy()` and `movePanel/newTab/leaveOut/moveTab/renameTab` follow his EdgeLine model.

**Defaults (close to today):** today notifications and media appear in both sidebars; with one instance each, the defaults keep the controls sidebar's column exactly as today (its `enabledWidgets` order, including notifications and media, then screenTime/pomodoro/todo when enabled) and the AI & notifications sidebar keeps the AI and Translator tabs. Migration from `enabledWidgets`: listed widgets in today's order become the right tab, unlisted ones go to the shelf; if the user had turned notifications or media off on the right, they go to the left instead (a "Notifications" tab, as today). Runs once, logged. My call; the user can drag either back in edit mode.

**Edit mode:** a pencil button in each sidebar's header (and `qs ipc call sidebarLeft arrange` / `sidebarRight arrange`). In edit mode: panels show a drag handle and a ✕ (to shelf); the tab strip shows tabs with rename/icon/remove and a "+ new tab" drop target; a shelf drawer at the bottom lists hidden panels; the other sidebar opens too so panels can be dragged between them. If both sidebars are on the same edge, dragging between them isn't possible on screen, so each panel's menu offers "Move to the other sidebar". Done/Esc ends edit mode; auto-close-on-leave is suppressed while editing. Writes once per drop.

**Settings → Sidebars** gets the same model as a list editor (menus, no drag needed) for keyboard users.

**Loading:** only the active tab's panels load while its sidebar is open (WarmKeeper rules unchanged).

## 3. Bar and pill: drag content in place

AnoShell's bar already has groups (`bars[i].groups`, `BarEdit.moveModule/addGroup`), and the pill form is the bar in `islands`/pill style, so "bar and pill content" are both bar groups. Today they're rearranged only in the Settings preview.

**In place (his TopBar model):** any module on the bar starts a drag after 8 px of movement (a plain click still works); a ghost follows the pointer; dropping onto a group merges into it at the caret, dropping into a gap between groups makes a new group there; a whole group drags by its edge/handle to reorder. A drop off the bar cancels. Right-click group menu keeps Detach/Attach/Customize. Drag is disabled while a popout is open. Writes `bars.i.groups` once per drop. Same on every bar form and edge; vertical bars drag vertically.

## 4. Workspace disc

A revolver-cylinder of workspaces peeking from a screen corner (his WorkspaceDisc + one skin, "Cog"; Waterwheel and Gris as options). Hover the corner → it opens; the ring turns so the active workspace faces the corner; click a chamber → go there; hover an occupied chamber → its windows (live thumbnails on Hyprland, a list elsewhere); drag the disc to another corner. Auto-hide after `hideAfter` s, reveal on switch/hover; expressive mode sizes the ring to live workspaces. Built on AnoShell's Revolver corner plumbing and `CompositorService`; config `workspaceDisc.*` in AnoShell's config (not his separate file); off by default; corner conflicts with the Revolver or hot corners are refused with a note in Settings. Input mask limited to the disc.

## 5. Screenshot editor

His editor (pen, highlighter, line, arrow, box, ellipse, text, numbered counters, pixelate, crop; fill; three sizes; ink; undo/redo; copy; save with name/folder; unsaved-changes prompt; same keys) as AnoShell's built-in editor: the preview's Edit button and `anos`/IPC `screenshot edit <path|last>` open it; satty/swappy stay as a fallback setting (`screenshot.editor` = `builtin|satty|swappy`). Surfaces use AnoShell's SurfaceMaterial. Files go through AnoShell's existing screenshot dir and temp dir; delete uses trash when available.

## 6. Widgets as pieces

- 11 themed clocks as extra faces of the existing Clock faces piece (`pieces/clock-faces`): Abyss, Deco, Devaloka, Gothic, Grimoire, Observatory, Sekiro, Siege, Wabi, Wasteland, Xianxia. They update per minute (seconds only where the face shows them).
- A Quote piece (his "Dad joke"): fetches a joke every 10 min and on click, through anod (no curl in QML), cached, off-line shows the last one. Network use stated in its description.

## 7. Style Book (an alternative Settings style)

`settings.style` = `pages` (today, default) | `book`. The book: his mechanics (cover, spreads, page turn, riffle, thumb-index tabs, ribbon to contents; ←/→/PgUp/PgDn turn, Home contents, 1–9/0 chapters, Esc closes) with AnoShell's content. Chapters map to AnoShell's settings areas: How things open (animations, connected mode), The bar (and pill), The workspace disc, Windows & corners, Theme & colour, The desktop (pieces, wallpaper, desktop theme), Notices (notifications, OSD), The sidebars (incl. panels), The launcher, The player (game layer). Each spread: left plate = an existing live preview (Bar/AnoSpot preview, theme previews, lock preview) or a simple figure; right page = the same controls as the Settings page, bound through `Config.setNestedValue`. The book's look follows the desktop theme when one is on (HUD → instruction manual, Mainframe → man page, Neon Noir → neon zine), otherwise a neutral paper. Built lazily (two spreads at most). Search (Ctrl+K) works in book mode and turns to the matching page.

## Resizing (user, 2026-12-15: "rearrangeable components should be resizable too, within limits, and remain responsive")

- **Sidebars:** each sidebar's width is draggable at its inner edge in edit mode, 320–640 px (`sidebar.leftWidth`, `sidebar.rightWidth`; default today's width). Panels lay out by width classes (compact < 380, regular, wide > 520): e.g. quick toggles go 3/4/5 per row, media switches to a horizontal layout when wide.
- **Panels:** in edit mode each panel has a bottom-edge handle to set its height within its own min/max (from the panel registry: e.g. notifications 120–800, calendar fixed rows 1–6, systemInfo compact/full, AI ≥ 240); `fill` panels share leftover space. Stored as `panelSizes: {id: px}`; a stored size outside the limits is clamped on load.
- **Bar groups:** groups size to their modules (no free resize); modules with a width option (e.g. active window title, media) get a drag handle in edit mode within their existing min/max settings.
- **Workspace disc:** `discRadius` 36–96 by dragging the disc's rim in edit (arrange) mode; chamber size follows.
- **Pieces** already resize on the grid; unchanged.
- Responsiveness: every resizable thing re-lays-out live while dragging without dropping frames (no re-creation of panel content on resize; layouts bind to width/height classes).

## 8. Broadsheet desktop theme (user, 2026-12-15)

A fourth desktop theme package `desktop-themes/broadsheet/` alongside HUD/Mainframe/Neon Noir, linking the already-ported `newspaper` lock screen and `broadsheet` power menu: tone `print` (added to tone.js), bar dressing kind `print` (ruled above/below, heavy+thin; added to barDressing.js), Old Standard TT (already bundled with the newspaper lock screen), window rules (rounding 0, hard offset shadow, inactive-border colours), the front-page clock (BroadsheetClock: edition, dateline, year progress), and the desktop layer (halftone print of the wallpaper, fold across the middle, bottom-right clipping with name, level and circulation from `player`). Layer-contract addition: layers get a read-only `wallpaper` property (path of the current wallpaper for that screen) so the halftone shader can sample it; documented in docs/desktop-themes.md; existing themes ignore it. Optional `newspaper` screen effect. Piece dressing "clipping" frame for the clock/media/system/lyrics pieces.

## Order

1 → 2 → 3 (sidebars and bar first: the AI sidebar work builds on panels), then 4, 5, 6, 7, then docs/demos. The AI sidebar plan follows this plan.

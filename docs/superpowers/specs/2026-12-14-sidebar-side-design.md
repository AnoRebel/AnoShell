# Sidebar side: choose the edge each sidebar opens from — short design

Date: 2026-12-14. Small change; built as Task 0 of the AI sidebar plan.

**What and why (user's words):** an option to choose whether each sidebar
opens from the left or the right edge, for each of the two sidebars.

**Today:** the "left sidebar" (AI chat, notifications, translator) is fixed
to the left edge and the "right sidebar" (quick controls, media, calendar,
system info) to the right; each computes its x, slide-in and connected-frame
edge (`ConnectedSurfaceLease` `edge`) from its fixed side.

**Approaches:** (1, picked) one setting per sidebar, `sidebar.leftSide` and
`sidebar.rightSide` ∈ `left|right` (defaults `left`, `right`), read by each
sidebar for its position, slide direction, frame edge and insets; ids, IPC
targets (`sidebarLeft`/`sidebarRight`) and layer namespaces stay, so no
keybind or compositor config changes. (2) Swap the sidebars' contents
instead — rejected: binds and docs naming "left/right sidebar" would then
open the wrong content. (3) A single "swap sidebars" switch — rejected: the
user asked for each sidebar separately.

**Design (my calls):**
- Settings → Sidebars: "AI & notifications sidebar opens from: Left / Right"
  and "Controls sidebar opens from: Left / Right". User-facing names follow
  the content, not the old left/right ids.
- A sidebar slides in from, and shapes its connected-frame join with, the
  edge it's on (animation starts at the surface's own edge).
- Both on the same edge is allowed; opening one closes the other on that
  monitor, so they never overlap.
- Insets (bar, pill, panels on that edge) and the "beside the pill" logic
  follow the chosen edge.
- Changing the setting while a sidebar is open closes it and reopens it on
  the new edge.
- Docs: configuration table rows; plain-word search "sidebar side",
  "sidebar on the right".

**Left to the builder:** where the shared edge maths lives (a small helper
both sidebars use), how the swap is animated.

# Sidebars

AnoShell has two sidebars: the **AI & notifications** sidebar (IPC
`sidebarLeft`, Super+B) and the **controls** sidebar (IPC `sidebarRight`,
Super+N). Both can open from either screen edge, and what each one shows is
yours to arrange.

![The controls sidebar](images/sidebar-right.webp)

## Which side

Settings → Sidebars → **Sidebar Side** picks the edge each one opens from:
`sidebar.leftSide` (default `left`) and `sidebar.rightSide` (default `right`),
each `left` or `right`. A sidebar slides in from, and joins the connected
frame on, its own edge. With both on the same edge, opening one closes the
other. Changing the side while one is open closes it and reopens it on the new
edge. Keybinds and IPC names stay the same whichever side they are on.

## Edit mode: move panels around

Each sidebar is a set of **tabs**, each tab a scrolling column of **panels**
(AI chat, Translator, Notifications, Media, Quick toggles, Calendar, System
info, To-do and so on). Panels you don't want wait on a **shelf**. The AI chat
panel has [a page of its own](ai.md).

Press the pencil at the top of a sidebar (or run
`qs -c ano ipc call sidebarLeft arrange`, `sidebarRight arrange`): both
sidebars open and show handles.

![Sidebars in edit mode](images/sidebar-edit.webp)

- **Drag a panel by its grip** to another place in the tab, onto another tab,
  into the other sidebar, onto **+ New tab**, or onto the shelf. Drag a chip
  off the shelf the same way, or click it to add it to this sidebar.
- The panel's **⋮ menu** does the same without dragging: Move to a tab, In a
  new tab, Move to the other sidebar (the way to cross over when both open from
  the same edge), To the shelf, Natural height.
- Tabs can be renamed, given an icon, reordered and removed in the active
  tab's edit row. A tab never stays empty.
- Letting go off the sidebars changes nothing. Each drop is one change to
  `sidebar.panels` in your config (so one undo).
- **Done**, the pencil again, or Esc ends edit mode. Closing both sidebars
  ends it too.

Settings → Sidebars → **Sidebar Panels** is the same arrangement as a list
(tabs, order, "Move to…" menus, the shelf).

Screen time, Pomodoro, To-do and Notepad are in the controls tab from the start but show only
while their feature is on (Settings → Sidebars → Productivity); turning one on brings its panel
out of the shelf if an earlier layout had put it there. In edit mode a panel that is off shows as
a placeholder you can move or shelve.

Defaults reproduce the layout from before the panels were movable: the
controls on the right, AI and Translator on the left. The first start builds
`sidebar.panels` from the old `sidebar.right.enabledWidgets` once.

## Resizing

In edit mode:

- **Width.** Drag a sidebar's inner edge: 320–640 px
  (`sidebar.leftWidth`, `sidebar.rightWidth`, default 460). On a screen too
  narrow for both, they are capped so they never overlap; the stored value is
  kept.
- **Height.** Drag the bottom edge of a panel, within its limits
  (`sidebar.panelSizes`, by panel id; a stored value outside the limits is
  clamped when shown):

  | Panel | Height limits (px) |
  |---|---|
  | AI chat, Translator | at least 240 / 200; they fill what is free |
  | Notifications | 120–800 |
  | Media | 80–400 |
  | Quick toggles | 60–600 |
  | Network detail | 80–700 |
  | Calendar | 160–420 |
  | System info | 80–480 |
  | Screen time | 80–600 |
  | To-do, Notepad | 120–800 |
  | System buttons, Quick sliders, Pomodoro | natural height only |

  [Watch a sidebar widened and narrowed (WebM)](images/sidebar-resize.webm)

- **Layout by width.** Panels adapt to the width: Quick toggles show 2, 3 or 4
  to a row, the media controls sit beside the track when wide, and System
  info's gauges go two to a row when narrow (under 380 px compact, over
  520 px wide).

The width and height are saved once, when you let go.

## Folding the Network card

Click the title line of the right sidebar's Network card to fold it to one line,
which still names the connected VPNs. It stays folded after a restart
(`sidebar.networkFolded`). What the card shows: [VPN](configuration.md#vpn).

## Wi-Fi and hotspot tiles

Click the Wi-Fi tile for the network list, right-click it to turn Wi-Fi on or off:
[hidden networks and covered names](configuration.md#hidden-networks-and-covered-names).
The tile beside it starts and stops the [hotspot](configuration.md#hotspot).

## Night light tile

Right-click turns it on or off. Left-click opens its quick actions:

- **Off**, **On** (warm until you turn it off), **Sunset** (warm from sunset to
  sunrise; needs your location) or **Times** (move the start and end by half an
  hour with − and +).
- **Soft**, **Warm** and **Candle**, or the Night slider for anything between.
  With a schedule on, the Day slider sets the colour outside those hours.

The gear opens the rest: Settings → Services.

## Memory and idle

Edit mode builds its handles, shelf and ghost only while it runs. Outside it
nothing extra exists, and closed sidebars are freed as before (see
[configuration](configuration.md#memory)). A sidebar at rest draws nothing
new; the controls sidebar's System info gauges animate while it is open, as
they always did.

Panels and tab model ideas after dhrruvsharma's EdgeLine (GPL-3.0); the code
is reimplemented for AnoShell.

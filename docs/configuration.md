# Configuration

## Two files

| File | What it is |
|---|---|
| `~/.config/quickshell/ano/config.json` | the bundled defaults that ship with the shell. Nothing the shell does writes here |
| `~/.config/anoshell/config.json` | your per-machine **delta**: only the keys you changed. Settings writes here |

On start the shell reads the bundled defaults and deep-merges your delta on top:

- Objects merge key by key, so setting `bar.layout.height` leaves the rest of
  `bar` alone.
- Arrays and plain values replace the default entirely.
- Removing a key from your file brings back the default.
- Because the file is sparse, it's portable to another machine, and new
  defaults in a shell update reach you for every key you haven't changed.

You can edit the file by hand; the shell watches it and applies saves without a
restart. A file that isn't valid JSON gets a notification with the line and
column of the error, and the last good config keeps applying.

```json
{
  "bar": { "form": "islands", "layout": { "height": 38, "radius": 16 } },
  "anoSpot": { "enable": true, "position": "bottom" },
  "appearance": { "connectedCorners": { "enable": true } }
}
```

Check a hand-edited file with `anos config validate`, and bring an old one up
to date with `anos config migrate` (see [The `anos` CLI](cli.md#config)).

## Your own additions

Everything of yours lives in `~/.config/anoshell` (`$XDG_CONFIG_HOME/anoshell`),
never in the shell checkout, so updates never touch it and uninstalling keeps
it (`--purge` removes it):

```
~/.config/anoshell/
├── config.json          your settings (the delta above)
├── keybinds.json        your keybind changes (Settings → Keybinds)
└── compositors/         your own compositor lines, loaded last by the bundled configs
    ├── README.md        what each file is (AnoShell's; refreshed on update)
    ├── hyprland/        env.lua execs.lua general.lua rules.lua colors.lua keybinds.lua
    ├── niri/custom.kdl
    ├── sway/custom.conf
    ├── mango/custom.conf
    ├── umbriel/custom.toml
    └── labwc/           custom-autostart custom.env
```

What goes where, first match wins:

1. **Startup apps:** Settings → Services → Autostart. Add an app (from its
   desktop entry) or a command, each with a delay and an on/off switch; anod
   starts them once per session on every compositor (in a systemd scope when
   there is a user manager). The compositor files are only for what a
   compositor must start itself.
2. **A shared keybind:** Settings → Keybinds changes it on every compositor.
3. **Something only one compositor has** (a window rule, an extra bind, an
   environment variable, a Hyprland option): that compositor's file in
   `compositors/`. The installer and anod create each from a commented
   template once (one you delete stays deleted) and never overwrite it;
   `anos doctor` lists them. Details per compositor, and what each can't do
   (Umbriel's main config keys, labwc's `rc.xml`):
   [Compositors](compositors.md#your-own-additions).

Check a compositor file after editing it: Super+Shift+O (`anos run config`)
opens your files and runs the compositor's checker when you close the editor,
and `anos doctor` runs it too. A broken file costs differently per compositor:
Hyprland loads the other files and shows the error; niri rejects the whole
config, so at the next login the session can come up without your config
(no shell, no binds); Umbriel falls back to its defaults at login; sway and
mango skip the bad lines. The folder's README.md has the commands.

## Settings

![Settings, General page](images/settings-general.webp)

Open Settings with `anos ipc call settings toggle` (bound to `Super+,` in the
bundled Hyprland config), or as a standalone window with
`qs -n -p ~/.config/quickshell/ano/settings.qml`. Both use the same pages and
open on Home. `anod/install.sh` also adds **AnoShell Settings** to your app
launcher (`~/.local/share/applications/anoshell-settings.desktop`). The
standalone window has its own app id, `anoshell-settings`, and icon; the
bundled Hyprland and niri configs float it.

| Page | Config keys it owns |
|---|---|
| Home | `user` |
| Player | none (your level, stats, equipment and trophies; see [Game layer](game.md)) |
| General | `audio`, `battery`, `time`, `notifications`, `interactions`, `sounds.battery`, `sounds.volume`, `sounds.login`, `sounds.notifications`, `sounds.panels`, `sounds.alerts`, `sounds.alertThreshold`, `sounds.alertGap`, `session` |
| Modules | `disabledPanels`, `panelFamily`, `familyTransitionAnimation`, `greeter`, `osd`, `screenCorners`, `revolver`, `altSwitcher`, `apps`, `focusTime`, `taskView`, `media`, `compositor`, `hacks`, `displayManager`, `display.primaryMonitor`, `sounds.theme`, `bar.morphingPanels` |
| Bar | `bar`, `bars`, `tray` |
| Dock | `dock` |
| Sidebars | `sidebar` |
| AnoSpot | `anoSpot` |
| Appearance | `appearance`, `background`, `animations`, `settings.softenWallpaper`, `settings.style`, `terminal`, `desktopTheme` |
| Overview | `overview`, `scrolling` |
| Services | `ai`, `autostart`, `gameMode`, `performance`, `powerProfiles`, `network`, `vpn`, `nightLight`, `lyrics`, `calendar`, `resources`, `light`, `shell`, `weather` |
| Displays | `cursor`, `icons` |
| Keybinds | `keyboard` |
| Gestures | none (kept in `gestures.json`; see [Gestures](gestures.md)); not shown on niri and labwc |
| Atelier | `atelier` |
| Actions | `actions` |

- **Home** comes first, with **Quick settings**: dark or light, patterns on
  surfaces (off: plain colour everywhere), rounded corners, text size and a
  wallpaper picker. Your profile, the shell's details and the credits follow.

  ![Settings, Home page](images/settings-home.webp)
- **Search** at the top of the page list (or `Ctrl+K`) searches every setting
  and card in plain words: "make the bar smaller" puts Bar height first,
  "square corners" finds the corner switch, "dark mode" the mode. Filler words
  are dropped, common words find their setting's terms, and a card's own title
  ("Bar layout") goes straight to the card. Config keys work too, ignoring
  case, punctuation and spaces ("wifi" finds Wi-Fi). Enter jumps to the card
  that owns the result. Typing a letter or digit while no field has focus
  starts a search with it.

  ![Settings search: "make the bar smaller"](images/settings-search.webp)
- `Ctrl+1` … `Ctrl+9` jump to a page; `Esc` closes.
- **The Style Book** is another way to open the same settings, as a book
  you leaf through (`settings.style`: Pages or Book, on Home's Quick settings
  and in Appearance → Settings style). It opens on its cover; the contents
  list eleven chapters: How things open, The bar, The workspace disc,
  Windows & corners, Theme & colour, The desktop, Notices, The sidebars, The
  launcher, The player, and Everything else (every page the chapters don't
  show whole). Each spread has a plate on the left (a live preview, such as
  the bar you can drag modules on, or a figure) and, on the right, the very
  cards from that Settings page, so a switch there is the same switch.
  `←`/`→` or `PgUp`/`PgDn` turn a page (or click a lower corner), `Home` goes
  to the contents (or the ribbon), `1`…`9` and `0` to chapters 1–10 (or the
  tabs on the edge), `Esc` closes. On a touch screen (or dragging the
  paper with a pointer), swipe sideways to turn: the page follows your finger
  and turns past a third of its width or on a quick flick, else it falls
  back; an up/down drag scrolls the page, and the tabs, ribbon, corners and
  contents answer a tap. `Ctrl+K` (or typing) searches as in the
  pages and turns to the page holding the result. The book dresses itself
  for the desktop theme: an instruction manual under HUD, a man page under
  Mainframe, a neon zine under Neon Noir, the palette's own pages in a book
  face (EB Garamond, Playfair Display) without one. Reduced motion turns the
  pages at once. Its mechanics (cover, page turn, riffle, thumb index,
  ribbon) are ported from dhrruvsharma's customizer book (GPL-3.0).
  `anos ipc call settings book` opens it once whatever the style;
  `settings bookChapter <id|number>` opens it on a chapter (`bar`, `3`).
  The standalone Settings window (`settings.qml`) always shows the pages.

  ![The Style Book's contents](images/settings-book-contents.webp)
  ![The Theme & colour chapter, bound as HUD's instruction manual](images/settings-book-hud.webp)
- `Ctrl+Z` undoes the last change made while Settings is open, resets
  included (up to 50), and a toast names the key. A key that was at its
  default goes back out of your file. A text field with focus undoes its own
  text first. `qs -c ano ipc call config undo` does the same, and
  `config reset <key>` puts one key back to its default.
- **Home → Errors** lists the QML warnings and errors the running shell
  logged, deduplicated with counts (newest first; Refresh, and every 10 s
  while it's open). Their number shows next to Home in the page list. It
  reads Quickshell's log through anod (`shell.errors`), so it needs anod;
  `anos doctor` reports the same count.
- **Previews you can edit** sit at the top of some pages and change the real
  shell as you go (written once, when you let go):
  - **Bar** and **AnoSpot**: a miniature of your screen with the bar, pill and
    dock as they are. Drag a module within or between groups, or the bar, the
    pill or the dock to another edge; click a group to find it in the editor.
  - **Appearance** and **Atelier**: every theme drawn in its own colours and
    every look in its own shape, material and type, as a small desktop; the
    Look card can show them in a dark or a light palette.
  - **General → Lock screen**: the chosen lock screen in miniature. In the
    built-in one and Simple, drag an element anywhere and resize one by its
    round handle (`lock.layouts.<id>`); **Edit layout** opens the full-screen
    editor and **Reset layout** goes back to the lock screen's own arrangement
    ([lock screens](lockscreens.md#arranging)).
  - **General → Notifications** and **Modules → OSD**: drag the notifications
    to a corner or an edge, their side handle for their width
    (`notifications.popupWidth`), or the volume OSD up or down.

  [Watch the bar dragged to another edge in the preview (WebM)](images/bar-preview.webm)
- Each page's **Reset** clears only the keys that page owns from your delta.
  **Reset every setting** on the Home page clears the whole delta. Neither
  writes defaults into your file.


### Corners and fonts

**Appearance → Corners** sets how round everything is: **Rounded corners**
off makes every corner square (pills and switches stay round), **Roundness**
scales every corner on top of the look's own shape, and **By place** gives
panels, popups and menus, desktop pieces, the bar, the dock and app windows a
size of their own (far left: follow the setting above). App windows means the
compositor's window rounding, which anod sets on Hyprland, niri and mango
(`appearance.radius`).

![Settings → Appearance → Corners](images/settings-corners.webp)

**Appearance → Fonts** works the same way: a main, title, numbers, monospace,
reading and expressive font, one **Text size** for every text in the shell,
and **By place** fonts for the bar, panels, popups and menus, desktop
pieces and the dock (empty: the main font). Each picker lists your installed fonts, shows
each in its own face, and flags a name that isn't installed (aliases such as
`JetBrainsMono NF` count) (`appearance.fonts`).

![Settings → Appearance → Fonts](images/settings-fonts.webp)

### Memory

Panels are built when you open them and freed when you're done with them,
so a long session doesn't keep every panel you ever opened in memory:

- The sidebars, the control panel and the overview stay built while open and
  for 90 seconds after closing, so reopening them is instant; then they're
  freed. When the system runs low on memory (under 768 MB or 10% available,
  whichever is more) a closed one is freed at once.
- Settings is freed 30 seconds after it closes.
- **Sidebars → Keep left / right sidebar loaded** keeps a sidebar built all
  the time, for instant opens at the cost of its memory
  (`sidebar.keepLeftSidebarLoaded`, `sidebar.keepRightSidebarLoaded`).
- **Sidebars → Sidebar Side** picks the screen edge each sidebar opens from:
  the AI & notifications sidebar (`sidebar.leftSide`, default `left`) and the
  controls sidebar (`sidebar.rightSide`, default `right`). It slides in from,
  and joins the frame on, its own edge. With both on one edge, opening one
  closes the other; changing the side while one is open reopens it on the new
  edge. IPC names (`sidebarLeft`, `sidebarRight`) and keybinds don't change.
- **Sidebars → Sidebar Panels** arranges what each sidebar shows
  (`sidebar.panels`: tabs of panels per sidebar, and a shelf of hidden ones),
  each sidebar's width (`sidebar.leftWidth`, `sidebar.rightWidth`, 320–640 px)
  and panel heights (`sidebar.panelSizes`, kept within each panel's limits).
  The same in place: a sidebar's pencil, or `qs -c ano ipc call sidebarLeft
  arrange` (or `sidebarRight`), opens both sidebars for dragging; Done or Esc
  ends it. Each drop is one change to your config. The first start builds the
  layout from `sidebar.right.enabledWidgets` once and logs it.
- `anos doctor` warns when the shell has piled up memory over a long session
  (Qt's JavaScript heap leaving freed blocks behind) and suggests
  `anos restart`.

See [sidebars](sidebars.md) for the side choice, edit mode and the resize
limits.

### Workspace disc

![The workspace disc open in a corner, listing a chamber's window](images/workspace-disc.webp)

`workspaceDisc` (Settings → Modules → Workspace Disc, off by default) puts a
cylinder of workspaces in a screen corner: a sliver at rest, it opens on hover,
a click on a chamber switches, and an occupied chamber lists its windows
(thumbnails where the compositor lets the shell capture single windows).
Keys: `enable`, `corner` (`topLeft`, `topRight`, `bottomLeft`, `bottomRight`;
drag the disc to another corner), `skin` (`cog`, `waterwheel`, `gris`),
`expressive` (one chamber per live workspace, at least `minWorkSpaceAmount`,
1–10) or a fixed `workSpaceAmount` (3–10), `discRadius` (36–96 px; right-click
the disc, or the Settings button, and drag its rim), `peekOffset` (6–48 px
showing at rest), `visibility` (`always`, or `auto` to tuck away after
`hideAfter` seconds, 1–120), `revealOnSwitch`, `revealOnHover`, `openOnSwitch`.
A corner the Corner Revolver or a hot corner with an action uses is refused,
and the disc says why. IPC: `workspaceDisc arrange`, `layout`. Ported from
dhrruvsharma's shell (GPL-3.0).

### Screenshot editor

`screenshot.editor` (Settings → Modules → Screenshots → Editor) is `builtin`
(the annotate-before-save editor, see [extras](extras.md#marking-up-a-shot)),
`satty` or `swappy`; an editor that isn't installed falls back to the built-in
one. Deleting from it uses `gio trash`, else `trash-put`.

## Bars

![The pill bar (the default) and the classic bar](images/bar-styles.webp)
![Bar forms, top to bottom: full, fit, islands, notch](images/bar-forms.webp)
![A classic bar on each edge: top, bottom, left, right](images/bar-edges.webp)
![Settings → Bar: forms, groups and their modules](images/settings-bar.webp)

Bars are defined in the `bars` array. Each bar sits on an edge (`top`,
`bottom`, `left` or `right`) and has its own modules; `bar.*` holds the
defaults every bar falls back to.

In the pill style the pill is the bar: Settings → Bar shows its setting
(`anoSpot.autoHide`) and the ones below don't apply. `bar.autoHide.mode` hides the bars (Settings → Bar → Bar auto-hide; one bar's
`bars[].autoHide` overrides it): `"off"`, `"always"`, or `"smart"`, which
tucks a bar only while a window on its screen's workspace overlaps it
(Hyprland and sway report where windows are; elsewhere Smart is Always). A
hidden or smart bar reserves no space, so tiled windows reach the edge: with
tiling, Smart mostly shows the bar on empty or floating-only workspaces. A
hidden bar shows when the pointer rests at its edge for
`bar.autoHide.revealDelay` (150 ms), so passing over the edge on the way to a
browser's tabs doesn't pull it out; it stays for `bar.autoHide.delay` after
the pointer leaves. On a touchscreen a tap on the edge or a swipe in from it
brings it out, and a swipe back toward the edge lets it go. It also comes out
for 2.5 s on a notification, a track change, a workspace switch and a volume
or brightness change (`bar.autoHide.revealOn.*`), on the focused screen. Not
while a fullscreen window is on the focused screen, nor under Do not disturb or
while GameMode holds popups back, unless the notification is critical. Each bar
on each screen decides alone. `qs -c ano ipc call bar reveal`, `bar toggleHide`
(**Super+Alt+Shift+B** on every compositor: flips the focused screen's bars
between shown and tucked; again goes back to automatic) and `bar autoHide`
(state, JSON).
The old `bar.autoHide.enable: true` and `bars[].autoHide: true` mean
`"always"`; the shell and `anos config migrate` rewrite the former. The dock works the same way
(`dock.revealDelay`, 150 ms), and with `dock.magnify` (on) its icons swell by
distance from the pointer and lift off the edge. Pinned or not, the dock hides
while a fullscreen window is up.

### Forms

`bar.form` (or `form` on one bar) shapes the whole bar:

| Form | Shape |
|---|---|
| `full` | edge to edge (the default) |
| `fit` | inset from the screen edges, floating |
| `islands` | every group is its own pill |
| `notch` | all groups packed in the middle; the bar hugs its content |

`fit` and `islands` sit `bar.layout.formMargin` (6 px) off the screen edge.
Switching forms animates.

### Groups

A bar's modules are arranged in **groups**. Each group has an id, a zone
(`start`, `center` or `end`), its modules, and whether it is attached to the
bar body:

```json
{
  "bars": [{
    "id": "main",
    "edge": "top",
    "form": "full",
    "groups": [
      { "id": "start",  "zone": "start",  "modules": ["sidebarButton", "activeWindow"], "attached": true },
      { "id": "center", "zone": "center", "modules": ["workspaces"], "attached": false },
      { "id": "end",    "zone": "end",    "modules": ["clock", "battery", "network", "tray"], "attached": true }
    ]
  }]
}
```

- A detached group (`"attached": false`) becomes its own island, with
  `bar.layout.groupGap` (10 px) opened on each side. In the `islands` form every
  group is detached.
- Attached groups sit `bar.layout.groupSpacing` (8 px) apart.
- A bar without `groups` uses its older `modules.left/center/right` lists as
  three groups (start, center, end); the first edit through Settings or the
  group menu saves them as `groups`.

Edit groups on the **Bar** page (pick the form, detach groups, drag modules
between groups), or right-click a group on the bar for **Detach group** /
**Attach group** and **Customize bar…**.

You can also rearrange the bar where it is, on any form and edge:

- Press a module and move it a little (8 px): it lifts off and follows the
  pointer. Drop it on a group to put it there (a line shows where), or in the
  space between groups to start a new group there. A plain click still works
  as before.
- Press the space between a group's modules to move the whole group.
- Dropping off the bar puts everything back; nothing is saved. Popouts close
  while you drag.
- A group that loses its last module goes away.

[Watch a module and a group dragged along the bar (WebM)](images/bar-drag.webm)

Groups and some modules can be made longer or shorter. Right-click a group
and pick **Resize**; **Done resizing** hides the handles. On a vertical bar
every length below is a height.

- **A group**: a handle just past its inner edge (end groups grow towards the
  centre; a centre group grows both ways). Its content stays centred and its
  background, body and connected frame follow. At least its content, at most
  60% of the bar; double-click the handle to go back to the content's length.
  Saved per group as `length` (`{ "id": "e", "zone": "end", …, "length": 320 }`).
  On a shorter bar or screen the lengths shrink alike down to their content,
  so the groups never run past the bar.
- **The window title and the media title** have a longest length, with a
  handle on their inner edge (window title 80–600 px, default 300, or 160 on a
  vertical bar; media 60–400 px, default 150). Saved per bar in `moduleWidths`
  (`"moduleWidths": { "activeWindow": 240 }`), the length along that bar.

**Reset sizes** under Settings → Bar → Bar layout drops both.

Bar modules: `sidebarButton`, `activeWindow`, `workspaces`, `clock`,
`weather`, `battery`, `network`, `bluetooth`, `volume` (hover: the volume
slider; click: output and input devices; middle-click mutes), `tray`, `media`, `resources`,
`keyboard` (also `keyboardLayout`), `notifications`, `idle`, `privacy`,
`drives`, `gamemode`, `nightlight` (click toggles, scroll sets the
temperature), `downloads` (shown while a browser downloads into your
download folder: size and rate; finished ones open the file or folder). Any of them can also sit on the pill
(`anoSpot.modules`).

`bar.workspaces.hoverWindows` (off by default): hovering a workspace button
shows that workspace's windows as live thumbnails; clicking one goes to the
workspace and focuses the window.

`dock.previews` (on by default): resting the pointer on a running app in the
dock for a moment shows its windows (up to six) as live thumbnails with their
titles, above the icon (beside it on a side dock). Click one to focus it,
middle-click to close it. The dock stays up while the pointer is on them.

Pinned apps (`dock.pinnedApps`) keep the order you give them: press a pinned
icon and drag it along the dock (a short wobble still counts as a click), or
use the up/down arrows in Settings → Dock → Pinned Apps.

Right-click an icon, or press and hold it for half a second without moving, for
its menu: New window, the app's own actions (such as "New private window"),
its open windows, Move to workspace… (where the compositor can: Hyprland, niri,
sway, mango, Umbriel), Pin/Unpin, and Close or Close all. A click elsewhere
closes it; the dock stays up meanwhile.

![The dock's icon menu: a pinned browser's own actions, and a running terminal's windows](images/dock-menu.webp)

Drop files or links on an icon to open them in that app. It takes them the way
its desktop entry says (`%F`/`%U`: all at once, `%f`/`%u`: one launch each;
`%f`/`%F` local files only); an app whose entry takes no files refuses the drop
(its icon dims), so a dropped script is never handed to a terminal. A hidden
dock comes up when a drag reaches its edge. (Ideas from Bioma.)

## Network panel

`network.panelStyle` picks what the network and Bluetooth entry points open:

| Value | Opens |
|---|---|
| `"classic"` (default) | The inline pickers: the bar popouts pin open with the Wi-Fi / Bluetooth list, and the sidebar chevrons expand them. |
| `"orbit"` | **Network Orbit**, an animated panel adapted from ilyamiro's network popup. |

Set it on **Settings → Services → Network panel**. With `"orbit"`:

- Clicking the bar's `network` module opens Orbit on Wi-Fi (Ethernet when
  wired), and clicking `bluetooth` opens it on Bluetooth. Click again to close.
- The right sidebar's Wi-Fi and Bluetooth chevrons open it on that tab.
- Clicking the Wi-Fi or Bluetooth tile in the control panel or the right sidebar opens it (a right-click turns the radio on or off).

Network Orbit has a tab per available connection type: Ethernet, Wi-Fi,
Bluetooth, and VPN (when a provider is set under `vpn.providers`).

- **Cores:** connected devices glow in the middle. Several Bluetooth devices
  orbit each other.
- **Cards:** networks and devices you can connect to orbit around the cores.
  Once you're connected, the cards show the connection's details instead.
  **Scan** / **Current device** switches between the two.
- **Press and hold** a card to run it: connect, pair, copy the IP, sign in to a
  portal, forget the network, or unpair the device. Press and hold a core to
  disconnect it.
- **Password:** a secured Wi-Fi network with no saved password asks for it in
  the core before trying (as does one whose password is refused, saying "Wrong
  password"). Enter connects, and Escape cancels.
- **Joining:** the card being joined shimmers and reads "Connecting…" from
  the press until NetworkManager says connected or failed, and "Waiting for
  password…" while its prompt is open. A failure shows NetworkManager's reason
  on the card ("Out of range", "Timed out", "No address from the network
  (DHCP)"…).
- **Power:** the power button turns the tab's radio on or off. On the VPN tab
  it connects or disconnects, or opens the sign-in link when the provider asks
  for one.
- **Keys:** Tab cycles the tabs, and Escape closes the panel.

The panel is the `anoNetworkOrbit` module (Overlays, in the ano and hefty
families). Its IPC target is `networkOrbit`:

```sh
anos ipc call networkOrbit open wifi     # wifi | bt | vpn | eth
anos ipc call networkOrbit toggle bt     # "" toggles whatever tab is open
anos ipc call networkOrbit close
```

The Wi-Fi list in the right sidebar (the Wi-Fi chevron with the `list`
panel style) and in the bar's pinned network popout shows the same states: a
spinner and "Connecting…" on the network being joined, the password field
under a secured network with no saved password ("Waiting for password…",
Enter or Connect joins, Esc or × cancels), and the reason a join failed
(cleared after 10 s or on the next try). A prompt left unanswered closes after
2 minutes, or when its list is hidden; clicking another network while one is
connecting stops that connect and joins the new one. A typed password is passed
to nmcli as its `password` argument, so for the seconds the connect runs it shows
in the process list to other users on the machine. The bar's popout is a popup, which
Wayland compositors may not give the keyboard: if its password field takes no
typing, use the sidebar or Orbit.

### Hidden networks and covered names

![The Wi-Fi list with one network left out, and the row for joining a hidden one](images/wifi-list.webp)

- **Join a network that doesn't broadcast its name:** "Join a hidden network…"
  under the sidebar's Wi-Fi list, or Settings → Services → Wi-Fi privacy and
  hotspot. Type its name exactly (capitals count) and its password, or leave the
  password empty for an open network; its security type is found by itself. It's
  saved as hidden and reconnects like any other. NetworkManager finds such
  networks by calling out their name, wherever you are, so only do this for ones
  you need. With the Orbit panel, join it from Settings.
- **Leave networks out of the list:** point at one and press the list button on
  its right. "Show left-out networks" at the bottom of the list, or Settings,
  brings it back (`network.hiddenNetworks`, a list of names). Only AnoShell's
  lists change, Orbit included; the network you're connected to always shows.
- **Cover network names:** the eye above the list, or `network.maskNames`, shows
  dots instead of names in the bar, HUD, sidebar, OSD, lock screen, Orbit and
  lists, for screenshots and screen sharing. Point at a name in the list, the
  sidebar's Wi-Fi tile or the bar's popout to read it. Other programs (nm-applet,
  say) still show theirs.

### Hotspot

Share this computer's connection over Wi-Fi:

1. Set it up in Settings → Services → **Wi-Fi privacy and hotspot** (Ctrl+K,
   "hotspot"): its name (`network.hotspot.ssid`, `AnoHotspot` at first) and
   password (`.password`, 8 to 63 characters; left empty, one is made up at the
   first start, and the eye button shows it).
2. Turn it on or off with the hotspot tile, next to the Wi-Fi tile in the right
   sidebar. It reads "Off" until the hotspot runs.

Changes apply the next time it starts. If this computer is itself online over
Wi-Fi, starting the hotspot usually disconnects it: one adapter does both jobs.

**Hide the hotspot's name** (`.hidden`) stops it broadcasting the name, so devices
have to type it. That uses a NetworkManager profile of its own, "AnoShell hidden
hotspot". Hiding a name isn't protection: the password is.

### Wired & tethering

The bar's `network` popout and the right sidebar's network card list every
non-Wi-Fi link under **Wired & tethering**: ethernet, USB tethering (a phone
whose USB driver is RNDIS, CDC Ethernet/NCM or Apple's ipheth), Bluetooth
tethering and mobile broadband. Each row shows the link's type icon, name,
state and IPv4 address, and a link button connects or disconnects it
(`nmcli device connect|disconnect`). The one the default route goes through
(the lowest metric in `ip route show default`) has a **Traffic** badge, and
the bar icon shows its type. The section is hidden when there are none.

Container, VM, bridge and tunnel interfaces (`docker`, `veth`, `vboxnet`,
`virbr`, `br-`, `tun`, `wg`…) are never listed and never count as
"Ethernet" for the bar icon; VPNs have their own row. The list refreshes on
`nmcli monitor` events. Needs `nmcli` and `ip` (iproute2).

### NetworkManager VPNs

VPN and WireGuard connections you set up in NetworkManager
(nm-connection-editor, `nmcli connection import`) are listed in
Settings → Services → NetworkManager VPNs with a switch each
(`nmcli connection up|down`). A VPN type needs its NetworkManager plugin
(e.g. `networkmanager-openvpn`). While one is up the bar's network icon shows
a small shield and its popout names the connection. The list follows
`nmcli monitor`, like the wired links.

Wi-Fi state and the network list come live from Quickshell's
`Quickshell.Networking` module (NetworkManager over D-Bus), so nothing is
re-read when they change; `nmcli` still runs scans, connects and the hotspot.

### Hello and goodbye

`anos start` and `anos restart` bring the shell up with a short greeting: a dot
lands mid-screen, opens into a pill and flies to the edge your pill or bar is on.
`anos stop` and `anos restart` say goodbye the same way, which takes about 1.5 s. It
takes no clicks or keys, and doesn't play after a crash or a reload, while the screen
is locked, or with animations off, reduced motion or battery saver. Turn it off with
`greeter: false` (Settings → Modules → Hello and goodbye).

### VPN

The shell shows and controls one VPN, in the right sidebar's Network card. By
default (**Automatic** in Settings → Services → VPN) that is the one that is
connected, or the only one installed. With several, pick one in the card or in
Settings; this doesn't disconnect the one before. To hide VPNs altogether, turn
off **Enable VPN service**.

When another VPN is connected too (another program's, or a NetworkManager
connection), the card lists it with its own Disconnect, and the bar's network
popup names it. NetBird and Tailscale both use 100.x addresses, so with both on
some computers may not be reachable; the card says so. Click the card's title to
fold it to one line (`sidebar.networkFolded`).

![The Network card with NetBird connected](images/sidebar-network.webp)

### NetBird

With NetBird in use, the right sidebar's Network card shows
the management and signal servers (with their errors), your NetBird IP and
FQDN (copy buttons), and how many peers are connected. It checks every 30 s,
every 2 s while the sidebar is open, and backs off to 5 min while the NetBird
service is down; `vpn.notifyOnChange` announces a management or signal
change.

- **Exit node:** choose **Direct** or one of your exit nodes (networks routing
  `0.0.0.0/0`). Only one is used at a time; choosing one deselects the others.
- **Networks:** each routed network has a switch (`netbird networks select -a`
  / `deselect`).
- **Profile:** your NetBird profiles (`netbird profile list`); choosing another
  one disconnects, selects it and reconnects.
- **Server:** Settings → Services → VPN → NetBird server shows the management
  server the active profile really uses, read from NetBird, so it always
  matches the `netbird` command and NetBird's own window. Entering another and
  pressing **Use** reconnects with `netbird up --management-url`. NetBird has no
  admin URL option any more. When NetBird needs you to log in, its login page
  opens in your default browser.
- **Options:** the common options of `netbird up` are boxes and short fields in
  the same place, showing what NetBird uses now (`netbird debug config`), also
  when you set it in a terminal. A change you haven't applied is marked "Not in
  use yet". Anything else goes in **Other options**. Pasting a whole
  `sudo netbird up …` command there fills in all of them: the server and the
  setup key go to their own fields and `sudo` sets **Connect as
  administrator** to **Always**. They are used the next time the shell connects;
  **Reconnect** does it now. A box you turn off is saved as `--option=false`,
  because NetBird remembers the last value it was given.
- **Connect as administrator:** **When needed** (the default) asks for your password
  (`pkexec`) only when NetBird would refuse the change otherwise: turning on its SSH
  or VNC server, root login, "No SSH login check" or jobs from the server, and, while
  the SSH or VNC server is on, changing the NetBird server or unblocking incoming
  connections. Options NetBird already has don't need it again. **Always** asks at
  every connect. Tailscale asks unless you are its **User allowed without sudo**.
- **Setup key:** only for joining without the login page. It is kept with
  AnoShell's other secrets (`~/.local/share/anoshell/secrets/`), never in
  `config.json`, and is passed to NetBird as a file.
- The bar's network icon carries a small shield while the VPN is up, filled
  while traffic goes out an exit node; its popup names the exit node.

### Tailscale and WireGuard

Both can be picked in Settings → Services → VPN once installed. Tailscale has the
same boxes, **Other options** and **Connect as administrator** as NetBird, for
`tailscale up`. WireGuard has only the tunnel's name
(`/etc/wireguard/<name>.conf`), as `wg-quick` takes no options: they are set in
that file.

## Default applications

Settings → Modules → **Default Applications** (`apps`): the terminal, browser
and file manager the bundled keybinds and the shell open through `anos run
terminal|browser|files` (`apps.terminal`, `apps.browser`, `apps.fileManager`;
any command line, or a pick from the installed ones; a missing one falls back
to the first installed of the usual ones), and the **Launcher** Super+D opens
on every compositor (`anos run launcher`; set it to `vicinae toggle` to use vicinae):

- **AnoShell's** (`apps.launcher` `anoshell`, the default): its own launcher.
- **Custom** (`custom`): `apps.launcherCommand`, for example
  `~/.config/rofi/scripts/launcher.sh`. `~` and `$VARIABLES` expand; the command
  is split on spaces and run directly, not through a shell. Empty, AnoShell's
  opens.

To use it from your own compositor config, bind a key to `anos run launcher`
(the full path, `~/.local/bin/anos`, if that compositor's startup `PATH` lacks
it). `anos run --print launcher` shows what it would run.

## Launcher

Settings → Modules → **Launcher style** (`search.style`): the list, a wheel, an app tree or a
card catalogue; **Ctrl+Tab** in the launcher switches too. With the wheel, **Wheel face**
(`search.face`) picks how it looks; with the app tree, **Branch style** (`search.branchStyle`).
**App Launcher** on the same page turns providers and plugins on. See [Launcher](launcher.md).

## Overview and switchers

The overview (Super+Tab, `qs -c ano ipc call anoview toggle`) lays windows out
in the layout picked on Settings → Overview (`overview.layout`); the task view
(Super+Grave) has its own (`taskView.layout`), and shows the workspaces in use as
small previews below the windows; click one to go there. Keys: arrows or `hjkl`
move the choice (down reaches the workspaces), Tab and Shift+Tab step through your
recent windows on every workspace shown (one Tab is the window before this one),
Enter opens it, `1`–`9` go to a workspace, Delete closes the chosen window
and Esc leaves.

![The task view, with the other workspaces below](images/task-view.webp)

`overview.liveThumbnails` (Settings → Overview): `off` (default, one still
frame per window), `hovered` (only the hovered or selected window streams) or
`all` (the first 12 stream). It covers the overview, the task view and the
Alt+Tab list, and streams only while the view is open; the fan switcher is
always live. Window capture needs Hyprland.

## anod hooks

Event hooks for anod live under `hooks` in the same file. See
[anod → Event hooks](anod.md#event-hooks).

## Location

`location` (Settings → Services → Location) is where you are, for the bar's
weather, night light's sunset-to-sunrise schedule and the sun and moon of the
Bioma pieces:

- `enable` (on): off looks nothing up; the weather then uses
  `bar.weather.city`, or wttr.in's guess from your IP address, and the
  sunset schedule waits.
- `mode` `"auto"` (default): GeoClue through Qt Positioning (needs the
  `geoclue` service and `qt6-positioning`; Wi-Fi or GPS as GeoClue is set
  up). If it gives nothing within 20 s or refuses, the Wi-Fi access points
  around you (`wifi`, below), then the IP address through ip-api.com
  (`curl`; city-level, and it sends your IP address to them). A Wi-Fi or IP
  fix is looked up again every 2 hours. `"manual"`: `city`, `latitude` and
  `longitude` as you set them.

- `wifi` (on): in `"auto"`, before the IP address, ask
  [beaconDB](https://beacondb.net) where the access points NetworkManager
  sees are (`nmcli`, `jq`, `curl`; `scripts/location/wifi-locate.sh`). It sends
  their hardware addresses and signal strengths, not their names, and skips
  networks named `…_nomap` and randomised addresses. beaconDB is young, so it
  may not know your area; then the IP address is used.

`qs ipc call location get` prints what's known; `refresh` looks again.

## Notification history

![The notification history with sample notifications](images/notification-history.webp)

`notifications.history` keeps every notification the shell receives, also
after you dismiss or clear it, so you can look it up later (the History
button on the notification card, Settings → General → Notification history,
`qs -c ano ipc call notificationHistory toggle` or `search "<text>"`, and
`anos notifications history`). anod writes it; without anod nothing is kept.

- `enable` (on).
- `path` (`""`): the folder, `~` allowed; empty is
  `$XDG_DATA_HOME/anoshell/notifications`. Changing it starts writing there;
  the old files stay where they were.
- `keepDays` (30, 0 forever) and `maxEntries` (5000, 0 no limit): older
  entries and those past the cap are deleted.
- `rotateSizeMB` (5, 0 never) and `rotateKeep` (5): past the size the file
  is set aside as `history.1.jsonl`; that many set-aside files are kept and
  still searched.
- `excludeApps` (`[]`): app names or desktop entries never written (they
  still show). Blocked apps (`blockedApps`) are never recorded either.

The history panel searches summaries, text and app names, filters by app,
urgency and time, and pages 50 at a time. Deleting one entry is immediate;
deleting an app's entries, the matches or everything asks first, naming how
many go, and can't be undone.

## System section and Bubble Monitor

`sidebar.right.systemInfo.style` picks how the right sidebar's system section
looks (Settings → Sidebars → System Info Style):

- `gauges` (default): rings for CPU, memory, swap and battery, and network speed.
- `graphs`: a battery card (charge, state, time left, power draw, uptime) and
  cards for CPU, memory, temperature and disk filled with water to their level;
  CPU, memory and temperature carry a graph of their history.
- `rings`: nested rings for battery, CPU and memory with a legend, and pills for
  temperature, disk, uptime and power draw.
- `bubble`: a small live bubble view with a button to the Bubble Monitor.

The Bubble Monitor (`qs -c ano ipc call bubbleMonitor toggle`) fills the screen
with bubbles for CPU, memory, temperature, network and disk and for the twelve
busiest processes, sized by CPU use. Drag empty space to look around, use the
wheel to zoom (30–100%), drag a bubble to carry it, click one for its details;
Esc closes the details, then the monitor. `bubbleMonitor`:

- `mode` (`"processes"`): `"apps"` shows open windows grouped by app instead,
  each with its processes added up.
- `sound` (off): a soft knock when bubbles collide, at the sound effects volume.

Processes, apps and sensors come from anod (`sysmon.*`), sampled once a second
and only while a bubble view is open.

## Corner revolver

![The corner revolver open, and the cat](images/pet-revolver.webp)

`revolver` (Settings → Modules → Corner Revolver; off by default): rest the
pointer in `corner` (`"bottomLeft"`) for `dwellMs` (90) and a quarter of a
cylinder grows out of the corner with three quick actions; leaving it for a
moment closes it. The wheel or a touchpad swipe turns it a quarter to the next
three (up to 12 in `actions`, wrapping round). A chamber runs its action and
closes the revolver; toggles (night light, do not disturb, keep awake,
performance mode) stay open and glow while on. Lock fires a bullet to the
opposite corner, then locks. It replaces that screen corner's action (Settings
says so). `qs -c ano ipc call revolver toggle` opens it on the focused screen.

Action ids: `lock`, `wallpaperPicker`, `shuffleWallpaper` (a random wallpaper
from the rotation folder now), `nightLight`, `settings`, `restartShell`, `dnd`,
`caffeine`, `performance`, `overview`, `clipboard`, `session`, `sidebarLeft`,
`sidebarRight`, and `macro:<name>` for one of your macros.

## Desktop pet

`pet` (Settings → Modules → Desktop Pet, or right-click the pet; off by
default): a duck, a cat or a dog (`kind`) on one screen (`screen`, empty: the
one focused when it appears), standing on the bottom of the area the bars
leave free. It idles, walks, sits, grooms, stretches, looks around, calls
(Quack!, Meow, Woof!) and, after three quiet minutes, may fall asleep; the duck
also preens and pecks, the cat kneads and flicks its tail, the dog sniffs and
wags. Click its head to pet it; drag its body to carry it and let go to drop
or throw it. On Hyprland and sway the tops of windows on the current workspace
are floors too (it falls when the window under it closes or moves away);
elsewhere only the bottom is. It hides while a window is fullscreen on its
screen.

- `size` (128): 64–256 px; drawn as vectors, sharp at any size.
- `colors.duck` / `colors.cat` / `colors.dog`: `white`, `mallard`, `apricot`;
  `tabby`, `black`, `calico`; `golden`, `tuxedo`, `brown`.
- `sound` (off): its call at the sound effects volume (`sounds.volume`),
  silent while Do not disturb is on.
- `chase` (on): every few minutes at most it walks to the pointer when the
  pointer is near its floor; Hyprland only (the others don't report the
  pointer).
- `layer` (`above`): where it's drawn.
  - `above`: over windows.
  - `below`: on the desktop, behind every window (it then walks only on the
    bottom).
  - `auto`: over windows, but behind them while a window is maximised over it
    (Hyprland and sway; a lone tiled window counts) or one is being moved or
    resized (Hyprland, niri), back a second after.

  In every mode it goes behind while a shell panel covers it (connected mode,
  where the frame draws the panels), so it is never over one. Switching remaps
  its window for a frame; where it is and what it does carry on (not while you
  hold it: then after the release).

`qs -c ano ipc call pet act <behaviour>` makes it do one (`idle`, `walk`,
`sit`, `groom`, `stretch`, `look`, `call`, `sleep`, `happy`, and its kind's
own), `pet editor` opens the editor beside it, `pet state` prints where it is.
At rest it redraws at most 15 times a second; hidden, not at all. Its sounds:
`assets/sounds/SOURCES.md`.

## Weather scene

`bar.weather.scene` (Settings → Bar → Weather) draws the current weather at
the top of the weather panel (and in the weather piece with its *Animated
scene* setting): the sky follows the real sunrise and sunset (06:00–18:00
when wttr.in doesn't say), with dawn and dusk colours, the sun or the moon in
its real phase on an arc, and stars at night; clear, cloudy, overcast, mist,
rain, snow (lying on the hills) and storm (with lightning), drifting with the
wind. A change of weather eases over a couple of seconds: clouds gather before
rain, rain stops before it clears. It animates only while shown; with reduced
motion it is a still picture.

- `enable` (on).
- `look` (`"flat"`): `"pixel"` (drawn at a quarter of the size, unsmoothed) or
  `"soft"` (blurred, muted).
- `strength` (1): 0.2–1, how heavy rain, snow, mist and lightning look.

## Weather warnings

`bar.weather.alerts` (Settings → Bar → Weather):

- `enable` (on): anod fetches official warnings for your location and
  notifies each new one; active ones show as a badge by the bar's weather
  and in the weather panel. Feeds (free, no key): NWS (US), MET Norway,
  DWD via Bright Sky (Germany), MeteoAlarm (the rest of Europe, matched by
  area name). Nowhere else has one. The country comes from a Nominatim
  (OpenStreetMap) reverse geocode, once per place: it sends your
  coordinates there, and the feed's request sends them to that service.
  Needs anod and a known location.
- `rain` (off), `rainThreshold` (60 %), `rainHours` (3): one notification
  when wttr.in's hourly chance of rain reaches the threshold within that
  many hours.
- `quiet` (off), `quietFrom` / `quietTo` (`"22:00"`–`"07:00"`): in quiet
  hours both go to the notification history without a popup; extreme
  warnings still pop up.

## AI sidebar

`ai` (Settings → Services → AI; what each part does is in [the AI sidebar](ai.md)):

- `defaultEngine` (`"http"`): what a new chat uses, `"http"`, `"pi"` or `"acp"`.
- `defaultMode` (`"chat"`): `"chat"` or `"work"` (pi and your own agents only).
- `defaultModel` (`""`): `"<provider>/<model>"`, e.g. `"openai/gpt-4.1-mini"`;
  empty (or a provider with no key): anod picks the first model of the first
  provider with a key, else of a local server that answers, and says so in the
  chat.
- `protection` (`"net"`): for work chats, `"net"` (the safety net: approval
  cards) or `"wall"` (the cards plus the sandbox). The new-chat menu can pick
  either per chat.
- `providers` (`[]`): HTTP providers, `[{id, type, name, baseUrl}]`, `type` one
  of `"openai"`, `"anthropic"`, `"gemini"`. Never a key: keys are in anod's
  secrets folder (`secrets/ai-<id>`).
- `harnesses` (`[]`): your own ACP agents, `[{id, name, command, args,
  envSecrets, stateDirs}]`. `command` is the program (or quoted words), never
  run through a shell. `envSecrets` names variables whose values anod keeps in
  `secrets/ai-env-<name>` (the variable's name in lower case) and sets only for the agent. `stateDirs` are `~/…`
  folders the agent may write behind the security wall (its sessions).
- `piExtensions` (`[]`): your pi extensions allowed in work mode, each a source
  pi's `-e` takes. They run with your permissions, around the cards.
- `piChatExtensions` (off): let pi load your extensions in chat mode too.
- `sensitivePaths`: places where a read always asks (`~/…` paths and globs; a
  plain name like `.env` matches anywhere). Unset, the default list:
  `~/.ssh`, `~/.gnupg`, pi's logins, `~/.netrc`, `~/.aws`, `~/.config/gh`,
  Docker's login, keyrings, the password store, browser profiles, `.env`,
  `.env.*`. Settings can reset it.
- `showStats` (off): the stats strip under the header.
- `temperature` (0.5) and `systemPrompt`: for HTTP chats (`/temp`, `/prompt`).
- `tabs`: the open tabs (chat ids), kept by the panel.

The old `ai.models` and `ai.extraModels` are still read without an error, and
not used: model lists now come from the providers.

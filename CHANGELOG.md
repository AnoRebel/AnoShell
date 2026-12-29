# Changelog

What changed in each AnoShell release, newest first. Settings → Updates shows
this file (searchable, one entry per version) and, when an update is offered,
the part between your version and the new one. Each release adds its section
here; its GitHub release notes are taken from it.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.9.0] - 2026-12-29

### Added

- Night light's section in the sidebar and control panel has quick actions: off, on,
  sunset to sunrise or set times, three warmths, and the day and night sliders.

### Fixed

- Night light did nothing on Hyprland, which accepts `wlsunset`'s colours without showing
  them. It uses `hyprsunset` there now, and the slider changes the screen smoothly.

## [0.8.1] - 2026-12-27

### Added

- Media center: a volume slider for a phone connected through KDE Connect, under this
  computer's.

### Fixed

- Media center: moving a muted volume slider unmutes it.
- Volume sliders (media center, bar, sidebar, control panel, OSD): raising the output by
  more than 10% at once snapped back. The jump protection now only stops jumps you
  didn't make yourself.

## [0.8.0] - 2026-12-27

### Added

- Wi-Fi: join a network that doesn't broadcast its name, from the sidebar's list or
  Settings → Services → Wi-Fi privacy and hotspot.
- Wi-Fi: leave networks out of the list, and bring them back.
- Wi-Fi: cover network names with dots in the bar, sidebar, lock screen and lists, for
  screenshots and screen sharing; point at one to read it.
- Hotspot: its name and password in Settings, and a switch to not broadcast the name.

### Fixed

- Turning the hotspot off could miss it, as each start may get a new profile name.

## [0.7.1] - 2026-12-25

### Added

- Alacritty takes the wallpaper's colours, like kitty, Ghostty and foot (Settings →
  Appearance → Colour Alacritty). Colours or an `import` list of your own in
  `alacritty.toml` are left alone and win.

### Fixed

- Terminal look: turning it on could break an `alacritty.toml` that writes its general
  settings as `general.…` lines or has a comment after `[general]`, and could hide a
  config kept in `~/.alacritty.toml` or the old YAML format.

## [0.7.0] - 2026-12-25

### Added

- Super+O is a media center: a position bar to seek with, lyrics you can scroll and
  click, every player with its own buttons, the output device, each app's volume and
  EasyEffects' presets. The pill grows into the same one.

### Fixed

- The media panel's keys, Esc included, stopped working once something in it was clicked.

## [0.6.1] - 2026-12-25

### Added

- The shell says hello when `anos start` or `anos restart` brings it up, and goodbye
  when `anos stop` or `anos restart` ends it (Settings → Modules → Hello and goodbye).
  In a terminal the three commands show each step as it works.
- The control panel's Capture row has Look up, which opens the picture search card.

### Fixed

- The infinite desktop toggle did nothing to maximised windows on Hyprland, and showed
  nothing with a single window. Windows now take a step back when it turns on, and a
  note says it is on and how to pan.
- The control panel's tiles work like the right sidebar's: a click opens the networks,
  Bluetooth devices or night light's temperature, a right-click turns it on or off.
  Its Bluetooth and Night tiles did nothing before.

## [0.6.0] - 2026-12-25

### Added

- **Search a picture** (Super+Shift+G): take a region, window, screen or all
  screens, open a file, or paste or drop an image or link; correct the text read
  from it, then copy it, search the web, open the link or ask the AI, for each
  piece of text or all of it. The card can be moved.
- `anos lookup` pipes an image or text into that card from a script
  (`grim - | anos lookup`): it is only shown, and takes no keys until you point
  at it.
- Settings → Gestures: touchpad swipes and pinches, set to workspaces, windows,
  AnoShell's panels or your own commands, on Hyprland, sway and mango (Umbriel
  takes a fixed few; hidden on niri and labwc). It also lists the gestures your
  compositor config already sets, and acts out the one you are choosing.
- NetBird and Tailscale: the common connect options as boxes and fields, filled in
  with what the VPN uses now, and a field for any others (paste your whole
  `netbird up` command to fill them in). It connects as administrator only when a
  change needs it, or always. NetBird's setup key is kept with the other
  secrets. WireGuard can be picked in Settings, with its tunnel's name.
- The task view (Super+`) works with the keyboard: arrows or `hjkl`, Tab for
  recent windows (also on other workspaces), Enter, `1`–`9`, Delete to close a
  window, Esc.
- The task view (Super+`) shows the workspaces in use as small previews below
  the windows (their icons where the compositor can't capture windows), instead
  of numbers only.
- Settings → Services → VPN: pick the provider there instead of in config.json.
- When the shell ends, anod logs how and its last output
  (`~/.local/state/ano/anod.log`), so an exit without a crash report leaves a
  reason too.

### Changed

- NetBird: Settings shows the server NetBird really uses and changes it there,
  so the shell, the `netbird` command and NetBird's own window always agree.
  The admin URL is gone: NetBird no longer has that option.
- Settings → General → Notifications → Per-app: one compact row per app, the
  first five until "Show all", with a search.
- Settings → Bar shows the pill's auto-hide while the pill is your bar (the
  classic bar's did nothing there).

### Fixed

- Clearing a group with many notifications no longer freezes the shell (200 took up
  to 15 seconds): they go in one step, also when an app closes many at once.
- Hyprland: the 4-finger up and down swipes open and close the overview (they called
  a shortcut that didn't exist), Super+' no longer raises an error on a scrolling
  workspace.
- Settings opens and changes pages faster, in both windows: pages stay ready while
  it is open, and one is prepared when you point at its name.
- With no VPN picked the shell now uses the one that is connected (or the only one
  installed), so NetBird shows up by itself. With several, the right sidebar's
  Network card lets you choose.
- The Network card folds to one line, and shows every VPN that is connected at the
  same time, each with its own Disconnect.
- Changing the VPN provider no longer announces the other one as disconnected.
- A crash after hovering the workspace buttons with window previews on (the
  dock's previews had the same fault), and previews that said "No windows".
- The auto-hidden pill comes out when the pointer reaches the screen's edge with
  the connected frame on; only the few pixels beside the edge worked.
- Settings pages open at their top instead of the last page's scroll position.
- The standalone Settings window: a close button in its header, and a page list
  that scrolls instead of pushing buttons out of the window.
- NetBird profiles are listed again (0.85 marks the active one differently).

## [0.5.3] - 2026-12-24

### Fixed

- Rotating a screen no longer reloads the whole shell, which took the bar and pill away for several
  seconds and could crash it when the screen was turned back and forth. The bar, pill, dock and
  frame hide while it turns and come back once it holds still. A scale or resolution change still
  reloads.

## [0.5.2] - 2026-12-23

### Added

- Launcher (List): a grip on the card's top edge moves it around the screen; double-click it to
  centre the card. The spot is kept until the shell restarts, like the clipboard manager's.

### Changed

- A notification popup and the screenshot preview stay up while the pointer is on them; the
  countdown starts over when the pointer leaves.
- The pointer now shows what is clickable (hand), draggable or swipeable (open and closed hand) and
  disabled or busy (arrow, busy), across the reader, notifications, bar modules and shared widgets.

### Fixed

- Launcher (List): moving the selection with the arrow keys scrolls the list to keep it in view.
- Screenshot preview: the Copy button takes clicks across its whole face as soon as the preview
  arrives (only its edge worked until the first click).
- Clipboard manager: the pin, copy, paste and delete buttons work again, and so does clicking an
  entry in the Scratchpad's clipboard tab. The drag-out grip laid over each row was taking every
  click under it; it now sits on the row's own click area, and dragging entries out still works.

## [0.5.1] - 2026-12-20

### Added

- A keybind for a feature that's switched off (the readers, HUD, dock, focus time, display
  manager) shows a notice with **Turn on** (turns it on, then does what the keybind asked) and
  **Settings**, instead of doing nothing.

## [0.5.0] - 2026-12-20

### Added

- **Wallpaper picker:** two more views next to the deck: **fan** (blades of whole wallpapers
  opening from a hub) and **carousel** (a ring of wallpapers in perspective). L or the head's view
  button cycles them; Settings → Appearance → Wallpaper Picker → Picker view chooses one
  (`background.picker.view`). Hovering lifts a blade or card, a chosen one flies as the whole
  picture from where it stood into the wallpaper, and the fan's hub can be dragged anywhere
  (double-click puts it back; `background.picker.fanHubX`/`fanHubY`).
- **AI:** menus with more than 8 entries (a provider's models) have a search box; Settings → AI →
  pi program chooses `pi`, `pi-bolt` or the path of another build.

### Fixed

- **AI:** with no chat open, the model menu lists the default engine's models (it always listed
  the HTTP providers', so pi showed none).
- **AnoView:** Super+Tab uses the layout chosen in Settings.
- **Connected frame:** a sidebar's corners against the frame band no longer leave an unblurred
  crescent when the frame's corner radius is changed.

## [0.4.3] - 2026-12-19

### Changed

- **Calendars:** holidays are tinted and every calendar (clock popup, sidebar, calendar panel) marks
  days with holidays or events; clicking a day lists its holidays and events under the month.
- **Settings:** a choice with more than seven options shows as a dropdown, so long lists (such as the
  lock screens) no longer run off their card.

### Fixed

- **Quickshell crashing when a preview closes:** the Workspace Disc's window popup, Task View, Alt+Tab
  (list and fan), the screen-share picker, Live Pins and their picker, and the session and lock
  screens' desktop snapshot now drop their live previews before their window goes. Arch's quickshell
  0.3.2, built for Qt 6.12.0, crashes on Qt 6.12.1 when a window still holding them is destroyed.

## [0.4.2] - 2026-12-19

### Added
- **Super+Backspace** goes back to the previous workspace, on all six compositors.

### Fixed
- **AnoView (Super+Tab) crashed the shell** on closing: its window is no longer destroyed while holding window previews (a crash in Arch's quickshell 0.3.2 on Qt 6.12.1). Clicking a window in it now switches to that window.
- **Sidebars showed only blur:** after a fullscreen window, the screen frame came back above the sidebars and covered their contents.
- **Alt+Tab on Hyprland:** picking a preview now switches to that window; a quick tap switches straight to the previous window instead of leaving the switcher on screen; Tab wraps round the windows (the arrow keys still flip to workspace cards). The bundled hyprland.lua gains a key-event hook for this, so reload Hyprland after updating.

## [0.4.1] - 2026-12-18

### Fixed
- Changing a display's scale left a gap (or an overlap) next to the monitor beside it: a monitor flush against the changed one's right or bottom edge now moves with it.
- A scale change could be undone by an older saved display profile, with a second "Keep these display settings?" prompt: anod now applies a saved profile only when a monitor is really plugged in or unplugged.

## [0.4.0] - 2026-12-18

### New
- **Updates from Settings:** Settings → Updates checks your update channel (Stable: the newest release; Dev: the dev branch) once a day, or when you press Check now, and notifies once per new version. Home shows a card when one is waiting, with what changed since your version. Update installs it the same way `anos setup update` does (fast-forward only; a checkout with uncommitted changes or its own diverging commits is left alone, with the reason), rebuilds anod when it changed, then says what's left: the shell reloads by itself, Restart now when anod changed, your compositor's config is reloaded when its bundled config changed, and Log out to finish when environment settings or session units changed.
- **Update channel** setting (`updates.channel`): switching only changes what is offered. Moving from Dev back to Stable asks first when you have commits the release doesn't, and keeps them on an `ano-backup/<time>` branch.
- **Changelog** on Settings → Updates: every version, newest first, collapsible, with a search box.
- **`anos update [--check] [--channel stable|dev] [--allow-switch]`** does the same from a terminal.
- **Pill and bar clicks open what you clicked:** the battery opens a power view (charge, time left, power profile, session menu), the temperature opens the weather, the time or date opens the calendar; the pill grows into them where that's turned on. The bar's battery and clock do the same.
- **Interactive volume and brightness:** the pill's level display and the on-screen displays stay up while hovered, change the level on drag or scroll, and mute from the icon. Clicking the monitor-connected display opens Settings → Displays.
- **The pill shows a new track's title**, like the other on-screen displays (it used to appear behind the pill).
- **Clipboard dates:** each entry shows when it was copied, with Today / Yesterday / This week / Older filters; the clipboard manager can be dragged by its grip.
- **Wi-Fi feedback:** every Wi-Fi list shows a spinner while joining, "Waiting for password…" while its prompt is open, and why a join failed. Picking another network while one is connecting switches to it.
- **EasyEffects card** in Settings → Audio while EasyEffects runs: bypass, output and input presets, audio sharing, microphone monitoring, Open and Reset.

- **Settings → Displays on mango:** monitors with their real modes and refresh rates (read from the monitor's EDID, since mango doesn't report them), scale, position, rotation, VRR and on/off. Apply writes AnoShell's managed rules file, checks it with `mango -p` and reloads mango. A monitor your `custom.conf` already has a `monitor_rule` for is edited in that line instead, so Settings and hand edits work together.
- **labwc display guidance:** Settings → Displays, the docs and `anos doctor` point to `wlr-randr` or `kanshi`, since labwc has no display settings of its own.
- **Custom display scale:** type any scale (0.25–4) next to the presets; display modes are a dropdown with duplicates merged.
### Fixed
- Volume dropped to 0 when a monitor (and its audio output) was connected or disconnected.
- The connected frame's sidebar corner where it meets the band.
- Audio output and input lists are dropdowns, so long device lists don't fill the page.
- The media controls' players row scrolls instead of cutting off players.
- Image rows in the clipboard manager showed no delete button when the image was wide; the key hints no longer clip.
- Settings pages with nested settings (General, Modules, Appearance) now show their Reset button when one is changed.
- niri and mango drew blurred rectangles (and a full-screen blurred overlay with rofi or Settings) because their configs blurred AnoShell's mostly transparent windows whole; AnoShell shapes its own blur.
- Settings only softens the wallpaper of the screen it opened on (on Umbriel the other screen became a blurred overlay).
- Sidebars opened on the laptop screen on niri even with the other monitor focused.
- Sidebars beside a top or bottom pill stopped a pill-height short of the band and showed a second corner.
- The screenshot preview joins the connected frame.
- A screenshot cancelled with Esc on niri blocked new ones for two minutes.
- Wallpapers at login: each screen keeps its own instead of all switching to one image.
- Umbriel gets an automatic display scale when its config sets none.
- The Wi-Fi list could stay empty after the shell started, and the Wi-Fi tile could say Disconnected while connected.
- Notifications showed blank buttons for unlabelled or default actions.
- Tray menus on mango: they open once their entries load, submenus switch without half-drawn pages, aren't cut off, and going back no longer closes the menu.
- Super+Y with the scratchpad off now says so, with a Turn on button, instead of doing nothing.
- `anos doctor` warns when swaync, mako or dunst can start on D-Bus at login and take notifications from AnoShell; the compositor docs show how to stop it.

## [0.3.3] - 2026-12-18

### Fixed
- Wallpaper changes hung and timed out ("anod didn't answer in time"): a colour hook that touched the terminal (pywal's `kitten @ set-colors`) was frozen by the kernel, because anod runs in the compositor's terminal session. anod now starts its programs in a session of their own.
- The swaync colour hook waited for a swaync that isn't running (20 s per wallpaper); it now skips straight away.
- Clicking a notification runs the app's default action, or else opens the sidebar that holds the notifications panel, on its tab (it always opened the left sidebar). The pill's Pomodoro shortcut likewise finds its panel.
- Sidebar corners in the connected frame: one curve where a sidebar meets the band, in the drawing and in the blur behind it.
- Opening panels blur as they slide in instead of being see-through until they settle.

### New
- Wallpaper picker, per display: with more than one monitor, **D** sets the wallpaper on the display the picker is open on only.

### Note
- Default `background.hooks` changed for swaync; a config that lists its own hooks keeps them.

## [0.3.2] - 2026-12-18

Fixes found while switching a real Hyprland session over to AnoShell.

### Fixed
- GTK apps crashed when started from Hyprland ("No GSettings schemas are installed"): the bundled config set `XDG_DATA_DIRS` with shell syntax Hyprland's Lua config doesn't expand. It's now built in Lua, each folder once.
- A closing sidebar could keep a full-screen invisible window that took every click on that monitor. It now only takes input on its own panel and always finishes closing within 1.5 s.
- Super+D always opens your launcher setting (`anos run launcher`); it used to prefer vicinae whenever it was installed.
- Installer: the dry run no longer says it would add the include line to a config it links to the bundled one.

### Known
- On Hyprland 0.57.2, a launcher that takes exclusive keyboard focus (seen with vicinae) can leave Hyprland refusing to focus any window until you log out.

## [0.3.1] - 2026-12-17

### Changed
- Your own compositor additions live in `~/.config/anoshell/compositors/<compositor>/` (Hyprland `env/execs/general/rules/colors/keybinds.lua`, niri `custom.kdl`, sway and mango `custom.conf`, Umbriel `custom.toml`, labwc `custom-autostart` and `custom.env`), loaded last so your lines win. They are created once from commented examples and never overwritten; edits in the old places are copied over once. Nothing you edit lives in the checkout any more, so updates are never blocked.
- On Hyprland each override file loads on its own; one broken file no longer stops the others.
- Optional apps in the bundled configs (vicinae, pypr, nm-applet, kdeconnectd, hyprpicker, …) are only started or bound when installed.
- bauh-tray and the user-run iio-sensor-proxy are no longer started.

### New
- Startup apps for every compositor: Settings → Services → Autostart.
- Super+Shift+O (`anos run config`) opens your override files in `$EDITOR`, then runs the compositor's own checker; `anos doctor` runs it too.
- Super+F1 toggles performance mode on all six compositors.

### Fixed
- Stopping an AI chat withdraws its waiting approval cards at once.
- An undefined shadow colour in the Hyprland overview.

## [0.3.0] - 2026-12-16

A big release: lock screens, power menus, desktop themes, launcher styles, a rebuilt AI sidebar, and the groundwork for using AnoShell daily on any of the six supported compositors.

### New
- 17 lock screens and 18 power menus, picked in Atelier; only the chosen one loads, and the built-in one takes over if a package fails.
- A light game layer: level, XP and trophies from real use; a Player page in Settings and a card on Home.
- Desktop themes (HUD, Mainframe, Neon Noir, Broadsheet) that restyle windows, bar, desktop, clock, colours, fonts, corners, lock screen and power menu together, as a layer over your settings.
- Launcher styles on one shared core: list, wheel (17 faces), trie and card catalogue.
- AI sidebar: any provider, models read from the provider, pi and ACP agents, tabs, a conversation list; work mode asks before commands and edits, with an optional bubblewrap + Landlock sandbox.
- Choose which edge each sidebar opens from; move, resize and hide panels between sidebars.
- Resizable bar groups and modules; smart auto-hide for the pill and bars.
- Workspace disc, screenshot editor, the Style Book settings view, new widgets, a 12-step welcome wizard.
- Optional systemd user services (`anos setup service enable|disable|status`).

### Changed
- All six bundled compositor configs pass their own checkers and load the same shared bind set.
- Installer and uninstaller: restore the newest backup, recover an interrupted install, never touch the live session in a test run.

## [0.2.1] - 2026-12-08

### Changed
- AnoShell no longer switches the desktop's icon theme and cursor on first start; nothing changes until you pick one in Settings → Displays.

### Fixed
- Calendar piece, to-do piece and the "add a piece" list were wider than their cards.
- Settings search finds a card by its own title first.
- Font pickers no longer flag an installed font as missing when it's set by another of its names.
- `anos keybinds migrate` with an unknown flag (`--help` too) ran the migration; it now prints usage.

## [0.2.0] - 2026-12-08

### Changed
- **Breaking:** the CLI is renamed from `ano` to `anos`. Config folders and `qs -c ano` keep their names; the installer removes the old `ano` binary.
- One set of keybinds, edited in Settings → Keybinds, drives Hyprland, niri, sway, mango and Umbriel; labwc's bundled `rc.xml` carries them in a generated block. sway's "reload config" moves to Super+Ctrl+Shift+R.
- Settings: About is now Home, with quick settings; search understands plain words.
- niri no longer starts xwayland-satellite itself (niri ≥ 25.08 does).

### New
- Closed panels are freed 90 s after closing, or at once when memory runs low.
- Rounded corners and fonts per place.
- `anos doctor` warns when the shell's memory has crept up, and checks that a Secret Service answers.

### Fixed
- Super+Tab (the overview) works again on every compositor.
- Apps opened from the shell land on your current workspace.

## [0.1.1] - 2026-11-20

### New
- One-line install and uninstall (`curl -fsSL https://anoshell.anorebel.net/i | bash`), with a small terminal wizard that installs missing dependencies from your distro's repositories after you confirm.

### Changed
- Super+R in the bundled Hyprland config opens AnoShell's launcher or your own command (Settings → Modules → Default Applications → Launcher).
- The corner revolver is a quarter disc centred on the screen corner in connected mode.

## [0.1.0] - 2026-11-20

The first versioned release: a Quickshell desktop shell for Wayland with its Go daemon `anod` and the `ano` command, for Hyprland, niri, sway, mango, labwc and Umbriel.

### New
- Bars, the AnoSpot pill, sidebars, dock, launcher, overview and four panel families, optionally fused into one connected frame.
- Liquid, Ink, Neo-tech and Clay looks; static or wallpaper-derived themes; the Atelier for themes, looks, pieces, plugins, lock screens, wallpapers and rices.
- Pieces (desktop widgets), the Scratchpad, launcher plugins, a lock screen on every compositor, terminal looks, scrolling workspaces, an infinite desktop and a reader.
- System stats, GPU and events from `anod`: the shell idles at about 0.2 % of a core.

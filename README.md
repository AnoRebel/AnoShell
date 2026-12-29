# AnoShell

A Quickshell desktop shell for Wayland compositors (developed and tested on
Quickshell 0.3.2 / Qt 6.11). **Hyprland**, **niri**, **sway**, **mango**, **labwc** and **Umbriel** are
supported (each with a bundled config in `external/`), and any other
compositor runs on an experimental generic backend ([docs/compositors.md](docs/compositors.md)). The
backend is picked from the session at start.

**Documentation:** [anoshell.anorebel.net](https://anoshell.anorebel.net) (stable) · [anoshell-dev.anorebel.net](https://anoshell-dev.anorebel.net) (development) · source in [`docs/`](docs/overview.md)

## What's in it

- **Ask an agent:** an agent skill for Claude Code, Codex, Pi and others, linked
  by the installer, so a coding agent can find settings, fix problems and add
  pieces or themes the safe way ([coding agents](docs/installation.md#coding-agents)).
- **Panels and the pill:** bars in several forms with attachable groups, the
  AnoSpot pill (faces, transients, any edge), sidebars (either edge, movable panels: [sidebars](docs/sidebars.md)), dock, launcher,
  overview, and four panel families; with the connected frame they fuse into
  one curved surface ([overview](docs/overview.md), [the pill](docs/anospot.md)).
- **Looks and colours:** Liquid, Ink, Neo-tech and Clay looks, static themes or
  wallpaper colours (matugen), glass, colour modes, your own looks
  ([looks](docs/looks.md)).
- **Atelier:** themes, looks, pieces, launcher plugins, launcher faces, lock screens, power menus,
  wallpapers (and Wallhaven) and whole-setup rices from built-in, your folders
  and catalogs, with previews, checksums, a code check and undo
  ([atelier](docs/atelier.md)).
- **Pieces** (desktop widgets) in pages on a grid: clocks and clock faces, a
  world clock, day progress, system, gauges, weather, media, lyrics, calendar, to-do,
  news, screen time, the wallpaper's palette, the Bioma organisms, plus your
  own ([pieces](docs/pieces.md)).
- **Scratchpad & Pins:** notes, to-do, clipboard and calendar in one panel
  that grows from the pill, pinned commands (in a terminal or the background)
  and a prompt for notes, to-dos, commands, web searches and AI questions
  ([scratchpad](docs/scratchpad.md)).
- **Launcher** in four styles: the list, a wheel with 17 faces, an app tree and a
  card catalogue, ported from dhrruvsharma; Ctrl+Tab switches
  ([launcher](docs/launcher.md)).
- **Launcher plugins:** web search, files, kaomoji, unicode symbols, keybinds,
  windows and clipboard history, plus your own ([plugins](docs/plugins.md)).
- **Lock screen** on every compositor with the session lock protocol (Hyprland
  included, or hand it to hyprlock), fingerprint unlock, intros (waves, padlock,
  portal), a layout editor, and replaceable lock screens (built-in, Simple,
  Minimal, Bioma Gate, 17 themed ones ported from dhrruvsharma, your own)
  ([lock screens](docs/lockscreens.md)).
- **Power menus:** the built-in ring or one of 18 themed scenes where the
  ceremony is the confirmation; the shell runs every action and falls back
  to the ring if a scene fails ([power menus](docs/powermenus.md)).
- **Desktop themes:** HUD, Mainframe, Neon Noir and Broadsheet restyle the whole desktop as
  one thing (windows, bar, a layer over the wallpaper, the clock, a screen
  grade, widget dressing, lock screen and power menu), part by part, as a layer
  over your settings that never overwrites them; on every compositor, window
  styling and the screen effect where it allows ([desktop themes](docs/desktop-themes.md)).
- **Game layer:** a level, XP, rank, streak, trophies and live stats (HP, MP,
  stamina, faillock lives, equipment) drawn from real use of the machine, kept
  locally by anod, on the themed lock screens and power menus and the Player
  page in Settings ([game layer](docs/game.md)).
- **Terminal looks** for kitty, foot, Ghostty and Alacritty (translucency, blur,
  padding, cursor, font) and prompt styles for zsh, bash and fish in the palette's
  colours, with Starship when installed ([terminal](docs/terminal.md)).
- **Scrolling workspaces and an infinite desktop:** pick which workspaces scroll
  (Hyprland's own layout, niri, mango's scroller) and per-app column widths, or
  turn a workspace into a canvas of floating windows you pan around
  ([workspaces](docs/workspaces.md)).
- **Reader:** novels, manga and anime (resume, intro skip, Airing), fused into
  the frame ([reader](docs/reader.md)).
- **System:** network panel with NetBird, Tailscale and WireGuard, touchpad gestures, Bluetooth, audio and EasyEffects,
  brightness, night light, power and performance mode, device pills, package
  updates, removable drives, notifications with DND (critical ones still show),
  inline replies and per-app rules, focus mode, a screen-share picker on
  Hyprland, KDE Connect, screen time
  with limits, screenshots (freeze-frame regions, an editor to mark them up before saving), text recognition (OCR), searching the text in a picture and screen recording,
  song recognition, lyrics ([extras](docs/extras.md), [configuration](docs/configuration.md)).
- **AI sidebar:** chats with HTTP providers (local Ollama and LM Studio too), pi
  or your own ACP agents; work mode with an approval card for each command and
  write, and an optional sandbox ([AI sidebar](docs/ai.md)).
- **anod and `anos`:** the companion daemon (wallpapers, hooks, keybinds,
  displays, backups, the Atelier, the reader backend) and its CLI: `anos doctor`,
  `anos backup`, `anos atelier`, `anos keybinds`, `anos lookup` ([anod](docs/anod.md), [CLI](docs/cli.md)).
- **Settings** for all of it, as an overlay or a standalone window, with a
  search over every option and previews you edit in place: drag the bar's
  modules, the bar, pill and dock, the lock screen's parts and the
  notifications; themes and looks drawn in their own colours and shapes.
  Ctrl+Z undoes changes made there (resets included); typing anywhere starts
  a search.

Shell source lives at `~/.config/quickshell/ano/`. Generated state and user-writable overrides live under the `anoshell` namespace: `~/.config/anoshell/` (config, themes, looks, pieces, plugins, lock screens, rices, lyrics), `~/.local/state/anoshell/`, `~/.cache/anoshell/`.

## Quick Start

```bash
# One line: dependencies, the shell, anod + anos, optionally a compositor config
curl -fsSL https://anoshell.anorebel.net/i | bash        # dev channel: anoshell-dev.anorebel.net/i
# Uninstall (keeps your settings unless --purge): curl -fsSL https://anoshell.anorebel.net/u | bash

# Or by hand: the shell where Quickshell finds it, then the daemon and CLI
git clone https://github.com/AnoRebel/AnoShell.git ~/.config/quickshell/ano
~/.config/quickshell/ano/anod/install.sh     # anod + anos into ~/.local/bin

# Launch it (from a terminal; in your compositor's startup it's just "anos start")
anos start -d

# Check what's installed and what's missing
anos doctor

# Update later (or Settings → Updates)
anos update

# Settings on their own
qs -n -p ~/.config/quickshell/ano/settings.qml
```

To start it with your session, use the bundled compositor configs
(`external/`: Hyprland, niri, sway, mango, labwc, Umbriel); see
[docs/installation.md](docs/installation.md).

## Services

Service singletons sit under `services/` and are auto-loaded by `import "services"` in `shell.qml`. They expose state and methods that any module (and IPC handlers) can read/call. Most are dormant until referenced.

### Compositor & windows

| Service | What it provides |
|---------|------------------|
| `CompositorService` | One API over the compositor backends in `services/compositor/` (Hyprland, niri, sway, mango, labwc, Umbriel; experimental: generic): workspaces, windows (leased), outputs, fullscreen, keyboard layout, actions. |
| `NiriService` | Full Niri IPC over its UNIX socket — events, window list, workspace list, focus changes. |
| `HyprlandKeybinds` / `NiriKeybinds` | Parsers for the live keybinds files. Power the cheatsheet. |
| `AnoSocket` | Auto-reconnecting socket helper used by NiriService. |
| `MinimizedWindows` | Niri-only minimize emulation registry (Niri has no native minimize concept). |
| `WindowMru` | Most-recently-used window order for every switcher style, from focus changes (no polling). |
| `PanelRegistry` | The connected frame's geometry registry: surfaces publish their bodies, the frame fuses them. |
| `InfiniteDesktop` | Scrolling rules (asks anod to rewrite them) and the infinite desktop: floating canvas, panning, focus follow, parking, state ([workspaces](docs/workspaces.md)). |
| `DefaultApps` | Launches your default apps (`apps.*`); binds call it, so changing an app never regenerates binds. |

### Audio, brightness, input

| Service | What it provides |
|---------|------------------|
| `Audio` | PipeWire default sink/source. Volume/mute, mic mute, volume protection. |
| `Brightness` | Per screen: the backlight under its connector (`brightnessctl`; a firmware/ACPI one goes to the built-in panel; `light.device` overrides), else `ddcutil` over DDC/CI for an external monitor; a screen with neither isn't offered a slider. |
| `Battery` | UPower charge/health/time-remaining + auto-suspend trigger. |
| `KeyboardLayoutService` | Active XKB layout on both Hyprland and Niri; clicking cycles it where the backend can. |
| `LockKeys` | Caps Lock / Num Lock state, read on demand (no polling) for the OSD and the lock screen warning. |
| `TerminalLooks` | Runs `scripts/terminal/apply-terminal.sh` when `terminal.*` changes and asks anod for the terminal window rules ([terminal](docs/terminal.md)). |
| `EasyEffects` | EasyEffects bypass, output and input presets, audio sharing, microphone monitoring and reset through its command line. |
| `Idle` | Wayland IdleInhibitor toggle (caffeine-style). |
| `IdleInhibitor` | Per-app inhibit registry. |

### Network, devices, system

| Service | What it provides |
|---------|------------------|
| `Network` | Wi-Fi state and networks read live from `Quickshell.Networking` (NetworkManager over D-Bus); nmcli for scans, connect/disconnect, hotspot toggle; wired & tethering links (ethernet, USB/Bluetooth tether, mobile broadband) and which carries the default route; NetworkManager VPN and WireGuard connections on/off (Settings → Services → NetworkManager VPNs). |
| `NetworkUsage` | rx/tx throughput polled from `/proc/net/dev`. Opt-in via `network.usage.enable`. |
| `VPN` | Connect/disconnect/status for tailscale, netbird, warp, wireguard, or custom providers: the connected one (or the only one installed) unless you pick, and any others connected beside it. |
| `BluetoothStatus` | Adapter state + paired/connected device list. |
| `TrayService` | System tray entries with pinning + DBus menu support. |
| `Cliphist` | Clipboard history with fuzzy search; re-listed on a copy only while something showing it is open (and when one opens). |
| `ResourceUsage` | CPU (total and per core) / RAM / swap / network from `/proc`, CPU temperature (thermal zone) and disk use of `/` (`df`). |
| `SysMon` | The Bubble Monitor's busiest processes, open apps and sensors (anod's `sysmon.*`). |
| `Privacy` | Mic-active and cam-active detection. |
| `GameMode` | Follows gamemoded over D-Bus (no polling) and drives performance mode (pauses animations, blur, visualisers and popups while a game runs, a window is fullscreen, or by hand). |
| `PowerProfilePersistence` | Restores last `power-profiles-daemon` profile on shell start. |
| `ShellExec` | Shell-runtime detection + safe exec helper. |
| `KdeConnect` | Paired phones over kdeconnectd's D-Bus (reachability, battery, ring, ping, clipboard, files, pairing prompts). Opt-in. |
| `DeviceEvents` | Bluetooth devices, USB plugs, audio output and display changes as short pills (per-kind switches). |
| `Drives` | Removable drives: partitions, mount/unmount, eject, and whether data is still being written. |
| `Downloads` | Downloads in progress in the download folder, from anod's watcher (bytes so far, rate). |
| `Updates` | Pending package updates (checkupdates, plus paru/yay for the AUR). Opt-in. |
| `ShellUpdates` | AnoShell's own updates from its channel, through anod (Settings → Updates, the Home card). |
| `PolkitAuth` | The shell's polkit agent (the password prompt is `modules/polkit`). |
| `Anod` | Client for the anod daemon's socket; without anod its features show as unavailable. |
| `Location` | Where you are, for weather, night light's sun schedule and sun/moon widgets. |

### Theme & appearance

| Service | What it provides |
|---------|------------------|
| `MaterialThemeLoader` | Watches the wallpaper-derived MD3 JSON and writes into `Appearance.m3colors` when source is Material You. |
| `StaticThemeLoader` | Loads `assets/themes/<name>.json` (or `~/.config/anoshell/themes/<name>.json`) when source is static. Defers to `Appearance.previewTokens` during Settings hover-preview. |
| `ThemeRegistry` | Discovers + indexes all available themes (bundled + user). Exposes `themes` ListModel and `themeContents` (parsed JSON cache). |
| `Wallpapers` | The wallpaper folder for the picker, anod palette (hue, stills), favourites, apply via anod. |
| `Wallhaven` | Wallhaven search + download for the picker; API key in `~/.local/share/anoshell/secrets/wallhaven` (0600). |
| `AntiFlashbang` | Screen shader that darkens bright screens (backends with screen shaders: Hyprland). IPC-controlled. |
| `ScreenFilters` | Eye-care screen filters: grayscale, sepia, high contrast, protan/deutan/tritan correction (Hyprland). |
| `Looks` | The switchable looks (Liquid, Ink, Neo-tech, Clay, yours): shape, material, texture, type and motion ([docs/looks.md](docs/looks.md)). |
| `Glass` | Glass material settings and the wallpaper alignment maths behind it. |
| `AppColorScheme` | Light/dark for your apps, independent of the shell (freedesktop color-scheme, GTK and Qt). |
| `PaletteThemes` | Cursor and icon themes drawn in the current palette (built on demand). |
| `FontService` | Installed font families (`fc-list`) for the Settings font pickers. |
| `BarStyle` | Pill or classic bar (Ano family), and moving the pill or dock to an edge. |
| `PillTransient` | The moments the pill morphs into (volume, brightness, mic, layout, notifications, charging, recording, devices). |
| `Atelier` | The shell side of anod's content store (themes, looks, pieces, plugins, launcher faces, lock screens, power menus, desktop themes, wallpapers, rices). |
| `Launcher` / `LauncherFaces` | The launcher's core for every style (query, ranked apps, the home list of recents, most used and A–Z, provider and plugin results, launching and launch counts) and the wheel's face packages, bundled and yours ([launcher](docs/launcher.md)). |
| `LauncherPlugins` / `LockScreens` / `PowerMenus` | Launcher plugin, lock screen and power menu packages, bundled and yours ([plugins](docs/plugins.md), [lock screens](docs/lockscreens.md), [power menus](docs/powermenus.md)). |
| `Game` | The game layer's stats from anod (`game.*`), fetched when something shows them (a lock screen only if it calls `ctx.wantStats()`) and leased for live values only while it stays open ([game layer](docs/game.md)). |
| `Pieces` | Desktop piece registry (bundled `pieces/` + `~/.config/anoshell/pieces/`, live, broken ones marked) and the per-screen layout; the layer is `modules/pieces` ([docs/pieces.md](docs/pieces.md)). Off by default. |
| `NightLight` | hyprsunset (Hyprland) or wlsunset wrapper. Warm now (the toggle), or automatically from sunset to sunrise or between set times. Opt-in. |

### Media

| Service | What it provides |
|---------|------------------|
| `MprisController` | Active Mpris player tracking, duplicate filtering, position polling. |
| `LyricsService` | Synced `.lrc` parsing — local files first, falls back to LRCLIB / NetEase. Opt-in. |
| `SpectrumService` | Cava audio spectrum, reference-counted (only runs when something subscribes). |
| `Screenshot` | Region, window and screen captures (grim/slurp; niri's own actions) and text recognition (`screenshot ocr`, tesseract), with the preview card in `modules/screenshot` and the editor in `modules/screenshot/editor` (`screenshot.editor`: built-in, satty or swappy). |
| `ScreenSearch` | Picture search (Super+Shift+G, `anos lookup`): the text in part of the screen, a file, a pasted, dropped or linked image, read with tesseract; card in `modules/screenshot`. |
| `MusicRecognition` | "What's playing?" with songrec, one bounded recording of the output or the mic. Opt-in. |
| `Reader` / `ReaderNovel` / `ReaderManga` / `ReaderAnime` | The reader panels' side of anod's reader backend: novels (FreeWebNovel, NovelArrow), manga, anime ([docs/reader.md](docs/reader.md)). |
| `RecorderStatus` | Screen recording with gpu-screen-recorder, wl-screenrec or wf-recorder (fps, audio none/system/mic/both, discard, finish preview); state from its own recorder process. |

### Time, weather, notifications, calendar, AI

| Service | What it provides |
|---------|------------------|
| `DateTime` | Formatted clock + uptime. |
| `Weather` | wttr.in API client with optional GPS, fetched only while something showing the weather is up; official warnings from anod and a rain-soon notice (`bar.weather.alerts`). |
| `Notifications` | DBus notification server with persistent storage and popup management: inline replies, per-app rules (normal / silent / blocked), Do Not Disturb that still lets critical ones pop up. |
| `CalendarSync` | iCal/CalDAV pull from configured URLs. Opt-in. |
| `Ai` | The AI sidebar's side of anod's chats: tabs, streaming, approval cards, slash commands ([AI sidebar](docs/ai.md)). |
| `Notepad` / `Todo` | Notepad tabs (JSON) and the to-do list (a `todo.txt` synced both ways). Opt-in. |
| `CalendarEvents` / `Holidays` | Your own events with recurrence and reminders; public holidays per country. |
| `Pomodoro` | Pomodoro, stopwatch and countdown. Opt-in. |
| `Chrono` | Alarms (minute-aligned check, snooze/dismiss notification, sound) and world clocks for the Clock panel; the timer and stopwatch are `Pomodoro`'s. |
| `ScreenTime` | Focused time per app and title on every compositor, not counted while idle or locked: screen time (opt-in, with daily and per-app limits) and FocusTime (on by default, kept for good, minus `focusTime.excludeApps`), both stored by anod. |
| `Scratchpad` | Pinned commands (terminal or background), the prompt bar's parser, and the tabs over notes, to-do, clipboard and calendar ([docs/scratchpad.md](docs/scratchpad.md)). Opt-in. |

### AnoSpot

| Service | What it provides |
|---------|------------------|
| `AnoSpotState` | Aggregated state shared between the AnoSpot pill and its widgets. |
| `AnoSpotStash` | Manages the drag-and-drop stash directory ($XDG_RUNTIME_DIR/anoSpot or fallback) and the shelf's recent screenshots. |

## Configuration

All settings in `config.json`. GUI via Settings overlay (`qs -c ano ipc call settings toggle`) or standalone window (`qs -n -p settings.qml`). Both share the same page components and behave identically — including keyboard navigation:

| Key | Action |
|-----|--------|
| `Ctrl+K` | Open the command palette (search every config key) |
| `Up` / `Down` | Cycle nav rail (when no input is focused) |
| `Tab` / `Shift+Tab` | Cycle pages or default Tab traversal inside an input |
| `Ctrl+1`..`Ctrl+9` | Jump to page N |
| `Ctrl+0` | Jump to last page |
| `Esc` | Close the panel (overlay) or quit (standalone) |
| `Ctrl+Z` | Undo the last change made while Settings is open (resets included; up to 50), with a toast |
| any letter or digit | Start a search with it (when no field has focus) |

**Search (the field at the top of the page list, or `Ctrl+K`).** Search every setting by the words you see in Settings (card titles, control labels and descriptions) or by config key — case-insensitive, multi-word (every term must match somewhere), punctuation and spaces ignored ("wifi" finds Wi-Fi). Keys come live from the config; labels come from `modules/settings/settings-index.json` (generated, see *Keeping settings wired* below). Up/Down move the highlight, Enter jumps to the page that owns the key and scrolls to its card, Esc closes.

```
Ctrl+K → "event border"   → anoSpot.eventBorder.holdMs   → AnoSpot · Event border animation
Ctrl+K → "hotspot"        → network.hotspot.password     → Services · Wi-Fi privacy and hotspot
Ctrl+K → "lyrics"         → lyrics.dir                   → Services · Lyrics
Ctrl+K → "wallpaper rot"  → background.randomize         → Appearance · Wallpaper Rotation
```

Each page also has a per-page "Reset" affordance in its header (only visible when that page has overridden any keys), and the Home page (`AboutPage.qml`) has a global "Reset every setting" card. Both reset paths target only the user delta at `~/.config/anoshell/config.json`; bundled defaults are never written to.

### How config persistence works

There are two config files:

- **`~/.config/quickshell/ano/config.json`** — bundled defaults that ship with the shell. Read-only at runtime; nothing the shell does writes here.
- **`~/.config/anoshell/config.json`** — your per-machine delta. Sparse: only contains keys you've actually changed. **The Settings UI writes here.**

On startup the shell reads the bundle for defaults, then deep-merges your delta on top. This means:

- The user file is **portable** — copy it to another machine for an identical configuration without bringing the entire bundle along.
- Shell upgrades that bump bundle defaults reach you automatically for any keys you haven't customised.
- "Reset to defaults" (per-page or global, in Settings) deletes keys from the user file rather than writing the default value into it.

You can edit the user file directly if you prefer JSON over the GUI. The shell watches it with `watchChanges: true` — saves apply within ~100ms with no restart needed:

```json
// Example ~/.config/anoshell/config.json — only the keys you've customised
{
  "bar": {
    "layout": { "height": 38, "radius": 16 },
    "actions": { "leftClick": "settings" }
  },
  "anoSpot": {
    "enable": true,
    "position": "bottom"
  },
  "appearance": {
    "theme": { "source": "static", "static": "tokyo-night-dark" }
  },
  "nightLight": { "schedule": "times", "start": "21:00", "end": "07:00", "nightTemp": 3500 }
}
```

**Semantics**

- Plain objects merge recursively (your `bar.layout.height` doesn't wipe `bar.actions`).
- Arrays and scalars replace entirely (setting `disabledPanels: [...]` replaces the whole list).
- A malformed JSON file fires a desktop notification with the line/column of the parse error and the last-known-good config keeps applying — the shell never crashes on a stray comma.
- Removing a key from the user file reverts that key to the bundle default on the next reload.

### Settings pages

The Settings UI has 16 pages, opening on Home, each owning a set of top-level config keys. With `settings.style` = `book` (Home → Quick settings, or Appearance) it opens as the **Style Book** instead: the same cards in eleven chapters you leaf through, dressed by your desktop theme (see [configuration](docs/configuration.md)). Search (`Ctrl+K`, or just start typing) takes plain words — "make the bar smaller", "square corners" — as well as config keys. The "Reset" header button on each page only clears keys it owns; the global "Reset every setting" card on the Home page wipes the entire user delta.

| Page         | Owns                                                                                     | What you'll find there |
|--------------|------------------------------------------------------------------------------------------|------------------------|
| Home         | `user`                                                                                   | Quick settings (dark/light, patterns, rounded corners, text size, wallpaper), presets, export/import, backup & restore (through anod, same archives as `anos backup`), avatar picker, system info, the shell's QML errors (Errors card; their count shows on Home in the page list), credits, global "Reset every setting" card |
| Player       | —                                                                                        | Your level, rank, XP, streak, live HP/MP/stamina/lives, equipment and trophies; change your picture (`~/.face`) |
| General      | `audio`, `battery`, `time`, `notifications`, `interactions`, `sounds.*` (but `theme`), `session` | Volume protection, battery thresholds (with ordering warning), clock/date format with live preview, notification timeout/silent/max popups and per-app rules, logout & shutdown confirmation, scroll speed |
| Modules      | `disabledPanels`, `panelFamily`, `osd`, `screenCorners`, `revolver`, `pet`, `altSwitcher`, `apps`, `focusTime`, `taskView`, `media`, `compositor`, `displayManager`, `display.primaryMonitor`, `sounds.theme`, `bar.morphingPanels`, `search` | Searchable + categorised module enable/disable, OSD indicators, hot corners, app launcher options, launcher style (list, wheel and its face, app tree and its branches, card catalogue), compositor fallback, panel-family picker, advanced toggles |
| Bar          | `bar`, `bars`, `tray`                                                                    | A live preview of the bar, pill and dock you drag things in; edge picker, per-group module chips, click/scroll actions, layout sliders, weather, tray pinning |
| Dock         | `dock`                                                                                   | Position, style (pill/macOS), sizing, hover-reveal, window previews, pinned apps and their order |
| Sidebars     | `sidebar`                                                                                | Behavior toggles (instant open, keep loaded), which edge each sidebar opens from, Sidebar Panels (the same arrangement as the sidebars' edit mode, as a list), quick-slider sub-toggles, productivity toggles |
| AnoSpot      | `anoSpot`                                                                                | Position, per-widget visibility, click bindings, event border animation, drag/drop config + custom drop actions |
| Appearance   | `appearance`, `background`, `animations`, `desktopTheme`                                                 | Desktop theme (HUD, Mainframe, Neon Noir, Broadsheet; a switch per part, screen effect strength), Theme source (Material You / static) with hover-preview, Corners (on/off, roundness, a size per place), Fonts (six families, text size, a font per place), bezel preview, animation speed, wallpaper rotation |
| Overview     | `overview`, `scrolling`                                                                  | AnoView layout selector (11 cards); scrolling workspaces; infinite desktop |
| Services     | `ai`, `autostart`, `gameMode`, `performance`, `powerProfiles`, `network`, `vpn`, `nightLight`, `lyrics`, `calendar`, `resources`, `light`, `shell`, `weather` | Toggle and configure every optional service (see Optional services below) |
| Displays     | `cursor`, `icons`                                                                        | Monitor arrangement, mode, scale, rotation, VRR and profiles (through anod), cursor and icon themes |
| Keybinds     | `keyboard`                                                                               | Search, record, add, change or remove binds (Hyprland, niri, sway, mango, Umbriel); keyboard layouts |
| Atelier      | `atelier`                                                                                | Themes, looks, pieces, plugins, launcher faces, lock screens, power menus, desktop themes, wallpapers and rices: browse, preview, install, use, undo |
| Actions      | `actions`                                                                                | Macros: build, reorder, test and run step lists; the ring on Super+Ctrl+X (see docs/actions.md) |
| Updates      | `updates.channel`, `updates.autoCheck`                                                   | AnoShell's own updates: channel (Stable/Dev), daily check, Check now, the update on offer with its changelog and Restart now / Log out to finish; every version's changelog, searchable (see docs/updates.md; also a card on Home) |

Settings opens via `qs -c ano ipc call settings toggle`, the standalone window via `qs -n -p ~/.config/quickshell/ano/settings.qml` (or **AnoShell Settings** in your app launcher: `anod/install.sh` writes `anoshell-settings.desktop`; the window's app id is `anoshell-settings`, floating under the bundled Hyprland and niri rules), or `Super+,` (Hyprland default).

### Bar System

Each bar has a **form** (`full`, `fit`, `islands`, `notch`) and **groups** of
modules, each in a zone (`start`, `center`, `end`) and attached to the bar
body or detached as its own island. Switching forms animates live. End zones
read from the screen edge inwards. Full reference:
[docs/configuration.md](docs/configuration.md#bars).

```json
{
  "bar": { "style": "classic", "form": "full" },
  "bars": [{
    "id": "main",
    "edge": "top",
    "form": "full",
    "groups": [
      { "id": "start",  "zone": "start",  "modules": ["sidebarButton", "activeWindow"], "attached": true },
      { "id": "center", "zone": "center", "modules": ["workspaces"], "attached": true },
      { "id": "end",    "zone": "end",    "modules": ["clock", "battery", "network", "tray"], "attached": false }
    ]
  }]
}
```

A bar without `groups` still reads its older `modules.left/center/right`
lists. `bar.style: "pill"` (the default in the Ano family) makes the pill the
bar instead. Edit groups on Settings → Bar (drag chips between groups, detach a
group) or right-click a group on the bar. **Resize** there puts handles on
the groups and on the window and media titles, on any edge (lengths along the
bar: heights on a vertical one; see docs/configuration.md).

Bar modules: `sidebarButton`, `activeWindow`, `workspaces`, `clock`, `weather`, `battery`, `network`, `bluetooth`, `volume`, `tray`, `media`, `resources`, `keyboard` (alias `keyboardLayout`), `notifications`, `idle`, `privacy`, `gameMode`, plus the ones listed in the add menu (drives, downloads, updates, KDE Connect…).

### Panel Families
Switch entire layout presets atomically. A family is the set of modules it hosts, declared in `modules/common/PanelGate.qml` (`familyModules`); switching only loads/unloads the modules that differ. Turning a module off in Settings → Modules (or its own enable key) works in every family:

| Family   | Includes                                                                  | Best for                          |
|----------|---------------------------------------------------------------------------|-----------------------------------|
| `anos`    | Bar + Dock + both Sidebars + HUD + AI + Overview + Focus Time + Display Manager + everything | Default daily driver |
| `hefty`  | Same as `anos` minus Focus Time/Display Manager; morphing panels always on | Maximalist visual                 |
| `clean`  | Bar + Sidebars + clipboard/cheatsheet/calendar. No dock, hot corners, HUD | Focused work                      |
| `minimal`| Bar + bare overlays only. No sidebars, no dock, no HUD                    | Lightweight / external launchers  |

Connected mode and AnoSpot are available in every family.

Set via `panelFamily: "ano"|"hefty"|"clean"|"minimal"` in `config.json`, cycle with `Ctrl+Super+P`, or via `qs -c ano ipc call panelFamily cycle`. Switching plays a configurable ripple-transition animation (`familyTransitionAnimation: true`).

### Sidebar panels
Both sidebars hold movable panels (`sidebar.panels`): each sidebar is a set of tabs, each tab a
scrolling column of panels, and panels you don't use wait on a shelf. Press a sidebar's pencil (or
`qs -c ano ipc call sidebarLeft arrange` / `sidebarRight arrange`) to arrange them: both sidebars
open, and you drag a panel by its grip to another place, another tab, the other sidebar, "+ New tab"
or the shelf; its ⋮ menu does the same without dragging ("Move to the other sidebar" when both open
from the same edge). Drag a sidebar's inner edge to set its width (320–640 px,
`sidebar.leftWidth`/`rightWidth`) and a panel's bottom edge to set its height within its limits
(`sidebar.panelSizes`). Done or Esc ends it. Settings → Sidebars → Sidebar Panels has the same as a
list. The first start builds the layout from the old `sidebar.right.enabledWidgets`, once.

| Panel           | Purpose                                                            |
|-----------------|--------------------------------------------------------------------|
| `ai`            | AI chat (fills the free space)                                     |
| `translator`    | Translator (fills the free space)                                  |
| `systemButtons` | Uptime + reload/settings/session row                               |
| `quickSliders`  | Volume / Brightness / (optionally) Mic                             |
| `quickToggles`  | WiFi / Hotspot / BT / DND / Idle / NightLight pills (2, 3 or 4 to a row by width) |
| `networkDetail` | Bandwidth (rx/tx) + VPN status (auto-hides when both dormant)      |
| `media`         | Compact Mpris player (controls beside the track when wide)         |
| `notifications` | Recent notifications                                               |
| `calendar`      | Month grid                                                         |
| `screenTime`, `pomodoro`, `todo`, `notepad` | Shown while turned on (Settings → Sidebars → Productivity) |
| `systemInfo`    | CPU / RAM / battery and more: gauges, graphs, rings or bubbles (`sidebar.right.systemInfo.style`) |

The night-light pill has a chevron — tap the body to toggle, tap the chevron to expand an inline temperature slider (animated reveal).

### Theme system
Two color sources, switched via `appearance.theme.source`:

- **`materialYou`** (default) — `MaterialThemeLoader` derives Material 3 palette from the active wallpaper via matugen.
- **`static`** — `StaticThemeLoader` reads `assets/themes/<name>.json` (or user override `~/.config/anoshell/themes/<name>.json`). 75 themes ship in the bundle (dark + light variants of Catppuccin, Dracula, Nord, Tokyo Night, Gruvbox, Kanagawa, Rosé Pine, Ayu, Eldritch, Noctalia, Inir, plus Angel and Aurora, and Crystal Neuo's six materials).

Pick from Settings → Appearance → Theme grid (hover-preview, click-to-commit). Themes optionally export `glass_*` keys consumed by `Appearance.glassTokens` for translucent surfaces (RecordingOsd, AnoSpot pill, AnoSpot stash popout).

### AnoSpot (dynamic-island overlay)
Top/bottom/left/right pill overlay aggregating now-playing (Mpris), latest notification, recording indicator (with elapsed timer), clock/weather, workspace number, and battery. Compositor-agnostic (Hyprland + Niri). Click to expand into related panels; drag from a file manager to stage files for triage actions like sending via LocalSend.

```json
"anoSpot": {
  "enable": false,
  "position": "top",            // top | bottom | left | right (invalid → top)
  "widthPx": 420, "heightPx": 36,

  // Per-widget visibility
  "showMpris": true,
  "showNotification": true,
  "showRecording": true,
  "showClockWeather": true,
  "showWorkspace": true,
  "showBattery": true,
  "showTimer": true,             // live activity: a running countdown/pomodoro/stopwatch (click opens it)
  "showPrivacy": true,           // live activity: camera (green) / microphone (orange) dot, app name on hover
  "notificationTimeoutMs": 4000,

  // Brief morphs, each switchable: volume, brightness, mic, keyboard,
  // notification, charging, recording, device, download, screenshot.
  // Job-done ones (recording saved, download finished, screenshot taken)
  // open their file on click. Rank: one on show is only replaced by one of
  // at least its rank (levels < notification/device < charging < job-done;
  // the volume etc. always show at once).
  "transients": { "download": true, "screenshot": true /* , … */ },

  // Click bindings — each value is the IPC target opened by `qs -c ano ipc call <target> toggle`
  "actions": {
    "leftClick": "mediaControls",
    "rightClick": "controlPanel",
    "middleClick": "anoview",
    "scrollOnMpris": "audio"     // wheel on the Mpris widget → volume up/down
  },

  // Animated gradient halo that pulses on configured events
  "eventBorder": {
    "enable": true,
    "holdMs": 1500,
    "events": ["notification", "track", "recording", "workspace"]
  },

  // Drag-handle to reposition (release snaps to nearest screen edge)
  "draggable": true,

  // Auto-hide: "off", "always", or "smart" (only while a window overlaps it;
  // Hyprland and sway, elsewhere as always). Out when the pointer rests on the
  // edge (revealDelay ms), on a tap or swipe in from it, and for 2.5 s on events.
  "autoHide": "off",
  "revealDelay": 150,
  "revealOn": { "notification": true, "track": true, "workspace": true, "volume": true, "brightness": true },

  // Drag and drop
  "acceptDrops": true,
  "stashDir": "",                // empty = auto ($XDG_RUNTIME_DIR/anoSpot, /tmp/anoSpot-<UID> fallback)
  "dropTargets": [],             // user-defined custom action buttons; see below
  "shelfSize": 8                 // shelf: newest copies + screenshots beside the pins (0 = pins only)
}
```

Toggle from Settings → AnoSpot. Page warns when `anoSpot.position` collides with `bars[0].edge` (visual overlap likely).

#### Click bindings
| Trigger              | Default action                        | Configurable via                      |
|----------------------|---------------------------------------|---------------------------------------|
| Left click           | open the media center                 | `actions.leftClick`                   |
| Right click          | open Control Panel                    | `actions.rightClick`                  |
| Middle click         | open AnoView (overview)               | `actions.middleClick`                 |
| Wheel on Mpris area  | volume up/down                        | `actions.scrollOnMpris` (`""` = off)  |
| Click Workspace widget | open AnoView (overview)             | (hard-coded discoverability shortcut) |

Each `actions.*` value is the IPC target name; the dispatcher invokes `qs -c ano ipc call <target> toggle`. Set to `""` to disable.

#### Drag and drop
Drop files (or any `text/uri-list` payload) on the pill to stage them in an ephemeral stash directory. The popout opens with a thumbnail-grid view of the staged items, per-item × removal, and an action toolbar.

Built-in actions:

| Action       | Behavior                                                 | Requires                          |
|--------------|----------------------------------------------------------|-----------------------------------|
| LocalSend    | mDNS + /24 sweep for LocalSend devices, then send each staged file to the picked device | `python3`, `curl`, `openssl`, `iproute2` (all standard) |
| Open         | `xdg-open` each staged item with the user's default app  | `xdg-utils`                       |
| Copy path    | Newline-joined absolute paths to the wl-clipboard        | `wl-clipboard`                    |
| Move to…     | zenity directory picker, then `mv` each item there       | `zenity`                          |
| Reveal       | `xdg-open` the parent directory in the user's file manager | `xdg-utils`                     |
| Clear all    | Empty the stash and close the popout                     | —                                 |

#### Shelf
The same popout is a shelf: below the dropped files, your pins (the clipboard's pins, `clipboard-pins.json`; a pinned screenshot is copied in) and the `shelfSize` newest clipboard entries and screenshots. Click copies (`wl-copy`, pictures with their MIME type), drag out drops the file (`text/uri-list`) or the text into another app, the corner pin pins/unpins. Open it with `qs -c ano ipc call shelf toggle` or a click action set to `"shelf"`.

Stash directory resolution order:
1. `Config.options.anoSpot.stashDir` if non-empty (explicit override)
2. `$XDG_RUNTIME_DIR/anoSpot` (preferred — per-user, ephemeral, auto-cleaned at logout)
3. `/tmp/anoSpot-<UID>` (fallback if `XDG_RUNTIME_DIR` is unset)

The directory is created on first use. Originals are never moved; AnoSpot stages copies and acts on those copies.

#### Custom drop actions
Add user-defined buttons to the popout footer via `Config.options.anoSpot.dropTargets[]`. Each rule:

```json
{
  "name":    "Encode for web",
  "icon":    "compress",          // any Material Symbols name
  "action":  "shell",             // "exec" = argv-split (safe, no shell) | "shell" = bash -c
  "command": "ffmpeg -i {path} -c:v libx264 -crf 28 {dir}/{name}.web.mp4",
  "perItem": true                 // true = invoke once per staged item; false = once with full set
}
```

Placeholder substitution:

| Placeholder | Substituted with                              |
|-------------|-----------------------------------------------|
| `{path}`    | First item's full absolute path               |
| `{name}`    | First item's basename                         |
| `{dir}`     | First item's parent directory                 |
| `{ext}`     | First item's extension (without leading dot)  |
| `{paths}`   | Newline-joined absolute paths (full set)      |
| `{names}`   | Newline-joined basenames (full set)           |

Action modes:
- **`exec`** — Splits `command` on whitespace, substitutes each arg individually, runs the resulting argv directly. No shell, no globs, no pipes. Safe for paths with spaces or special characters.
- **`shell`** — Runs `command` via `bash -c`; pipes, redirects, and globs work. Each placeholder becomes a variable (`{path}` → `${ANO_PATH}`, also `ANO_NAME`, `ANO_DIR`, `ANO_EXT`, `ANO_PATHS`, `ANO_NAMES`), so a file name is never run as shell code. Quote it (`"{path}"`) for names with spaces.

Edit the rule list in Settings → AnoSpot → "Custom drop actions" — fields, add, remove, and a built-in placeholder cheat-sheet.

#### Event border animation
The pill renders a gradient halo behind itself that pulses when configured events fire. Subscribe/unsubscribe per event type via `eventBorder.events` (e.g. drop `"workspace"` if it's too chatty for your workflow). Hold duration controls how long the halo stays visible before fading.

> **Renamed** from `ActivSpot`. If your existing `config.json` still uses the old `activSpot` key, it is migrated automatically on first start (values copied to `anoSpot`, old key removed; one-shot, idempotent).

### Overview (AnoView)
Layouts: `smartgrid`, `justified`, `bands`, `masonry`, `hero`, `spiral`, `satellite`, `staggered`, `columnar`, `vortex`, `random`

`overview.liveThumbnails` (Settings → Overview): `off` (default, one still frame per window), `hovered` (only the hovered or selected window streams) or `all` (the first 12 stream). Covers the overview, the task view and the Alt+Tab list, and streams only while the view is open; the fan switcher is always live.

### AI sidebar
Chats as tabs, run by anod: HTTP providers (OpenAI, Anthropic, Gemini, OpenRouter, Groq, Mistral, DeepSeek, xAI, local Ollama and LM Studio, or your own), pi, and your own ACP agents. Work mode lets an agent act in a folder with an approval card per step, optionally inside a sandbox. Commands: `/model`, `/key`, `/clear`, `/temp`, `/prompt`, `/save`, `/load`, `/engine`, `/mode`, `/cd`. See [docs/ai.md](docs/ai.md).

### Optional services
All of the following are **disabled by default**. Enable from Settings → Services or by editing `config.json` directly.

| Block | Purpose | Notable keys |
|---|---|---|
| `gameMode.enable` | Bar indicator while a game holds GameMode | — |
| `performance` | Performance mode: what turns it on (`onGameMode` on by default, `onFullscreen`, `apps` globs) and what it pauses | `stopAnimations`, `stopBlur`, `stopVisualizers`, `holdPopups`, `stopShadows`, `hidePieces`, `slowPolling` + `pollInterval`, `manual`; Hyprland: `hyprAnimations`, `hyprBlur`, `hyprShadows` (on), `hyprGaps`, `hyprRounding`, `hyprTearing` (off), restored after (docs/extras.md); IPC `performance toggle\|on\|off\|status` |
| `sounds` | Sound effects: login, notifications, panels, alerts (all off) | `volume`, `alertThreshold`, `alertGap`; IPC `sounds play <name>` |
| `autostart.entries` | Startup applications anod starts once per login | `[{desktopId \| command, enabled, delayMs}]` |
| `powerProfiles.restoreOnStart` | Restore last `power-profiles-daemon` profile on shell start | `preferredProfile` (auto-populated when you change profiles) |
| `network.usage` | Per-interface rx/tx polling for the sidebar bandwidth panel | `intervalMs`, `historyLength` |
| `network.hotspot` | WiFi tethering toggle backed by `nmcli` | `ssid`, `password` (auto-generated on first enable), `hidden` (don't broadcast the name) |
| `network` | Wi-Fi names and lists ([configuration](docs/configuration.md#hidden-networks-and-covered-names)) | `maskNames` (dots instead of names), `hiddenNetworks` (names left out of the lists) |
| `vpn` | VPN status and connect/disconnect for tailscale/netbird/warp/wireguard/custom ([VPN](docs/configuration.md#vpn)) | `enable`, `providers[]` (empty: automatic), `notifyOnChange` |
| `calendar` | KHal/CalDAV pull into the calendar panel | `upcomingDays`, `externalSync.{enable, refreshMinutes, sources[]}` |
| `lyrics` | Synced lyric overlay in MediaControls + AnoSpot | `enable`, `backend`, `dir` |
| `apps` | Default apps for binds (`anos run …`) and shell actions ([configuration](docs/configuration.md#default-applications)) | `terminal`, `browser`, `fileManager`, `launcher` (`anoshell`/`custom`), `launcherCommand` |
| `nightLight` | warm-shift: hyprsunset on Hyprland, wlsunset on niri and sway | `enable` (on now), `schedule` (off/sun/times), `start`, `end`, `fade` (min), `dayTemp`, `nightTemp`, `latitude`, `longitude`, `gamma`, `outputs` |
| `search` | The launcher ([launcher](docs/launcher.md), [providers](docs/extras.md#launcher-providers), [plugins](docs/plugins.md)) | `style` (`list`/`wheel`/`trie`/`catalogue`), `face` (the wheel's; `""` plain), `branchStyle` (`auto`/`organic`/`circuit`/`chart`/`constellation`), `launchCounts`, `recentApps`, `plugins.<provider>`, `userPlugins` |
| `lock` | Who locks (`locker`: `shell` everywhere with the session lock protocol, or `external` running `externalCommand`), the lock screen package, the intro and arranged layouts ([lock screens](docs/lockscreens.md)) | `locker`, `externalCommand`, `screen`, `intro` (none/waves/padlock/portal), `layouts.<id>` |
| `lock.notifications` | Mirror notifications onto the lock screen | `maxItems` |
| `terminal` | Terminal looks (one marked include per terminal) and prompt styles ([terminal](docs/terminal.md)) | `enable`, `apps.<kitty\|foot\|ghostty\|alacritty>`, `background`, `opacity`, `blur`, `padding`, `cursor`, `font.family`, `font.size`, `prompt` (own/segments/minimal), `shells` |
| `scrolling` | Scrolling workspaces through anod's managed compositor file ([workspaces](docs/workspaces.md)) | `workspaces` (`[{id, direction}]`), `columnWidth` (0 = default), `apps` (`[{app, width}]`) |
| `lock.osk` | On-screen keyboard for password entry | — |
| `lock.statusRow` | Battery + WiFi + clock chips on the lock screen | — |
| `lock.dim` | Auto-dim the lock background after idle | `idleMs`, `opacity` |
| `lock.passwordInput.expandOnFocus` | Animate the password field on focus | — |
| `anoSpot.showLyrics` | Swap track title for the current lyric line | requires `lyrics.enable` |
| `anoSpot.workspaceHoverPreview` | Hover the workspace pill to see live thumbnails | `openDelayMs`, `closeDelayMs`, `thumbnailWidth`, `thumbnailHeight` |
| `dock.previews` | Rest on a running app in the dock to see its windows as live thumbnails (up to 6); click focuses, middle-click closes | — |
| `appearance.theme` | Switch between dynamic Material You and bundled static themes | `source` (`materialYou`/`static`), `name` (theme name; see [the bundled themes](docs/looks.md#the-bundled-themes)) |

`appearance.theme.source = "static"` activates the StaticThemeLoader, which reads `assets/themes/<name>.json` (or `~/.config/anoshell/themes/<name>.json` to override). 75 themes ship in the bundle (Catppuccin, Dracula, Nord, Tokyo Night, Gruvbox, Kanagawa, Rosé Pine, Ayu, Eldritch, Noctalia, Aurora, Inir, Angel, Crystal Neuo's six materials — most with dark/light variants).

### Module Enable/Disable
Every module is toggleable via the `disabledPanels` array (the modules you've switched off; an old `enabledPanels` list is still read) or the Modules settings page, in every panel family. A module loads only when its family hosts it, you haven't switched it off, its own feature key (e.g. `dock.enable`, `focusTime.enable`) is on, and the compositor supports it — see `modules/common/PanelGate.qml`. Disabled modules are never even compiled.

### Keeping settings wired (developers)
- Every key lives in the schema (`modules/common/Config.qml`), the bundled defaults (`config.json`) and is read by runtime code outside `modules/settings/`.
- Runtime code changes settings only through `Config.setNestedValue("a.b", value)`; it is a no-op when the value doesn't change, so controls echoing their initial value never write.
- Per-bar fields in `bars[]` are `null` to follow the global setting.
- After adding or renaming a control or key, run:

```sh
python3 scripts/dev/settings-index.py   # regenerate the palette label index
python3 scripts/dev/settings-audit.py   # exit 1 on dead, undeclared, mismatched keys or a stale index
```

## IPC Commands
```bash
qs -c ano ipc call <target> <method>
```
| Target | Methods |
|--------|---------|
| `bar` | `toggle`, `open`, `close` |
| `sidebarLeft` / `sidebarRight` | `toggle`, `open`, `close` |
| `anoview` | `toggle`, `open`, `openLayout <layout>`, `close` |
| `overviewWorkspacesToggle` | `toggle` (workspace-strip overview) |
| `settings` / `settingsStandalone` | `toggle`, `open`, `close`, `page n`, `palette query`, `reveal key` (open on a setting's card), `status` / `open` |
| `audio` | `toggleMute`, `toggleMicMute`, `increment`, `decrement` |
| `brightness` | `increment`, `decrement`, `status` (per screen: percent, backlight or DDC, as JSON) |
| `mpris` | `pauseAll`, `playPause`, `previous`, `next` |
| `idle` | `toggle`, `enable`, `disable` |
| `hud` | `toggle`, `open`, `close` |
| `session` | `toggle`, `open`, `close`, `status` (JSON), `choose key` (tests: only with `ANOSHELL_POWER_DRYRUN=1`) |
| `actions` | `run name` (queued if one runs), `list`, `ring` (toggle) |
| `dock` | `toggle`, `pin`, `unpin` |
| `notifications` | `toggleDnd`, `setDnd on`, `clearAll`, `status`, `list`, `reply id text` |
| `config` | `get key`, `set key json`, `reset key`, `undo` (a JSON array must start with a space, `' ["a","b"]'`: `qs ipc call` splits an argument that starts with `[`) |
| `focus` | `toggle`, `on`, `off`, `status` (bar away + Do Not Disturb) |
| `undo` | `last`, `list` (the Undo toast after a removal) |
| `dropTerminal` | `toggle`, `open`, `close`, `status` (Super+Shift+T; [extras](docs/extras.md#dropdown-terminal)) |
| `pieces` | `add id`, `remove id`, `place id col row`, `move uid col row`, `list`, `grid`, `next`, `prev`, `page n`, `edit`, `done` |
| `clock` | `toggle`, `open`, `close`, `countdown seconds`, `stopwatch`, `dismiss`, `snooze`, `next` |
| `shelf` | `toggle`, `open`, `close` (the pill's shelf) |
| `performance` | `toggle`, `on`, `off` (performance mode by hand), `status` |
| `sharePicker` | `pick`, `pending`, `cancel` (used by `anos share-pick`, not by hand) |
| `clipboard` / `cliphistService` | `toggle`, `open`, `close` / direct cliphist actions |
| `altSwitcher` | `open`, `toggle`, `hide`, `next`, `prev`, `activate` |
| `search` | `toggle`, `open`, `close`, `status` (what's on screen, as JSON), `actions id` (an app's actions menu, as a right-click) |
| `launcher` | `style id` (`list`, `wheel`, `trie`, `catalogue`), `status` (query, results, style, face, as JSON), `query text`, `launch id`, `app id` |
| `taskView` | `toggle`, `open`, `close` |
| `mediaControls` | `toggle`, `open`, `close` |
| `controlPanel` | `toggle`, `open`, `close` |
| `weatherPanel` | `toggle`, `open`, `close` |
| `powerPanel` | `toggle`, `open`, `close`, `status` (battery, power profile and the session menu; the bar's battery click) |
| `osd` | `test indicator value icon` (shows an OSD without touching a device), `status` (JSON) |
| `anospot` (tests) | `testTransient kind value` (a level capsule without a device), `transient` (JSON) |
| `calendar` | `toggle`, `open`, `close` |
| `recordingOsd` | `toggle`, `open`, `close` |
| `cheatsheet` | `toggle`, `open`, `close` |
| `lock` | `lock` (or `lock.externalCommand`), `status`, `preview id`, `endPreview`, `previewDenied` (tests: a played wrong password in a preview), `editLayout id`, `endEditLayout`, `layout id` |
| `desktopTheme` | `set id` (`""`: none), `pick id` (on, or off when it's the one on), `status` (what the shell resolves, as JSON), `overriddenBy key` |
| `wallpapers` / `wallpaperSelector` | `apply path` / `toggle` |
| `ai` | `run "text or /command"` |
| `panelFamily` | `cycle`, `set family` |
| `shell` | `reload`, `quit` |
| `screenCorners` | `enable`, `disable`, `toggle` |
| `revolver` | `toggle` (the corner revolver, on the focused screen) |
| `workspaceDisc` | `arrange` (resize mode on/off), `layout` (where everything is, JSON) |
| `screenshot` | `region`, `window`, `screen`, `ocr`, `delayed mode seconds`, `cancel`, `last`, `edit path` (or `edit last`: the newest shot, in the editor `screenshot.editor` names), `editorState` (the open editor, JSON, for tests) |
| `screenSearch` | `toggle`, `open`, `close`, `from source` (`region`, `window`, `screen`, `all`, `file`, `paste`), `take what` (a link, a `file://` address or text), `piped` (used by `anos lookup`), `state` (picture search) |
| `pet` | `act behaviour`, `editor`, `state` (the desktop pet) |
| `focusTime` | `toggle`, `open`, `close` |
| `displayManager` | `toggle`, `open`, `close` |
| `antiFlashbang` | `toggle`, `enable`, `disable` |
| `niriKeybinds` | `reload` (re-parse KDL) |
| `minimize` | `toggle` (Niri minimize emulation) |
| `zoom` | `zoomIn`, `zoomOut` |
| `TEST_ALIVE` | _(no methods — existence check)_ |

## Keybinds (Hyprland)

The shared binds (the same chords on every compositor) are anod's generated file (`~/.config/hypr/ano-managed-binds.lua` on Hyprland), changed in Settings → Keybinds ([docs/keybinds.md](docs/keybinds.md)). Your own Hyprland binds: `~/.config/anoshell/compositors/hyprland/keybinds.lua`, loaded after them (`hl.unbind` takes a shared chord back).

### QuickShell UI Toggles
| Key | Action |
|-----|--------|
| `Super` (tap) | Search/launcher |
| `Super+Tab` | Overview (AnoView) |
| `Super+`` ` | Task view (arrows or `hjkl`, Tab for recent windows, `1`–`9`, Delete, Esc) |
| `Super+B` | AI sidebar (AI chat, notifications; either edge, [docs/sidebars.md](docs/sidebars.md)) |
| `Super+N` | Controls sidebar (either edge) |
| `Super+A` | App search |
| `Super+I` | Control panel |
| `Super+,` | Settings |
| `Super+Shift+I` | HUD |
| `Alt+V` | Clipboard history |
| `Super+O` | Media center: what's playing, lyrics, players, per-app volume ([docs/extras.md](docs/extras.md#media-center)) |
| `Super+X` | Session menu |
| `Super+/` | Cheatsheet |
| `Super+Shift+B` | Toggle bar |
| `Super+Alt+B` | Pill: show / tuck (auto-hide) |
| `Super+Alt+Shift+B` | Bars: show / tuck (auto-hide) |
| `Super+Shift+D` | Toggle dock |
| `Super+Shift+W` | Weather panel |
| `Super+Shift+F` | FocusTime tracker |
| `Super+−` / `Super+=` | Zoom out / in |
| `Ctrl+Super+D` | Display manager |
| `Ctrl+Super+T` | Wallpaper selector |
| `Ctrl+Super+B` | Anti-flashbang shader |
| `Ctrl+Super+P` | Cycle panel family |
| `Ctrl+Super+R` | Restart QuickShell |
| `Super+D` | Launcher: AnoShell's, or your own command (a rofi script, `vicinae toggle`, …) (Settings → Modules → Default Applications → Launcher; `anos run launcher`) |

### Pyprland (optional; these binds do nothing without it)
| Key | Action |
|-----|--------|
| `Super+Shift+T` | Dropdown terminal (AnoShell's own, every compositor: [docs/extras.md](docs/extras.md#dropdown-terminal)) |
| `Super+M` | Toggle minimized workspace |
| `Super+Shift+-` | Minimize/restore window |
| `Ctrl+Super+L` | Fetch lost windows |

### Screenshots & Capture
| Key | Action |
|-----|--------|
| `Super+Shift+S` | Region screenshot |
| `Super+Shift+X` | OCR (text recognition) |
| `Super+Shift+G` | Search a picture: from the screen, a file, the clipboard, a drop or a link |
| `Super+Shift+R` | Screen recording |
| `Super+Shift+C` | Color picker |
| `Print` | Full screenshot to clipboard |
| `Shift+Print` | Region screenshot (a card offers copy, save, edit, delete) |

### Window Management
| Key | Action |
|-----|--------|
| `Super+Space` | Toggle floating |
| `Super+F` | Fullscreen |
| `Super+S` | Toggle split |
| `Super+Q` | Kill active |
| `Super+C` | Center window |
| `Super+G` | Toggle group |
| `Super+Alt+A` | Toggle special workspace |
| `Super+Ctrl` (tap) / `Super+Ctrl+I` | Infinite desktop on/off for this workspace |
| `Super+Alt` + drag | Pan the infinite desktop |
| `Super+Shift+A` | Move to special workspace |
| `Super+1-0` | Switch workspace 1-10 |
| `Super+Shift+1-0` | Move to workspace 1-10 |

### Session
| Key | Action |
|-----|--------|
| `Super+L` | Lock screen |
| `Super+Shift+L` | Suspend |
| `Super+Alt+F1` | VM mode (disable keybinds) |

## External Packages

### Required
| Package | Purpose |
|---------|---------|
| `quickshell` (tested with 0.3.2) | Shell framework |
| `awww` + `awww-daemon` | Wallpaper engine |
| `matugen` ≥4.0 | Material You color generation; the Theme studio |
| `jq` | JSON parsing in scripts |
| `brightnessctl` | Screen backlight |
| `NetworkManager` (`nmcli`) | WiFi/Ethernet, USB/Bluetooth tethering, mobile broadband, VPN/WireGuard connections (a VPN plugin such as `networkmanager-openvpn` for its type) |
| `cliphist` + `wl-clipboard` | Clipboard, AnoSpot Copy-path action |
| `curl` | HTTP (weather, AnoSpot LocalSend send) |
| `openssl` | Random fingerprint for AnoSpot LocalSend |
| `iproute2` (`ip`) | Network introspection for AnoSpot LocalSend discovery; the default route (which wired/tether link carries traffic) |
| `libnotify` | Notifications, AnoSpot LocalSend status messages |
| `python3` | Scripts (general + AnoSpot LocalSend discovery/send) |
| `xdg-utils` (`xdg-open`) | AnoSpot Open / Reveal actions |

Sway (1.12+), Mango (0.18), labwc (0.20) and Umbriel (1.1; the backend also runs on 1.0) sessions have their own backends and bundled configs (`external/sway/ano.conf`, `external/mango/ano.conf`, `external/labwc/`, `external/umbriel/ano.toml`); see [docs/compositors.md](docs/compositors.md). Sway needs `swaymsg` (part of sway), Umbriel its `umbriel` CLI (part of umbriel); Mango and labwc need nothing extra (labwc users with a `<privilegedInterfaces>` block must allow the protocols listed there).

For the Niri session specifically, **niri ≥ 26.04** is required — `~/.config/niri/ano.kdl` uses the `background-effect { blur }` and window-rule `popups { … }` blocks introduced in 26.04 for visual parity with Hyprland-Ano.

### Recommended
`oo7` or another Secret Service (password storage for your apps; AnoShell starts no keyring, `anos doctor` checks one answers — oo7: `systemctl --user enable --now oo7-daemon.service`), `xwayland-satellite` (X11 apps on niri; niri starts it itself), `pyprland` (minimize, lost windows), `pywal` (terminal colors), `ddcutil` (external monitors), `cava` (spectrum), `zenity` (file picker — required for AnoSpot's "Move to…" action), `ydotool` (paste), `translate-shell` (translator), `wf-recorder` (screen recording — drives AnoSpot's recording widget), `xdg-desktop-portal-*` (one of `-gtk`/`-kde`/`-hyprland` — file open/screenshare integration; almost always already installed by the desktop)

### Optional
`ffmpeg`, `hyprpicker`, `qalc` (calculator), `grim`+`slurp` (screenshot), `hyprsunset` (night light on Hyprland), `wlsunset` (night light on niri and sway), `localsend` (the GUI app — only needed on the **receiving** device for AnoSpot's LocalSend action; the sender side ships ready-to-use scripts in `scripts/anoSpot/`)

### AnoSpot dependency map
Each AnoSpot widget/action and the underlying tool that makes it work:

| Surface                  | Provided by                                                |
|--------------------------|------------------------------------------------------------|
| Mpris widget             | Mpris D-Bus (any modern player); `playerctl` recommended    |
| Notification widget      | `libnotify`-emitted notifications via the QS service       |
| Recording widget         | a recorder: `gpu-screen-recorder`, `wl-screenrec` or `wf-recorder`; `ffmpeg` (finish thumbnail), `gio` (Discard to trash), `pactl` (system + mic mix) |
| Battery widget           | UPower D-Bus (standard on every Linux desktop with a battery) |
| Workspace widget         | `CompositorService` → Hyprland or Niri IPC                 |
| Clock/Weather widget     | Built-in `DateTime` + `Weather` services                   |
| Timer activity           | Built-in `Pomodoro` service (Clock panel, timer piece, sidebar card) |
| Privacy activity         | PipeWire (Quickshell); `anod` for cameras opened directly  |
| Download transient       | `anod` (downloads watcher); `xdg-open` to open the file    |
| Screenshot / recording transient | the screenshot / recorder services; `xdg-open` to open the file |
| Click bindings           | QuickShell IPC (`qs -c ano ipc call …`); no external deps  |
| Drag handle              | Qt `MouseArea`; no external deps                           |
| Drop target              | QML `DropArea` (Wayland data-device protocol)              |
| Stash                    | bash + `cp`/`rm`/`stat`/`du`/`mkdir`/`ls` (coreutils)      |
| Shelf                    | `cliphist` + `wl-clipboard` (copy, pins); drag-out via the Wayland data-device protocol |
| Action: LocalSend        | `bash`, `python3`, `curl`, `openssl`, `iproute2`           |
| Action: Open / Reveal    | `xdg-utils` (`xdg-open`)                                   |
| Action: Copy path        | `wl-clipboard` (`wl-copy`)                                 |
| Action: Move to…         | `zenity` (file picker) + coreutils `mv`                    |
| Action: Custom           | whatever your rule's `command` invokes                     |

If any dependency is missing, the corresponding action shows a `notify-send` failure message but the rest of AnoSpot keeps working.

### System integration dependency map
What each feature needs from the system (`anos doctor` checks the binaries):

| Feature | Needs | Without it |
|---------|-------|------------|
| Apps launched in their own unit (dock, launcher, default apps) | a systemd user manager (`systemd-run`, `systemctl`), else `setsid` (util-linux) | plain detached launch |
| Password prompt (polkit) | `polkit` (polkitd; `pkaction` for Details), `procps-ng` (`pgrep`, `ps`) for the pkexec command in Details; no other agent running (e.g. hyprpolkitagent) | another agent answers, Settings says so |
| Blur behind the polkit prompt (`polkit.blur`) | the bundled Hyprland/niri layer rules for `quickshell:polkit` / `quickshell:polkitPlain` | the compositor's own rules decide |
| Sensitive clipboard entries skipped | `wl-clipboard` (`wl-paste --watch`) + `cliphist` (verified with 0.7.0) | password-manager copies land in the history |
| Privacy: microphone, PipeWire cameras | PipeWire + WirePlumber | not shown |
| Volume bar module (`volume`), output/input device pickers (Settings → General → Audio, sidebar, control panel) | PipeWire + WirePlumber | no volume, no devices listed |
| Privacy: cameras opened directly | anod running (inotify on `/dev/video*`, no packages) | only PipeWire cameras shown |
| System figures (CPU, memory, network, temperature, disk; bar, sidebar, pieces) | anod running (reads `/proc` and `/sys`; no packages) | the shell reads them itself (more work in `qs`) |
| GPU figures | anod running; AMD (amdgpu) and Intel (i915, xe) need no packages; NVIDIA needs `nvidia-smi` (`nvidia-utils`) | no GPU shown (NVIDIA: the name only); without anod, AMD only |
| Privacy: screen sharing | Hyprland (screencast events); portal casts via `xdg-desktop-portal` + `-hyprland` (or `-gnome` on niri) and PipeWire | not shown (a browser sharing its own tab is never visible to the desktop) |
| System events (network, devices, logind lock, GameMode, KDE Connect) | anod running (its D-Bus and udev watchers; `godbus`, no packages) | the shell runs `nmcli monitor`, `udevadm monitor`, `gdbus monitor`, `dbus-monitor` itself |
| Long-running helpers (`hyprsunset`, `wlsunset`, `cava`; without anod also `nmcli monitor`, `udevadm monitor`) | `setpriv` (util-linux): started with `--pdeathsig TERM` so they end with the shell, even a killed one | the helper fails to start |
| Network (bar `network`, sidebar, Network Orbit, Settings → Services → NetworkManager VPNs) | NetworkManager running; Quickshell's `Quickshell.Networking` module (part of Quickshell when built with its network module, the default; reads Wi-Fi state and networks over NetworkManager's D-Bus); `nmcli` (scans, connect, hotspot, wired links, VPN and WireGuard profiles, `nmcli monitor`); `ip` (iproute2) for the link carrying traffic; a NetworkManager VPN plugin (e.g. `networkmanager-openvpn`) for that VPN type | no networks listed; a VPN type without its plugin won't connect |
| Brightness (OSD keys, sliders, `brightness` IPC) | `brightnessctl` for backlights; `ddcutil` (and the `i2c-dev` module) for external monitors over DDC/CI | that screen gets no slider (an external screen without DDC is left alone) |
| Removable drives (bar module `drives`) | `udisks2` (`udisksctl`), `util-linux` (`lsblk` ≥ 2.37 for `MOUNTPOINTS`), udev (`udevadm`: systemd-udev or eudev), `libnotify` (`notify-send`) | no drives listed / no notifications |
| Night light (Settings → Services, bar/pill module `nightlight`, sidebar toggle) | Hyprland: `hyprsunset` (warms every monitor); elsewhere `wlsunset` and a compositor with wlr-gamma-control (niri, sway) | the toggle does nothing |
| Qt apps in the palette (`appearance.theme.qt`) | `qt6ct` (and `QT_QPA_PLATFORMTHEME=qt6ct`); `qt5ct` for Qt 5 apps; `kvantum` for the default Kvantum mode | Qt apps keep Qt's default look |
| Terminal colours (`appearance.theme.terminals`, docs/wallpaper.md) | the terminal (kitty, Ghostty, foot, Alacritty); `jq`; `pkill` (procps-ng) to recolour running kitty/Ghostty windows | that terminal keeps its own colours; without `pkill` only new windows change |
| Downloads (bar/pill module `downloads`) | anod running (inotify on the download folder from `user-dirs.dirs`, else `~/Downloads`); `xdg-utils` (`xdg-open`) to open | not shown |
| Keyboard layout catalogue (Settings → Keybinds) | `xkeyboard-config` (`/usr/share/X11/xkb/rules/evdev.xml`), anod running | no catalogue to pick from |
| Terminal looks (`terminal.enable`) | `jq`; kitty, foot, Ghostty or Alacritty; blur: Hyprland, or niri 26.04+, with anod's managed file in its config; font list: `fc-list` (fontconfig) | nothing applied / no blur / no font list |
| Pointer warp switch, niri xray (`cursor.warp`, `niri.xray`) | anod's managed file included in the Hyprland / niri config | the switch has no effect |
| Prompt styles (`terminal.prompt`) | `jq`; `git` for the branch; a Nerd Font for Segments; optional `starship` | no branch / boxes for the separators / the shell's own prompt code |
| Scrolling workspaces (`scrolling`) | Hyprland (built-in scrolling layout), niri or mango; anod running; anod's managed file in your compositor config (mango: the bundled config sources it) | unavailable on sway, labwc, Umbriel / nothing applied |
| Infinite desktop (Super+Ctrl tap on Hyprland, Super+Ctrl+I) | Hyprland, niri, sway, mango or Umbriel (their own IPC; sway: `swaymsg`, Umbriel: `umbriel`); edge push: Hyprland | unavailable on labwc |
| Desktop pet (`pet`) | nothing for the pet itself; window-top floors: Hyprland or sway; walking to the pointer: Hyprland; `sound`: `pipewire` (`pw-play`) | it stays on the bottom edge / doesn't follow the pointer / silent |
| Corner revolver (`revolver`) | `loginctl` (systemd-logind) for Lock; Shuffle wallpaper: anod's rotation, else `find` in the rotation folder; the other chambers use the shell's own panels and services | Lock does nothing |
| AI sidebar: HTTP chats | anod running (HTTP in Go, no extra binaries); network access to the provider's API, or none for Ollama / LM Studio on this computer; a key per provider in anod's secrets folder (`secrets/ai-<id>`, never in config); model lists cached in `$XDG_CACHE_HOME/anoshell/ai` for a day | the panel says anod isn't running / the reply ends with the provider's error ("… has no key", a network error) |
| AI sidebar: pi chats | `pi` (the pi coding agent) on PATH or in `~/.local/bin`, logged in with `pi auth`; anod keeps these chats' sessions in `$XDG_STATE_HOME/anoshell/ai/pi-sessions` | choosing pi says it isn't installed; HTTP chats still work |
| AI sidebar: pi work mode (approval cards) | `pi` as above; AnoShell's approval extension `ai/pi/anoshell-approvals.ts` (ships with the shell; pi loads it with `-e`); a socket per chat in `$XDG_RUNTIME_DIR/ano/ai` (must be yours and 0700, else a private temp folder); reads in `ai.sensitivePaths` (`~/.ssh`, keyrings, browser profiles, `.env`…) always ask; pi's `shellCommandPrefix` (its `settings.json`) is shown on command cards; your own pi extensions only when switched on (`ai.piExtensions`); with the sidebar closed a card also pops a notification (`notify-send`; `gdbus` closes it once answered) | a work chat refuses to run and says why (nothing is sent to the model); chat mode still works / the notification stays until dismissed |
| AI sidebar: your own harness (ACP agents) | any agent that speaks the Agent Client Protocol, started from its command: your `ai.harnesses` entries (command as a list or quoted words, never through a shell; `envSecrets` values from `secrets/ai-env-<name>`, the variable's name in lower case), plus Claude Code (`claude-code-acp`), Gemini CLI (`gemini --experimental-acp`), Codex (`codex-acp`) and OpenCode (`opencode acp`) when on PATH; log the agent in from a terminal first. In chat mode AnoShell refuses the agent's requests; the agent's own built-in tools may still run, in an empty folder (private per chat, never home); work mode serves its file reads/writes and commands through the approval cards (pi's rules: "for this chat" only for plain build/test/read commands, never the agent's "always") and turns its own permission requests into cards. **The agent decides what it asks about**: tools it runs inside itself without asking aren't gated (only pi's gate covers every tool). `anos doctor` lists the agents | the new-chat menu lists no agents / a chat with a missing agent says which program it can't find |
| AI sidebar: security wall (optional) | `bubblewrap` (`bwrap`), unprivileged user namespaces and **Landlock ABI 6+ (Linux 6.12+)**; ABI 9+ is better (path sockets refused by the kernel instead of found by a walk of home). With `ai.protection` set to `"wall"` a work chat's agent (pi, or an ACP agent and the commands AnoShell runs for it) runs inside a sandbox **as well as** the approval cards: your home and the system read-only, only the chat's project folder writable (plus a few of the agent's own session files) — except, as a best-effort git guard, what git outside would run from: the whole `.git` (no commits from a sandboxed chat; commit outside); for a worktree, the git folders its `.git` file points to; and from every repo the folder is in (its own and each one above it, so a repo made in the folder can't hide the outer repo's), the top folder or file in the chat folder holding its `core.hooksPath` hooks (e.g. all of `.husky`), a config file its git config includes, or a submodule (any gitlink in the index or `.gitmodules`: submodules are read-only). A missing one of these is made as an empty placeholder folder or file in the project first. A guarded path that goes through a link, a `core.hooksPath` that is the chat folder itself, or git taking over 3 s to read the folder's settings refuses the wall. Also: the agent's other state (snapshots, todos, logs, memory…) in private per-chat folders that vanish when the chat ends, a private `/tmp`, `ai.sensitivePaths` hidden (and `.env` files in the chat folder), local daemons hidden (docker, podman, zed, codex and pi relays…), no Wayland/X11/D-Bus/AnoShell/SSH-agent or other desktop sockets (Landlock refuses abstract sockets and sockets made outside), its own PID namespace, no signals out, no sudo (no new privileges). **The network stays on** (the agent needs its model's API), and that includes services on this computer listening on TCP: dev servers, Ollama, a browser's debug port. The agent can still read the rest of your home, and pi can read its own login (`~/.pi/agent/auth.json`). The agents' own settings, hooks, plugins and logins in your home (`~/.claude`, `~/.codex`, `~/.gemini`, `~/.config/opencode`, `~/.pi`) are read-only inside, so a login refresh there fails: log in again outside; pi's own `~/.pi/agent` gets a throwaway writable layer inside (`bwrap --tmp-overlay`, bubblewrap 0.10+ and overlayfs in user namespaces, else a pi wall chat refuses): its lock files work, nothing reaches the real folder, and a login refreshed inside is discarded, so you may have to log in to pi again. **What the agent writes can still run later, when *you* use the folder outside the sandbox:** project files (a `Makefile`, `package.json` scripts, `.envrc`, `.vscode/tasks.json`, agent project settings like `.claude/settings.json` or `.pi/settings.json`…) and repos it makes: `git init` in a subfolder, or in the chat folder itself when it has no `.git` yet. Their hooks and config run when you use git there. Review the diff before you run things there. A Claude Code session resumed outside runs unsandboxed with whatever the agent wrote into it, including your earlier sessions for that folder. Per preset — written through to your home: Claude Code this folder's `~/.claude/projects/<folder>/` session files (none if AnoShell can't confirm the folder's name there, then resume doesn't persist) and `~/.claude/history.jsonl`; Codex `~/.codex/history.jsonl` only (its sessions don't persist: a resumed session could bring back its approval and sandbox settings); OpenCode nothing: it gets a private copy of `opencode.db` and `auth.json` (that database also holds stored permissions, MCP commands and credentials), dropped when the agent exits, so its sessions don't persist and a login made inside is lost; Gemini nothing (its sessions don't persist); your own harnesses their `stateDirs`. Private per chat: Claude Code `shell-snapshots`, `todos`, `statsig`, `logs`, `session-env`, `file-history`, `debug`, `paste-cache` and the project's `memory/`; Codex `sessions/` and `log/`; Gemini `tmp/`; OpenCode its whole `~/.local/share/opencode/` (the copy) and `~/.local/state/opencode/`. Files AnoShell writes for an ACP agent stay inside the chat folder, and an agent's variables (its API keys, a terminal's env) are set only inside the sandbox (handed over in bwrap's environment, never on a command line; an `envSecrets` name like `LD_PRELOAD` that changes how programs load is refused). A pi wall chat writes only its own session folder (`pi-sessions/wall/<chat>`). A command card adds "Run outside the sandbox (once)" (click only, never remembered). Needs a project folder (`/cd`), not your home. `anos doctor` tries `bwrap --ro-bind / / true` and shows the Landlock ABI | a wall chat refuses to run and says why ("The sandbox isn't available: …"); it never falls back to the safety net |
| Workspace disc (`workspaceDisc`) | nothing beyond the compositor's workspaces; live window thumbnails: a compositor that lets the shell capture single windows (Hyprland) | an occupied chamber lists its windows' titles and icons instead |
| Gauge piece | CPU, memory, temperature (`/sys/class/thermal`) and disk (`df`) from the shell's resource sampling; battery: `upowerd` | that reading shows `--` |
| Bioma organisms (pieces `bioma-*`) | `qt6-5compat` (Qt5Compat.GraphicalEffects); weather and photoperiod: `curl` and Open-Meteo (`geocoding-api.open-meteo.com`, `api.open-meteo.com`, no key); media band: `cava` and an MPRIS player; disks: `df`; system organisms: `/proc`, `/sys`, `upowerd` for the battery, `pgrep`/`awk`/`sed`/`xargs` for cytoplasm; recent files: `~/.local/share/recently-used.xbel`; rings: `stat`, ext-idle-notify | the organism shows why it's empty |
| Location (Settings → Services → Location: weather, night light's sunset schedule, the Bioma pieces' sun and moon) | automatic: `geoclue` (the GeoClue 2 service, Wi-Fi/GPS) and `qt6-positioning` (its geoclue2 plugin); after GeoClue: nearby Wi-Fi with `nmcli`, `jq` and `curl` to `api.beacondb.net` (sends nearby access points' hardware addresses, `location.wifi`); fallback and city name: `curl` to `ip-api.com` (sends your IP address, city-level); manual: nothing | weather falls back to its city setting or wttr.in's guess; the sunset schedule waits |
| Notification history (`notifications.history`: search, filters, retention, rotation) | anod running (Go, no extra binaries) | nothing is kept past dismissal; notifications still show |
| System section styles and Bubble Monitor (`sidebar.right.systemInfo.style`, `bubbleMonitor`) | `df` (coreutils) for disk use; the CPU temperature from `/sys/class/thermal`; processes, apps and sensors: anod running (reads `/proc` and `/sys`, no extra binaries); apps grouped by window: pids from Hyprland or niri, else matched by app id | no disk or temperature card; the bubbles show only CPU, memory, temperature, network and disk |
| Weather warnings and rain soon (`bar.weather.alerts`) | anod running (HTTP in Go, no extra binaries) and a known location; network access to `nominatim.openstreetmap.org` (country lookup, once per place) and the country's feed: `api.weather.gov` (US), `api.met.no` (Norway), `api.brightsky.dev` (Germany), `feeds.meteoalarm.org` (rest of Europe); `libnotify` (`notify-send`); rain soon: `curl` to wttr.in (as the weather) | no warnings (other countries have no feed); no notifications |
| Music recognition (`musicRecognition.enable`) | `songrec` (uses Shazam's unofficial service), `pipewire` (`pw-record`), `libnotify` (`notify-send` ≥ 0.7.10 for the Copy/Search actions), `wl-clipboard` | "Not recognised: songrec gave no answer" |
| Device event pills (`deviceEvents`) | BlueZ (Bluetooth), PipeWire (audio output), udev's `udevadm` (USB; systemd-udev or eudev) | that kind of event isn't shown |
| Caps Lock / Num Lock OSD, lock screen Caps Lock warning | Hyprland: the bundled `Caps_Lock`/`Num_Lock` binds (non-consuming) and `hyprctl` (reads the main keyboard, so keyd and other virtual keyboards are fine); elsewhere: keyboard LEDs in `/sys/class/leds` (read only while locked; bind a key to `qs ipc call lockKeys refresh` for the OSD) | no lock-key OSD; no warning |
| AnoShell updates (`updates.channel`, `updates.autoCheck`, Settings → Updates, `anos update`) | anod running (or `anos update` itself), `git` and the checkout's remote; `go` to rebuild anod (else the bundled binaries); `libnotify` (`notify-send`) for the new-version notice | "Couldn't check" (offline); no notification; a package install is updated by its package manager |
| Package updates (`updates.enable`, bar module `updates`) | `pacman-contrib` (`checkupdates`); `paru` or `yay` for AUR counts; a terminal (Settings → Default apps) to run the update | no count / AUR not counted |
| Shell errors (Settings → Home → Errors, `anos doctor`) | anod running (reads Quickshell's log in `$XDG_RUNTIME_DIR/quickshell/by-pid/`) | the card says it needs anod; `anos doctor` reads the log itself |
| Freeing closed panels (sidebars, control panel; Settings after 30 s) | `/proc/meminfo` (released at once when the system runs low) | kept for 90 s after closing |
| Shell memory check (`anos doctor`) | `/proc/<qs pid>/maps` | check skipped when the shell isn't running |
| Secret Service check (`anos doctor`) | `busctl` (systemd); a Secret Service such as oo7 (`oo7-daemon.service`) or gnome-keyring | warns with the oo7 hint |
| Touchpad gestures (Settings → Gestures) | Hyprland, sway, mango or Umbriel; anod writes `ano-managed-gestures.*` there (mango: in its binds file), which the bundled configs load | the config's own gestures; the page is hidden on niri and labwc |
| VPN: connect as administrator | `pkexec` (`polkit`) and a password prompt | connects without administrator rights |
| Shared keybinds (every compositor) | anod writes `~/.config/hypr/ano-managed-binds.lua`, `~/.config/niri/ano-managed-binds.kdl`, `~/.config/{sway,mango}/ano-managed-binds.conf` and `~/.config/umbriel/ano-managed-binds.toml`, which the bundled configs include; anod reloads Hyprland, sway (`swaymsg`) and mango (its socket); niri and Umbriel reload by themselves; labwc's bundled `rc.xml` carries the defaults | the bundled config's own extras only |
| Atelier (Settings → Atelier, `anos atelier`) | anod running (downloads, checksums and archives in Go, no extra binaries); catalogs need the network | the page says anod isn't running; catalogs show the cached index |
| Quote piece (`quote`) | anod running (HTTP in Go, no extra binaries); network access to `icanhazdadjoke.com` (one plain-text request at most every 10 minutes, nothing about you but a generic `AnoShell-quote` user agent); cached in `$XDG_CACHE_HOME/anoshell/quote.json` | the piece says anod isn't answering; offline it keeps the last joke |
| News piece (`news`) | `curl` to `news.google.com` (RSS, no key; local news sends the place you set); source icons: Google's favicon service (`www.google.com/s2/favicons`, sends only the source's site; off with the widget's "Source icons" setting) | the widget says it couldn't reach Google News; no icons |
| Pieces: lyrics, world clock, palette, screen time | lyrics: as the Lyrics service (`lyrics.enable`; `curl` to lrclib.net / NetEase, `find` for local `.lrc`); world clock: `coreutils` (`date`), `sh` and `tzdata` (`/usr/share/zoneinfo`); palette: `wl-clipboard` (`wl-copy`); screen time: anod running and `screenTime.enable` | the piece says what's missing; the world clock marks an unknown zone; copying does nothing |
| Clock | the system clock; keep it synchronised (`systemd-timesyncd`: `sudo timedatectl set-ntp true`, or chrony) — `anos doctor` warns when it isn't | the clock drifts |
| EasyEffects quick toggle, presets and the Settings card (`audio.easyEffects.enable`) | `easyeffects` ≥ 7 running (its CLI: `-b`, `-p`, `-s`, `-l`, `-r`, `--audio-sharing`, `--microphone-monitoring`; a version without the last two hides those switches); the shell starts it only from the card's Start button | the pill stays hidden; the card says how to start it |
| Sound effects and battery sounds (`sounds.*`) | `pipewire` (`pw-play`); battery sounds: a sound theme (`sound-theme-freedesktop`) | silence |
| Startup applications (`autostart.entries`) | anod running; a systemd user manager (`systemd-run`, `systemctl`), else `setsid` (util-linux) | nothing starts at login |
| Performance mode for listed apps (`performance.apps`) | nothing (the compositor's window list) | — |
| Performance mode's Hyprland levers (`performance.hypr*`) | Hyprland with the Lua config (`hyprctl getoption`, `hyprctl eval`) | not applied (nothing happens on niri) |
| Game mode indicator, performance mode during games | `gamemode` (gamemoded; games run with `gamemoderun` or libgamemode), `dbus` (`dbus-monitor`), `systemd` (`busctl`) | performance mode only by hand or for fullscreen windows |
| Smart auto-hide (`anoSpot.autoHide`, `bar.autoHide.mode` `"smart"`) | a compositor that reports window geometry: Hyprland or sway | Smart works as Always (tucked until you point at the edge) |
| Palette cursors and icons | `librsvg` (`rsvg-convert`), `imagemagick` (`magick`) | the palette themes can't be built |
| Lock screen (`lock.locker` `shell`, `lock.screen`) | `pam` with `/etc/pam.d/login` (the password check, faillock included); a compositor with ext-session-lock-v1 (Hyprland, niri, sway, labwc, mango); `glib2` (`gdbus`) to lock on `loginctl lock-session` | Super+L and `qs ipc call lock lock` still lock; `loginctl lock-session` (session menu, idle tools) doesn't; no protocol: a notice and nothing locks |
| Power menu packages (`session.powerMenu`) | `systemd` (`busctl`) to ask logind whether hibernate works (`anos doctor` warns without it); the actions as for the built-in ring (`loginctl`, `systemctl`); the fonts and pieces some reuse from `lockscreens/` (shipped together); level, streak and rank: anod running | packages don't offer hibernate; a package that can't load falls back to the ring; no stats without anod |
| Game layer (lock screens, power menus, Settings → Player) | anod running; read access to faillock's record `/var/run/faillock/$USER` and `/etc/security/faillock.conf` (pam_faillock; the record is the user's own); `/proc`, `/sys/class/power_supply`, `/etc/os-release`; `systemd` (`systemctl --failed`) for the health score without a battery; active-time XP and the streak: Screen time or FocusTime on (FocusTime is by default); update XP: pacman (`/var/log/pacman.log`); "Critical!" flash: UPower battery; `anos doctor` reports the progress file | stats hidden without anod; lives hidden if the record can't be read; no failed-unit penalty without systemctl; no active-time XP with both Screen time and FocusTime off; no update XP off Arch; no flash without a battery |
| Lock intros (`lock.intro`) | screen capture in the compositor (`wlr-screencopy` or `ext-image-copy-capture`) for the still of the desktop | the wallpaper stands in for it |
| Lock screens ported from dhrruvsharma (`lock.screen` `zen`, `terminal`, `cosmos`, `wabisabi`, `wasteland`, `artdeco`, `cyberpunk`, `gothic`, `abyss`, `newspaper`, `sekiro`, `devaloka`, `xianxia`, `grimoire`, `siege`, `observatory`, `arcade`) | fonts the packages can't carry because their licences don't allow it (each bundles the rest in its `fonts/`, or `modules/lock/dh/fonts/` for shared ones, OFL/Apache, licences beside them): ESPACION (Astral), KogniGear, Electroharmonix (Black ICE); stats, lives and the unlock reward: anod running (`unlockTime` from `/etc/security/faillock.conf`); hold-to-confirm power buttons: `systemctl` (anod's reboot/shutdown hooks first, as in the session menu); `anos doctor` reports missing fonts (info) | the shell's own title or main font stands in; without anod the stats and lives are hidden and lockouts last "a while" |
| Desktop themes (`desktopTheme.id` `hud`, `mainframe`, `neon-noir`, `broadsheet`; Settings → Appearance → Desktop theme) | nothing new for the bar, layer, clock, fonts, corners, dressing, lock screen and power menu (their fonts ship in the packages); window styling: anod running (it writes the compositor's managed file; Hyprland, niri, sway, mango and Umbriel, each what it supports); the screen effect: Hyprland (its screen shader); the player level, street cred and Broadsheet's byline: anod; Broadsheet's wallpaper print: anod and `ffmpeg` (anod renders it once per wallpaper); optional fonts KogniGear and Electroharmonix (Neon Noir's clock digits and street name, not redistributable), `anos doctor` reports them (info) | without anod, no window styling and no player readout, and Broadsheet is plain newsprint (the paper's colour, no wallpaper print); the screen effect's switch is greyed out off Hyprland; Orbitron and Fragile Bombers stand in for the two fonts |
| External locker (`lock.locker` `external`) | whatever `lock.externalCommand` runs (`hyprlock` by default) | `qs ipc call lock lock` does nothing useful |
| KDE Connect (`kdeConnect.enable`, off by default; bar module "Phone") | `kdeconnect` with `kdeconnectd` running (the shell doesn't start it; every bundled compositor config does, when it's installed), `systemd` (`busctl`), `glib2` (`gdbus`), `util-linux` (`setpriv`); sending a file: `zenity` | no pill and no phone actions; a hung kdeconnectd shows as not answering |
| Fingerprint unlock (niri lock; `lock.fingerprint.enable`, off by default) | `fprintd` (`fprintd-list`, `pam_fprintd.so`) and at least one enrolled print (`fprintd-enroll`); the shell's own `modules/lock/pam/fprint` service, no faillock | password only |
| Launcher styles and faces (`search.style`, `search.face`) | nothing new (the wheel, app tree and catalogue are drawn by the shell; the faces' fonts come from the bundled lock screens); the Neon, Ensō and Luopan faces' lettering: the system's Noto Sans CJK JP, Noto Serif CJK JP and Noto Serif CJK SC (`noto-fonts-cjk`), `anos doctor` reports them (info) | another font stands in for those characters; a face that doesn't load gives way to the plain one |
| Launcher plugins (`search.userPlugins`; bundled `clipboard`, `websearch`, `files`, `kaomoji`, `unicode`, `keybinds`, `windows`) | nothing for the loader; `clipboard` needs `cliphist`; `files` needs `fd`; `kaomoji`, `unicode` and `keybinds` copy with `wl-copy` (`wl-clipboard`); `keybinds` needs anod | that plugin shows nothing (keybinds says anod isn't running) |
| Scratchpad & Pins (`scratchpad.enable`, off by default) | `wl-clipboard` (copy), `libnotify` (`notify-send`: failed background commands), a terminal (Settings → Default apps) for terminal pins; `??` needs an AI provider (the AI sidebar) | no copy / no failure notice / terminal pins don't open / `??` says no provider |
| Text recognition and picture search (Super+Shift+X, Super+Shift+G, `screenshot ocr`, `screenSearch toggle`) | `tesseract` and the data for each of `screenshot.ocrLanguages` (`tesseract-data-eng` by default); picture search also `zenity` (opening a file), `wl-clipboard` (pasted images), `curl` (links to images) and `file`; on Hyprland and other wlroots: `grim` + `slurp`; `wl-clipboard` | a notification names what's missing |
| Screenshot editor (the card's Edit, `screenshot edit <path|last>`; `screenshot.editor`) | built-in: `wl-clipboard` (`wl-copy`) for Copy; Delete: `gio` (glib2) or `trash-cli` (`trash-put`); optional: `satty` or `swappy` when `screenshot.editor` names them | Copy does nothing; Delete asks before deleting for good; a missing satty or swappy opens the built-in editor |
| Clock panel alarms and world clocks (middle-click the bar clock, `qs ipc call clock toggle`) | `libnotify` (`notify-send` ≥ 0.7.10: the Snooze/Dismiss actions), `pipewire` (`pw-play`) and a sound theme with `alarm-clock-elapsed` (`sound-theme-freedesktop`) for `clock.alarmSound`; world clocks: `coreutils` (`date`, `test`) and `tzdata` (`/usr/share/zoneinfo`) | no alarm notification / a silent alarm / "Unknown time zone" |
| Frame jelly (`appearance.connectedCorners.jelly`) | nothing (a spring in the frame shader) | — |
| Screen-share picker (Hyprland; `sharePicker.enable`, Settings → Services → Screen sharing) | `xdg-desktop-portal-hyprland` with `custom_picker_binary` in `~/.config/hypr/xdph.conf` set to `scripts/share-picker` (the Settings button or `anos share-pick install` writes it, after a backup); `anos` (`~/.local/bin` or PATH); region: `slurp`; fallback: `hyprland-share-picker` (ships with xdph) | the stock picker opens |
| Actions (Settings → Actions, the ring on Super+Ctrl+X, `actions` IPC) | per step: open file/URL `xdg-utils` (`xdg-open`); shell command `sh`; brightness as for brightness (`brightnessctl`, or `ddcutil` for external monitors); power profile `power-profiles-daemon`; wallpaper anod (else `awww`) | that step fails, a notification names it, and the steps after it don't run |
| Umbriel session | `umbriel` ≥ 1.0, bundled config ≥ 1.1 (its CLI: `umbriel subscribe` for workspaces, windows, layouts and outputs, `umbriel msg` for actions, `umbriel config set` for gaps and display settings, through anod with Keep/revert and profiles) and `UMBRIEL_SOCKET`, which umbriel exports; shaped blur through ext-background-effect-v1 (`appearance.blur.client_requests`, on in `external/umbriel/ano.toml`), other shell blur from that file's layer rules | the generic backend (ext-workspace, foreign-toplevel); no blur |
| Settings → Displays on mango and labwc | mango: `mmsg` (part of mango) and the monitors' EDID in `/sys/class/drm`; anod writes `monitor_rule` lines to `~/.config/mango/ano-managed-outputs.conf` (checked with `mango -p`) and reloads mango. labwc: nothing in Settings; optional `wlr-randr` or `kanshi` (`anos doctor` names them) | labwc: Settings → Displays says to use them; mango without the `source_optional` line (bundled config has it): changes don't apply |
| Dropdown terminal (Super+Shift+T, `dropTerminal`) | a terminal that sets its window class: `kitty`, `foot`, `alacritty`, `ghostty` or `wezterm` (Settings → Default apps); on Umbriel the `anodrop` scratchpad from `external/umbriel/ano.toml` | a notification says the terminal can't; on Umbriel without that file it doesn't hide |
| Live pins (Super+Alt+P, `livePins`) | window capture: Hyprland (hyprland-toplevel-export) | not offered on other compositors |

Tested on Quickshell 0.3.2 (Qt 6.11), Hyprland (Lua config) and polkit with pam_faillock.

### Color Pipeline
```
Wallpaper → awww (apply) → matugen (Material You → colors.json) → MaterialThemeLoader
                         → pywal (terminal colors + cava gradients)
                         → gtk.css block (anod, GTK 3/4 + libadwaita; appearance.theme.gtk)
                         → applycolor.sh (kitty/ghostty/foot/alacritty/Qt)
Wallpapers are applied by anod: `anos wallpaper set IMAGE` (awww, matugen colours, then `background.hooks`).
```

## Widget Library (50+ components)
**Foundation**: StyledText, MaterialSymbol, Circle, PointingHandInteraction, FadeLoader, Revealer, StyledImage, WavyLine, DragManager, RoundCorner
**Controls**: RippleButton, StyledSlider, StyledSwitch, StyledProgressBar, CircularProgress, CombinedCircularProgress, Graph, StyledScrollBar, StyledFlickable (fades its top/bottom edge where content is cut off; `edgeFade: false` opts out), Tooltips, StyledTextInput/Area
**Composite**: ToolbarButton, Toolbar, GroupButton, ButtonGroup, ConfigRow/Switch/Slider, ConfigTextInput (placeholder + validator + inline errors), ChoiceRow (single-select icon-row picker), RestartRequiredBadge (clickable reload-now pill), ContentSection, NoticeBox, KeyboardKey, CalendarView, NotificationItem, StyledBlurEffect, StyledDropShadow, ScrollEdgeFade (gradient edge fade for any Flickable/ListView, colour taken from the background behind it), StyledPopup, SettingsCard (with `configKeys` for command-palette resolution), SettingsPageHeader (per-page reset), SettingsCommandPalette (Ctrl+K dynamic-search overlay)
**Animation**: Anim, CAnim, AbstractChoreographable, FlyFadeEnterChoreographable, ChoreographerLayout
**Morph**: ShapeCanvas, MorphedPanel, TopLayerPanel, BarWidgetPopout, BarModulePopout (16 JS shape files)
**Spectrum**: LinearSpectrum, MirroredSpectrum

## Morphing Panel System (from hefty-hype)
Set `morphingPanel: true` on any bar in `bars[]` to use polygon-based ShapeCanvas backgrounds that morph between states. The `BarModulePopout` wrapper auto-detects morph mode — 8 bar modules have rich morph-capable popouts.

## Credits
Built from: **@rebels** (base), **@hyprview** (layouts), **@inir** (Niri/dock/alt-switcher/translator), **@ilyamiro** (FocusTime/display manager/Network Orbit/widget designs), **@caelestia** (animations/HUD), **@noctalia-shell** (spectrum/settings), **@end-4** (AI chat/anti-flashbang/systray menus), **@end-4 hefty-hype** (polygon morphing system), **wallpaperpicker** (wallpaper card deck, spectrum ribbon, Wallhaven source)
**Bioma** (GPL-3.0: palette cursors and icon themes, the Bioma Gate lock screen, the sound effects in `assets/sounds` and their player, the files launcher plugin, the dock's icon menu and file drops (ideas), the desktop "organisms" in `pieces/bioma-*` with their support code in `pieces/_bioma`, downloads, ideas throughout), **novelmangareader** (GPL-3.0: the reader), **dhrruvsharma** (GPL-3.0: the clock faces piece, with the eleven lock-screen-world faces (`pieces/clock-faces/*Face.qml`, the Abyss diver's watch and its shader beside them), the Quote piece (`pieces/quote/`, after his Quote widget; anod's `quote.next`), the kaomoji list; the 17 lock screens in `lockscreens/` with their shared pieces in `modules/lock/dh/`, the 18 power menus in `powermenus/` with `modules/session/dh/`, the game layer's trophies, ranks and unlock bonuses, the desktop themes' tones, window styling and widget dressing (`services/desktopThemes/`, `anod/internal/desktoptheme`, `anod/internal/display/theme.go`; the screenshot editor in `modules/screenshot/editor/`) and the HUD, Mainframe, Neon Noir and Broadsheet desktop themes (`desktop-themes/hud`, `desktop-themes/mainframe`, `desktop-themes/neon-noir`, `desktop-themes/broadsheet`), the launcher's style switch, stage, wheel, trie and card catalogue (`modules/launcher/StyleSwitch.qml`, `LauncherStage.qml`, `LauncherWheel.qml`, `WheelItem.qml`, `PlainFace.qml`, `LauncherTrie.qml`, `TrieNode.qml`, `appTrie.js`, `LauncherCatalogue.qml`, `CatalogueCard.qml`), and the wheel faces in `launcher-faces/` (`hud`, `reel`, `neon`, `sonar`, `orrery`, `astrolabe`, `enso`, `shield`, `konark`, `rose`, `tsuba`, `circle`, `luopan`, `phone`, `valve`, `garden`, `sunburst`, with the Siege buckler shader in `launcher-faces/shield/`); the idea of choosing LRCLIB lyrics by track length; the sidebars' movable panels, tabs and shelf after his EdgeLine (`modules/sidebars/`, `modules/common/panelModel.js`); dragging bar content in place after his TopBar (`modules/bar/BarDrag.qml`); the workspace disc and its Cog, Waterwheel and Gris skins (`modules/workspaceDisc/`, `services/WorkspaceDisc.qml`), themselves derived from Squirrel Modeller's zesis-shell (GPL-3.0); the Style Book's cover, page turn, riffle, thumb index and ribbon after his customizer book (`modules/settings/book/`, `shaders/vert/page_turn.vert`, `shaders/frag/page_turn.frag`)), **iNiR** theme presets (GPL-3.0: 37 colour themes).
**[minflair](https://github.com/t4lentles5/minflair)** (GPL-3.0; ideas only, reimplemented): the terminal font, the Hyprland pointer-warp switch and niri xray as a setting.
**[Anserin](https://github.com/lukpednoi/Anserin)** (AGPL-3.0; ideas only, everything reimplemented and no code copied): Wi-Fi location, the desktop pets, the corner revolver, the system monitor views and Bubble Monitor, the wavy clock and gauge pieces, the animated weather scene, the Simple lock screen and lock layout editor, the terminal looks, scrolling workspaces on every compositor and the infinite desktop.

## Licence

GPL-3.0 (`LICENSE`), as the ported Bioma and novelmangareader code requires.

The fonts bundled with the lock screens, power menus and desktop themes (their `fonts/` folders and `modules/lock/dh/fonts/`) keep their own licences, each file beside its font: the SIL Open Font License 1.1, Apache 2.0 for Special Elite, and CC0 (public domain) for Fragile Bombers (Ray Larabie, Typodermic) in `lockscreens/cyberpunk`. The desktop themes reuse the lock screens' Orbitron, JetBrains Mono, Iosevka and Noto Sans JP cut and bundle Rubik (OFL) in `desktop-themes/neon-noir/fonts/`. The launcher faces bundle no fonts of their own: they load the lock screens' copies by relative path. Most are cut down to the characters a package draws; fonts with a Reserved Font Name ship unmodified.

## Architecture

<details>
<summary>Source tree (click to expand)</summary>

```
ano/
├── shell.qml                       # Entry point — panel-family loader, IPC handlers
├── settings.qml                    # Standalone Settings window (FloatingWindow)
├── GlobalStates.qml                # All panel/overlay open/close states
├── config.json                     # Bundled defaults (read-only at runtime)
│
├── modules/
│   ├── common/                     # Singletons + reusable widgets
│   │   ├── Config.qml              # JSON config R/W; user delta lives at ~/.config/anoshell/config.json
│   │   ├── Appearance.qml          # MD3 colors, glass tokens, fonts, animation curves, previewTokens
│   │   ├── Directories.qml         # XDG paths, theme paths, user-config path
│   │   ├── AnimationConfig.qml     # Animation presets
│   │   ├── FamilyTransitionOverlay.qml
│   │   ├── functions/              # ColorUtils, DateUtils, FileUtils, Format (formatDuration), ObjectUtils, StringUtils
│   │   └── widgets/                # 50+ reusable widgets (see Widget Library)
│   │       ├── shapes/             # Polygon morph system (16 JS + 1 QML from hefty-hype)
│   │       └── spectrum/           # LinearSpectrum, MirroredSpectrum (cava)
│   │
│   ├── bar/                        # Multi-bar system
│   │   ├── BarManager.qml          # Creates N bars per monitor, respects morphingPanel
│   │   ├── BarWindow.qml           # PanelWindow on any edge
│   │   ├── BarContent.qml          # Spacing/padding/click/scroll actions
│   │   ├── BarGroup.qml            # Rounded pill container
│   │   └── modules/                # 22 bar modules (see Bar Modules list)
│   │
│   ├── overview/                   # AnoView with 11 layout algorithms
│   ├── taskView/                   # This workspace's windows + previews of the others
│   ├── altSwitcher/                # Alt-Tab switcher with thumbnails
│   ├── search/                     # App launcher: the list style + providers
│   ├── launcher/                   # The launcher's stage, wheel, app tree and card catalogue
│   ├── sidebars/                   # The sidebars' panel host: tabs, movable panels, edit mode (Arrange), widths
│   ├── sidebarLeft/                # The AI chat and Translator panels
│   ├── sidebarRight/               # The controls panels (see Sidebar panels)
│   ├── controlPanel/               # Floating notification-shade
│   ├── settings/                   # 16-page settings system (book/: the Style Book) + SettingsKeyHandler + SettingsPageHeader + SettingsCommandPalette (Ctrl+K) + SettingsRegistry (dynamic search index)
│   ├── osd/                        # 6-indicator on-screen display
│   ├── hud/                        # Heads-up display
│   ├── session/                    # Power menu: the built-in ring (press twice to confirm) and the host for power menu packages
│   ├── dock/                       # Pill / macOS application dock
│   ├── clipboard/                  # cliphist browser
│   ├── mediaControls/              # Media center: now playing, lyrics, players, sound
│   ├── weather/                    # Detailed weather panel
│   ├── notifications/              # Notification list component
│   ├── notificationPopup/          # Floating popup notifications
│   ├── cheatsheet/                 # Searchable keybinds viewer
│   ├── wallpaperSelector/          # Wallpaper card deck (local / favourites / Wallhaven)
│   ├── lock/                       # Session lock, intros, arranged elements + layout editor, opt-in notifications/OSK/status row
│   ├── focusTime/                  # App-usage tracker UI
│   ├── displayManager/             # Monitor overlay (Hyprland, niri, sway, Umbriel)
│   ├── revolver/                   # Corner revolver (quick actions on a cylinder)
│   ├── workspaceDisc/              # Workspace disc (workspaces on a cylinder in a corner)
│   ├── screenshot/                 # The card after a capture, the picture search card; editor/: mark up a shot before saving
│   ├── pet/                        # Desktop pet (duck, cat, dog)
│   ├── infiniteDesktop/            # Infinite desktop drag surface, pan overlay, canvas map
│   ├── screenCorners/              # Hot corners
│   ├── recordingOsd/               # Live screen-recording overlay
│   ├── calendar/                   # Standalone calendar with event dots
│   └── anoSpot/                    # Dynamic-island pill + drag/drop stash + workspace hover-preview
│
├── services/                       # 99 service singletons (see Services section)
│
├── assets/themes/                  # 75 bundled static themes
├── layouts/                        # 11 overview layout algorithms
├── launcher-faces/                 # The launcher wheel's faces (face.json + Face.qml + preview.webp)
├── lockscreens/                    # Lock screen packages (lockscreen.json + QML, fonts/ with licences)
├── powermenus/                     # Power menu packages (powermenu.json + QML)
├── desktop-themes/                 # Desktop theme packages (theme.json + layer, clock, effect; docs/desktop-themes.md)
├── pieces/                         # Desktop pieces (docs/pieces.md)
├── looks/                          # The four looks (Liquid, Ink, Neo-tech, Clay) and their schema
├── presets/                        # Bundled presets (Settings → Home → Presets)
├── ai/                             # pi integration (the approvals gate extension)
├── agent-skill/                    # An agent skill for managing AnoShell
├── docs/                           # The documentation (also the docs site's content)
├── docs-site/                      # The docs site (Nuxt), rendering docs/*.md
│
├── scripts/
│   ├── colors/applycolor.sh                # app colours (an anod wallpaper hook)
│   ├── terminal/                   # apply-terminal.sh (terminal looks), prompt/ (zsh, bash, fish, Starship)
│   ├── hyprland/get_keybinds.py
│   ├── anoSpot/                    # LocalSend send/discover scripts
│   └── focustime/export.py          # one-time import of the old FocusTime database into anod
│
├── anod/                           # Go daemon (anod) and CLI (anos); install.sh builds both
│   └── installer/                  # install.sh / uninstall.sh: served as <docs site>/i and /u, embedded in anos setup
├── plugins/                        # Launcher plugins (docs/plugins.md)
├── external/                       # Bundled compositor configs (Hyprland, niri, sway, mango, labwc, Umbriel)
│   └── templates/                  # Commented starting points for your own additions (below)
└── translations/                   # Future content
```

Yours, outside the checkout (updates never touch it; uninstall keeps it unless `--purge`):

```
~/.config/anoshell/                 # $XDG_CONFIG_HOME/anoshell
├── config.json                     # Your settings: only the keys you changed
├── keybinds.json                   # Your keybind changes (Settings → Keybinds)
└── compositors/                    # Your own compositor lines, loaded last by the bundled configs
    ├── README.md                   # What each file is
    ├── hyprland/                   # env.lua execs.lua general.lua rules.lua colors.lua keybinds.lua
    ├── niri/custom.kdl
    ├── sway/custom.conf
    ├── mango/custom.conf
    ├── umbriel/custom.toml
    └── labwc/                      # custom-autostart custom.env
```

Startup apps for every compositor: Settings → Services → Autostart ([docs/configuration.md](docs/configuration.md#your-own-additions)).

</details>

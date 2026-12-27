---
name: anoshell
description: Manage the user's AnoShell desktop shell (Quickshell + the anod daemon, on Hyprland, niri, sway, mango, labwc or Umbriel). Use when the user asks about their bar, launcher, settings, themes, wallpaper, keybinds, lock screen, power menu, widgets (pieces), plugins, or anything "AnoShell", "anos" or "anod"; to find where something is configured, fix a problem with the shell, change its look or behaviour, or add a piece, plugin, look or theme.
---

# AnoShell

AnoShell is a Wayland desktop shell: a Quickshell (QML) config plus a Go daemon,
`anod`, and a CLI, `anos`. It runs on Hyprland, niri, sway, mango, labwc and
Umbriel.

## Where things live

| Path | What | Edit? |
|---|---|---|
| `~/.config/anoshell/config.json` | the user's settings: a sparse delta over the defaults, only the keys they changed | **yes**: this is where changes go |
| `~/.config/anoshell/{looks,themes,pieces,plugins,lockscreens,powermenus,desktop-themes}/` | the user's own packages (same format as the bundled ones) | yes |
| `~/.config/anoshell/compositors/<wm>/` | the user's own compositor lines, loaded last by the bundled configs (`README.md` there lists them) | **yes**: compositor-specific additions go here |
| `~/.config/quickshell/ano/` | the shell's checkout: QML, `config.json` defaults, bundled packages, `docs/` | **no**: read it, don't edit it (updates overwrite it) |
| `~/.config/quickshell/ano/docs/` | the documentation; start with `configuration.md`, `cli.md`, `keybinds.md`, `compositors.md` | read |
| `~/.local/bin/anos`, `~/.local/bin/anod` | the CLI and daemon | no |

The shell watches `config.json` and applies saves live; no restart is needed for
settings. Keys are dotted paths into it (`bar.height`, `search.style`). Valid
keys and types are in `~/.config/quickshell/ano/modules/common/Config.qml` (defaults) and
checked by `anos config validate`.

## Each compositor

Find the running one with `anos status` (it names the backend). The keybinds and
the interface are the same on all of them; what differs is below. Full details:
`docs/compositors.md`, `docs/keybinds.md`, `docs/displays.md`.

anod writes **managed files** (`ano-managed*`) next to each compositor's config:
displays, cursor, keyboard layout, desktop-theme window styling, and the shared
keybinds (`ano-managed-binds.*`). Never edit them by hand (anod rewrites them);
change the setting instead, then `anos keybinds apply` for binds. Touchpad gestures
are set in Settings → Gestures (`~/.config/anoshell/gestures.json`, `docs/gestures.md`;
not on niri or labwc). They only take
effect once the user's config loads them, at its end.

- **Hyprland:** the config is Lua (`~/.config/hypr/hyprland.lua`), loading
  `ano-managed.lua` and `ano-managed-binds.lua` with `pcall(dofile, …)`. Check
  with `Hyprland --verify-config`. Runtime commands use Lua forms
  (`hyprctl dispatch 'hl.dsp.…'`). `hyprctl eval`/`keyword` apply settings
  **live** to the user's session: never use them to "test" a value. Only
  Hyprland has the screen shader (desktop-theme screen effects), cursor zoom
  and window previews.
- **niri:** `~/.config/niri/config.kdl` must `include optional=true
  "ano-managed.kdl"` (and the binds file) **at the end**: niri applies rules
  in file order, so later rules win. niri reloads its config on save; check
  with `niri validate -c <file>`; query with `niri msg`. Shaped blur and a
  screen-sharing indicator work here; no dimming of inactive windows. niri
  starts xwayland-satellite itself.
- **sway:** include `~/.config/sway/ano-managed.conf` and
  `ano-managed-binds.conf` at the end of the sway config; check with
  `sway -C -c <file>`; `swaymsg` for runtime. Border colours only (no
  shadows, rounding or blur). "Reload config" is Super+Ctrl+Shift+R
  (Super+Shift+R is the screen recorder).
- **mango:** `~/.config/mango/config.conf`, binds in `ano-managed-binds.conf`;
  check with `mango -p -c <file>`. Has pointer position (the pet can chase it),
  outer gaps, dimming and one global blur switch (no per-app blur rules). No
  window-move events, so the infinite desktop's edge push is off.
- **labwc:** no IPC. Its binds live in its bundled `rc.xml` (a generated block)
  and are **not** edited by Settings → Keybinds (doctor and the cheatsheet say
  "defaults only"); no window styling from themes, no display or cursor control
  through anod. Focus and close still work.
- **Umbriel:** `~/.config/umbriel/config.toml`, binds in
  `ano-managed-binds.toml`; check with `umbriel config validate`. Display
  and theme changes are runtime overrides (`umbriel config set …`) that end
  with Umbriel; anod sets them again at start, so there's no managed file for
  them. Shaped blur works; floated windows keep their size.
- **Others:** the experimental generic backend: only what shared Wayland
  protocols give.

The bundled configs in the checkout (`external/<compositor>/`) are the
reference for what AnoShell expects; never edit them (an edited checkout
won't update). Where a user's own addition goes, first match wins:

1. A startup app (any compositor): Settings → Services → Autostart
   (`autostart.entries` in `config.json`: `{desktopId | command, enabled,
   delayMs}`); anod starts them once per session on every compositor.
2. A shared keybind: Settings → Keybinds (or `~/.config/anoshell/keybinds.json`
   then `anos keybinds apply`).
3. Anything else for one compositor, in
   `$XDG_CONFIG_HOME/anoshell/compositors/` (`~/.config/anoshell/…`), loaded
   last so it wins: Hyprland `hyprland/{env,execs,general,rules,colors,keybinds}.lua`
   (`keybinds.lua` loads after the shared binds; `hl.unbind("SUPER + T")`
   first to take a shared chord), niri `niri/custom.kdl`, sway
   `sway/custom.conf`, mango `mango/custom.conf` (always `~/.config/…`),
   Umbriel `umbriel/custom.toml` (can't change a key the bundled config sets,
   e.g. `general.autostart`), labwc `labwc/custom-autostart` (sourced by sh)
   and `labwc/custom.env` (`rc.xml` has no include). AnoShell created these
   once from commented templates and never overwrites them (a deleted one stays
   deleted). **Always run the compositor's checker after editing one** (a
   broken niri include rejects the whole config, which at login can leave the
   session without the shell); `anos doctor` runs it too. Older installs kept them in the checkout's
   `external/hyprland/custom/` or `~/.config/<wm>/local.conf`; anod copies
   those over once and `anos doctor` flags leftover edits.

## Commands

- `anos doctor`: checks dependencies, config, sockets, recent QML errors (and the
  log file they're in) and the last crash. Run it first for any "something's
  broken" question.
- `~/.local/state/ano/anod.log`: anod's log; also how the shell last ended and its last
  lines, for a shell that vanished without a crash report.
- `anos status [--json]`: is the shell and anod running, which compositor.
- `anos config validate`: check `config.json` after editing it.
- `anos restart` / `anos reload`: restart everything / reload only the shell.
- `anos ipc call <target> <fn> [args]`: drive the running shell, e.g.
  `anos ipc call settings open`, `anos ipc call search toggle`.
- `anos keybinds list` / `anos keybinds apply`: the shared keybind set (the same on
  every compositor) and regenerating the compositor bind files.
- `anos wallpaper set IMAGE` / `anos wallpaper next`.
- `anos atelier list|install|remove`: themes, looks, pieces, plugins, lock
  screens, power menus and desktop themes.
- `anos run config`: opens the user's override files for this compositor in
  `$EDITOR`, then runs its checker. `anos run PROGRAM`: runs a program if
  installed, else notifies (the shared binds use it for optional apps).
- `anos setup service enable|disable|status`: optional systemd user units
  (`anod.service`, `anoshell.service`); `anos start` does nothing while they run.
- `anos update [--check] [--channel stable|dev]`: AnoShell's own update from its
  channel (Settings → Updates); fast-forward only, says what's left (restart,
  log out). Only run it when the user asks to update.
- `anos setup update` / `anos setup uninstall [--purge]` / `anos welcome`
  (the first-start wizard again).
- `anos backup create|list|restore`.
- `anos lookup [FILE]`, or a pipe (`grim - | anos lookup`): shows an image or text to
  the user in the picture search card. It only shows it; exit 1 when it's in use.
- `anos --help` lists the rest; `docs/cli.md` has every command.

## Features and their settings

All of these are in Settings (search finds them in plain words); the keys are
for editing `config.json` directly. Defaults are in the checkout's
`modules/common/Config.qml`, types in `anod/internal/config/schema.json` (its
`config.json` lacks some newer keys).

| Feature | Where | Notes |
|---|---|---|
| Pill / bar auto-hide | `anoSpot.autoHide`, `bar.autoHide.mode` (`off`/`always`/`smart`), per bar `bars[].autoHide`; `…revealDelay` | Smart hides only when a window covers it (Hyprland, sway report geometry; elsewhere it acts like Always). A hiding bar reserves no space. Super+Alt+B (pill), Super+Alt+Shift+B (bars); IPC `anospot toggleHide`, `bar toggleHide` |
| Sidebar sides and contents | `sidebar.leftSide`, `sidebar.rightSide` (`left`/`right`), `sidebar.panels` | Panels move, resize and hide in the sidebars' edit mode (the pencil in the header); don't hand-edit `sidebar.panels` unless asked |
| Bar layout and sizes | `bars[].groups` (with `groups[k].length`), `bars[].moduleWidths` | Edit mode on the bar ("Customize bar…"); Settings → Bar → Reset sizes |
| Launcher | `search.style` (`list`/`wheel`/`trie`/`catalogue`), `search.face`; `apps.launcher` (`anoshell`/custom) + `apps.launcherCommand` | Super+D runs `anos run launcher`, which follows `apps.launcher` |
| Desktop theme | `desktopTheme.id` (`""`, `hud`, `mainframe`, `neon-noir`, `broadsheet`), `desktopTheme.parts.*` | A layer over the user's settings; never copies values into them. Turning a part off keeps the user's own setting |
| Lock screen / power menu | `lock` and `session` blocks; packages in Atelier | Never lock the session or run a power action to test; previews only |
| AI sidebar | `ai.defaultEngine` (`http`/`pi`/`acp`), `ai.defaultMode` (`chat`/`work`), Settings → Services → AI | API keys live only in `~/.local/share/anoshell/secrets/`; never write them into config |
| VPN | `vpn.enable`, `vpn.providers` (empty: automatic, the connected one or the only one installed) | Settings → Services → VPN has the connect options. NetBird's setup key lives in the secrets folder, never in config. Don't connect, disconnect or change the user's VPN unless asked |
| Wi-Fi lists and names | `network.hiddenNetworks` (names left out of the lists), `network.maskNames` (dots instead of names) | Settings → Services → Wi-Fi privacy and hotspot, which also joins a network that doesn't broadcast its name. Don't connect, disconnect or forget networks unless asked |
| Hotspot | `network.hotspot.ssid`, `.password` (empty: made up at the first start), `.hidden` | Same Settings card; the sidebar's hotspot tile starts and stops it, and changes apply at the next start. Starting it usually drops the Wi-Fi connection: only when asked. Don't print the password |
| Media center | Super+O; `anos ipc call mediaControls toggle` | Player, lyrics, per-app volumes, output device, and a KDE Connect phone's volume |
| Terminal colours and look | `appearance.theme.terminals.{kitty,ghostty,foot,alacritty}`, `terminal.*` | One marked include in each terminal's config; an `import` list or colours of the user's own in `alacritty.toml` win |
| Touchpad gestures | `~/.config/anoshell/gestures.json` (Settings → Gestures) | Hyprland, sway, mango, Umbriel only; a gesture set there replaces the config's own that it overlaps |
| Picture search | Super+Shift+G; `screenshot.searchEngine` (`ddg`/`g`/`b`), `screenshot.ocrLanguages` | Pipe into it with `anos lookup`; needs `tesseract` |
| Startup apps | `autostart.entries` | See above; the same on every compositor |
| AnoShell updates | `updates.channel` (`stable`/`dev`), `updates.autoCheck` | Settings → Updates (also the searchable changelog, `CHANGELOG.md`); `updates.enable` is system packages, not AnoShell |
| Welcome | `onboarding.seen` | `anos welcome` reruns it; Skip changes nothing |

## How to work

1. **Find before changing.** Grep the docs and the defaults
   (`~/.config/quickshell/ano/modules/common/Config.qml`) for the setting; Settings' search uses
   the same plain words people use, so `docs/configuration.md` usually names it.
2. **Change the user's delta, not the checkout.** Edit
   `~/.config/anoshell/config.json` (keep it valid JSON; add only the keys being
   changed), then `anos config validate`. Prefer the Settings app
   (`anos ipc call settings open`) when the user would rather click.
3. **Back up first** for anything bigger than one key: `anos backup create`, or
   copy the file to `config.json.bak-<date>`.
4. **New things go in the user's folders.** A new piece, plugin, look or theme is
   a package folder under `~/.config/anoshell/<type>/<id>/`, copied from a bundled
   one in the checkout as a starting point. See `docs/pieces.md`, `docs/plugins.md`,
   `docs/looks.md`, `docs/desktop-themes.md`.
5. **Check it worked:** `anos doctor`, and for QML packages the errors it reports.
6. **A real bug in the shell itself** (not the user's config): say so, show the
   `anos doctor` output and the relevant log lines, and suggest reporting it at
   https://github.com/AnoRebel/AnoShell/issues instead of patching the checkout.

## Ask the user before

- restarting the shell or anod, or reloading the compositor;
- editing compositor configs (`~/.config/hypr`, `~/.config/niri`, …) beyond the
  AnoShell include line;
- `anos atelier remove`, `anos backup restore`, `anos keybinds migrate`, or
  deleting any file;
- anything that locks the session, logs out, suspends or shuts down;
- installing packages.

Never put the user's secrets (API keys in `~/.local/share/anoshell/secrets/`)
into config files, commands or messages.

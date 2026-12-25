# The `anos` CLI

`anos` is the command-line front end for the shell and [anod](anod.md). It is
installed next to anod by `anod/install.sh` (see [Installation](installation.md)).
`anos help` prints the summary; `anos setup help` and `anos backup` print theirs.

## Shell and daemon

| Command | What it does |
|---|---|
| `anos start [-d]` | starts anod, which starts the shell, restarts it after crashes and raises its open-file limit: the one line for a compositor's startup. `-d` starts them in the background and returns once anod answers. Already running: says so |
| `anos stop` | stops anod and the shell it supervises (or a shell started on its own) |
| `anos restart` | `anos stop`, then `anos start -d` |

In a terminal these three show each step as it works, and `start -d` and `restart` wait until the bar is drawn. In a script (or with `NO_COLOR` set) they print one plain line and return as soon as anod answers. The shell says hello and goodbye on screen too: see [Hello and goodbye](configuration.md#hello-and-goodbye).

| Command | What it does |
|---|---|
| `anos status [--json] [--frame]` | anod's state (version, pid, uptime, clients, supervisor) and the shell's (running, compositor backend). `--frame` also lists the surfaces fused into the connected frame |
| `anos doctor [--json]` | checks required and optional dependencies, the config, sockets, the last crash, QML warnings/errors the running shell logged and competing wallpaper rotators. Exits 1 on any FAIL |
| `anos reload` | reloads the shell |
| `anos ipc <args…>` | passes through to `qs -c ano ipc` |
| `anos emit <event> [key=value …]` | sends a shell event to anod, which runs its hook |
| `anos share-pick [--allow-token]` | the Hyprland screen-share picker, as xdph runs it (through `scripts/share-picker`); falls back to `hyprland-share-picker`. `anos share-pick status` says what xdph.conf uses; `anos share-pick install [--picker PATH] [--dry-run]` sets it, after a backup ([extras → Screen sharing](extras.md#screen-sharing-hyprland)) |
| `anos version` | prints the version and the API version |

```sh
anos ipc show                       # list the shell's IPC targets
anos ipc call settings open         # open Settings
anos ipc call settings bookChapter bar   # Settings as the Style Book, on the bar chapter
anos emit theme_mode_changed themeMode=light   # try a hook
```

The events `anos emit` accepts are `started`, `wallpaper_changed`,
`theme_mode_changed`, `session_locked`, `session_unlocked`, `logging_out`,
`rebooting`, `shutting_down`, `wifi_changed`, `bluetooth_changed`,
`battery_changed` and `power_profile_changed`. What each hook receives is in
[anod → Event hooks](anod.md#event-hooks).

## Config

`--file` defaults to `~/.config/anoshell/config.json`, your delta over the
bundled `config.json` (see [Configuration](configuration.md)).

| Command | What it does |
|---|---|
| `anos config validate [--file F] [--json]` | checks the config against the schema: wrong types are errors (exit 1), unknown keys are warnings |
| `anos config migrate [--file F] [--prune-unknown] [--dry-run]` | rewrites old keys (`hud.enabled`, `activSpot`, `appearance.theme.static`, `bar.bars`, and `bars[0].autoHide`/`showBackground`). It first writes a new `config.json.bak-YYYYMMDD-HHMMSS`, follows a symlinked config and keeps the file's permissions. `--prune-unknown` also removes keys the shell ignores |

## Looks

| Command | What it does |
|---|---|
| `anos looks list [--json]` | every look the shell can load (built-in and yours), with what's wrong with any invalid one |
| `anos looks validate [FILE…] [--json]` | checks look files (all of them when none is given) against the rules in [Looks](looks.md#reference). Exits 1 on errors |

## Default apps

| Command | What it does |
|---|---|
| `anos run launcher` | opens the launcher Super+D is bound to on every compositor: AnoShell's own (`apps.launcher` `anoshell`, the default) or your command (`custom`: `apps.launcherCommand`, e.g. `~/.config/rofi/scripts/launcher.sh`; `~` and `$VARS` expand, run without a shell). Settings → Modules → Default Applications → Launcher. `--print` shows it |
| `anos run config` | opens this session's compositor config (`hypr/hyprland.lua`, `niri/config.kdl`, `sway/config`, `mango/config.conf`, `labwc/rc.xml`, `umbriel/config.toml` under `$XDG_CONFIG_HOME`) in `$EDITOR` (else `nano`) in your terminal; when that's the bundled config (a link into the checkout), your own files for it in `~/.config/anoshell/compositors/<compositor>/` instead ([your own additions](configuration.md#your-own-additions)). When the editor closes it runs the compositor's checker; a problem is shown, notified, and waits for Enter. Super+Shift+O on every compositor. `--print` shows it |
| `anos run PROGRAM [args…]` | runs any other program when it's installed, else prints and notifies that it isn't (the bundled binds for apps that aren't AnoShell's dependencies use it). `--print` shows the command |
| `anos run terminal\|browser\|files [args…]` | opens your default app (`apps.terminal`, `apps.browser`, `apps.fileManager`). If that program isn't installed, the first installed one of the usual ones is used (terminals: kitty, ghostty, alacritty, …). The bundled keybinds use it, so changing an app in Settings → Modules → Default Applications needs no bind change. `--print` shows the command instead of running it |

## Welcome

`anos welcome` runs the first-start wizard again. See [Welcome and presets](onboarding.md).

## Wallpaper

| Command | What it does |
|---|---|
| `anos wallpaper set IMAGE [--output O] [--mode dark\|light]` | applies a wallpaper through anod: the wallpaper engine, the colours and your hooks, on every screen or only `--output`. It prints a report of each step |
| `anos wallpaper next` | the next rotation image, now |
| `anos wallpaper status [--json]` | what's shown, and the rotation settings |
| `anos wallpaper migrate [--yes] [--dry-run]` | replaces an `awww_randomize_multi.sh`-style autostart line in your compositor config with anod's rotation: shows the lines, asks (unless `--yes`), backs the files up, comments the lines out and turns rotation on with the same folder and interval |

See [Wallpaper](wallpaper.md).

## Atelier

| Command | What it does |
|---|---|
| `anos atelier [type]` | opens Settings on the Atelier page, on that type's tab (`themes`, `looks`, `pieces`, `plugins`, `lockscreens`, `powermenus`, `desktop-themes`, `launcher-faces`, `wallpapers`, `rices`): through the running shell, else standalone Settings |
| `anos atelier list [type] [--json]` / `anos atelier refresh` | local and catalog items; `refresh` fetches the catalogs first |
| `anos atelier install <type> <id> [--catalog URL] [--yes]` | a verified install from a catalog. Code content (pieces, plugins, lock screens) shows the audit and the hosts and commands it declares, and asks unless `--yes` |
| `anos atelier remove <type> <id>` | removes a catalog install (never a built-in item or your own files) |
| `anos atelier wallhaven [query…] [--page N] [--purity sfw\|sketchy\|nsfw] [--sorting S] [--json]` | searches Wallhaven through anod. Beyond SFW needs your Wallhaven key (saved by anod as the `wallhaven` secret, never in the config) |
| `anos atelier wallhaven-install <id>` | downloads that wallpaper into `<wallpaper folder>/hub/wallhaven-<id>.<ext>`, with a receipt |
| `anos atelier pack <dir\|file> [--type T] [--id ID] [--version V] [--url-base URL] [--out DIR]` | archives an item in the catalog format, checks that it would install, and prints its index entry with the SHA-256 |

See [Atelier](atelier.md).

## Keybinds

| Command | What it does |
|---|---|
| `anos lookup [FILE]` | shows an image or text in the [picture search](extras.md#search-a-picture) card, from a file or a pipe (`grim - \| anos lookup`, `wl-paste \| anos lookup`). It only shows it: nothing is searched, opened, downloaded or sent until you do so. Images up to 20 MB, plain text up to 64 KB (terminal codes and hidden characters are removed). Exit 1 when the input is neither, the card is in use or the shell isn't running |
| `anos keybinds list [--json]` | the keybind set (defaults plus your changes) and which compositor each bind is for |
| `anos keybinds apply` | regenerates the managed bind files |
| `anos keybinds migrate [--dry-run]` / `--revert` | moves the binds out of your compositor configs into ano, or undoes that. See [Keybinds](keybinds.md) |

## Reader

| Command | What it does |
|---|---|
| `anos reader anime\|manga\|novel [open\|close\|toggle]` | shows or hides a reader panel (toggle by default). See [Reader](reader.md) |
| `anos notifications history [--search T] [--app A] [--urgency U] [--since today\|7d\|30d\|12h] [--limit N] [--json]` | the notification history, newest first (through anod, or the files when it isn't running) |
| `anos notifications history clear [filters] \| --all [--yes]` | deletes what matches, or everything with `--all`; asks first unless `--yes` |
| `anos notifications history stats [--json]` | where the history is, how many entries and how big |
| `anos reader status [--json]` | whether anod's reader backend is running, the open panels and playback |

## Setup: install, update, refresh

| Command | What it does |
|---|---|
| `anos setup status [--fetch] [--json]` | the shell checkout (branch, commit, uncommitted changes), how far it is ahead of or behind its remote (`--fetch` fetches first), and the state of the CLI, anod and your config |
| `anos setup install [--repo URL] [--branch B]` | clones the shell into `~/.config/quickshell/ano` if it isn't there (default branch `main`), builds anod and `anos`, then runs `anos doctor` |
| `anos update [--check] [--channel stable\|dev] [--allow-switch] [--json]` | updates the checkout from its channel (`updates.channel`) through anod, as Settings → Updates does: fast-forward only, rebuilds anod when it changed, then says what's left (restart, compositor reload, log out). `--check` only shows what's new. See [Updates](updates.md) |
| `anos setup update [--force]` | fast-forwards the checkout from its remote, then refreshes. It refuses when you have uncommitted changes or local commits that diverged |
| `anos setup overrides [DIR]` | creates your compositor additions (`~/.config/anoshell/compositors`) from the checkout's templates, each once, after copying legacy edits there once (the checkout's old `external/hyprland/custom`, edits an older `update --force` stashed, sway/mango `local.conf`, Umbriel `local.toml`); the installer runs it, anod does the same at start. `update` does it first and puts the copied checkout files back, so they don't block the update |
| `anos setup refresh` | rebuilds anod and `anos`, migrates your config (backup first), then restarts a running anod (keeping `--supervise`) or reloads a running shell |
| `anos setup uninstall [--purge] [--yes] [--dry-run]` | removes AnoShell and undoes its changes to your files ([Uninstalling](installation.md#uninstalling)); with no flags on a terminal, a wizard asks first. Also on the setup menu |
| `anos setup wizard install\|uninstall [--channel stable\|dev] [--version vX.Y.Z]` | the install or uninstall questions, then the script with your answers (what `curl … /i \| bash` opens on a terminal) |
| `anos setup script install\|uninstall [flags]` | runs the installer script built into `anos` as is (`--help` lists its flags) |

`install`, `update` and `refresh` also take:

- `--dry-run`: print each step without running it.
- `--no-restart`: leave anod and the shell running as they are.
- `--prebuilt`: use prebuilt binaries instead of building (automatic without Go).

They don't touch your compositor config.

`update --force` is for a checkout you've changed: it stashes your changes
(untracked files too), keeps any local commits on an `ano-backup/<time>`
branch, resets to the remote's latest and refreshes. Nothing is deleted.

### Interactive menu

`anos setup` with no command, run in a terminal, opens an interactive menu. Pick
an action, read its `--dry-run` plan, and press Enter to run it. The menu runs
the same subcommands, so scripts can keep calling them directly.

## Backup and restore

| Command | What it does |
|---|---|
| `anos backup categories` | lists what can be backed up; the defaults are marked |
| `anos backup create [--only a,b] [--add a,b] [-o FILE]` | archives the default categories, only the ones named (`--only`), or the defaults plus opt-in ones (`--add`) |
| `anos backup list` | lists the backups in the default folder with their categories |
| `anos backup restore FILE [--only a,b] [--dry-run] [--no-snapshot]` | restores every category in the backup, or only the named ones |

| Category | Contents | Default |
|---|---|---|
| `config` | `~/.config/anoshell/config.json`, including anod hooks | yes |
| `themes` | `~/.config/anoshell/themes` | yes |
| `atelier` | `~/.config/anoshell/` `pieces`, `plugins`, `lockscreens`, `powermenus`, `desktop-themes`, `launcher-faces`, `looks` and `rices` | yes |
| `data` | calendar, chats, notes and other shell data (not secrets) | yes |
| `secrets` | API keys | opt-in |
| `compositor` | `~/.config/hypr` and `~/.config/niri` | opt-in |
| `wallpapers` | the wallpaper folder (large) | opt-in |
| `avatar` | `~/.face` | opt-in |

Backups go to `~/.local/share/anoshell/backups/anoshell-<time>.tar.gz` with mode
0600; secrets keep 0600 inside the archive.

Before a restore replaces anything, it saves the files it will replace to
`pre-restore-<time>.tar.gz` (skip that with `--no-snapshot`). A restore never
writes outside your home, never overwrites a symlink, and follows a symlinked
folder (stow-style dotfiles) only if it stays inside your home.

Settings → Home → Backup & restore does the same through anod: pick the
categories, back up, choose a backup, pick what to restore, and Preview lists
the files a restore would replace before you run it.

```sh
anos backup create --add secrets,compositor
anos backup restore ~/.local/share/anoshell/backups/anoshell-<time>.tar.gz --only config --dry-run
```

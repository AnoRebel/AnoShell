# Installation

## One line

```sh
curl -fsSL https://anoshell.anorebel.net/i | bash        # stable (main)
curl -fsSL https://anoshell-dev.anorebel.net/i | bash    # development (dev)
```

`/i` is short for `/install.sh` (both work). On a terminal it opens a small
wizard (the `anos` from the release, checksum-verified) that asks what to do,
then runs the installer:

1. **Dependencies:** the required programs you're missing, from your package
   manager (pacman, apt, dnf or zypper), after you confirm, with `sudo`.
   Anything your distribution's own repositories don't have is listed with
   where to get it; no third-party repository (COPR, PPA, OBS) is added for you.
2. **The shell:** a git checkout at `~/.config/quickshell/ano` (`main`, `dev`,
   or a release tag with `--version v0.1.0`). An existing checkout is
   fast-forwarded, or left alone if it has your changes.
3. **anod and `anos`** in `~/.local/bin` (built with Go when it's installed,
   otherwise the release binaries) and the AnoShell Settings launcher.
4. **Compositors:** for each one installed (Hyprland, niri, sway, mango,
   labwc, Umbriel), whether to use AnoShell's bundled config. It is linked from
   the checkout; your own config is moved aside to `<file>.ano-backup-<time>`
   and the uninstaller puts it back. The default is no: then add `anos start`
   to your compositor's startup (step 3 below).
5. `anos doctor`.

Along the way it creates `~/.config/anoshell/compositors/`, where your own
compositor lines go (the bundled configs load them last), from commented
templates, each once; a file you already have is never overwritten, and edits from the
older layout (`~/.config/hypr/Ano/custom/*.lua` inside the checkout, sway and
mango `local.conf`, Umbriel `local.toml`) are copied there once. Startup apps
for every compositor are Settings → Services → Autostart.
See [Your own additions](configuration.md#your-own-additions).

Without a terminal (or with any flag) it asks nothing and installs no packages
unless you say so:

```sh
curl -fsSL https://anoshell.anorebel.net/i | bash -s -- --yes --compositor niri
```

| Flag | |
|---|---|
| `--channel stable\|dev` | which branch (default: the site's) |
| `--version vX.Y.Z` | a tagged release instead |
| `--dir PATH` | where the checkout goes |
| `--yes` | install missing dependencies without asking |
| `--no-deps` | skip the dependency step |
| `--recommended` / `--no-recommended` | also install (or don't ask about) the recommended programs: WirePlumber, grim + slurp, wf-recorder, ffmpeg, cava, ddcutil, zenity, translate-shell, qalc, wlsunset, hyprsunset, qt6ct, udisks2, tesseract, bubblewrap, fd, lua, glib2 (`gio`), pacman-contrib. pi, the AI sidebar's optional agent, is not a distro package ([AI](ai.md)) |
| `--compositor NAME` | use the bundled config for NAME (repeatable) |
| `--no-compositor` | don't ask about compositor configs |
| `--no-includes` | don't add AnoShell's include line (displays, cursor, corners) to the end of your own Hyprland, niri, sway and mango configs; added by default with a backup, removed by the uninstaller |
| `--service` / `--no-service` | start AnoShell as systemd user services instead of from the compositor's autostart, or don't ask ([below](#systemd-user-services)) |
| `--no-wizard` | plain prompts instead of the wizard |
| `--dry-run` | print the steps, change nothing |

The scripts are in the repository too (`anod/installer/install.sh`,
`uninstall.sh`), and `anos setup wizard install` / `anos setup script install …`
run the copies built into `anos`. What the installer changes outside the checkout
is listed in `~/.local/state/anoshell/install-manifest` for the uninstaller.

The rest of this page is the same by hand.

## 1. Clone the shell

```sh
git clone https://github.com/AnoRebel/AnoShell.git ~/.config/quickshell/ano
```

Quickshell finds it as the config `anos`. Install Quickshell and the packages
listed under *External Packages* in the [README](../README.md) (the required
ones, plus any recommended or optional ones for the features you want).

Clone the `dev` branch instead (`git clone -b dev …`) to follow development.

## 2. Install anod and the `anos` CLI

```sh
~/.config/quickshell/ano/anod/install.sh          # builds anod + anos into ~/.local/bin
~/.config/quickshell/ano/anod/install.sh --test   # runs the Go tests first
```

Building needs Go ≥ 1.27. Set `PREFIX` to install into `$PREFIX/bin` instead of
`~/.local/bin`. The script tells you when that directory isn't in your `PATH`.

### Prebuilt binaries

Without Go, or with `--prebuilt`, `install.sh` installs prebuilt static
binaries instead (amd64 and arm64):

- from `anod/dist/linux-<arch>/`, if you built them there with `anod/dist.sh`;
- otherwise from a GitHub release: it downloads
  `anoshell-linux-<arch>.tar.gz` and the release's `SHA256SUMS`, and installs
  nothing unless the checksum matches.

### Release channels

| Channel | Release tag | Built from | Pick it with |
|---|---|---|---|
| stable | `channel-stable` | every push to `main`; the default | `ANO_CHANNEL=stable` |
| dev | `channel-dev` | every push to `dev`; the default when the checkout is on `dev` | `ANO_CHANNEL=dev` |
| a version | `vX.Y.Z` | a pushed version tag | `ANO_RELEASE=vX.Y.Z` |

`channel-stable` and `channel-dev` are rolling: each push moves the tag and
replaces the tarballs. `ANO_RELEASE_URL` points the download at a mirror.

```sh
ANO_CHANNEL=dev ~/.config/quickshell/ano/anod/install.sh --prebuilt
ANO_RELEASE=v0.2.0 ~/.config/quickshell/ano/anod/install.sh --prebuilt
```

## 3. Start it with your compositor

One line in your compositor's startup does it:

```sh
anos start
```

It runs anod, which starts the shell (`qs -c ano`), restarts it after crashes
and raises its open-file limit. `anos stop` stops both, `anos restart` restarts
them, and `anos start -d` starts them in the background from a terminal.

The bundled compositor configs already use it (and start just the shell when
`anos` isn't installed):

- **Hyprland:** `external/hyprland/hyprland.lua`.
- **niri:** `external/niri/ano.kdl` (copy or symlink it to
  `~/.config/niri/config.kdl`; it needs niri ≥ 26.04).
- **sway:** `external/sway/ano.conf` → `~/.config/sway/config` (sway ≥ 1.12).
- **mango:** `external/mango/ano.conf` → `~/.config/mango/config.conf`
  (mango ≥ 0.18).
- **labwc:** `external/labwc/` → `~/.config/labwc/` (`rc.xml`, `autostart`,
  `shutdown`, `environment`; labwc ≥ 0.20).
- **Umbriel:** `external/umbriel/ano.toml` → `~/.config/umbriel/config.toml`
  (umbriel ≥ 0.1).

Each file's header says how to check it
([compositors](compositors.md#bundled-configs)). Their Super+Ctrl+R runs
`anos restart`. Don't edit them in the checkout (an update then refuses to
run): startup apps go in Settings → Services → Autostart, and the rest in your
own file under `~/.config/anoshell/compositors/`, which each bundled config
loads last ([your own additions](compositors.md#your-own-additions)). anod
creates any file a newer release adds at start (once: one you delete stays
deleted). Check a file after editing it; Super+Shift+O does when you close the
editor.

Your own compositor config: `hl.exec_cmd("anos start")` (Hyprland's Lua
config; `exec-once = anos start` in hyprlang),
`spawn-at-startup "anos start"` (niri), `exec anos start` (sway). If its startup
`PATH` lacks `~/.local/bin`, give the full path. To run just the shell
without anod: `qs -c ano`, after raising the open-file limit
(`ulimit -Sn 65536 2>/dev/null || ulimit -Sn $(ulimit -Hn); exec qs -c ano`).

`install.sh` also adds **AnoShell Settings** to your app launcher
(`~/.local/share/applications/anoshell-settings.desktop`), which opens the
standalone Settings window.

### systemd user services

Instead of the compositor's autostart, AnoShell can run as two systemd user
services: `anod.service` and `anoshell.service` (`qs -c ano`; it requires
anod and starts after it). Both are `WantedBy=` and `PartOf=`
`graphical-session.target`, so where your session reaches that target they
start with it and stop with it; systemd restarts them after a crash
(`Restart=on-failure`, at most 5 starts a minute). Where the session doesn't
reach it (table below), nothing stops them when you log out: `anos start` in
the next session clears and restarts both with that session's environment,
and an anod whose Wayland session has ended exits by itself.

```sh
anos setup service enable    # write them to ~/.config/systemd/user, daemon-reload, enable
anos setup service status
anos setup service disable   # disable, stop and remove them
```

The installer asks which way you want it (`--service` without a terminal);
the uninstaller removes them. `anos start`, `stop` and `restart` follow the
services while they are enabled: `anos start` starts them, after handing the
session's environment (`WAYLAND_DISPLAY`, the compositor's socket,
`XDG_CURRENT_DESKTOP`, the cursor) to the user manager, and never starts a
second shell beside them. So keep `anos start` in your compositor's startup
(the bundled configs have it): where the session doesn't reach
`graphical-session.target`, that line starts AnoShell. `anos doctor` shows the
services' state and warns when anod also runs from another startup line.

Who reaches `graphical-session.target` (checked against the installed
compositors' units and binaries, 2026-12-16):

| Compositor | Reaches it | How |
|---|---|---|
| Hyprland 0.57 | yes, through `hyprland-session.target` (Hyprland starts it; with uwsm, uwsm does) | — |
| niri | yes, when started as `niri-session` (the login manager's entry): `niri.service` binds it | `niri` run directly: `anos start` |
| sway | no (`sway-session.target` from sway-contrib exists, nothing starts it) | `anos start` |
| mango | yes: mango starts `mango-session.target` | — |
| labwc | only with `systemctl --user --no-block start labwc-session.target` in autostart (the bundled one has it commented out: it stops portals with a nested labwc) | `anos start` |
| Umbriel | yes, when started as `start-umbriel` (the login manager's entry): `umbriel-session.target` | `umbriel` run directly: `anos start` |

As services, a shell crash gets systemd's restart instead of anod's crash
notification, and `shell.hugePages` (applied by `anod --supervise`) has no effect.

## 4. Check the install

```sh
anos doctor
```

It checks required and optional dependencies, your config, the sockets, the
last crash and competing wallpaper rotators, and exits 1 on any failure.

AnoShell starts no keyring of its own: apps that store passwords (browsers,
mail, Git credential helpers) need a Secret Service running, and `anos doctor`
warns when none answers. [oo7](https://github.com/linux-credentials/oo7) is a
small one with a user service:

```sh
systemctl --user enable --now oo7-daemon.service
```

gnome-keyring or KeePassXC's Secret Service work as well; run one, not two.

## Coding agents

AnoShell ships an agent skill, `agent-skill/anoshell/SKILL.md`, that teaches
coding agents how to manage your install: where your settings live (and that
the checkout isn't edited), the `anos` commands, how to find a setting, fix a
problem or add a piece, plugin, look or theme, what each compositor can and
can't do, and what to ask you before doing. The installer links it, unless you
pass `--no-agent-skill`, for each agent that's set up:

| Agent | Link |
|---|---|
| Claude Code | `~/.claude/skills/anoshell` |
| Codex | `~/.codex/skills/anoshell` |
| Pi | `~/.pi/agent/skills/anoshell` |
| Others that read `~/.agents` | `~/.agents/skills/anoshell` |

A folder of your own at one of those paths is left alone. The links point into
the checkout, so the skill updates with the shell; the uninstaller removes them.
To link it by hand: `ln -s ~/.config/quickshell/ano/agent-skill/anoshell ~/.claude/skills/anoshell`.

## Uninstalling

```sh
curl -fsSL https://anoshell.anorebel.net/u | bash    # or: anos setup uninstall
```

It asks first (on a terminal, as a small wizard), then:

- stops anod and the shell;
- undoes AnoShell's changes to your own files: the include lines and moved
  binds in your Hyprland/niri config (`anos keybinds migrate --revert`), its
  marked blocks in kitty, Ghostty, foot, Alacritty and your shell's rc file, its
  block in `gtk.css` (a `gtk.css` that was a link becomes the link again), its
  Qt colour scheme lines, and the share-picker line in `xdph.conf`;
- resets the cursor and icon theme settings that point at AnoShell's generated
  themes, then removes those themes;
- deletes the files only AnoShell writes (`ano-managed.*` compositor includes;
  a sway include you added by hand keeps its file until you remove the line;
  the hyprtoolkit, Kvantum and QtQuick Controls files it generated);
- puts back the compositor configs the installer replaced;
- removes the checkout (asking first if it has local changes or commits), anod,
  `anos`, the Settings launcher and the caches.

Your settings, history and compositor additions stay (`~/.config/anoshell`
with its `compositors/` folder, listed at the end, `~/.local/state/anoshell`,
`~/.local/share/anoshell`), so installing again picks them up; `--purge` removes
them too, asking for each. Never touched: your `*.ano-backup*` and `*.bak-*`
copies (listed at the end; they are yours to keep or delete), `~/.face`,
downloaded wallpapers, and other apps' data. It also lists compositor files that
still start AnoShell. Flags: `--purge`, `--yes` (needed without a terminal),
`--dir`, `--dry-run`.

A package install (AUR) is removed with the package manager; the uninstaller
still undoes the changes to your files and leaves `/usr` alone.

## Updating

**Settings → Updates** checks your channel (Stable or Dev) once a day, shows
what changed, and updates with one button; `anos update` is the same from a
terminal. See [Updates and the changelog](updates.md).

```sh
anos update            # update from your channel, then say what's left (restart, log out…)
anos setup update      # fast-forward the checkout, rebuild, migrate the config, reload
```

`anos setup` with no arguments, in a terminal, opens an interactive menu for the
same actions. On another machine where `anos` is already installed,
`anos setup install` clones the shell into `~/.config/quickshell/ano` if it
isn't there, builds anod and `anos`, and runs `anos doctor`. See
[The `anos` CLI](cli.md) for every option.

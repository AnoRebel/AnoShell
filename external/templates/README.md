# Your own compositor additions

AnoShell's bundled compositor configs load the files in this folder last, after
AnoShell's defaults, its managed settings and the shared binds, so a line here
wins. They are yours: the installer and anod create a missing one from a
commented template and never overwrite one that exists. Uninstalling keeps this
folder (`--purge` removes it with the rest of `~/.config/anoshell`).

Startup apps for every compositor go in **Settings → Services → Autostart**
(a command or an app, with a delay and an on/off switch). A shared bind is
changed on every compositor in **Settings → Keybinds**. Use these files for
what only one compositor has.

| File | Loaded by | Notes |
|---|---|---|
| `hyprland/env.lua`, `execs.lua`, `general.lua`, `rules.lua`, `colors.lua`, `keybinds.lua` | the end of `hyprland.lua`, in that order | Lua (`hl.*`). `keybinds.lua` loads after the shared binds: `hl.unbind("SUPER + T")` takes a shared chord back before you bind it. A missing file is skipped. |
| `niri/custom.kdl` | `include optional=true` at the end of `config.kdl` | A bind on a shared chord replaces it. |
| `sway/custom.conf` | `include` at the end of `config` | `unbindsym` a shared chord, then bind yours. |
| `mango/custom.conf` | `source_optional` at the end of `config.conf` | mango reads it from `~/.config/anoshell/…` (it expands `~` but not `$XDG_CONFIG_HOME`). |
| `umbriel/custom.toml` | `[include.optional]` after the shared binds | Umbriel applies the main config after its includes: add binds, rules and environment, or replace a shared bind; a key the main config sets (`general.autostart`) keeps its value. |
| `labwc/custom-autostart` | sourced (`sh`) at the end of `autostart` | End long-running lines in `&`. |
| `labwc/custom.env` | `~/.config/labwc/environment.d/anoshell-custom.env` (a link to it) | `VARIABLE=value` lines. labwc's `rc.xml` has no include: there is no override file for it. |

The configs find this folder at `$XDG_CONFIG_HOME/anoshell/compositors`
(`~/.config/anoshell/compositors` without it). This README is AnoShell's and
is refreshed on update.

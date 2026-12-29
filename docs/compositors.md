# Compositors

AnoShell talks to the compositor through one backend
(`services/compositor/`, contract in `BackendContract.md`). It picks the
backend from the session, or from `compositor.backend` when you force one
(Settings → Modules → Compositor):

| Backend | Detected by | Status |
|---|---|---|
| `hyprland` | `HYPRLAND_INSTANCE_SIGNATURE` | supported |
| `niri` | `NIRI_SOCKET` | supported (niri ≥ 26.04) |
| `sway` | `SWAYSOCK` | supported (sway ≥ 1.12) |
| `mango` | `MANGO_INSTANCE_SIGNATURE` | supported (mango ≥ 0.18) |
| `labwc` | `LABWC_PID` | supported (labwc ≥ 0.20) |
| `umbriel` | `UMBRIEL_SOCKET` | supported (umbriel ≥ 1.1; the backend also runs on 1.0) |
| `generic` | anything else | experimental |

`UMBRIEL_SOCKET` with `XDG_CURRENT_DESKTOP=umbriel` comes before everything,
Hyprland included: umbriel run nested in Hyprland passes
`HYPRLAND_INSTANCE_SIGNATURE` on to its clients. When several of the
other backends' variables are set, a matching `XDG_CURRENT_DESKTOP`
wins, then `UMBRIEL_SOCKET`, `MANGO_INSTANCE_SIGNATURE`, `LABWC_PID`
and `SWAYSOCK` last (sway exports it, and labwc `LABWC_PID`, to the
systemd/D-Bus activation environment, where a later session can inherit it).

Sway, mango, labwc and Umbriel have workspaces, the focused output,
fullscreen detection, the window list (overview, Alt+Tab, dock previews),
window focus/close and the dropdown terminal, and the shell runs on each of
them: tested headless (sway, labwc, mango, Umbriel), panels, Settings and
overview included. They don't have everything Hyprland and niri have: no
runtime blur rules, cursor zoom or screen shader (Umbriel has the blur
protocol, so shaped blur works there). Settings → Keybinds edits
Hyprland, niri, sway, mango and Umbriel (labwc keeps its bundled binds). What each adds (checked against their current docs,
2026-11-20):

| | niri | sway | mango | Umbriel |
|---|---|---|---|---|
| Display settings (overlay, Settings → Displays) | `niri msg output` | `output …`; kept in `~/.config/sway/ano-managed.conf` (the installer adds the include at the end of your sway config) | `monitor_rule` lines in `~/.config/mango/ano-managed-outputs.conf`, checked with `mango -p` and reloaded; a monitor your custom.conf has a rule for is edited there (see [displays.md](displays.md#mango)) | `umbriel config set 'output."NAME".…'` overrides through anod, with the "Keep?" prompt and profiles; overrides end with umbriel, so anod reapplies the saved profile when it starts (no managed file) |
| Screen-sharing indicator | `CastsChanged` events | — | — | — |
| Shaped blur (ext-background-effect-v1) | yes | — | — | yes |
| Reserved space (`reservedOf`) | — | yes | — | `usable_area` |
| Pointer position (pet chasing) | — | — | `get cursorpos` | — |
| Outer gaps (connected mode) | — | `gaps outer` | `setoption gap_outer_*` | struts: outer = `layout.gap` + strut |
| Move to workspace (dock menu) | yes | yes | `tagsilent` | focus, then move |
| Infinite desktop | yes | yes | yes (no edge push: mango reports no moves) | yes; floated windows keep their size (umbriel sizes only the focused one, by fraction) |

Desktop theme window styling ([desktop themes](desktop-themes.md)), what
anod writes for a theme's `window` block and Corners part (checked in nested
and headless rigs, 2026-12-13):

| Compositor | Takes | How |
|---|---|---|
| Hyprland | glow (focused window's shadow), inactive shadow, shadow offset and a hard (sharp) shadow, dimming, border gradient, rounding | managed file, and live through `hyprctl eval`; what Hyprland had before a theme is kept and put back without a reload |
| niri | glow (window-rule shadow with `inactive-color` and `offset`; no hard shadow), border and focus-ring colours or gradient (whichever you have on), rounding; no dimming (niri has none) | managed file; niri reloads it |
| sway | border colours (`client.focused` / `client.unfocused`, a gradient's first colour); no shadows, dimming or rounding | managed file, and live through `swaymsg`; your config's colours are put back |
| mango | shadow (every window alike, in the glow's colour, offset by `shadows_position_x`/`_y`; no hard shadow), dimming, focus and border colours, the Corners part's rounding | managed file; anod reloads mango |
| Umbriel | focused and unfocused border colours, shadow (one colour for every window, softness), the Corners part's corner radius; no dimming or gradients | runtime overrides (`umbriel config set`); anod unsets only the ones it set, so your own stay; they end with umbriel, and anod sets them again when it starts |
| labwc | none (no IPC; theme files only) | — |

The rest of a desktop theme works on every compositor: the bar, the desktop layer, the clock,
colours, fonts, corners (the shell's own surfaces), widget dressing, the lock screen and the
power menu are drawn by the shell. The **screen effect** needs a compositor screen shader,
which only Hyprland has; elsewhere its switch in Settings → Appearance → Desktop theme is
greyed out with "not available on <compositor>", and the **Windows** switch says what this
compositor takes (or "not available" on labwc and the generic backend).

Not wired, and why: mango blur is one global switch (no per-app rule for
terminal blur) and its layout list isn't readable for "previous layout";
Umbriel's scrolling is per active workspace only and its screen effects need
presets defined in its config; labwc has no IPC (window focus and close go
through the toplevel); window capture off Hyprland needs Quickshell support
for ext-image-capture first. Their reply parsing is tested against recorded replies
(`scripts/dev/test-sway-model.js`, `scripts/dev/test-mango-model.js`,
`scripts/dev/test-umbriel-model.js`).

`generic` (any other compositor) shows an "experimental" badge in Settings
and `anos doctor`: it has only what the shared protocols give.

## What differs per compositor

With the bundled configs, every compositor starts the same shell with the
same keybinds, panels, lock screen, idle actions, clipboard history,
screenshots, notifications and polkit prompts: those are the shell's own
(all six have session lock, idle notify, screencopy, data control and gamma
control). What stays different is each compositor's own:

| | Hyprland | niri | sway | mango | labwc | Umbriel |
|---|---|---|---|---|---|---|
| Shared keybinds | `ano-managed-binds.lua` | `ano-managed-binds.kdl` | `ano-managed-binds.conf` | `ano-managed-binds.conf` | defaults in `rc.xml` (your edits don't reach it) | `ano-managed-binds.toml` |
| Touchpad gestures ([Settings → Gestures](gestures.md)) | all actions | its own, fixed | commands and actions | commands and actions | none | its own four actions |
| Binds left out | — | — | maximize, column actions | tabs, column pull in/out | directional focus/move, floating, centring, tabs, columns (stacking) | fit-to-screen |
| Extra binds of its own | Caps/Num Lock OSD, Super tap search, pyprland | — | reload on Super+Ctrl+Shift+R, Super tap search, mode_toggle, sticky, splits, scratchpad | reload on Super+Ctrl+Shift+R, global, minimize, layouts, tagmon, scratchpad | Super tap search, snap to edges, always on top | Super tap search, pinned, wheel workspaces, scratchpads |
| Workspaces | numbered, shared | dynamic, per output | numbered, shared | tags 1–9 per output | 9 desktops | dynamic, per output |
| Scrolling layout | built-in | always | — | scroller tags | — | its own (per workspace) |
| Displays, cursor, keyboard layouts (anod) | managed file, live | managed file (niri reloads) | managed file, live (`swaymsg`) | displays: managed rules file + reload (modes from EDID); cursor: GTK only | — (`wlr-randr`/`kanshi`) | outputs and cursor at runtime (`umbriel config set`) |
| Window styling of a desktop theme | most | most, no dimming | border colours | shadow, dimming, colours | — | colours, shadow |
| Blur behind the shell | layer rules | ext-background-effect (no niri layer rule: it blurs a whole surface) | — | one global switch, mostly-transparent shell windows and rofi excluded | — | ext-background-effect |
| Screen-share portal | `-hyprland` | `-gnome` | `-wlr` | `-wlr` | `-wlr` | `-umbriel` |
| Activation environment | the config imports it | the config / niri-session | `/etc/sway/config.d` | mango itself | labwc itself | Umbriel itself |
| Reaches graphical-session.target (for `anos setup service`; where it doesn't, the config's `anos start` starts the services) | yes (`hyprland-session.target`, Hyprland 0.57; or uwsm) | as `niri-session` | no | yes (`mango-session.target`) | only with the commented `labwc-session.target` line in `autostart` | as `start-umbriel` |
| Screen effects, cursor zoom | yes | — | — | — | — | — |
| Window thumbnails | yes | — (the app's icon) | — (the app's icon) | — (the app's icon) | — (the app's icon) | — (the app's icon) |

Dynamic workspaces (niri, Umbriel) keep one empty workspace after the last
used one and drop other empty ones, so the numbers shift: Super+N past the
end lands on that empty workspace, and moving the only window off workspace 1
leaves it at 1 again. labwc's desktops don't say which windows they hold
(ext-workspace has no window list): the bar marks only the shown one occupied.

`anos doctor` checks the session's part of this: the shared binds and anod's
managed file are loaded, no second polkit agent or notification daemon runs,
and the portal backend for screen sharing is installed.

**Another notification daemon taking over at login.** swaync, mako and dunst
ship a D-Bus activation file that claims the notification service. If an app
notifies before AnoShell is up, D-Bus starts that daemon and AnoShell can't
take notifications back (`anos doctor` warns). To stop it, for swaync:

```
systemctl --user mask swaync
mkdir -p ~/.local/share/dbus-1/services
printf '[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/bin/false\n' \
  > ~/.local/share/dbus-1/services/org.erikreider.swaync.service
```

Undo with `systemctl --user unmask swaync` and deleting that file.

## Bundled configs

`external/` has an AnoShell config for each compositor: it starts the shell
and anod, has the AnoShell keybinds (`qs -c ano ipc call …`, Super+Shift+T
for the dropdown terminal included) and the window and layer rules the shell
wants. Copy or link it; each file's header says where it goes and how to
check it.

| Compositor | Files | Check with |
|---|---|---|
| Hyprland | `external/hyprland/hyprland.lua` → `~/.config/hypr/hyprland.lua` | `Hyprland --verify-config` |
| niri | `external/niri/ano.kdl` | `niri validate -c` |
| sway | `external/sway/ano.conf` → `~/.config/sway/config` | `sway -C -c` |
| mango | `external/mango/ano.conf` → `~/.config/mango/config.conf` | `mango -p -c` |
| labwc | `external/labwc/{rc.xml,autostart,shutdown,environment}` → `~/.config/labwc/` | labwc's log on start |
| Umbriel | `external/umbriel/ano.toml` → `~/.config/umbriel/config.toml` | `umbriel config validate` |

### Your own additions

Startup apps for every compositor go in Settings → Services → Autostart, and
a shared bind changes on every compositor in Settings → Keybinds. For what only
one compositor has, each bundled config loads your own file(s) last, from
`$XDG_CONFIG_HOME/anoshell/compositors/<compositor>/` (`~/.config/anoshell/…`),
outside the checkout, so updating the shell never touches them. The installer
and anod create each once from a commented template (`external/templates/`;
one you delete stays deleted, one a later release adds still arrives, both
recorded in `~/.local/state/anoshell/overrides-seeded`) and never overwrite
one; `anos doctor` lists them and runs the session compositor's checker. Check
after editing (`anos run config` does when the editor closes): a broken
`custom.kdl` makes niri reject the whole config, which at login can leave the
session without the shell and binds. The folder's README.md says what goes
where and what a broken file does on each:

| Compositor | Your files | Loaded |
|---|---|---|
| Hyprland | `hyprland/{env,execs,general,rules,colors,keybinds}.lua` | at the end of `hyprland.lua`, after the managed settings and shared binds (`hl.unbind` in `keybinds.lua` takes a shared chord back); a missing file is skipped; a broken or unreadable one is reported after the others have loaded. `require("name")` finds `name.lua` there; the old `require("Ano.…")` paths and the commented `Ano.monitors`/`Ano.workspaces` hooks are gone (put such lines in `general.lua`) |
| niri | `niri/custom.kdl` | `include optional=true`, last |
| sway | `sway/custom.conf` | `include`, last |
| mango | `mango/custom.conf` | `source_optional`, last; mango expands `~` but not `$XDG_CONFIG_HOME`, so it's always `~/.config/anoshell/…` (with `$XDG_CONFIG_HOME` elsewhere, link that path to yours; the installer and `anos doctor` say so) |
| Umbriel | `umbriel/custom.toml` | `[include.optional]` after the shared binds; Umbriel applies the main file after its includes, so a key it sets (`general.autostart`) keeps its value |
| labwc | `labwc/custom-autostart`, `labwc/custom.env` | sourced at the end of `autostart`; read as `~/.config/labwc/environment.d/anoshell-custom.env` (a link the installer makes). `rc.xml` has no include, so there is no file for it |

Before this, the Hyprland files were `custom/*.lua` inside the checkout
(`~/.config/hypr/Ano`, a link the installer now removes), and sway, mango and
Umbriel loaded `~/.config/<compositor>/local.conf` (`local.toml`). The
installer, `anos setup update` and anod copy edited ones over once, into a file
that is missing or still the template (never over your own edits); that
includes edits an older `anos setup update --force` put in the checkout's git
stash (`anos doctor` lists those; the uninstaller keeps a checkout with a
stash). The old local files are left where they are, no longer loaded; other
files in `custom/` aren't copied (they wouldn't load).

The bundled configs used to start `bauh-tray` (Hyprland, niri; its rules are gone too) and run
`iio-sensor-proxy` as your user; they don't any more (it's a system service
D-Bus starts). nm-applet, kdeconnectd, pyprland and iio-hyprland/iio-niri start
only when installed. Anything else you want at login: Settings → Services →
Autostart.

The labwc
autostart leaves `labwc-session.target` off: starting it ties
graphical-session.target (portals, notifiers) to labwc's lifetime.

## Sway

Written against sway 1.12 ([sway-ipc(7)](https://github.com/swaywm/sway/blob/1.12/sway/sway-ipc.7.scd),
[sway(5)](https://github.com/swaywm/sway/blob/1.12/sway/sway.5.scd)).

- Workspaces come from ext-workspace-v1, which sway has since 1.12; earlier
  versions show none.
- Quickshell's I3 module gives the focused output and runs commands
  (`workspace number N`, `workspace next_on_output`, `exit`,
  `output * power off|on`, `gaps outer all set N`,
  `input type:keyboard xkb_switch_layout next|prev`, `[con_id=N] focus|kill`).
- Which workspaces hold windows, fullscreen and the window list come from
  `swaymsg -t get_tree`, and keyboard layouts from `swaymsg -t get_inputs`,
  refreshed on window, workspace and input events. Needs `swaymsg` (part of
  sway).
- Sway numbers workspaces across outputs, like Hyprland. A workspace without
  a leading number gets the smallest number no other workspace on its output
  has; switching goes through its
  ext-workspace handle, so it lands on the right one. Sway has no maximised
  state, so only fullscreen (a window's, a container's, or a global one,
  which covers every output) hides the bar.
- Infinite desktop ([workspaces](workspaces.md)): `floating enable`,
  `resize set`, `move absolute position` and `floating disable` per
  `[con_id=N]`, one command list per batch. A floating window whose centre
  crosses to another output moves to that output's workspace, so the shell
  parks such windows past every output. No scrolling layout.

## Mango

Written against mango 0.18.3 ([IPC](https://mangowm.github.io/docs/ipc/),
[dispatchers](https://github.com/mangowm/mango/blob/0.18.3/docs/bindings/keys.md),
[src/ipc/ipc.c](https://github.com/mangowm/mango/blob/0.18.3/src/ipc/ipc.c)).

- The shell connects to the socket in `MANGO_INSTANCE_SIGNATURE` directly; no
  `mmsg` needed. One line per connection: `watch all-monitors` and
  `watch all-clients` stay open and resend the whole state on every change;
  each `dispatch …` gets one reply and the connection closes. A watch that
  drops reconnects after 2 s.
- Tags are the workspaces: per monitor, numbered 1–9, several can be shown
  at once. A tag counts as occupied when it holds a client.
- Actions: `view,N` (or `viewcrossmon,N,<monitor>` on another monitor),
  `viewtoleft`/`viewtoright`, `quit`, `sleep_monitor`/`wakeup_monitor`
  per monitor, `switch_keyboard_layout` (forward only: mango's IPC doesn't
  list the layouts), `focusid` and `killclient` with `client,<id>`.
- Fullscreen and maximised clients come from the client list. With two tags
  shown on a monitor, its windows count as on the first.
- The dropdown terminal is minimized while hidden (`minimized`,
  `restore_minimized`) and placed with `resizewin`, `centerwin` and
  `smartmovewin`; it floats through the window rule in
  `external/mango/ano.conf` (without it, it opens tiled).
- Scrolling ([workspaces](workspaces.md)): anod writes
  `~/.config/mango/ano-managed.conf` (`tag_rule=id:N,layout_name:scroller`,
  `scroller_default_proportion`, `window_rule=scroller_proportion:…`), which
  the bundled config sources, and sends `dispatch reload_config` on the
  socket. Infinite desktop: `togglefloating`, `resizewin` and `movewin` per
  client; a leading `-` or `+` makes `movewin` relative (mango 0.18.5
  `src/dispatch/bind.c`), so moves are sent relative to the last position.
- The bundled config uses mango 0.18's keyword names (`exec_once`,
  `window_rule`, `layer_rule`, `border_px`); mango's newer docs spell some
  differently. Lines are read up to 255 bytes.

## Umbriel

Written against umbriel 1.1.0 (`umbriel --help`, `umbriel msg --help`,
`umbriel config schema --json`, [docs](https://github.com/noctalia-dev/umbriel/tree/v1.1.0/docs/user)),
run nested in Hyprland.

- The bundled config needs umbriel 1.1 or newer: the dropdown terminal's
  scratchpad (`anodrop`) sets `capture_launches = false`, so an app launched
  while the dropdown is shown opens as a normal window instead of inside the
  dropdown's pad. Older Umbriel refuses the key, so the bundled config needs 1.1.
  Your own `main` scratchpad keeps Umbriel's default (launches go into it
  while it's shown).
- 1.1 also fixes workspace switching across several monitors, keeps
  fullscreen windows inside the bar's reserved space, and removes a stall
  when closing windows with blur on. Its overview additions (workspace
  strip, right-button pan) are Umbriel's own overview; AnoShell's overview
  (Super+Tab) doesn't use them.

- Umbriel exports `UMBRIEL_SOCKET` (`$XDG_RUNTIME_DIR/umbriel-<display>.sock`)
  and `XDG_CURRENT_DESKTOP=umbriel` to everything it starts; the `umbriel`
  CLI finds the compositor through the first.
- One `umbriel subscribe windows,workspaces,keyboard_layout,outputs` process
  drives the backend: it prints a JSON line `{"event": …, "data": …}` holding
  the whole state of that kind at start and on every change (identical
  repeats are dropped). If it exits (umbriel restarted), it's started again
  after 2 s.
- Workspaces are per output, numbered from 1 (`index`), like niri's; umbriel
  keeps an empty one at the end. A window's `active` flag marks the focused
  window (`focused` only means focused within its workspace). Geometry is in
  layout coordinates.
- Fullscreen: a shown fullscreen window. Covered (wallpaper hidden): also a
  window maximised to the edges (`window-toggle-maximize-to-edges`); a
  full-width column (`window-toggle-maximize`) isn't.
- Actions run `umbriel msg`: `workspace-switch --index N [--output O]`,
  `workspace-next`/`workspace-previous`, `session-quit skip-confirmation`,
  `dpms-off`/`dpms-on`, `keyboard-layout-next` (Umbriel only steps forward:
  back is forward n−1 times), `window-focus <id>`, `window-close <id>`.
- Runtime settings are `umbriel config set` overrides, which last until
  umbriel exits: outer gaps (connected mode) through `layout.struts.*`, the
  cursor (Settings → Looks) through `input.cursor.theme`/`size` (anod sets it
  again when it starts), and the display overlay through `output."NAME".mode`/`scale`/`position`
  (`transform`/`enabled`/`vrr` too). Umbriel refuses a value that gives any
  error or warning.
- Display settings (overlay and Settings → Displays) go through anod's
  Umbriel backend like on the other compositors: it reads
  `umbriel outputs --json` (VRR from `config get output."NAME".vrr`, since
  `adaptive_sync` is what the monitor supports), checks every value first,
  then sets only what changed (positions always, as umbriel places outputs
  without one itself). On a refusal it sets the values it already changed
  back and reports Umbriel's reason, so nothing stays half-applied. Risky
  changes ask "Keep these settings?" and revert after 15 s. Overrides last
  until umbriel exits and anod writes no Umbriel file, so it reapplies the
  profile saved for the connected monitors when it starts (and on hotplug);
  settings you want without anod go in `[output."NAME"]` in your config.
  VRR on is `vrr = "always"`; a monitor matched by an identity section
  (`[output."Make Model Serial"]`) reads as VRR off. Keyboard layouts aren't
  applied on Umbriel (set them in its config). Without anod, the overlay
  applies through the backend directly: a refused value stops the batch
  there (earlier values stay) and a notification says why.
- Outputs (`outputs` event) feed the display overlay; `reservedOf` is each
  output's `usable_area` inside its position and logical size.
- Blur: Umbriel 1.1 implements ext-background-effect-v1 while
  `appearance.blur.enabled` and `appearance.blur.client_requests` are on (the
  bundled config sets the latter), so surfaces that send a blur region
  (notification cards, the connected frame, the reader) get shaped blur, and
  the region wins over a layer rule. Everything else still blurs through the
  layer rules in the bundled `external/umbriel/ano.toml` (copy or link it to
  `~/.config/umbriel/config.toml`; it starts the shell and anod, and has the
  AnoShell keybinds with `qs -c ano ipc call …`).
- Settings → Keybinds edits Umbriel's binds too: anod writes the shared ones
  to `~/.config/umbriel/ano-managed-binds.toml`, which the bundled config
  includes (Umbriel reloads by itself). Umbriel-only extras stay in the
  bundled `[keybinds]` table; check hand edits with `umbriel config validate`.
- Not wired, and why: no screen-sharing indicator (Umbriel's `screencast`
  event carries screencast *target* commands — window, output, follow,
  clear — not capture started/stopped); no cursor zoom (Umbriel has none);
  no screen shader (Umbriel's effect presets use their own GLSL entry point
  and are declared in its config; AnoShell's shaders are Hyprland-style);
  window capture isn't offered (Quickshell captures windows through
  Hyprland's toplevel export only).
- In a nested umbriel 0.1.0, `dpms-off` left the compositor unable to
  answer `outputs` queries, and `dpms-on` then hung; not retried on 1.0 or
  on a real session.

## labwc

Written against labwc 0.20 ([labwc(1)](https://github.com/labwc/labwc/blob/0.20.2/docs/labwc.1.scd),
[labwc-config(5)](https://github.com/labwc/labwc/blob/0.20.2/docs/labwc-config.5.scd)).

labwc has no IPC. Workspaces and windows come from ext-workspace-v1 and the
foreign-toplevel protocol, as on the generic backend, and the session ends
with `labwc --exit`. The dropdown terminal is minimized and restored through
foreign-toplevel; where it opens comes from the window rule in
`external/labwc/rc.xml` (1440×640 at the top edge; labwc sizes in pixels).

If your `rc.xml` has a `<privilegedInterfaces>` block, labwc hides every
privileged protocol it doesn't list from non-sandboxed clients. AnoShell
needs these allowed:

| Interface | For |
|---|---|
| `zwlr_layer_shell_v1` | every shell surface (required) |
| `zwlr_foreign_toplevel_manager_v1` | windows: dock, switcher, task view |
| `ext_workspace_manager_v1` | workspaces |
| `ext_session_lock_manager_v1` | the lock screen |
| `zwlr_screencopy_manager_v1` | screenshots (`grim`) and window previews |
| `ext_data_control_manager_v1`, `zwlr_data_control_manager_v1` | clipboard history (`wl-paste`, `cliphist`) |
| `zwlr_gamma_control_manager_v1` | night light (`wlsunset`; Hyprland uses `hyprsunset` instead) |
| `ext_idle_notifier_v1` | idle actions |

## Generic

Any other Wayland compositor: workspaces from ext-workspace-v1 (shown ones
only count as occupied), windows and fullscreen from foreign-toplevel. No
session control (exit, DPMS, layouts).

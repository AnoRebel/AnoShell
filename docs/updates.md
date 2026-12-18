# Updates and the changelog

AnoShell updates itself from **Settings → Updates**, without a terminal, and
shows what changed in every version. `anos update` does the same from a
terminal. Both work on a git checkout (the installer's
`~/.config/quickshell/ano`); a shell installed from a package is updated with
the package manager.

## The channel

**Settings → Updates → Update channel** (`updates.channel`):

| Channel | Follows |
|---|---|
| Stable (default) | the newest release tag (`vX.Y.Z`) on the `main` branch |
| Dev | the tip of the `dev` branch: changes before they're released |

Until you pick one, the channel follows the checkout's branch: Dev when it is
on `dev`, Stable otherwise (the installer's choice too).

Switching the channel only changes what is checked and offered; nothing moves
until you press **Update** (or **Switch**). Stable → Dev is normally a
fast-forward. Dev → Stable moves the checkout back to the release; when the
checkout has commits the release doesn't, the card says so and asks first
("Keep my commits on a backup branch and switch"), and keeps them on an
`ano-backup/<time>` branch.

## Checking

With **Check once a day** (`updates.autoCheck`, on by default), anod runs
`git fetch` for the channel's branch and the tags once a day (an hourly look at
when it last did, so a suspended laptop catches up), and **Check now** does it
at once. No GitHub API and no account: the remote the checkout already uses.
Offline or a failed fetch shows a quiet "couldn't check" line, never a
notification.

When the channel has something new, anod sends one notification per new
version, and Settings → **Home** shows a card: "AnoShell 0.3.4 is available"
with the changelog between your version and the new one (the sections of the
new `CHANGELOG.md` newer than yours; on Dev, the `[Unreleased]` entries your
checkout doesn't have yet, else the commit subjects).

## Updating

**Update** does what `anos setup update` does without `--force`:

1. Your old in-checkout compositor edits are moved to
   `~/.config/anoshell/compositors` first, so they don't block the update.
2. A checkout with uncommitted changes, or with local commits that diverge
   from the channel, is left alone, with the reason (the card says so before
   you press anything). `anos setup update --force`
   in a terminal handles those (it stashes and backs up); there is no force
   from Settings.
3. The checkout fast-forwards to the channel's target.
4. When anything under `anod/` changed, anod and `anos` are rebuilt
   (`anod/install.sh`; the bundled binaries without Go) and your config is
   migrated. If that build fails, the checkout is already updated: the card
   then offers **Rebuild**, which tries the build again.

Then the card says what the update still needs, least disruptive first:

| Changed | Then |
|---|---|
| QML, scripts, shaders, assets | nothing: the shell reloads by itself ("Updated — reloaded") |
| `external/<compositor>/` | that compositor's config is reloaded, when it is the one running (niri reloads its config by itself) |
| `anod/` | **Restart now** (`anos restart`; the bar and pill are gone for a few seconds) |
| environment lines (Hyprland `hl.env`, niri `environment {}`, Umbriel `[environment]`, mango `env=`, labwc `environment`, `import-environment`) or `systemd/` units | **Log out to finish**: running programs keep the old environment. There is no button that logs you out |

The same result shows in Settings when the update was run with `anos update`.
A restart or log-out still to do stays on the card across the shell's reload
(and across a restart, for the log-out) until it has happened or you press
**Dismiss**.

## The changelog

`CHANGELOG.md` at the top of the checkout lists every version, newest first
([Keep a Changelog](https://keepachangelog.com/en/1.1.0/): one
`## [x.y.z] - YYYY-MM-DD` section each, plus `## [Unreleased]` on dev).
Settings → Updates → **Changelog** shows it: each version folds open, and the
search box keeps the versions that mention what you type, opened, with the
matches highlighted. The Ctrl+K palette finds the page ("changelog",
"update channel"), not each entry.

Each release adds its section; the GitHub release notes are taken from it.

## From a terminal

```sh
anos update --check              # what's new on your channel, nothing changes
anos update                      # update, then say what's left
anos update --channel dev        # use the dev channel this once
anos update --allow-switch       # agree to a switch that leaves local commits (kept on a backup branch)
anos update --check --json       # the status as JSON
```

anod does the work when it runs (so Settings sees the result); without anod,
`anos update` does it itself.

## Settings

| Key | Default | |
|---|---|---|
| `updates.channel` | `"stable"` | `stable` or `dev`; while it isn't in your own config, the checkout's branch decides (dev → Dev) |
| `updates.autoCheck` | `true` | anod checks the channel once a day and notifies once per new version |

The other `updates.*` keys (`enable`, `intervalMin`, `command`) are for your
system's package updates (Settings → Services → Package updates), not
AnoShell's.

## For scripts: anod methods

| Method | |
|---|---|
| `updates.status {channel?}` | the status as last checked (no network) |
| `updates.check {channel?}` | fetch, then the status |
| `updates.apply {channel?, allowSwitch?}` | update; `{result: {from, to, version, actions, rebuilt, backup, upToDate}, compositorReloaded}` |
| `updates.restart` | restart anod and the shell, detached |
| `updates.changelog` | every section of the checkout's `CHANGELOG.md` |
| `updates.dismiss` | forget what the last update still needed |

Events: `updates.status` after each check and update, `updates.applied` after
an update. anod remembers the last check, the last version it notified about, a
rebuild still owed and what the last update still needs in
`$XDG_STATE_HOME/anoshell/updates.json`. The status carries `diverged`,
`rebuild` and `pending` for those.

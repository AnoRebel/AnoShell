# Updates, changelog, clipboard dates, pill clicks, network feedback, interactive OSDs — short design

Date: 2026-12-18. Approved by the user in chat ("Yes, but also: …").

## Intent
The user is switching to AnoShell daily on six compositors. They want to stay current without a
terminal, see what changed, find old clipboard items by when they were copied, and have the small
surfaces (pill items, OSDs, network) respond to what they actually touched.

## 1. Updater (anod + Settings → Updates)
- **Channel**: Settings → Updates → "Update channel": Stable (tagged releases on `main`) | Dev (the
  `dev` branch). Stored as `updates.channel` ("stable" default). Switching channel only changes what
  is checked and offered; nothing moves until Update is pressed (switching stable→dev is a fast-forward
  usually; dev→stable may need a reset: say so and ask, keeping local commits on a backup branch like
  `anos setup update --force`).
- **Check**: anod `git fetch`es the channel's remote branch (and tags) once a day
  (`updates.autoCheck`, default true) and on "Check now". No GitHub API. Offline/auth failure: a quiet
  "Couldn't check" line, no notification.
- **Offer**: when the channel has commits the checkout doesn't: a notification (once per new version)
  and a card on Settings → Home: "AnoShell 0.3.4 is available" + the changelog between the installed
  version and the new one (sections of CHANGELOG.md newer than the installed version, read with
  `git show <remote>/<branch>:CHANGELOG.md`; dev channel with no new section: the commit subjects).
- **Update**: the same steps as `anos setup update` (keepLegacyEdits, fast-forward only; dirty or
  diverged checkout → refuse with the reason, no --force from the UI), then rebuild `anod`/`anos`
  (`anod/install.sh`) when anything under `anod/` changed. Then decide from the changed paths:
  - only QML/scripts/shaders/assets → the shell hot-reloads; say "Updated — reloaded".
  - `anod/` changed → "Restart now" button (`anos restart`; bar/pill gone for a few seconds).
  - `external/<compositor>/` changed → reload that compositor's config (the running one only).
  - environment lines (`hl.env`, niri `environment`, sway/mango env, labwc `environment`) or
    `systemd/` units changed → "Log out to finish" (no button that logs out).
  Several apply: show all, most disruptive last.
- **CLI**: `anos update [--check] [--channel stable|dev]` mirrors it (anod does the work).

## 2. Changelog
- `CHANGELOG.md` at the repo root, Keep-a-Changelog style, one `## [x.y.z] - YYYY-MM-DD` section per
  version, newest first; back-filled for 0.1.0–0.3.3 from the tags and release notes. Every release
  adds its section (release notes are then taken from it).
- Settings → Updates: every version, newest first, collapsible, with a search box (matches headings
  and lines, highlights hits; Ctrl+K palette indexes the page, not each entry).

## 3. Clipboard
- Copy time: Cliphist.qml stamps each id the first time it sees it (every copy already calls
  `cliphistService update` right after `cliphist store`), kept in
  `$XDG_STATE_HOME/anoshell/clipboard-times.json` (id → epoch ms), pruned to ids still listed.
  Entries from before have no time and count as "Older".
- Shown on each row of the clipboard manager and the pill's stash: relative under an hour
  ("2 min ago"), else "14:02" today, "Mon 14:02" this week, "12 Dec" older.
- Filter chips in the manager: All · Today · Yesterday · This week · Older (with the existing search).
- The manager gets `PanelDragHandle` (key "clipboard"); position kept for the session.
- Key hints wrap (done, 989d29e).

## 4. Pill item clicks
- A left click on the pill's battery item opens battery/power: the pill grows into a new
  "power" target (battery %, time left, charging, power profile, and the session buttons), or the
  bar's battery popout content if it fits; on a desktop without a battery the item isn't shown.
- A left click on the weather/temperature item opens the weather panel (`weatherPanel` IPC).
- Elsewhere on the pill, clicks keep `anoSpot.actions`. Same rule for the bar: battery and weather
  modules open their own panels on click (they have hover popouts today).

## 5. Network feedback
- The network manager (networkOrbit and the sidebar's network panel) shows a spinner on the network
  being joined from the click until NetworkManager reports connected or failed, and while its password
  prompt is open (the row shows "Waiting for password…"). A failure shows the reason inline.

## 6. Interactive OSDs
- Volume and brightness OSDs take the pointer: hovering keeps them up (the hide timer pauses), the bar
  is a slider (drag or wheel), the icon toggles mute (volume) / does nothing for brightness unless the
  backend supports off. They hide on the normal timer after the pointer leaves.
- The display OSD (monitor connected/disconnected): clicking it opens Settings → Displays.
- Keyboard-only users: unchanged (OSDs still appear on keys).

## 7. EasyEffects in Settings (added 2026-12-18)
- With `audio.easyEffects.enable` on and EasyEffects running, Settings → General → Audio shows an
  EasyEffects card: global bypass, output preset and input preset (dropdowns from `easyeffects -p`,
  current from `-s`), audio sharing and microphone monitoring toggles (`--audio-sharing`,
  `--microphone-monitoring`), "Open EasyEffects" and "Reset". All through its command line
  (services/EasyEffects.qml), never its config files. Not running: one line saying how to start it.
- The audio device lists are dropdowns (done, d25d372).

## Not changing
- No auto-install of updates; no GitHub API; no force-reset from the UI.

## Open (bug, needs the user)
- Copying an image in WhatsApp Web: history shows only text/html and a blob: URL for that copy, no
  image/png. Next step: the user copies an image and we read `wl-paste --list-types`.

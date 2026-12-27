# Launcher providers and productivity

Everything here is **off until you turn it on**. While off, nothing is
created, read or run.

## Launcher providers

Settings → Modules → **App Launcher**. Results appear above your apps, and the
arrow keys and Enter work across both.

| Provider | Key (`search.plugins.…`) | How to use it | Needs |
|---|---|---|---|
| Calculator | `calculator.enable` | type a sum or a conversion (`2+2*3`, `5 km to mi`); Enter copies the answer | `qalc` (libqalculate) |
| Emoji | `emoji.enable` | type a name (`fire` → 🔥); `:` alone lists only emoji; Enter copies | nothing |
| Packages | `packages.enable` | `pkg firefox`; Enter installs it in your terminal | `paru` or `yay` (`packages.helper` picks one) |
| Actions | `actions.enable` | type an action's name: Lock screen, Suspend, Reboot, Power off | nothing |
| Colour schemes | `schemes.enable` | `scheme …` switches the Material variant (tonal-spot, rainbow…) or a fixed theme, live | anod (for the variant) |
| Looks | `looks.enable` | `look …` switches the look, live | nothing |

**Actions** come from `search.plugins.actions.items`. Each item has a `name`,
an `icon` (Material Symbols), a `command` (an argument list, never run through
a shell) and `dangerous`. A dangerous action (reboot, power off) is refused,
with the reason shown, until you turn on `actions.enableDangerous`.

```json
{ "name": "Restart Wi-Fi", "icon": "wifi", "command": ["nmcli", "radio", "wifi", "off"], "dangerous": false }
```

`anos doctor` warns when a provider is on but its tool is missing.

## Productivity

![The calendar popup](images/calendar.webp)
![The HUD](images/hud.webp)

Settings → Sidebars → **Productivity**.

- **Notepad** (`notepad.enable`): tabs of text in the right sidebar, saved
  as you type to `~/.local/share/anoshell/notepad.json`. A tab is named after
  its first line.
- **To-do** (`todo.enable`): a list kept in a todo.txt (one task per line,
  `x <date> ` in front when it's done). The file is `todo.file`, or
  `~/.local/share/anoshell/todo.txt` by default. Edit it in any editor and the
  sidebar updates at once; changes made in the sidebar are written straight
  back. Tick a task and it strikes through, then folds under **Done**;
  double-click a task to edit it; remove one (or clear the done ones) and the
  **Undo** toast brings it back in its place for a few seconds. todo.txt markup shows as chips: `(A) ` priority (A red, B
  tertiary), `due:2026-10-25` (or `due:today`, `due:tomorrow`, `due:fri`),
  `+project` and `@context`.
- **Pomodoro and stopwatch** (`pomodoro.enable`): focus, short break and long
  break (`focusMinutes`, `breakMinutes`, `longBreakMinutes`,
  `cyclesBeforeLongBreak`), with a notification at each change. It is separate
  from Focus Time: it doesn't turn on Do Not Disturb or track apps.
- **Sticky note** (`stickyNotes.enable`): a note on the desktop, kept in
  `~/.local/share/anoshell/sticky.md`. With **click-through**
  (`stickyNotes.clickThrough`), clicks go to the windows below, except on its
  pin, which turns click-through off again. Also
  `qs -c ano ipc call stickyNote clickThrough`. Its place and size are
  `stickyNotes.x`, `y`, `width` and `height`.

## Undo

Removing a to-do, a clipboard entry or pin, a desktop piece or page, or a
keybind (Settings → Keybinds) needs no confirmation: it goes at once and a
toast at the bottom of the focused screen offers **Undo** for 6 seconds,
putting it back exactly where it was. The last three removals can be undone,
newest first: click Undo, press Ctrl+Z in Settings, or run
`qs -c ano ipc call undo last`. When the thing changed since (another edit to
the same layout or keybinds), Undo says so and changes nothing. Removing an
Atelier install, clearing the clipboard history and resetting all keybinds
have no undo.

## Media center

**Super+O** opens it, and so does a click on the pill (which can grow into it:
Settings → AnoSpot). The left side is what's playing: the art, a position bar
to drag, click or scroll, the song buttons and the output volume. A phone
connected through KDE Connect gets its own volume slider below this computer's,
while one of its players is listed. A grey slider is muted; moving it unmutes.
The right side has three tabs:

- **Lyrics**: the synced lyrics, following the song; click a line to go to it.
  Off until you turn them on (`lyrics.enable`): each song's title and artist
  are then looked up on LRCLIB and NetEase, after your own `.lrc` files.
- **Players**: every app and browser tab that is playing or paused. Click one
  to control it here; its buttons pause it, skip, or show the app. With song
  recognition on (`musicRecognition.enable`), "What's this song?" is here too.
- **Sound**: the output device, each app's own volume and mute, and
  EasyEffects' presets when that is on and running.

Keys: Space plays or pauses, Left/Right change song, Shift+Left/Right move
10 seconds, 1-3 pick a tab, Esc closes.

![The media center: what's playing beside its lyrics](images/media-center.webp)

## EasyEffects

With **Settings → General → Audio → EasyEffects quick toggle** on, the right
sidebar gets an EasyEffects toggle (bypass, output presets), and Settings →
General gets an **EasyEffects** card:

- **Bypass all effects**, the **Output preset** and **Input preset** (lists
  from `easyeffects -p`, the current ones from `-s`; `-l <name>` loads one),
  **Audio sharing** and **Microphone monitoring** (hidden on an EasyEffects
  without those options).
- **Open EasyEffects** (starts it when it isn't running) and **Reset…**, which
  asks once, then runs `easyeffects -r` (every EasyEffects setting back to its
  defaults).

Everything goes through EasyEffects' own command line, only while its server
socket exists, and is read when the sidebar or the card opens (never polled);
the shell never edits its files. When it isn't running, the card says how to
start it (`easyeffects --service-mode`). An input and an output preset with
the same name: `-l` loads whichever EasyEffects picks. `qs -c ano ipc call
easyEffects status` prints the state.

## Dropdown terminal

**Super+Shift+T** drops a terminal in from an edge of the focused screen and
puts it away again; the session inside keeps running while it's hidden. It is
your default terminal (Settings → Modules → Default Applications) started with
its own window class, `ano.dropterm`, so it needs one that can set it: kitty,
foot, Alacritty, Ghostty or WezTerm. Settings → Modules → Dropdown terminal
picks the edge (top, bottom, left, right or center), its width and height as a
share of the screen's free area, and a command to run in it instead of your
shell. Pressing the key while it is shown but another window has focus brings
it back to the front; pressing it again hides it.

![The dropdown terminal from the top edge](images/dropdown-terminal.webp)
![The dropdown terminal from the left edge](images/dropdown-terminal-left.webp)
![Its card in Settings → Modules](images/dropdown-terminal-settings.webp)

| Compositor | Hidden on | Placed by the side setting |
|---|---|---|
| Hyprland | the special workspace `anodrop` | yes |
| sway | the scratchpad | yes |
| niri | the empty workspace at the end of its screen | yes |
| Umbriel | the `anodrop` scratchpad (from `external/umbriel/ano.toml`) | yes, flush against the edge |
| mango | minimized | yes (floats by the rule in `external/mango/ano.conf`) |
| labwc | minimized | the rule in `external/labwc/rc.xml` (top edge, fixed size) |
| others | minimized | no: the compositor places it |

`qs -c ano ipc call dropTerminal toggle|open|close|status` drives it from
anything else, e.g. a keybind on a compositor without a bundled config.

## Live pins

Keep part of a window on screen, live: a video in a corner, a build log's
last lines, a chat while you work elsewhere. **Super+Alt+P** (or
`qs -c ano ipc call livePins pick`) shows your windows; click one, then drag
a rectangle over its preview. The pin opens where you drew it, at the
window's own size (at most 60% of the screen).

- Drag a pin to move it, its bottom-right corner to resize it (the shape is
  kept). Double-click it to focus the window it shows.
- Hover it for two buttons: move it between **above windows** and **on the
  desktop**, and close it. New pins open where `livePins.layer` says
  (`top` or `bottom`).
- Each pin captures the window `livePins.fps` times a second (default 10,
  Settings → Modules → Live pins). It stops capturing while pins are hidden,
  the screen is locked, or (desktop pins) a window covers the screen, or
  (pins above windows) a fullscreen window is up.
- When the window closes, its pin closes too and a notification says so.
- Pins last until you close them or the shell restarts.

`qs -c ano ipc call livePins pick | clear | toggle | list` (`clear` also cancels an open picker; `toggle` hides
and shows every pin; `list` prints them as JSON). It needs window capture,
which only the Hyprland backend has today (Hyprland's toplevel export);
elsewhere Settings shows the module as unavailable. Turn it off in Settings →
Modules → Enabled Modules.

## Clock

Alarms, world clocks, a timer and a stopwatch in one small panel: middle-click
the bar clock, press Super+Ctrl+C, or `qs -c ano ipc call clock toggle`
(Settings → Modules → Clock switches the panel off; alarms keep ringing).

- **Alarms**: a time, a label and the days it repeats on (none: once, then it
  switches itself off). They ring with the panel closed: a critical
  notification with **Snooze** and **Dismiss**, and, with **Alarm sound**
  (`clock.alarmSound`, on by default although other shell sounds are off), the
  sound theme's `alarm-clock-elapsed` every few seconds through `pw-play` at the
  output's volume. An alarm nobody answers stops after `clock.ringMinutes` and
  leaves a "Missed alarm" notification; one that came due while the machine
  slept rings on resume, or is reported missed when more than 30 minutes late.
  Snooze is `clock.snoozeMinutes` (a pending snooze is forgotten on restart).
  `qs -c ano ipc call clock snooze|dismiss`; `clock next` prints the next
  alarm, which the bar clock's popout and the lock screen (`clock.showOnLock`)
  also show.
- **World clocks**: IANA zone names (`Asia/Tokyo`, `America/New_York`), checked
  against `/usr/share/zoneinfo`; each zone's offset comes from `date +%z`
  (rechecked hourly, for daylight saving).
- **Timer** and **stopwatch**: the same ones as the timer piece and the
  sidebar's Pomodoro card. The timer ends on time with the panel closed, with a
  notification and the alarm sound. From a script:
  `qs -c ano ipc call clock countdown 300` sets a 5-minute timer and starts it;
  `clock stopwatch` starts or pauses the stopwatch.

Alarms and zones are kept in `~/.local/state/anoshell/clock.json`.

## Removable drives

The module `drives` (add it to any bar in Settings → Bar, or to the pill in
Settings → AnoSpot → Bar modules) appears while a USB stick, SD card or other
hot-pluggable disk is plugged in. Its popout lists each drive and its
partitions: **Mount** / **Unmount**, **Open** (your file manager) and
**Eject**, which unmounts everything and powers the drive off. While data is
still going to a drive the icon spins and the drive says *Writing … MB/s ·
not safe to remove*, with how much the system still has to write; during
Eject it says *Ejecting…* until the data is on the drive. A notification
says when a drive is plugged in and when it's safe to remove
(`drives.notify`, Settings → Services). `qs -c ano ipc call drives list`
prints the state; `mount`, `unmount` and `eject` take a device path.

## KDE Connect

Your phone through KDE Connect, off by default: **Settings → Services → KDE
Connect** (`kdeConnect.enable`). It needs `kdeconnectd` running (the bundled
Hyprland and niri configs start it; the shell never does) and a phone paired
from the KDE Connect app.

- The bar module **Phone** (`kdeconnect`) shows the phone and its battery;
  its popout lists paired devices with **Ring**, **Ping**, **Clipboard** (send
  yours) and **File…** (pick one with `zenity`).
- A pairing request from a phone shows a notification with Accept and Reject.
- With more than one paired device, `kdeConnect.device` picks the one the bar
  and actions use (empty: the first reachable one).
- `qs ipc call kdeConnect status | ring | ping | sendClipboard | refresh`.

The shell follows kdeconnectd's D-Bus signals and asks again only about the
device a signal names; nothing polls. Every call gives up after 5 s, so a
kdeconnectd that runs but doesn't answer is shown as "not answering" (restart
it) and asked again every minute. Off, nothing runs.

## Privacy indicator

The bar module `privacy` shows a red icon while the microphone, a camera or
the screen is being captured, and its tooltip names who: microphone and
camera use through PipeWire (by the app's stream, so virtual sources such as
EasyEffects' count too), cameras opened directly (anod watches `/dev/video*`
with inotify and reports a holder after 1.5 s, so an app only probing a
camera doesn't show), and screen captures (Hyprland's screencast events,
after 0.7 s so a screenshot doesn't show; portal casts also through
PipeWire). `qs -c ano ipc call privacy uses` prints the same list.

A browser sharing **one of its own tabs** captures it internally, with no
portal, PipeWire stream or compositor event, so nothing on the desktop can see
it and the indicator stays off; sharing a window or the screen shows.

## Password prompt (polkit)

When an app needs permission (pkexec, mounting a disk, a system setting),
AnoShell asks for your password on the focused screen: Enter authenticates,
Esc or Cancel says no. **Details** shows the polkit action, its description
and vendor (from `pkaction`) and, for pkexec, the full command waiting to run
and what started it.

Settings → General → Password prompt:

- `polkit.enable` (on): polkit takes one agent per session, so if another
  one (hyprpolkitagent, polkit-gnome…) is already running, AnoShell's stays
  quiet and the card says so. AnoShell never stops other agents; stop yours,
  then press **Retry**.
- `polkit.blur` (off): blur behind the prompt. Off, the prompt uses the
  namespace `quickshell:polkitPlain`, which the bundled Hyprland and niri
  configs leave unblurred (add the same rule to your own config if you don't
  use the bundled one).

## Clipboard history

![The clipboard manager](images/clipboard.webp)

Alt+V opens the clipboard history (cliphist). Entries show what they are:

- **Images** as thumbnails at their own shape, with type, size and weight.
- **Copied files** (from a file manager) as tiles: image files and a frame
  from each video (with a play badge), an icon for audio, PDFs and the rest.
- **Colours** (`#rrggbb`) with a swatch.

Each row says when it was copied: "2 min ago" within the hour, "14:02" today,
"Mon 14:02" this week, "12 Dec" before that. The chips under the search
(**All · Today · Yesterday · This week · Older**) narrow the list, together
with the search; This week is the last 7 days, today included. Times are kept
in `$XDG_STATE_HOME/anoshell/clipboard-times.json` (entry id → time) and
dropped with their entries. Every copy already tells the shell
(`cliphistService update` after `cliphist store`), which stamps an entry the
first time it lists it; entries from before this file existed have no time
and count as **Older**, and a copy made while the shell wasn't running gets
the time the shell next lists it. A pin's time is its entry's copy time, or
when it was pinned. The shelf (AnoSpot) shows the same times on its items.

Drag the panel by the grip on its top edge; double-click the grip to centre
it again. It stays where you put it until the shell restarts.

Previews are made only for rows in view, two at a time, under
`/tmp/quickshell-anoshell/media/cliphist` (cleared when the shell starts;
an image's preview goes when its entry does). Space, or the corner button,
opens a large preview; for a video, **Play** opens it in your default player.

**Pins** (the pin button, or Ctrl+P) keep an entry at the top, apart from the
history in `~/.local/share/anoshell/clipboard-pins.json` (pinned images are
copied to `clipboard-pins/` beside it), so clearing the history keeps them.
Unpinning removes the copy.

Deleting an entry or unpinning a pin happens at once, with an **Undo** toast
for 6 seconds; cliphist deletes the entry (and an unpinned image's copy goes)
only once the toast is gone, so Undo puts it back in its place. Clearing the
whole history has no undo.

**Drag an entry out** (here or in the Scratchpad's Clipboard tab) onto any
window that takes drops: press and move it 8 px (a still click works as
before). Text goes in full (up to 1 MB, not the cut-off preview), a lone URL
also as a link, copied files as those files, and a picture as an image file
plus its image data. The picture is decoded to a file only you can read in
`$XDG_RUNTIME_DIR/anoshell/clipdrag` (cleared when the shell starts, swept after
an hour, gone at logout). While you drag, the panel lets the drop through to
the window behind it.

Keys: ↑↓ select, Enter pastes, Space previews (search empty), Ctrl+P pins
or unpins, Delete removes the selected entry or unpins a pin (search empty);
Esc closes the preview, then the panel. Right-click copies without pasting.

**Passwords stay out.** A copy marked sensitive (a password manager's copy,
or `wl-copy --sensitive`) is never stored: wl-paste passes it on as
`CLIPBOARD_STATE=sensitive` and `cliphist store` (0.7.0) skips it. This needs
the bundled watch lines (`wl-paste --watch … cliphist store`), or your own,
to run `cliphist store` with the environment intact.

## Screenshots

![The preview card after a capture](images/capture-preview.webp)

Print (screen), Shift+Print or Super+Shift+S (region), Ctrl+Print (the focused
window), or `qs -c ano ipc call screenshot region|window|screen`, and
`screenshot delayed <mode> <seconds>` for a countdown. On Hyprland they use
slurp and grim; on niri, niri's own screenshot actions. The image goes on the
clipboard (`screenshot.copyOnCapture`) and a card shows it: Copy, Save (to
`screenshot.saveDir`, or Pictures/Screenshots), Edit (the editor below),
Delete, Close. It leaves after `screenshot.previewSeconds` (0 = stays) unless
the pointer is on it; `screenshot.onTimeout` then keeps the temp file, saves
it or deletes it. The card sits at `screenshot.previewEdge`.

With `screenshot.freezeRegion` on (Settings → Modules → Screenshots), a region
capture first takes each screen and shows it still while you drag, so the shot
is the moment you pressed the key, not whatever moved meanwhile (Hyprland and
other wlroots compositors; niri uses its own picker).

### Marking up a shot

![The screenshot editor with a few marks on a made-up window](images/screenshot-editor.webp)

Edit on the card, or `qs -c ano ipc call screenshot edit <path>` (`edit last`
for the newest shot), opens the shot over the whole screen. The tools along the
bottom, each with its key: select and move (V), pen (P), highlighter (H), line
(L), arrow (A), box (R), ellipse (O), text (T), numbered steps (N), pixelate (B)
and crop (C). F fills boxes and ellipses and puts text on a label; 1, 2 and 3
are the sizes; the dots are the colours. Shift keeps strokes straight, lines at
15° steps and boxes square. Ctrl+Z undoes, Ctrl+Shift+Z or Ctrl+Y redoes, and
Delete removes the mark you picked.

Above the shot, its folder and name. Save (Enter or Ctrl+S) writes the marks
and the crop into the file under the name typed; a shot from the card is saved
into `screenshot.saveDir` (or Pictures/Screenshots). The editor writes the new
picture to a hidden file beside the old one and only then puts it in its
place, so the original is never left half-written. Copy (Ctrl+C) puts the
picture as it is now on the clipboard. Delete asks once, then moves the file
to the trash (`gio` or `trash-cli`; without either it asks before deleting it
for good). Closing (Esc) with marks not saved asks whether to save them first;
a file deleted or moved by something else while it's open is reported and not
written back.

`screenshot.editor` (Settings → Modules → Screenshots) picks the editor:
`builtin`, `satty` or `swappy`. If the one you pick isn't installed, the
built-in editor opens instead. Ported from dhrruvsharma's shell (GPL-3.0).

### Text recognition (OCR)

Super+Shift+X, or `qs -c ano ipc call screenshot ocr`: pick a region and its
text goes on the clipboard. The card then shows the text (selectable) with
Copy, **Add to note** (the end of the current notepad tab; needs the notepad
on) and **Pin** (kept with the clipboard pins). It reads with `tesseract` in
the languages of `screenshot.ocrLanguages` (default `["eng"]`; Settings →
Modules → Screenshots), each needing its `tesseract-data-<code>` package. The
picture is deleted once it's read. No text, no tesseract or a missing language
each give a notification saying which, and leave the clipboard alone;
`anos doctor` checks tesseract and the languages.

### Search a picture

Super+Shift+G, or `qs -c ano ipc call screenSearch toggle`, opens a card that
reads the text in a picture and searches for it. The picture can be:

- a **region** (Ctrl+1), the focused **window** (Ctrl+2), the **screen**
  (Ctrl+3) or **all screens** (Ctrl+4);
- an image **file** (Ctrl+O; needs `zenity`);
- an image, file or link you **paste** (Ctrl+V) or **drop** on the card.

Capturing the focused window doesn't work on labwc, which doesn't say where its
windows are; pick a region there.

![The picture search card, with three pieces of text found](images/picture-search.webp)

Separate pieces of text are listed one by one, with **All** on top: each has its
own Copy, Search online and Ask the AI, and clicking one puts it in the field to
correct. **Enter** or **Search online** looks up what's in the field with the
engine of `screenshot.searchEngine` (Settings → Modules → Screenshots:
DuckDuckGo, Google or Brave); a web address opens instead. When the AI can be
used (anod is running and the [AI panel](ai.md) is in a sidebar), **Ask…**,
**Explain**, **Translate** and **Summarise** put the text in the AI panel's
message field, for you to check and send. **Copy** and **Add to note** are beside
the search button.

The text is read on your computer, and only sent when you press Search or send
it to the AI. A link that ends in an image type (`.png`, `.jpg`…) is downloaded
from its site to be read (20 MB at most), as is a picture dragged out of a web
page. The picture itself is never uploaded.
Esc closes the card, and so do 15 seconds without typing (a minute while empty).
`screenSearch from region` starts at once with a source, for a bind of your own.
Drag the grip on its top edge to move it (it stays there until the shell
restarts); double-click the grip to centre it.

Scripts can pipe an image or text into the card:

```bash
grim - | anos lookup                 # the whole screen
journalctl -b -p err -n 5 | anos lookup
curl -s https://example.com/chart.png | anos lookup
```

A script can only show something: searching, opening a link, asking the AI and
copying stay with you, and a link in piped text isn't fetched. A card a script
opened takes no keys until you move the pointer over it, so what you are typing
elsewhere can't end up in it, and `anos lookup` is refused while you are using
the card (exit 1).

## Screen recording

`qs -c ano ipc call recorder region|screen|stop|discard` (Super+Shift+R and
Super+Shift+Alt+R in the bundled binds) record with the recorder picked in
Settings → Services → Screen recording (gpu-screen-recorder, wl-screenrec or
wf-recorder; auto takes the first installed). `recording.fps` sets the frame
rate (30/60/120) and `recording.audioSource` the sound: none, system (what you
hear), mic, or both. gpu-screen-recorder mixes both itself; with the other two
the shell loads a temporary null sink and two loopbacks for the recording and
unloads exactly those afterwards, leaving your audio setup as it was.

While recording, a small floating indicator shows the time with Stop, Discard
(stops and moves the file to the trash), and mute buttons. When it's saved, a
notification shows the first frame with Open, Show in folder and Delete.
Recordings go to `recording.dir` (empty: ~/Videos).

## Screen sharing (Hyprland)

When an app asks to share the screen, xdg-desktop-portal-hyprland (xdph) runs a
picker. AnoShell has its own: tabs for **Screens** and **Windows** with live
previews, and **Region** (drag one out with `slurp`). Arrow keys choose, Enter
shares, Tab switches tabs, Esc cancels. **Allow restore** lets the app share
the same thing again later without asking (the portal's restore token).

The portal only runs it once `~/.config/hypr/xdph.conf` names it:

```
screencopy {
    custom_picker_binary = ~/.config/quickshell/ano/scripts/share-picker   # the full path
}
```

Settings → Services → Screen sharing writes that line when you press **Set in
xdph.conf** (never on its own; the old file is kept as `xdph.conf.bak-<time>`),
as does `anos share-pick install`. Restart the portal afterwards
(`systemctl --user restart xdg-desktop-portal-hyprland`) or log in again.

How it works: `scripts/share-picker` runs `anos share-pick`, which reads the
portal's `XDPH_*` lists, asks the shell (`qs -c ano ipc call sharePicker pick`)
and waits up to 60 s for the answer, then prints the one
`[SELECTION]<flags>/<choice>` line the portal reads (`screen:<output>`,
`window:<id>` or `region:<output>@x,y,w,h`; flag `r` = allow restore). The
choice is checked against what the portal offered. The portal waits while a
picker is open, so the wait is bounded; no answer in time means "cancelled".
If the shell isn't running, `sharePicker.enable` is off, or the shell reloads
mid-pick, the stock `hyprland-share-picker` opens instead, so sharing keeps
working. `anos doctor` says whether xdph.conf points at the picker.

## Screen time

`screenTime.enable` (Settings → Sidebars → Productivity) counts how long each
app, and each of its window titles, is focused: every 15 s the focused window
gets 15 s, unless there has been no input for `screenTime.idleSeconds`
(default 120) with nothing playing, or the screen is locked. Idle inhibitors
are ignored, so a forgotten "keep awake" toggle doesn't count the night.
anod keeps one file per day in `~/.local/state/anoshell/screentime/` (0600,
never sent anywhere) and deletes days older than `screenTime.keepDays`
(default 30). The sidebar card shows today's total, the top apps (click one
for its top titles) and the last 7 days.

Limits: `screenTime.dailyLimitMinutes` (all apps) and `screenTime.appLimits`
(`{ "firefox": 90 }`, by app id) in the same Settings card. Reaching one gives
a single critical notification that day (remembered across restarts);
nothing is blocked or closed.

## Focus Time

`focusTime.enable` (on by default; `Super+Shift+F` or
`qs -c ano ipc call focusTime toggle`) is the app-usage panel: today's total,
the apps by time, a half-hourly chart, the week and month, a week heatmap and
the busiest hour, for any day, and per app when you click one. It counts the
same way as screen time (15 s ticks, not while idle or locked) on every
compositor, but on its own: it needs no `screenTime.enable`, leaves out
`focusTime.excludeApps`, and keeps its days for good in
`~/.local/state/anoshell/focustime/` (one file per day, 0600). Unsaved time
is written once a minute and when anod stops.

The first time anod starts with this, it imports the history of the old
FocusTime tracker (`~/.local/share/focustime/focustime.db`, through
`python3 scripts/focustime/export.py`; the database itself is left as it was)
and notes it in `focustime/.imported`. Its log lists any day whose total came
out different.

## Performance mode

While a game holds GameMode (started with `gamemoderun` or a libgamemode
game), the shell pauses its animations, blur, audio visualisers and
notification popups (critical ones, like low battery, still pop up);
notifications still reach the notification centre. It also turns off shadows,
puts the desktop pieces away and reads CPU, memory and network every
`performance.pollInterval` ms (10 s) instead of every few seconds.
`performance.onFullscreen` also turns it on for any fullscreen window, and
`performance.apps` while a window of one of those apps is open: app ids with
`*` and `?` as wildcards, case ignored (`["steam_app_*", "blender"]`).
The quick toggle, the bar's `gamemode` module (click),
Settings → Services → Performance mode or
`qs -c ano ipc call performance toggle` (`on`, `off`, `status`) turn it on by
hand; that stays on across restarts (`performance.manual`). Turned off by hand
while a game or app holds it, it stays off until they are all gone.
gamemoded is followed over D-Bus, never polled and never started by the
shell. Each paused effect has its own switch (`performance.*`).

### Hyprland's own effects

On Hyprland performance mode also turns compositor options while it lasts,
each with its own switch:

| Key | Hyprland option | While on | Default |
|---|---|---|---|
| `hyprAnimations` | `animations:enabled` | `false` | on |
| `hyprBlur` | `decoration:blur:enabled` | `false` | on |
| `hyprShadows` | `decoration:shadow:enabled` | `false` | on |
| `hyprGaps` | `general:gaps_in`, `general:gaps_out` | `0` | off |
| `hyprRounding` | `decoration:rounding` | `0` | off |
| `hyprTearing` | `general:allow_tearing` | `true` | off |

Each option is read first (`hyprctl getoption`). Only the ones not already at
that value are changed (`hyprctl eval 'hl.config({ … })'`), and exactly those
are put back afterwards, to the values they had. The originals are kept in
`$XDG_STATE_HOME/anoshell/performance-hyprland.json` before anything changes,
so a shell that restarts mid-mode puts them back once performance mode is off.
Turning a switch off while the mode is on puts that option back straight
away; turning one on takes it from then.

- Tearing only happens for windows with an `immediate` window rule; the option
  only allows it.
- Saving `hyprland.lua` (or `hyprctl reload`) during the mode brings your
  values back early; performance mode doesn't apply them again until it next
  turns on.
- The floating-bar gaps of AnoScreen also set `gaps_out`; with `hyprGaps` on,
  ending the mode puts back the value read when it started.
- niri and other compositors: nothing is changed (the shell-side levers above
  still work).

## Sound effects

All off until you turn them on in Settings → General → Sound effects. Each kind
has its own switch, with one volume (`sounds.volume`, 60 %) for all of them:

- `sounds.login`: when the desktop first appears, once per session (a restart
  of the shell doesn't play it again).
- `sounds.notifications`: for each notification that pops up. An app that
  brings its own sound (the `sound-name` or `sound-file` hints) gets its own
  sound instead; one that asks for silence (`suppress-sound`) gets none.
  Nothing plays while popups are held (Do Not Disturb, performance mode).
- `sounds.panels`: a panel opening and closing (sidebars, launcher, overview,
  control panel, …). Switching from one panel to another plays only the open.
- `sounds.alerts`: CPU or memory use going over `sounds.alertThreshold`
  (90 %), or the battery reaching its critical level while unplugged. Once on
  the way in; a value must stay under the limit `sounds.alertGap` seconds
  (300) before it can sound again. Nothing sounds in the first 15 seconds.

Sounds play with `pw-play` (PipeWire). The battery sounds (`sounds.battery`)
use the same player and come from the sound theme in `sounds.theme`
(`freedesktop` by default, in `/usr/share/sounds`). The bundled sounds are
Bioma's (GPL-3.0). Try one: `qs -c ano ipc call sounds play notification`.

## Startup applications

anod starts the apps in Settings → Services → Startup applications once per
login, on Hyprland and niri alike (`autostart.entries`). Each entry is an
installed app (`{"desktopId": "firefox"}`) or a command run with `sh -c`
(`{"command": "syncthing serve --no-browser"}`), with `enabled` and an
optional `delayMs` wait. Each app gets its own systemd scope
(`systemd-run --user --scope`), or its own session (`setsid`) without a
systemd user manager. Restarting anod or the shell doesn't start them again;
the play button in Settings starts one now. Apps in `~/.config/autostart` are
listed there but not started unless you add them. This needs anod running.

## Window switcher (Alt+Tab)

**Alt+Tab** opens on the window you used before this one; keep Alt held and
press Tab (Shift+Tab goes back) to move on, let go of Alt to switch. A quick
tap switches straight to the previous window. Windows are in most recently
used order (`altSwitcher.useMostRecentFirst`), at most `altSwitcher.maxVisible`.

**Settings → Modules → Alt-Tab Window Switcher** picks the style
(`altSwitcher.style`):

- **fan** (default): window cards on an arc from the pill's edge, always live.
  Going on past the last window flips the deck to workspace cards; going
  back past the first workspace flips back.
- **list**: a panel of thumbnails (`overview.liveThumbnails` decides whether
  they stream). Typing filters by title or app, Enter switches, Escape closes.
- **fullscreen**: opens the overview instead.

The bundled Hyprland, sway and mango binds call `qs -c ano ipc call
altSwitcher next` / `prev`; `open`, `toggle`, `hide` and `activate` are there
too. On Hyprland the compositor reports Alt being let go (a release bind on
`quickshell:altSwitcherRelease`), so it works even before the switcher has
the keyboard; elsewhere the switcher sees the release itself.

## Notifications

- **Replies:** a chat app that offers an inline reply gets a **Reply** field on
  its popup and in the notification centre. Enter sends it and closes the
  notification; Escape cancels. `qs -c ano ipc call notifications list` prints
  the notifications (id, app, summary, whether they take a reply) and
  `notifications reply <id> "text"` answers one.
- **Per-app rules** (Settings → General → Notifications → Per-app): every app
  that has notified is listed, each **Normal**, **Silent** (kept in the
  history, no popup) or **Blocked** (dropped). The first five show until
  "Show all"; type to find one, or press Enter to add an app that hasn't
  notified yet. The names are kept in `notifications.silentApps` and
  `notifications.blockedApps`, case ignored.
- **Do Not Disturb** holds the popups, except critical ones (low battery, an
  alarm, an extreme weather warning), which still pop up.
- **Focus mode** is one switch for the bar going away and Do Not Disturb
  coming on; turning it off puts back what was there before.
  `qs -c ano ipc call focus toggle` (`on`, `off`, `status`), or the
  "Focus mode" step in [Actions](actions.md).

## On-screen display

The volume and brightness OSDs take the pointer: while it's on one (moved
there; a pointer resting where it appears doesn't count), it stays up; it hides on the usual timeout (`osd.timeout`) once the pointer leaves. Its
bar is a slider (drag it, or the wheel over it), and the volume (or
microphone) icon toggles mute. A display connected or disconnected OSD opens
Settings → Displays on a click. Only the OSD card takes clicks; the rest of
its strip lets them through. Keys work as before. When the pill shows the
level instead, its capsule does the same ([AnoSpot](anospot.md)).
`qs -c ano ipc call osd test volume 0.4 ""` shows one without touching a device
(the third argument is an icon; `desktop_windows` makes it a display OSD);
`osd status` reads it as JSON.

## Lock keys and Do Not Disturb

![Notification popups](images/notifications.webp)

The OSD shows Caps Lock and Num Lock changes, and the lock screen says when
Caps Lock is on. The microphone's volume (not only mute) can show too:
`osd.indicators.micVolume`, off by default since call apps' gain control
moves it all the time. On Hyprland the lock keys need the bundled `Caps_Lock`/`Num_Lock`
binds (non-consuming), which ask the shell to read the main keyboard from
`hyprctl devices`; elsewhere bind a key to `qs -c ano ipc call lockKeys refresh`
(the lock screen reads the keyboard LEDs while locked). Do Not Disturb:
`qs -c ano ipc call notifications toggleDnd` (also `setDnd true|false`,
`clearAll`, `status`).

## Device events

A short pill (or the OSD when no pill can show it) when a Bluetooth device
connects or disconnects, a USB device is plugged in or removed (hubs are
skipped), the audio output changes or a display comes or goes. Wi-Fi and
charging already have their own indicators. Nothing polls: USB events come
from one `udevadm monitor` that runs only while `deviceEvents.usb` is on.
The first seconds after the shell starts are quiet, and so are the lock
screen and the first seconds after unlocking (devices re-enumerate on
resume, which goes through the lock screen); the same message twice within
4 s shows once. Settings → Modules → Device events;
`qs -c ano ipc call deviceEvents test "Some device connected"` shows a sample.

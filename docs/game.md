# The game layer

Your session as a game character: a level, XP, a rank, a daily streak,
trophies and live stats. Every number comes from something real about you or
the machine, nothing is made up, and a value that can't be read is hidden
rather than guessed. It shows on the [lock screens](lockscreens.md) and
[power menus](powermenus.md) ported from dhrruvsharma, on **Settings →
Player**, and as a small card on **Settings → Home**.

anod (the AnoShell daemon) keeps the score: it owns the progress file and
reads the machine; the shell only draws and tells it about events (an unlock,
a finished to-do or focus session). Without anod the stats are hidden; the
lock screens and power menus work as before.

## Stats

| Stat | Where it comes from |
|---|---|
| Name | `$USER`; the real name from your account (GECOS) when it's set |
| Avatar | `user.avatarPath` when set, else `~/.face` |
| Class | your distribution's name (`NAME` in `/etc/os-release`) and the compositor (`XDG_CURRENT_DESKTOP`), e.g. "Arch Linux · Hyprland" |
| HP | the battery's charge (`/sys/class/power_supply`). Without a battery, a health score: 100, minus 2 per °C the hottest sensor is above 70 °C (at most 40), minus 2 per point of free space on `/` below 20 % (at most 30), minus 10 per failed systemd unit, system or user (at most 30). Settings labels which one you're seeing |
| MP | free memory: `MemAvailable` / `MemTotal` from `/proc/meminfo` |
| Stamina | CPU headroom: 100 − CPU use. From anod's system sampler while something shows the stats, else two reads of `/proc/stat` 0.25 s apart |
| Lives | wrong passwords left before faillock locks your account: `deny` from `/etc/security/faillock.conf` (3 by default) minus the failures in `/var/run/faillock/$USER` within `fail_interval` (900 s by default). No record yet means no failures; a record that can't be read hides the lives rather than showing them full. With `deny = 0` there are no lives to show |
| XP, level | from real use (below) |
| Rank | a title for your level (below) |
| Streak | days in a row with at least 30 minutes of active use; missing a day starts it again |

## Equipment

| Slot | Where it comes from |
|---|---|
| Armor | the compositor, its version and how long it has been running |
| Weapon | your terminal (`TERM_PROGRAM`, `TERMINAL`, or your Default apps terminal) and login shell (`$SHELL`), with versions, e.g. "kitty + zsh" |
| Trinket | `$EDITOR` (or `$VISUAL`), with its version |

Versions come from running each program once with `--version` (`-v` for
Hyprland, niri, sway and mango) the first time they're asked for; anod keeps
the answer until it restarts.

## XP and levels

Level *L* starts at 50 · *L* · (*L* − 1) XP: level 2 at 100, level 10 at
4,500, level 25 at 30,000, level 50 at 122,500.

| Source | XP | Limit |
|---|---|---|
| Active time at the machine | 60 an hour | counted while Screen time or FocusTime is on (FocusTime is on by default), once even with both; idle and locked time don't count; while anod is stopped at most 5 minutes wait for it |
| Unlocking after at least 5 minutes locked | 20, plus bonuses (below) | 8 paying unlocks a day |
| A to-do ticked off | 10 | 10 a day |
| A focus session of 15 minutes or more run to its end | 25 | 16 a day |
| A full system update (`pacman -Syu`, read from `/var/log/pacman.log`; Arch-based systems only) | 40 | |
| A new trophy | 40 | |

Unlock bonuses: **Daily bonus** 25 (the first paying unlock of the day),
**Flawless** 10 (no wrong tries or corrections), **Lightning fingers** 15 (8+
keys a second) or **Quick hands** 8 (5+), **New record** 10 (your fastest
typing yet), **Clutch** 15 (got in with one life left: faillock's `deny` minus this lock's
wrong tries) or **Comeback** 5 (after
a wrong try), **Well rested** 30 (2+ hours away) or **Rested** 12 (30+
minutes). A streak multiplies the unlock's XP by 5 % per day past the first,
up to +50 %.

An unlock after less than 5 minutes locked pays nothing, not even for a
trophy it earns; one past the day's eight pays only for new trophies. Both
still count towards trophies. To-dos and focus sessions past the day's
limit count for trophies too. Days follow your local time.

At about six active hours a day, active time alone takes you to level 10 in
about two weeks, 25 in about three months and 50 in about a year; unlocks and
the rest make it a little quicker. Everyone starts at level 1: nothing is
counted from before the game layer was installed (system updates included).

| From level | Rank |
|---|---|
| 1 | ROOKIE |
| 3 | LOCKPICK |
| 5 | KEYSMITH |
| 8 | CODEBREAKER |
| 12 | GATEKEEPER |
| 16 | CIPHER KNIGHT |
| 20 | VAULT WARDEN |
| 25 | SHADOW OPERATIVE |
| 30 | ARCHON |
| 40 | ASCENDANT |
| 50 | MYTHIC |

Some lock screens and power menus name your level in their own world (floors
of a hotel, ranks of an observatory); their descriptions say so.

## Trophies

| Trophy | How |
|---|---|
| Player One | unlock for the first time |
| Night Owl | unlock between midnight and 5 AM |
| Early Bird | unlock between 5 and 7 AM |
| Weekend Warrior | unlock on a Saturday or Sunday |
| Changed My Mind | unlock within 10 seconds of locking |
| Well Rested | come back after 2+ hours away |
| Speed Demon | type your password at 8+ keys a second |
| Clutch | unlock with a single life left |
| Perfectionist | 10 flawless unlocks in a row |
| On Fire | reach a 7-day streak |
| Unstoppable | reach a 30-day streak |
| Centurion | unlock 100 times |
| Gatekeeper | unlock 1,000 times |
| Double Digits | reach level 10 |
| Veteran | reach level 25 |
| Legend | reach level 50 |
| Hundred Hours | 100 hours of active use |
| Fully Patched | install a full system update |
| In The Zone | complete 50 focus sessions |
| Long Haul | stay up for a whole week (the system's uptime) |
| Inbox Zero | clear every notification |

There are hidden ones too: they show as "???" until you earn them.

## Where you see it

![Settings → Player (made-up stats in a test rig)](images/settings-player.webp)

- **Lock screens** draw your stats and lives, and after the right password may
  show what the unlock earned for up to 3 seconds (any key skips it; see
  [lock screens](lockscreens.md#stats-lives-and-the-reward)). A level-up and
  new trophies show there.
- **Critical!** flashes over the lock screen or a power menu package when the
  battery is under 5 % and not charging: once each time one opens, never on a
  machine without a battery, and without blinking when animations are off or
  reduced.
- **Power menus** show your level, streak or rank where their design has room.
- **Settings → Player**: your card (picture, name, level, rank, XP to the next
  level, streak), live HP, MP, stamina and lives, your equipment, and every
  trophy, earned ones lit.
- **Settings → Home**: a compact player card with the live stats; click it to
  open the Player page. It's hidden without anod.

**Changing your picture.** On the Player page, **Change picture** copies the
file you pick to `~/.face`, which the lock screens and the rest of the shell
use. The first time, your old `~/.face` is kept as `~/.face.bak` (later changes
don't overwrite that backup). If `user.avatarPath` was set, it's cleared so
`~/.face` is used. This works without anod.

## Cost

Nothing runs in the background for the game: the shell's screen-time ticks
(which run while Screen time or FocusTime is on) send the active seconds once a
minute, and anod checks the uptime for Long Haul when they arrive. Stats are fetched once when
a lock screen that shows them, a power menu, the Player page or Home opens; the
live values are pushed every 2 seconds only while one of them stays open. Lock
screens that show no stats (the built-in one, Simple, Minimal, Bioma Gate) ask
for nothing, so a night locked behind them samples nothing; one that shows them
keeps its live values coming for as long as the screen is locked.

## `anos doctor`

| Row | |
|---|---|
| `game` | your level and XP; warns when there's no progress yet or the file can't be read |
| `power menu: busctl` | warns when `busctl` is missing (power menu packages can't offer hibernate) |
| `font: ESPACION`, `fonts: lock screen Black ICE (cyberpunk)`, `fonts: desktop theme Neon Noir (neon-noir)` | info when fonts the packages can't bundle aren't installed (another font stands in; only Astral, Black ICE and Neon Noir use them) |

## Privacy

Everything stays on your machine. The progress is one file,
`~/.local/state/anoshell/game.json` (`$XDG_STATE_HOME`), with the previous good
copy beside it as `game.json.bak`, refreshed at most once a day (and written to
disk at once), so a bad save can't roll it over. A damaged or empty file
(`null`, `{}`) is set aside as `game.json.corrupt` and anod carries on from the
backup; both that and a fresh start over a lost file are logged
(anod's log, `~/.local/state/ano/anod.log`). A new install starts at level 1 with 0 XP and
no trophies. anod reads the files
named above and runs `systemctl --failed` (at most once a minute) and the
`--version` checks; nothing is sent anywhere. Your password never reaches
anod: the lock reports only its length, how long typing took, corrections and
failed tries. Delete `game.json` and its `.bak` (with anod stopped) to start
over.

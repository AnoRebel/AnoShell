# Power menus

The power menu (**Super+X**, `qs -c ano ipc call session toggle`) offers lock,
log out, sleep, restart and shut down. The built-in one is a ring of actions
around your picture; it stays the default and is the fallback for everything
below. Power menu packages replace how the menu looks, never what it does.

![The built-in ring (a dry run in a test rig)](images/powermenu-ring.webp)

## Picking one

**Settings → Atelier → Power menus**: **Use** sets `session.powerMenu`
(`default` is the built-in ring).

| Where | |
|---|---|
| `powermenus/<id>/` in the shell | bundled |
| `~/.config/anoshell/powermenus/<id>/` | yours; the same id overrides a bundled one |
| `~/.config/anoshell/powermenus/<id>~<n>/` | installed from a catalog |

Eighteen are bundled, all ported from dhrruvsharma's quickshell config
(GPL-3.0); his shared pieces are in `modules/session/dh/`. Most belong with a
[lock screen](lockscreens.md) of the same world:

| Name | id | |
|---|---|---|
| Plain | `plain` | his menu without a desktop theme: tiles that turn round when lit, in the shell's colours |
| Still | `zen` | frosted paper, one thin breathing circle, a pebble that rolls to the word you point at |
| Mainframe | `terminal` | a phosphor CRT dialog listing each action with the command it runs |
| Astral | `cosmos` | an orrery round a small star, each action a world on its orbit |
| Wabi-sabi | `wabi` | a paper card under this week's micro-season, an ensō drawn round the action |
| Wasteland | `wasteland` | a breaker panel in a dust storm, a lever for each action |
| Art Deco | `deco` | the Express Elevator's car panel: a floor dial over gilt push buttons |
| Neon Noir | `neon` | vertical neon signs in katakana over a rain-slick city |
| Cathedral | `gothic` | lancet windows with a candle before each action |
| Abyss | `abyss` | a submarine's engine order telegraph, its handle swung to the order |
| Broadsheet | `broadsheet` | a late front page with one story for each action |
| Sculptor's Idol | `sekiro` | resting at the idol: its menu, silver grass and the season drifting down |
| Devaloka | `devaloka` | a brass aarti thali of clay diyas under the Konark sun wheel |
| Cave Abode | `xianxia` | paper talismans on a cinnabar cord, each brushed with its seal |
| Grimoire | `grimoire` | tarot trumps dealt face down and turned over, a card for each action |
| Siege | `siege` | war banners along the battlements, each its own tincture |
| Observatory | `observatory` | tonight's sky as a star chart, the actions as brass stations round an astrolabe |
| HUD | `hud` | a game's pause screen: Resume, Lock, Sleep, Quit to title, Restart, Quit game |

Each one's description in the Atelier says what stands in for what his had.
With the battery under 5 % and not charging, **Critical!** flashes over the
package once each time the menu opens (the shell draws it, not the package).
Packages that show your level, streak or rank need anod (they leave them out
without it; see [the game layer](game.md)).

## Using one

Keys: arrows or Tab move, Enter or Space choose, **1–6** pick by position, or
**L** lock, **S** sleep, **O** log out, **R** restart, **P** shut down, **H**
hibernate. **Esc** turns back a ceremony, then closes the menu. With the pointer:
point at an action, click it.

**The ceremony is the confirmation.** Choosing log out, restart, shut down or
hibernate plays the package's ceremony (about 2 s, never more than 2.5 s);
the action runs when it ends. Esc, a click or another key press before then
turns it back and nothing runs. Lock and sleep act after a short beat.

With **Confirm logout** or **Confirm shutdown** off in Settings
(`session.confirmLogout`, `session.confirmShutdown`), that action's ceremony
still plays but can't be turned back: Esc and clicks are ignored until it ends
and the action runs. `qs -c ano ipc call session close` still closes the menu
and stops it. Restart and hibernate can always be turned back.

**Hibernate** appears only when logind says the system can hibernate (asked
once with `busctl` when a package is selected); packages then show a sixth
action. The built-in ring always offers it.

The safety rules of the built-in ring hold for every package:

- **The shell runs every action**, not the package: it owns the ceremony's
  timer and calls `loginctl`, `systemctl` or the compositor itself, telling
  anod first (its logout/reboot/shutdown hooks; the lock screens' power buttons
  go the same way). A package that throws or stops
  drawing mid-ceremony can't run, hold or skip an action.
- A double click or a bounced key isn't a second press (presses less than
  0.4 s apart count once), and the click that chose can't also cancel.
- Keys pressed before the package is ready do nothing, and a package can't
  choose an action on its own: its `choose()` counts only after you've pressed
  a key or clicked since the menu opened.
- No input while the menu fades out.

## Never stuck

The built-in ring opens instead when the chosen package:

- doesn't compile, or its manifest is invalid;
- fails to load, or has no `ctx` property;
- doesn't call `ctx.ready()` within 3 seconds (the shell logs
  `[power] ready <id> <ms> ms` when it does).

The fallback lasts until the menu closes; the next open tries the package
again. Several bundled packages reuse a lock screen's fonts and pieces by a
relative path (`../../lockscreens/<id>`; each description names which). They
ship together in the shell, so this always works there; a copy of such a
package placed somewhere else, without the lock screen beside it, falls back
to the ring.

Only the selected package is loaded, and only while the menu is open. With
`default` selected the package registry isn't even created.

## Making one

A folder with `powermenu.json` and the entry QML file. The manifest has the
same fields as a [lock screen's](lockscreens.md#making-one): `id`, `name`,
`description`, `author`, `version`, `entry`, and optionally `preview` (a
picture in the folder for the Atelier's card). The id `default` is reserved.

```json
{
  "id": "mine",
  "name": "Mine",
  "description": "What it looks like.",
  "author": "you",
  "version": "1.0.0",
  "entry": "main.qml",
  "preview": "preview.webp"
}
```

The entry's root `Item` fills the screen and gets `ctx`. If the entry uses
other QML files from its folder as types, add a `qmldir` listing them
(`MyPanel 1.0 MyPanel.qml`): the folder isn't one Quickshell scans, and
without it sibling types fail to resolve at random ("X is not a type").

| `ctx.` | |
|---|---|
| `actions` | `[{ key, icon, label, ceremony }]` in order: lock, logout, sleep, hibernate (only when the system can), reboot, shutdown. `ceremony`: plays one before it runs |
| `current` | the lit action's index |
| `chosen` | the action whose ceremony (or beat) is playing, `""` when none |
| `rite` | the ceremony's progress, 0 → 1; it runs back towards 0 when turned back |
| `riteMs` | set it to ask for a longer or shorter ceremony (the shell keeps it within 1000–2500 ms; 1800 by default) |
| `intro` | 0 → 1 as the menu opens, back to 0 as it closes: draw your intro and outro from it |
| `world` | the desktop as the menu opened, as an image URL; `""` if it couldn't be grabbed (fade in over the live desktop then) |
| `game` | the player's stats from anod, `{ state, live, user }`, or `null` without anod (as for [lock screens](lockscreens.md#making-one)) |
| `ready()` | call once you're set up; until then nothing is drawn and keys do nothing |
| `pick(index)` | light an action (on hover) |
| `choose(key)` | choose an action (on click); counts only after a key or click since the menu opened |
| `cancel()` | turn back the ceremony |
| `close()` | close the menu (does nothing during a ceremony) |

The shell handles every key, so a package only needs the pointer. Don't take
keyboard focus or accept Escape yourself: the shell's keys and Esc are
shortcuts on the menu's window, and a package that grabs focus or swallows
Escape's shortcut override can keep them from working (`qs -c ano ipc call
session close` still closes it).

```qml
import QtQuick

Item {
    id: root
    property var ctx
    Component.onCompleted: root.ctx.ready()

    Rectangle { anchors.fill: parent; color: "#101014"; opacity: 0.85 * root.ctx.intro }
    Row {
        anchors.centerIn: parent
        spacing: 24
        Repeater {
            model: root.ctx.actions
            Text {
                required property var modelData
                required property int index
                text: modelData.label
                color: index === root.ctx.current ? "white" : "#888"
                font.pixelSize: 28
                opacity: root.ctx.chosen === modelData.key ? 1 - root.ctx.rite : 1
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: root.ctx.pick(index)
                    onClicked: root.ctx.choose(modelData.key)
                }
            }
        }
    }
}
```

Like lock screens, a power menu runs with the shell's rights: install only
ones you trust. From a catalog the Atelier checks the code first and asks (see
[Atelier](atelier.md)). `anos doctor` warns when `busctl` is missing (no
hibernate in packages).

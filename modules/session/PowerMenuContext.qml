import QtQuick
import qs.services

/**
 * What a power menu package (services/PowerMenus.qml) gets as `ctx`. It only
 * draws: the shell owns the timers and runs the actions. choose() on log out,
 * restart, shut down or hibernate starts the ceremony (`rite` 0 → 1, driven by
 * the shell); Esc, a click or cancel() before it ends turns it back, and the
 * action runs when it ends (with confirmation off in Settings it can't be
 * turned back). Lock and sleep act after a short beat. The shell handles the
 * keys (arrows/Tab, Enter/Space, 1–6, L S O R P H, Esc), so a package only
 * needs the pointer: pick() on hover, choose() on click.
 *
 * A package calls ready() once it's set up; one that isn't ready within 3 s
 * (or fails to load, or has no `ctx` property) is dropped for the built-in
 * ring.
 */
QtObject {
    id: ctx

    // [{ key, icon, label, ceremony }]: lock, logout, sleep, hibernate (only when logind says
    // CanHibernate "yes"), reboot, shutdown. ceremony: plays one before it runs.
    property var actions: []
    property int current: 0            // the lit action's index
    property string chosen: ""         // the action whose ceremony (or beat) is playing, "" none
    property real rite: 0              // the ceremony, 0 → 1; runs back on cancel
    // How long the ceremony should take, ms: set it to ask for more or less (1000–2500).
    property int riteMs: 1800
    property real intro: 0             // 0 → 1 as the menu opens, back to 0 as it closes
    property string world: ""          // the desktop as the menu opened (an image URL), "" if it couldn't be grabbed
    // The player (services/Game.qml): { state, live, user } from anod, null without it; game.live
    // follows the 2 s pushes (Game.live).
    readonly property var game: Game.profile ? Object.assign({}, Game.profile, { live: Game.live }) : null

    signal readied()                   // the host's; packages call ready()
    signal chooseRequested(string key) // the host's; packages call choose()
    signal cancelRequested()           // the host's; packages call cancel()
    signal closeRequested()            // the host's; packages call close()
    signal pickRequested(int index)    // the host's; packages call pick()

    function ready() { ctx.readied() }
    function choose(key) { if (typeof key === "string") ctx.chooseRequested(key) }
    function cancel() { ctx.cancelRequested() }
    function close() { ctx.closeRequested() }
    function pick(index) { if (typeof index === "number") ctx.pickRequested(Math.floor(index)) }
}

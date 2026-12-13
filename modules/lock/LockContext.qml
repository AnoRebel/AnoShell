import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * What a lock screen (the built-in one or a package, docs/lockscreens.md) gets
 * as `ctx`. It only draws: the password goes to submit(), and the shell checks
 * it with PAM. In a preview nothing is checked and submit() ends the preview.
 */
QtObject {
    id: ctx

    property var screen: null          // the ShellScreen this surface covers
    property bool preview: false
    property bool busy: false          // checking a password
    property string error: ""          // why the last try failed ("" none)
    // Fingerprint, to show only (the shell runs the scan): available (a
    // reader with your print, and it's on), state "off"|"scanning"|"fail"|
    // "max"|"error", tries, maxTries, message ("" none).
    property var fingerprint: ({ available: false, state: "off", tries: 0, maxTries: 0, message: "" })
    readonly property bool capsLock: LockKeys.capsLock
    readonly property string user: Quickshell.env("USER") || "user"
    readonly property string avatar: `file://${Directories.userAvatarPath}`
    readonly property string wallpaper: {
        const p = Config.options?.background?.wallpaperPath ?? ""
        return p.length ? (p.startsWith("file://") ? p : "file://" + p) : ""
    }

    // How many characters are in the focused screen's field, shared by every
    // screen's copy so the others can mirror it as dots. Only the length
    // ever leaves the field, never the text. The host binds it.
    property int typedLength: 0
    // The right password went in and the lock is about to go (only when a lock screen asked for an
    // outro with wantOutro): play it now.
    property bool leaving: false
    // This lock screen's arrangement (lock.layouts, docs/lockscreens.md "Layouts"): the elements to
    // draw, for lock screens that support layouts. The host sets it.
    property var layout: []
    // Previews and the layout editor: the arrangement being edited, drawn instead of the saved one.
    property var layoutOverride: null
    // The player (services/Game.qml): { state, live, user } from anod, null without it. Fetched,
    // and kept live, only for a lock screen that asks with wantStats().
    // game.live follows the 2 s pushes (Game.live); the rest is the fetched profile.
    readonly property var game: Game.profile ? Object.assign({}, Game.profile, { live: Game.live }) : null
    // After the right password, for a lock screen that asked with wantReward: what the unlock
    // earned, { xp, lines: [{ label, xp }], levelUp, newTrophies }, while it shows (leaving is
    // true too); null otherwise. The host sets it.
    property var reward: null

    signal failed()                    // a wrong password: clear the field, shake
    signal submitted(string password)  // the host's; lock screens call submit()
    signal typedLengthReported(int length) // the host's; lock screens call reportTyped()
    signal outroRequested(int ms)      // the host's; lock screens call wantOutro()
    signal rewardRequested(int ms)     // the host's; lock screens call wantReward()
    signal rewardSkipRequested()       // the host's; lock screens call skipReward()
    signal statsRequested()            // the host's; lock screens call wantStats()
    signal rewardDone()                // the reward read-out is over (the lock goes now)
    signal fellBack()                  // the host's: the package was dropped for the built-in lock screen

    function submit(password) {
        if (typeof password !== "string" || password.length === 0 || ctx.busy) return
        ctx.submitted(password)
    }
    // Call from the field that has focus when its text changes (and when it
    // gains focus) with its length.
    // Ask for `ms` (up to 600) between the right password and the lock going away, to animate out
    // while ctx.leaving is true. Skipped when animations are off or reduced.
    function wantOutro(ms) {
        if (typeof ms === "number" && ms > 0) ctx.outroRequested(Math.min(600, Math.round(ms)))
    }
    // Ask for a reward read-out after the right password: up to `ms` (at most 3000) showing
    // ctx.reward. Any key or click ends it (or call skipReward()); skipped when animations are
    // off or reduced, without anod, or when anod doesn't answer within 300 ms.
    function wantReward(ms) {
        if (typeof ms === "number" && ms > 0) ctx.rewardRequested(Math.min(3000, Math.round(ms)))
    }
    function skipReward() { ctx.rewardSkipRequested() }
    // Call once (on load) if this lock screen shows the player's stats (ctx.game): the shell then
    // fetches them and keeps the live HP/MP/Stamina/lives coming every 2 s while it shows. A lock
    // screen that never calls it costs nothing: no stats are sampled for it.
    function wantStats() { ctx.statsRequested() }
    function reportTyped(length) {
        if (typeof length === "number") ctx.typedLengthReported(Math.max(0, Math.floor(length)))
    }
}

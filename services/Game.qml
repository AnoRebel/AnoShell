pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The player's stats and progress, from anod (game.*): `profile` is
 * { state, catalog, live, user } (anod/internal/game), null without anod, and
 * `live` the current HP/MP/Stamina/lives (profile.live is only the fetch's). Fetched when
 * something showing stats opens (hold(true)), with a lease for the live
 * HP/MP/Stamina/lives while one holds it; nothing runs otherwise.
 *
 * Tests: ANOSHELL_GAME_STUB=<json file> answers from the file instead of anod
 * ({ profile, unlockReward, unlockDelayMs }), re-read on each use.
 */
Singleton {
    id: root

    property var profile: null
    property var live: null

    // A reward to show in previews (no game.unlock, so no XP is earned).
    readonly property var sampleReward: ({ xp: 25, lines: [{ label: "Unlocked", xp: 10 }, { label: "Preview sample", xp: 15 }], levelUp: false, newTrophies: [], sample: true })

    readonly property string _stubPath: Quickshell.env("ANOSHELL_GAME_STUB") ?? ""
    FileView { id: stubFile; path: root._stubPath; blockLoading: true; printErrors: false }
    function _stub() {
        if (!root._stubPath) return null
        stubFile.reload()
        try { return JSON.parse(stubFile.text() || "{}") } catch (e) { console.warn(`[game] stub ${root._stubPath}: ${e}`); return {} }
    }

    function refresh() {
        const stub = root._stub()
        if (stub) { root._set(stub.profile ?? null); return }
        if (!Anod.available) { root._set(null); return }
        Anod.call("game.profile", {}, (r, err) => { if (r) root._set(r) })
    }
    function _set(p) { root.profile = p; root.live = p?.live ?? null }

    // While anything holds it (a lock screen, the power menu, the Player page): fetched on the
    // first hold, live stats pushed every 2 s (game.watch) until the last one lets go.
    property int _holds: 0
    function hold(on: bool): void {
        const was = root._holds
        root._holds = Math.max(0, root._holds + (on ? 1 : -1))
        if (was === 0 && root._holds > 0) { root.refresh(); root._watch(true) }
        else if (was > 0 && root._holds === 0) root._watch(false)
    }
    function _watch(on) {
        if (root._stubPath || !Anod.available) return
        Anod.call(on ? "game.watch" : "game.unwatch", {}, () => {})
    }
    Connections {
        target: Anod
        // A new connection: the lease died with the old one.
        function onAvailableChanged() {
            if (!Anod.available) { if (!root._stubPath) root._set(null); return }
            if (root._holds > 0) { root.refresh(); root._watch(true) }
            else if (root._wants > 0) root.refresh()
        }
        // Only `live` changes on a push: `profile` (state, trophies, catalog) keeps its identity,
        // so trophy lists bound to it don't rebuild every 2 s.
        function onEvent(name, data) {
            if (name !== "game" || root._holds === 0 || !root.profile) return
            root.live = data
        }
    }

    // Something worth XP happened: "todo" | "focus" | "inbox_zero". ("boot", "update" and
    // "uptime_week" are anod's own: refused over IPC.)
    function event(kind: string): void {
        if (root._stubPath) { console.log(`[game] event ${kind} (stub)`); return }
        Anod.call("game.event", { kind }, () => root._changed())
    }
    // After an event or an unlock: a fetched profile is fetched again (the
    // desktop layers' player readout reads it, never the live lease).
    function _changed() { if (root.profile || root._wants > 0) root.refresh() }

    // The profile without the live lease (the desktop layers' player readout): fetched
    // when the first one wants it, again when anod connects and after game events.
    property int _wants: 0
    function wantProfile(on: bool): void {
        const was = root._wants
        root._wants = Math.max(0, root._wants + (on ? 1 : -1))
        if (was === 0 && root._wants > 0) root.refresh()
    }

    // The unlock's reward (game.unlock with the attempt: lockedAt, unlockedAt, failures,
    // corrections, typeMs, length, livesLeft, maxLives), or null: cb runs once, within 300 ms
    // (a later reply still counts in anod, it just isn't shown). A preview gets sampleReward
    // instead and earns nothing.
    property var _unlockCb: null
    function unlock(attempt, cb, preview) {
        root._finish(null) // one at a time
        const stub = root._stub()
        if (!stub && !Anod.available) { cb(null); return }
        root._unlockCb = cb
        unlockLimit.restart()
        if (stub) {
            root._stubReward = stub.unlockReward ?? null
            stubDelay.interval = Math.max(0, stub.unlockDelayMs ?? 0)
            stubDelay.restart()
        } else if (preview) {
            Qt.callLater(() => { if (root._unlockCb === cb) root._finish(root.sampleReward) })
        } else {
            Anod.call("game.unlock", attempt, (r, err) => { if (root._unlockCb === cb) root._finish(r); if (r) root._changed() }, 5000)
        }
    }
    // Forget the pending unlock's callback without calling it (its asker went away).
    function cancelUnlock() { root._unlockCb = null; unlockLimit.stop(); stubDelay.stop() }
    function _finish(r) {
        const cb = root._unlockCb
        root._unlockCb = null
        unlockLimit.stop()
        stubDelay.stop()
        if (cb) cb(r ?? null)
    }
    Timer { id: unlockLimit; interval: 300; onTriggered: root._finish(null) }
    property var _stubReward: null
    Timer { id: stubDelay; onTriggered: root._finish(root._stubReward) }
}

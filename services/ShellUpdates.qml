pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * AnoShell's own updates (not system packages: that's Updates.qml), through
 * anod's updates.* methods (anod/internal/updates). anod checks the channel
 * (updates.channel) once a day with updates.autoCheck and notifies once per
 * new version; this keeps the latest status for Settings → Updates and the
 * card on Home, and runs Check now / Update / Restart now.
 *
 * status: {channel, branch, target, installed, latest, behind, ahead,
 *          available, switch, needsConsent, dirty, changelog: [{version,
 *          date, body}], commits, actions: [{kind, compositor, why}],
 *          checked, error}
 * result (after Update): {result: {from, to, version, actions, rebuilt,
 *          backup, upToDate}, compositorReloaded}
 */
Singleton {
    id: root

    // updates.channel when you set it, else what anod resolved: the
    // checkout's own branch (dev on dev, else stable).
    readonly property bool channelSet: Config.originOf("updates.channel") === "user"
    readonly property string channel: root.channelSet ? (Config.options?.updates?.channel ?? "stable") : (root.status?.channel ?? "stable")
    property var status: null
    property var result: null
    property var changelog: []      // every version of the checkout's CHANGELOG.md
    property bool checking: false
    property bool applying: false
    property string error: ""

    readonly property bool available: !!root.status?.available && !root.status?.error

    // The last update's open actions (restart, log out) come back with the
    // status after the reload the update itself causes; anod drops them
    // once done.
    onStatusChanged: {
        const p = root.status?.pending
        if (!p) { if (root.result?.fromPending) root.result = null; return } // done meanwhile
        if (!root.result) root.result = { result: p, fromPending: true }
    }

    function _channelParams() { return { channel: root.channelSet ? root.channel : "" } }

    // The status as anod last saw it (no network).
    function refresh() {
        Anod.call("updates.status", root._channelParams(), (r, e) => {
            if (r) root.status = r
        })
    }
    function check() {
        if (root.checking) return
        root.checking = true
        root.error = ""
        Anod.call("updates.check", root._channelParams(), (r, e) => {
            root.checking = false
            if (e) { root.error = e.message ?? String(e.code); return }
            root.status = r
        })
    }
    // allowSwitch: the user agreed to a channel switch that leaves local
    // commits (anod keeps them on a backup branch).
    function apply(allowSwitch) {
        if (root.applying) return
        root.applying = true
        root.error = ""
        root.result = null
        Anod.call("updates.apply", Object.assign(root._channelParams(), { allowSwitch: !!allowSwitch }), (r, e) => {
            root.applying = false
            if (e) { root.error = e.message ?? String(e.code); return }
            root.result = r
            root.refresh()
            root.loadChangelog()
        })
    }
    function restart() { Anod.call("updates.restart", {}) }
    // Forget what the last update still needed (the card goes).
    function dismiss() { root.result = null; Anod.call("updates.dismiss", {}) }
    function loadChangelog() {
        Anod.call("updates.changelog", {}, (r, e) => { if (r) root.changelog = r })
    }
    function hasAction(kind) {
        return (root.result?.result?.actions ?? []).some(a => a.kind === kind)
    }

    onChannelSetChanged: { root.result = null; root.refresh() }
    Connections {
        target: Config.options?.updates ?? null
        function onChannelChanged() { if (root.channelSet) { root.result = null; root.refresh() } }
    }
    Component.onCompleted: if (Anod.available) { root.refresh(); root.loadChangelog() }
    Connections {
        target: Anod
        function onAvailableChanged() { if (Anod.available) { root.refresh(); root.loadChangelog() } }
        function onEvent(name, data) {
            if (name === "updates.status" && (data?.channel ?? root.channel) === root.channel) root.status = data
            else if (name === "updates.applied") { root.result = data; root.loadChangelog() } // here or by `anos update`
        }
    }
}

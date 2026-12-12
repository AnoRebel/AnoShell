import QtQuick
import Quickshell
import qs.modules.common
import qs.services
import "."

/**
 * One screen's lock content: the chosen lock screen package (LockScreens), or
 * the built-in one when there is none, or it doesn't compile, fails to load,
 * isn't ready within 3 s, or has no `ctx` property (it couldn't take a
 * password). Ctrl+Shift+Escape also switches to the built-in one, in case a
 * package draws but doesn't let you type.
 */
FocusScope {
    id: host
    required property var ctx
    // A package id to show instead of the configured one (the preview).
    property string packageId: ""

    // Picked once, when this screen's lock starts: a package edited or
    // re-checked meanwhile isn't swapped in under your typing, and a fallback
    // lasts until you unlock.
    property var entry: null
    property bool fallback: false
    readonly property bool usePackage: !!host.entry && !host.fallback

    function _giveUp(why) {
        if (host.fallback) return
        console.warn(`[lock] ${host.entry?.id ?? "?"}: ${why}; using the built-in lock screen`)
        host.fallback = true
        host.ctx.fellBack() // its wantOutro/wantReward no longer apply
    }

    // ctx is set as the package is created (setSource), so its bindings and
    // Connections see it from the start.
    readonly property string _url: host.usePackage ? host.entry.url : ""
    on_UrlChanged: pkg.setSource(host._url, host._url ? { ctx: host.ctx } : {})
    Component.onCompleted: {
        host.entry = host.packageId !== ""
            ? (host.packageId !== "default" && LockScreens.registry.usable(host.packageId) ? LockScreens.registry.entries[host.packageId] : null)
            : LockScreens.current
    }
    // The arrangement this screen's lock screen draws (ctx.layout), for those that support layouts.
    Binding {
        target: host.ctx
        property: "layout"
        value: host.ctx.layoutOverride ?? LockScreens.layoutOf(host.usePackage ? host.entry.id : "default")
    }
    Loader {
        id: pkg
        anchors.fill: parent
        focus: host.usePackage
        onStatusChanged: if (status === Loader.Error) host._giveUp("it failed to load")
        // The Loader is a focus scope: the package's own focus: true field
        // gets the keys (focusing its root would take them from the field).
        onLoaded: if (!item.hasOwnProperty("ctx")) host._giveUp("it has no ctx property")
    }
    Timer {
        running: host.usePackage && pkg.status !== Loader.Ready
        interval: 3000
        onTriggered: host._giveUp("it wasn't ready within 3 s")
    }

    Loader {
        anchors.fill: parent
        focus: !host.usePackage
        active: !host.usePackage
        sourceComponent: DefaultLockSurface { ctx: host.ctx }
    }

    // The reward read-out (ctx.reward): any key press (not a held key's repeats) or click ends it. Over the package and with the
    // keys, so its field can't swallow them.
    readonly property bool _rewarding: !!host.ctx.reward
    on_RewardingChanged: if (host._rewarding) rewardCatcher.forceActiveFocus()
    Item {
        id: rewardCatcher
        anchors.fill: parent
        z: 100
        visible: host._rewarding
        // Auto-repeat is swallowed, not a skip: an Enter held a little long after the password
        // mustn't end the read-out it just started.
        Keys.onPressed: event => { if (!event.isAutoRepeat) host.ctx.skipReward(); event.accepted = true }
        MouseArea { anchors.fill: parent; onPressed: host.ctx.skipReward() }
    }

    // The game layer's "Critical!" flash (battery under 5 %), once per lock.
    CriticalFlash { active: true }

    // Keys the package leaves alone reach here (a Shortcut doesn't fire in
    // the lock's layer surface).
    Keys.onPressed: event => {
        if (host.usePackage && event.key === Qt.Key_Escape && (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)) {
            host._giveUp("Ctrl+Shift+Escape")
            event.accepted = true
        }
    }
}

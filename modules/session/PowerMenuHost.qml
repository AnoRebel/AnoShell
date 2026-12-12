import QtQuick
import qs.modules.lock
import "."

/**
 * One screen's power menu package (services/PowerMenus.qml), mirroring
 * modules/lock/LockSurfaceHost.qml. The package only draws; `menu`
 * (SessionScreen) owns the actions, the ceremony's timer and the keys. It's
 * dropped for the built-in ring (menu.fallBack) when it fails to load, has no
 * `ctx` property, or doesn't call ctx.ready() within 3 s (so one that throws
 * while setting up is dropped too).
 */
FocusScope {
    id: host
    required property var menu         // SessionScreen's root
    property string url: ""            // the package's entry, "" when not shown
    property string world: ""          // the desktop as the menu opened
    property bool ready: false
    property double _setAt: 0          // when the package was created, for the ready log

    readonly property PowerMenuContext ctx: PowerMenuContext {
        actions: host.menu.pkgActions
        current: host.menu.current
        chosen: host.menu.chosen
        rite: host.menu.rite
        intro: host.menu.intro
        world: host.world
        onReadied: if (!host.ready && host.url !== "") {
            host.ready = true
            host.menu.packageReady = true
            // From setSource to ready(), as the host sees it (scripts/dev/test-powermenu.sh checks it).
            console.log(`[power] ready ${host.menu.entry?.id ?? ""} ${Date.now() - host._setAt} ms`)
        }
        onChooseRequested: key => host.menu.packageChoose(key) // only after a key or click of yours
        onCancelRequested: host.menu.cancel()
        onCloseRequested: host.menu.close()
        onPickRequested: index => host.menu.pick(index)
        onRiteMsChanged: host.menu.riteMs = Math.max(1000, Math.min(2500, riteMs))
    }

    // ctx is set as the package is created (setSource), so its bindings see it from the start.
    onUrlChanged: {
        host.ready = false
        host.ctx.riteMs = 1800
        host.menu.riteMs = 1800 // a previous package's request doesn't carry over
        host._setAt = Date.now()
        pkg.setSource(host.url, host.url ? { ctx: host.ctx } : {})
    }
    Loader {
        id: pkg
        anchors.fill: parent
        visible: host.ready // a package that threw half way through setting up never shows
        onStatusChanged: if (status === Loader.Error) host.menu.fallBack("it failed to load")
        onLoaded: if (!item.hasOwnProperty("ctx")) host.menu.fallBack("it has no ctx property")
    }
    Timer {
        running: host.url !== "" && !host.ready
        interval: 3000
        onTriggered: host.menu.fallBack("it wasn't ready within 3 s")
    }

    // The game layer's "Critical!" flash (battery under 5 %), once per opening.
    CriticalFlash { active: host.url !== "" && host.ready }

    // While a ceremony can still be turned back, a click anywhere does it (over the package, so
    // one that stopped responding can't keep it).
    MouseArea {
        anchors.fill: parent
        z: 100
        visible: host.menu.chosen !== "" && host.menu.cancellable
        onPressed: host.menu.clickCancel()
    }

    // Marks your presses (see packageChoose) and lets them through to the package.
    MouseArea {
        anchors.fill: parent
        z: 101
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => { host.menu._userInput = true; mouse.accepted = false }
    }

    // The keys stay with the shell (Esc is the window's Shortcut).
    Keys.onPressed: event => {
        event.accepted = true
        if (event.isAutoRepeat) return // holding a key never chooses
        host.menu._userInput = true
        const acts = host.menu.pkgActions
        const n = acts.length
        const k = event.key
        if (k === Qt.Key_Right || k === Qt.Key_Down || k === Qt.Key_Tab) host.menu.pick((host.menu.current + 1) % n)
        else if (k === Qt.Key_Left || k === Qt.Key_Up || k === Qt.Key_Backtab) host.menu.pick((host.menu.current + n - 1) % n)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) host.menu.choose(acts[host.menu.current]?.key ?? "")
        else if (k >= Qt.Key_1 && k < Qt.Key_1 + n) host.menu.choose(acts[k - Qt.Key_1].key)
        else {
            const byLetter = { [Qt.Key_L]: "lock", [Qt.Key_S]: "sleep", [Qt.Key_O]: "logout", [Qt.Key_R]: "reboot", [Qt.Key_P]: "shutdown", [Qt.Key_H]: "hibernate" }
            if (byLetter[k]) host.menu.choose(byLetter[k])
            else event.accepted = false
        }
    }
}

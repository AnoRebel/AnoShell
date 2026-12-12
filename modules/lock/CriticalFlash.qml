import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * The game layer's "Critical!" flash: shown over a lock screen or power menu
 * package (LockSurfaceHost, PowerMenuHost) when the real battery is under 5 %
 * and not charging. Never on a desktop or with an unknown battery, at most once
 * while `active` stays true (one lock, one opening of the menu). With
 * animations off or reduced it shows still, without blinking. It takes no
 * input.
 *
 * Tests: ANOSHELL_BATTERY_STUB=<percent> stands in for the battery (discharging),
 * since the rig has none.
 */
Item {
    id: root
    anchors.fill: parent
    z: 99

    property bool active: false

    readonly property string _stub: Quickshell.env("ANOSHELL_BATTERY_STUB") ?? ""
    readonly property bool _known: root._stub !== "" ? true : (Battery.available && Battery.settled)
    readonly property real _level: root._stub !== "" ? Number(root._stub) / 100 : Battery.percentage
    readonly property bool _discharging: root._stub !== "" ? true : !Battery.isPluggedIn
    readonly property bool critical: root._known && root._discharging && root._level >= 0 && root._level < 0.05

    property bool _shown: false        // this opening already had its flash
    property bool showing: false
    onActiveChanged: if (!root.active) { root._shown = false; root.showing = false } else root._check()
    onCriticalChanged: root._check()
    Component.onCompleted: root._check()

    function _check() {
        if (!root.active || !root.critical || root._shown) return
        root._shown = true
        root.showing = true
        console.log(`[critical] flash (${Math.round(root._level * 100)}%)`)
        const still = !AnimationConfig.transitions || AnimationConfig.reducedMotion
        if (still) { label.opacity = 1; hideTimer.restart() }
        else blink.restart()
    }

    Timer { id: hideTimer; interval: 2500; onTriggered: root.showing = false }

    SequentialAnimation {
        id: blink
        loops: 3
        NumberAnimation { target: label; property: "opacity"; from: 0; to: 1; duration: AnimationConfig.scaledDuration(180); easing.type: Easing.Linear }
        PauseAnimation { duration: AnimationConfig.scaledDuration(420) }
        NumberAnimation { target: label; property: "opacity"; from: 1; to: 0; duration: AnimationConfig.scaledDuration(200); easing.type: Easing.Linear }
        onFinished: root.showing = false
    }

    Rectangle {
        anchors.fill: parent
        visible: root.showing
        color: Appearance.colors.colError
        opacity: label.opacity * 0.18
    }
    Text {
        id: label
        anchors.centerIn: parent
        visible: root.showing
        opacity: 0
        text: "Critical!"
        color: "white"
        style: Text.Outline
        styleColor: Appearance.colors.colError
        font.family: Appearance.font.family.title
        font.pixelSize: Math.round(Math.min(parent.width, parent.height) / 9)
        font.weight: Font.Black
    }
}

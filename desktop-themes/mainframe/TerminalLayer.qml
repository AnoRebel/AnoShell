pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.lock.dh
import qs.services

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/TerminalLayer.qml), GPL-3.0.
// Mainframe desktop theme, over the wallpaper: scanlines, a darker tube vignette
// and a console frame under the bar with its title tabs. Static once drawn: the
// frame draws itself in as it switches on. The clock is clock-faces' Terminal face.
// AnoShell: the layer contract's accent and minute; the bar's room from the
// compositor's reserved area (0 where it can't tell); his Iosevka Nerd Font as
// the terminal lock screen's Iosevka.
Item {
    id: root

    property real boot: 1
    property date now: new Date()
    property real pxScale: 1
    property color accent: Appearance.m3colors.m3primary

    readonly property FontLoader _iosevka: FontLoader { source: "../../lockscreens/terminal/fonts/Iosevka-Regular.ttf" }
    // His Iosevka Nerd Font when installed, else the lock screen's Iosevka (as clock-faces' Terminal face).
    readonly property string mono: LockTheme.font("Iosevka Nerd Font", LockTheme.font("Iosevka", Appearance.font.family.monospace, root._iosevka))
    readonly property string user: Quickshell.env("USER") || "user"
    readonly property string host: hostFile.text().trim() || "mainframe"

    // The room the bars take on each edge: [left, top, right, bottom].
    readonly property var _r: CompositorService.reservedOf(root.QsWindow.window?.screen?.name ?? "") ?? [0, 0, 0, 0]
    readonly property real clearLeft: root._r[0] ?? 0
    readonly property real clearTop: root._r[1] ?? 0
    readonly property real clearRight: root._r[2] ?? 0
    readonly property real clearBottom: root._r[3] ?? 0

    // The tabs' text (rig tests).
    function report() { return { tabs: [tty.text, os.text] } }

    FileView {
        id: hostFile
        path: "/etc/hostname"
        printErrors: false
    }

    ShaderEffect {
        anchors.fill: parent
        opacity: root.boot

        property real itemWidth: width * root.pxScale
        property real itemHeight: height * root.pxScale
        property real gridSize: 30
        property real dotAlpha: 0
        property real scanAlpha: root.pxScale < 1 ? 0.1 : 0.16
        property real tintAlpha: 0.16
        property real vignette: 0.5
        property color tintColor: Appearance.m3colors.m3background
        property color dotColor: root.accent

        fragmentShader: LockTheme.shader("lock_backdrop")
    }

    // Console frame: draws in from the top-left corner.
    Item {
        id: frame

        readonly property real draw: LockTheme.seg(root.boot, 0, 0.7)
        readonly property real line: root.pxScale < 1 ? 1 / root.pxScale : 1
        readonly property color lineColor: LockTheme.alpha(root.accent, 0.4)

        x: 16 + root.clearLeft
        y: root.clearTop + 10
        width: parent.width - 32 - root.clearLeft - root.clearRight
        height: parent.height - y - 16 - root.clearBottom

        Rectangle { width: parent.width * frame.draw; height: frame.line; color: frame.lineColor }
        Rectangle { width: frame.line; height: parent.height * frame.draw; color: frame.lineColor }
        Rectangle { x: parent.width - width; y: parent.height * (1 - frame.draw); width: frame.line; height: parent.height * frame.draw; color: frame.lineColor }
        Rectangle { x: parent.width * (1 - frame.draw); y: parent.height - height; width: parent.width * frame.draw; height: frame.line; color: frame.lineColor }

        component Tab: Rectangle {
            property alias text: tabText.text
            width: tabText.implicitWidth + 20
            height: 20
            color: Appearance.m3colors.m3background
            border.width: frame.line
            border.color: frame.lineColor
            opacity: LockTheme.seg(root.boot, 0.5, 1)

            Text {
                id: tabText
                anchors.centerIn: parent
                font.family: root.mono
                font.pixelSize: 12
                font.weight: Font.Medium
                font.letterSpacing: 1
                color: root.accent
            }
        }

        Tab {
            id: tty
            x: 24
            y: -10
            text: "tty1 · " + root.user + "@" + root.host
        }

        Tab {
            id: os
            x: parent.width - width - 24
            y: -10
            text: root.host.toUpperCase() + "-OS · SECURE CONSOLE"
        }

        Tab {
            x: parent.width - width - 24
            y: parent.height - 10
            text: Qt.formatDateTime(root.now, "yyyy-MM-dd")
        }
    }
}

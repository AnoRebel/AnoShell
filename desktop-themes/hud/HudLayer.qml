pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.lock.dh
import qs.services

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/HudLayer.qml), GPL-3.0.
// HUD desktop theme, over the wallpaper: a dot grid and vignette (the arcade
// lock's backdrop shader), viewfinder brackets in the corners and the player
// readout bottom right. Static once drawn: the only motion is a scan sweeping
// down as it switches on. The clock is the theme's (Clock.qml).
// AnoShell: the layer contract's accent and player (a one-shot game profile, never the
// live lease; the readout is left out without anod); the bar's room from the
// compositor's reserved area (0 where it can't tell); fonts from the shell's copies.
Item {
    id: root

    property real boot: 1
    property real pxScale: 1
    property color accent: Appearance.m3colors.m3primary
    property var player: null

    readonly property JetBrainsMono _jetbrains: JetBrainsMono {}
    readonly property string mono: LockTheme.font("JetBrains Mono", Appearance.font.family.monospace, root._jetbrains.regular)

    // The room the bars take on each edge: [left, top, right, bottom].
    readonly property var _r: CompositorService.reservedOf(root.QsWindow.window?.screen?.name ?? "") ?? [0, 0, 0, 0]
    readonly property real clearLeft: root._r[0] ?? 0
    readonly property real clearTop: root._r[1] ?? 0
    readonly property real clearRight: root._r[2] ?? 0
    readonly property real clearBottom: root._r[3] ?? 0

    ShaderEffect {
        anchors.fill: parent
        opacity: root.boot

        property real itemWidth: width * root.pxScale
        property real itemHeight: height * root.pxScale
        property real gridSize: 30 * root.pxScale * (root.pxScale < 1 ? 1.6 : 1)
        property real dotAlpha: 0.28
        property real scanAlpha: 0
        property real tintAlpha: 0.1
        property real vignette: 0.45
        property color tintColor: Appearance.m3colors.m3background
        property color dotColor: root.accent

        fragmentShader: LockTheme.shader("lock_backdrop")
    }

    // Brackets frame the area the bar leaves (his HudCorners: an L in each corner with a pip
    // inside, sliding in from beyond the edge; drawn here as rectangles, lighter than four Shapes).
    Item {
        id: corners
        x: root.clearLeft
        y: root.clearTop
        width: parent.width - root.clearLeft - root.clearRight
        height: parent.height - root.clearTop - root.clearBottom
        readonly property real size: 42
        readonly property real margin: 14
        readonly property real thickness: root.pxScale < 1 ? 2 / root.pxScale : 2
        readonly property color color: LockTheme.alpha(root.accent, 0.75)
        readonly property real enter: LockTheme.seg(root.boot, 0.1, 0.8)

        Repeater {
            model: 4
            Item {
                id: bracket
                required property int index
                readonly property bool isRight: index === 1 || index === 2
                readonly property bool isBottom: index >= 2
                readonly property real off: (1 - corners.enter) * corners.size * 1.5
                width: corners.size
                height: corners.size
                x: isRight ? corners.width - corners.margin - width + off : corners.margin - off
                y: isBottom ? corners.height - corners.margin - height + off : corners.margin - off
                opacity: corners.enter
                // The arm along the top or bottom edge, the arm down the side, the pip.
                Rectangle { width: parent.width; height: corners.thickness; y: bracket.isBottom ? parent.height - height : 0; color: corners.color }
                Rectangle { width: corners.thickness; height: parent.height; x: bracket.isRight ? parent.width - width : 0; color: corners.color }
                Rectangle { width: 4; height: 4; x: bracket.isRight ? parent.width - 12 : 8; y: bracket.isBottom ? parent.height - 12 : 8; color: corners.color }
            }
        }
    }

    // Player readout, bottom right (the game profile's level, rank and XP).
    Column {
        visible: root.player !== null
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 36 + root.clearRight
        anchors.bottomMargin: 34 + root.clearBottom
        spacing: 5
        opacity: LockTheme.seg(root.boot, 0.45, 1) * 0.85

        Text {
            anchors.right: parent.right
            text: ((root.player?.name || "player") + "  ·  LV " + (root.player?.level ?? 0) + "  ·  " + (root.player?.rank ?? "")).toUpperCase()
            font.family: root.mono
            font.pixelSize: 12
            font.weight: Font.Bold
            font.letterSpacing: 3
            color: root.accent
        }

        Row {
            id: xpRow
            anchors.right: parent.right
            spacing: 8

            readonly property int xp: root.player?.xp ?? 0
            readonly property int level: root.player?.level ?? 1
            readonly property int floorXp: LockStats.xpForLevel(xpRow.level)
            readonly property int ceilXp: LockStats.xpForLevel(xpRow.level + 1)

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 140
                height: 3
                color: LockTheme.alpha(Appearance.m3colors.m3onSurface, 0.15)

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (xpRow.xp - xpRow.floorXp) / Math.max(1, xpRow.ceilXp - xpRow.floorXp)))
                    height: parent.height
                    color: root.accent
                }
            }

            Text {
                text: xpRow.xp.toLocaleString(Qt.locale(), "f", 0) + " XP"
                font.family: root.mono
                font.pixelSize: 11
                font.letterSpacing: 1.5
                color: LockTheme.alpha(Appearance.m3colors.m3onSurface, 0.7)
            }
        }
    }

    // Boot scan: a line of light sweeping down once.
    Rectangle {
        width: parent.width
        height: 90
        y: root.boot * (parent.height + height) - height
        visible: root.boot < 1
        opacity: 1 - root.boot
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.92; color: LockTheme.alpha(root.accent, 0.18) }
            GradientStop { position: 1; color: LockTheme.alpha(root.accent, 0.8) }
        }
    }
}

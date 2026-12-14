import qs.modules.common
import qs.modules.common.functions
import QtQuick
import QtQuick.Shapes

/**
 * A launcher style drawn small for the Settings "Launcher style" card: the
 * list's card of rows, the wheel's disc with apps on its rim, the app tree's
 * branches, the catalogue's drawers and cards. Shapes only, no apps' names.
 */
Rectangle {
    id: root
    property string kind: "list"
    readonly property color ink: Appearance.m3colors.m3onSurface
    readonly property color accent: Appearance.colors.colPrimary
    readonly property color dim: ColorUtils.transparentize(ink, 0.7)

    implicitWidth: 132
    implicitHeight: 82
    radius: Appearance.rounding.small
    clip: true
    // The list floats over the desktop; the others stand on the darkened stage.
    color: kind === "list" ? Appearance.colors.colLayer1 : Appearance.m3colors.m3scrim

    // List: a field and rows, the first highlighted.
    Rectangle {
        visible: root.kind === "list"
        anchors.centerIn: parent
        width: 84; height: 62; radius: 6
        color: Appearance.m3colors.m3surfaceContainerHigh
        Column {
            x: 8; y: 8; spacing: 5
            Rectangle { width: 68; height: 9; radius: 4.5; color: root.dim }
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 68; height: 6; radius: 3
                    color: index === 0 ? root.accent : root.dim
                    opacity: index === 0 ? 1 : 0.6
                }
            }
        }
    }

    // Wheel: half a disc out of the left edge, apps riding its rim, the pointer at three o'clock.
    Item {
        visible: root.kind === "wheel"
        anchors.fill: parent
        Rectangle { x: -50; y: root.height / 2 - 50; width: 100; height: 100; radius: 50; color: "transparent"; border.color: root.dim; border.width: 2 }
        Repeater {
            model: 7
            Rectangle {
                required property int index
                readonly property real a: (index - 3) * 22 * Math.PI / 180
                x: -50 + 50 + 62 * Math.cos(a) - 4; y: root.height / 2 + 62 * Math.sin(a) - 4
                width: 8; height: 8; radius: 4
                color: index === 3 ? root.accent : root.dim
            }
        }
        Rectangle { x: 72; y: root.height / 2 - 3; width: 48; height: 6; radius: 3; color: root.ink; opacity: 0.8 }
    }

    // App tree: a trunk forking into branches, one path lit.
    Shape {
        visible: root.kind === "trie"
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.dim; strokeWidth: 2; fillColor: "transparent"
            PathMultiline { paths: [[Qt.point(14, 41), Qt.point(44, 41)], [Qt.point(44, 41), Qt.point(74, 18), Qt.point(110, 18)],
                    [Qt.point(74, 41), Qt.point(110, 41)], [Qt.point(74, 64), Qt.point(110, 64)]] }
        }
        ShapePath {
            strokeColor: root.accent; strokeWidth: 2.5; fillColor: "transparent"
            PathMultiline { paths: [[Qt.point(44, 41), Qt.point(74, 41), Qt.point(74, 64), Qt.point(110, 64)]] }
        }
    }

    // Catalogue: a cabinet of drawers and a fanned stack of cards, the front one read.
    Item {
        visible: root.kind === "catalogue"
        anchors.fill: parent
        Column {
            x: 10; y: 12; spacing: 4
            Repeater {
                model: 5
                Rectangle { required property int index; width: 22; height: 8; radius: 2; color: index === 1 ? root.accent : root.dim }
            }
        }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                x: 48 + (2 - index) * 8; y: 14 + (2 - index) * 6; width: 62; height: 46; radius: 3
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.color: root.dim; border.width: 1
                Rectangle { visible: index === 0; x: 6; y: 8; width: 40; height: 5; radius: 2; color: root.accent }
                Rectangle { visible: index === 0; x: 6; y: 18; width: 48; height: 3; radius: 1.5; color: root.dim }
                Rectangle { visible: index === 0; x: 6; y: 25; width: 34; height: 3; radius: 1.5; color: root.dim }
            }
        }
    }
}

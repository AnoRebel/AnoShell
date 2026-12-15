import QtQuick
import qs.modules.common

// Ported from dhrruvsharma's WidgetBar (https://github.com/dhrruvsharma, GPL-3.0).

/**
 * A meter in the theme's widget dressing (modules/pieces, DesktopThemes.dressing.bar):
 * `segments` (HUD: 20 blocks), `ascii` (Terminal: [####··]) or `neon` (Neon Noir: a lit tube
 * with a tip in the second neon) or `rule` (Broadsheet: a ruled box filled in the spot colour,
 * ticks at every tenth under it). Any other kind draws nothing. Fill `value` 0..1.
 */
Item {
    id: root
    property string kind: "segments"
    property real value: 0
    property color accent: Appearance.colors.colPrimary
    property color accent2: Appearance.colors.colTertiary
    property color ink: Appearance.colors.colOnLayer1
    property string mono: "monospace"
    readonly property real v: Math.max(0, Math.min(1, root.value))
    readonly property color track: Qt.rgba(ink.r, ink.g, ink.b, 0.14)
    function _a(c: color, a: real): color { return Qt.rgba(c.r, c.g, c.b, a) }

    implicitWidth: root.kind === "ascii" ? ascii.implicitWidth : 200
    implicitHeight: root.kind === "ascii" ? ascii.implicitHeight : root.kind === "neon" || root.kind === "rule" ? 8 : 6

    // segments
    Row {
        visible: root.kind === "segments"
        spacing: 2
        Repeater {
            model: root.kind === "segments" ? 20 : 0
            Rectangle {
                required property int index
                width: (root.width - 19 * 2) / 20
                height: 6
                color: (index + 0.5) / 20 <= root.v ? root.accent : root.track
            }
        }
    }

    // ascii
    Row {
        id: ascii
        visible: root.kind === "ascii"
        readonly property int cells: 22
        readonly property int filled: Math.round(root.v * cells)
        component Cell: Text { font.family: root.mono; font.pixelSize: 13 }
        Cell { text: "["; color: root._a(root.ink, 0.6) }
        Cell { text: "#".repeat(ascii.filled); color: root.accent }
        Cell { text: "·".repeat(ascii.cells - ascii.filled); color: root._a(root.ink, 0.3) }
        Cell { text: "]"; color: root._a(root.ink, 0.6) }
    }

    // neon
    Item {
        anchors.fill: parent
        visible: root.kind === "neon"
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: root._a(root.accent, 0.25) }
        Repeater {
            model: root.kind === "neon" ? 9 : 0
            Rectangle {
                required property int index
                x: root.width * (index + 1) / 10
                y: (root.height - height) / 2
                width: 1; height: 5
                color: root._a(root.accent, 0.3)
            }
        }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * root.v; height: 6; color: root._a(root.accent, 0.22) }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * root.v; height: 2; color: root.accent }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, parent.width * root.v - width)
            width: 3; height: 8
            color: root.accent2
        }
    }

    // rule
    Item {
        anchors.fill: parent
        visible: root.kind === "rule"
        Rectangle {
            width: parent.width; height: 6
            color: "transparent"
            border.width: 1; border.color: root.ink
            Rectangle { x: 1; y: 1; width: (parent.width - 2) * root.v; height: parent.height - 2; color: root.accent }
        }
        Repeater {
            model: root.kind === "rule" ? 9 : 0
            Rectangle {
                required property int index
                x: root.width * (index + 1) / 10; y: 6
                width: 1; height: index === 4 ? 2 : 1
                color: root.ink
            }
        }
    }
}

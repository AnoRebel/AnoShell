import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.modules.common
import qs.services

// Ported from dhrruvsharma's WidgetArt (https://github.com/dhrruvsharma, GPL-3.0).

/**
 * Cover art in the theme's widget dressing (DesktopThemes.dressing.art): `chamfer` (HUD: cut
 * corners and a tick), `square` (Terminal: a hairline box) or `neon` (Neon Noir: cut, with the
 * frame twice more in each neon, knocked out of register). Square, no dressing: any other kind.
 */
Item {
    id: root
    property string kind: "square"
    property url source
    property color accent: Appearance.colors.colPrimary
    property color accent2: Appearance.colors.colTertiary
    readonly property real cut: root.kind === "chamfer" ? 10 : 14
    readonly property string shape: root.kind === "square" ? "boxed" : root.kind
    function _a(c: color, a: real): color { return Qt.rgba(c.r, c.g, c.b, a) }

    readonly property var _outline: {
        const o = BarDressing.outlineOf(root.shape, root.width, root.height, root.cut, 0)
        return o.length ? o.concat([o[0]]).map(p => Qt.point(p[0], p[1])) : []
    }

    implicitWidth: 76
    implicitHeight: 76

    // The cut outline as a mask, so the art takes the same shape as the hairline over it.
    Shape {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "white"
            strokeColor: "transparent"
            PathPolyline { path: root._outline }
        }
    }

    // neon: the frame again in each neon
    Repeater {
        model: root.kind === "neon" ? [{ dx: -3, dy: 3, a: false }, { dx: 3, dy: -3, a: true }] : []
        DressedTag {
            required property var modelData
            x: modelData.dx; y: modelData.dy
            width: root.width; height: root.height
            kind: "neon"; cut: root.cut
            glowing: false
            line: root._a(modelData.a ? root.accent : root.accent2, 0.6)
            mark: "transparent"
        }
    }

    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        Rectangle {
            anchors.fill: parent
            color: root._a(root.accent, 0.18)
            MaterialSymbol { anchors.centerIn: parent; text: "music_note"; iconSize: root.width * 0.42; color: root.accent }
        }
        Image {
            anchors.fill: parent
            source: root.source
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(root.width * 2, root.height * 2)
            asynchronous: true
            visible: status === Image.Ready
        }
    }

    // the hairline (chamfer: and its tick; neon: lit, with the edge in the second neon)
    DressedTag {
        anchors.fill: parent
        kind: root.shape; cut: root.cut
        glowing: false
        line: root.kind === "square" ? root._a(root.accent, 0.5) : root.accent
        mark: root.kind === "neon" ? root.accent2 : root.accent
    }
}

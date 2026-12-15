import QtQuick
import QtQuick.Shapes
import qs.services

// Ported from dhrruvsharma's HudFrame, NeonFrame and Workspaces (https://github.com/dhrruvsharma, GPL-3.0).

/**
 * A tag in the shape bar.dressing gives it (services/BarDressing.qml): the
 * fill and hairline over its outline (cut corners for chamfer and neon, a
 * plain box for boxed), the accent mark along the cut, and for neon the faint
 * tube glow bleeding in from the line; print is ruled instead (a thin rule
 * above, a heavy one below, in the hairline's colour). Sized by its user; draws nothing with no
 * dressing. Widget dressing (modules/pieces) uses it with a kind, cut and
 * colours of its own.
 */
Shape {
    id: root
    property color fill: "transparent"
    // The bar's by default; a widget frame or artwork sets its own.
    property string kind: BarDressing.kind
    property real cut: BarDressing.cut
    property color line: BarDressing.line
    property color mark: BarDressing.mark
    property color glow: BarDressing.accent
    property bool glowing: root.kind === "neon"

    visible: root.kind !== ""
    preferredRendererType: Shape.CurveRenderer

    // The outline, closed, hairline half a pixel in.
    readonly property var _outline: {
        const o = BarDressing.outlineOf(root.kind, root.width, root.height, root.cut, 0.5)
        return o.length ? o.concat([o[0]]).map(p => Qt.point(p[0], p[1])) : []
    }
    readonly property var _mark: BarDressing.markOf(root.kind, root.width, root.height, root.cut, 0.75).map(p => Qt.point(p[0], p[1]))

    ShapePath {
        fillColor: root.fill
        strokeColor: root.glowing ? Qt.rgba(root.glow.r, root.glow.g, root.glow.b, 0.1) : "transparent"
        strokeWidth: 5
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._outline }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: root.kind === "print" ? "transparent" : root.line
        strokeWidth: 1
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._outline }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: root._mark.length ? root.mark : "transparent"
        strokeWidth: 1.5
        capStyle: ShapePath.FlatCap
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._mark }
    }
    // Print's rules (barDressing.js rules).
    Repeater {
        model: BarDressing.rulesOf(root.kind, root.height)
        Rectangle {
            required property var modelData
            y: modelData[0]; width: root.width; height: modelData[1]
            color: root.line
        }
    }
}

import QtQuick
import QtQuick.Shapes
import qs.services

// Ported from dhrruvsharma's HudFrame, NeonFrame and Workspaces (https://github.com/dhrruvsharma, GPL-3.0).

/**
 * A tag in the shape bar.dressing gives it (services/BarDressing.qml): the
 * fill and hairline over its outline (cut corners for chamfer and neon, a
 * plain box for boxed), the accent mark along the cut, and for neon the faint
 * tube glow bleeding in from the line. Sized by its user; draws nothing with no
 * dressing.
 */
Shape {
    id: root
    property color fill: "transparent"

    visible: BarDressing.on
    preferredRendererType: Shape.CurveRenderer

    // The outline, closed, hairline half a pixel in.
    readonly property var _outline: {
        const o = BarDressing.outline(root.width, root.height, 0.5)
        return o.length ? o.concat([o[0]]).map(p => Qt.point(p[0], p[1])) : []
    }
    readonly property var _mark: BarDressing.markPath(root.width, root.height, 0.75).map(p => Qt.point(p[0], p[1]))

    ShapePath {
        fillColor: root.fill
        strokeColor: BarDressing.kind === "neon" ? Qt.rgba(BarDressing.accent.r, BarDressing.accent.g, BarDressing.accent.b, 0.1) : "transparent"
        strokeWidth: 5
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._outline }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: BarDressing.line
        strokeWidth: 1
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._outline }
    }
    ShapePath {
        fillColor: "transparent"
        strokeColor: root._mark.length ? BarDressing.mark : "transparent"
        strokeWidth: 1.5
        capStyle: ShapePath.FlatCap
        joinStyle: ShapePath.MiterJoin
        PathPolyline { path: root._mark }
    }
}

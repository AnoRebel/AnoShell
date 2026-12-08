import QtQuick
import qs.modules.common

/**
 * Fades the top/bottom edge of a Flickable/ListView where content is cut off.
 * Two gradient Rectangles over the view (no mask, no shader); each shows only
 * while there is content beyond its edge and is not drawn otherwise.
 *
 * It reparents itself onto the view (not its contentItem), so it can be
 * declared anywhere: `ScrollEdgeFade { target: myList }`. StyledFlickable has
 * one built in (`edgeFade`).
 */
Item {
    id: root
    property Flickable target
    property real fadeHeight: 24
    // The colour the fade blends into: by default the nearest painted
    // Rectangle behind the view (re-read when that colour changes).
    property color fadeColor: {
        for (let p = target?.parent; p; p = p.parent) {
            const c = p.color
            if (c !== undefined && c.a !== undefined && c.a > 0.05) return c
        }
        return Appearance?.colors.colLayer0 ?? "#1C1B1F"
    }

    parent: target
    anchors.fill: parent
    z: 1 // above the view's contentItem
    enabled: false // never takes input

    // Where the view reaches a corner of the nearest rounded card it sits in,
    // the fade takes that corner's rounding and stays inside its border, so
    // it never paints a square corner over the card's rounded one.
    readonly property Item _box: {
        for (let p = target?.parent; p; p = p.parent) {
            const r = p.effectiveRadius ?? p.radius
            if (r !== undefined && r > 0) return p
        }
        return null
    }
    readonly property real _bw: root._box?.border?.width ?? 0
    readonly property real _r: Math.max(0, (root._box ? (root._box.effectiveRadius ?? root._box.radius) : 0) - root._bw)
    property bool _l: false; property bool _t: false; property bool _rt: false; property bool _b: false
    function _place() {
        if (!root._box || !root.target || root.width <= 0) { root._l = root._t = root._rt = root._b = false; return }
        const p = root.target.mapToItem(root._box, 0, 0)
        root._l = Math.abs(p.x) < 1.5
        root._t = Math.abs(p.y) < 1.5
        root._rt = Math.abs(p.x + root.width - root._box.width) < 1.5
        root._b = Math.abs(p.y + root.height - root._box.height) < 1.5
    }
    onWidthChanged: Qt.callLater(root._place)
    onHeightChanged: Qt.callLater(root._place)
    on_BoxChanged: Qt.callLater(root._place)
    Connections { target: root._box; function onWidthChanged() { Qt.callLater(root._place) } function onHeightChanged() { Qt.callLater(root._place) } }
    Component.onCompleted: Qt.callLater(root._place)

    readonly property real _fh: Math.min(root.fadeHeight, root.height / 4)

    Rectangle {
        id: topFade
        anchors { top: parent.top; left: parent.left; right: parent.right
            topMargin: root._t ? root._bw : 0; leftMargin: root._l ? root._bw : 0; rightMargin: root._rt ? root._bw : 0 }
        height: Math.max(root._fh, root._t ? root._r : 0)
        topLeftRadius: root._t && root._l ? root._r : 0
        topRightRadius: root._t && root._rt ? root._r : 0
        opacity: root.target && !root.target.atYBeginning ? 1 : 0
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.fadeColor }
            GradientStop { position: root._fh / Math.max(1, topFade.height); color: Qt.rgba(root.fadeColor.r, root.fadeColor.g, root.fadeColor.b, 0) }
        }
        Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(150) } }
    }

    Rectangle {
        id: bottomFade
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right
            bottomMargin: root._b ? root._bw : 0; leftMargin: root._l ? root._bw : 0; rightMargin: root._rt ? root._bw : 0 }
        height: Math.max(root._fh, root._b ? root._r : 0)
        bottomLeftRadius: root._b && root._l ? root._r : 0
        bottomRightRadius: root._b && root._rt ? root._r : 0
        opacity: root.target && !root.target.atYEnd ? 1 : 0
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 1 - root._fh / Math.max(1, bottomFade.height); color: Qt.rgba(root.fadeColor.r, root.fadeColor.g, root.fadeColor.b, 0) }
            GradientStop { position: 1.0; color: root.fadeColor }
        }
        Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(150) } }
    }
}

import QtQuick
import QtQuick.Controls
import qs.modules.common

Flickable {
    id: root
    maximumFlickVelocity: 3500
    boundsBehavior: Flickable.DragOverBounds

    property real touchpadScrollFactor: Config?.options.interactions.scrolling.touchpadScrollFactor ?? 100
    property real mouseScrollFactor: Config?.options.interactions.scrolling.mouseScrollFactor ?? 50
    property real mouseScrollDeltaThreshold: Config?.options.interactions.scrolling.mouseScrollDeltaThreshold ?? 120
    property real scrollTargetY: 0

    ScrollBar.vertical: StyledScrollBar {}

    // Top/bottom fade where content is cut off; set false to opt out, or
    // edgeFadeColor when the auto-detected background is wrong.
    property bool edgeFade: true
    property alias edgeFadeColor: edgeFadeItem.fadeColor
    ScrollEdgeFade { id: edgeFadeItem; target: root; visible: root.edgeFade }

    MouseArea {
        visible: Config?.options.interactions.scrolling.fasterTouchpadScroll
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: function(wheelEvent) {
            const delta = wheelEvent.angleDelta.y / root.mouseScrollDeltaThreshold
            var scrollFactor = Math.abs(wheelEvent.angleDelta.y) >= root.mouseScrollDeltaThreshold ? root.mouseScrollFactor : root.touchpadScrollFactor
            const maxY = Math.max(0, root.contentHeight - root.height)
            const base = scrollAnim.running ? root.scrollTargetY : root.contentY
            var targetY = Math.max(0, Math.min(base - delta * scrollFactor, maxY))
            root.scrollTargetY = targetY
            root.contentY = targetY
            wheelEvent.accepted = true
        }
    }

    // Go to y at once (a new page starts at its top; the wheel's glide doesn't run).
    property bool _jumping: false
    function jumpTo(y) { scrollAnim.stop(); root._jumping = true; root.contentY = y; root._jumping = false }

    Behavior on contentY {
        enabled: !root._jumping
        NumberAnimation {
            id: scrollAnim
            duration: Appearance.animation.scroll.duration
            easing.type: Appearance.animation.scroll.type
            easing.bezierCurve: Appearance.animation.scroll.bezierCurve
        }
    }

    onContentYChanged: { if (!scrollAnim.running) root.scrollTargetY = root.contentY }
}

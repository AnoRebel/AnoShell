import QtQuick

// A swipe across the paper (touch, or a pointer dragging it): x only, so a
// vertical drag stays the page's Flickable's; a control that claimed the drag
// first (keepMouseGrab: a slider) keeps it, the threshold being higher than its.
// The book decides what a swipe does (swipe.js); this only reports it.
DragHandler {
    id: sw

    signal moved(real dx)
    signal ended(real dx, real dy, real vx)

    target: null
    // A pointer can report itself as a touchpad (the rig's does).
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen
    acceptedButtons: Qt.LeftButton
    yAxis.enabled: false
    dragThreshold: 24
    grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything

    property real _dx: 0
    property real _dy: 0
    property real _vx: 0
    readonly property real dx: sw.centroid.position.x - sw.centroid.pressPosition.x
    onDxChanged: if (sw.active) {
        sw._dx = sw.dx;
        sw._dy = sw.centroid.position.y - sw.centroid.pressPosition.y;
        sw._vx = sw.centroid.velocity.x;
        sw.moved(sw.dx);
    }
    onActiveChanged: if (!sw.active) sw.ended(sw._dx, sw._dy, sw._vx)
}

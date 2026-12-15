import QtQuick
import qs

// A swipe across the paper (touch, or a pointer dragging it): x only, so a
// vertical drag stays the page's Flickable's; a control that claimed the drag
// first (keepMouseGrab: a slider) keeps it, the threshold being higher than its.
// The book decides what a swipe does (swipe.js); this only reports it.
DragHandler {
    id: sw

    signal moved(real dx)
    signal ended(real dx, real dy, real vx)
    signal letGo(point scenePos)   // a press it only watched (passively) ended

    target: null
    // A pointer can report itself as a touchpad (the rig's does).
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen
    acceptedButtons: Qt.LeftButton
    yAxis.enabled: false
    dragThreshold: 24
    // Taking over from an item is only allowed from paper (a Flickable, a card):
    // a press on a control (a slider, a switch, a text field, a draggable
    // module) leaves the drag to it, whatever its preventStealing says.
    readonly property int _fromHandlers: PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything
    grabPermissions: sw._fromHandlers | PointerHandler.CanTakeOverFromItems
    // Not under the Ctrl+K palette.
    enabled: !GlobalStates.settingsCommandPaletteOpen
    onGrabChanged: (t, pt) => {
        if (t === PointerDevice.GrabPassive)
            sw.grabPermissions = sw._fromHandlers | (sw.onControl(pt.scenePosition) ? 0 : PointerHandler.CanTakeOverFromItems);
        else if (t === PointerDevice.UngrabPassive)
            sw.letGo(pt.scenePosition);
        // Its last move to the release, in the input's own time (a slow rig's frames don't count).
        if (t === PointerDevice.UngrabExclusive) sw._still = pt.timestamp - pt.lastTimestamp;
    }
    property real _still: 0
    // Something under the press that takes presses itself: a MouseArea taking
    // buttons, a button/slider (`pressed`), a text input.
    function onControl(scenePos) {
        for (let it = sw.parent; it;) {
            const p = it.mapFromItem(null, scenePos.x, scenePos.y);
            const c = it.childAt(p.x, p.y);
            if (!c) return false;
            // `swipeThrough`: a big click target that is still paper (a card's header).
            if (c.enabled && !c.swipeThrough && (c.cursorPosition !== undefined
                    || c.pressed !== undefined && c.acceptedButtons !== Qt.NoButton))
                return true;
            it = c;
        }
        return false;
    }

    property real _dx: 0
    property real _dy: 0
    property real _vx: 0
    onCentroidChanged: if (sw.active) {
        const dx = sw.centroid.position.x - sw.centroid.pressPosition.x;
        sw._dy = sw.centroid.position.y - sw.centroid.pressPosition.y;
        if (dx === sw._dx) return;   // not a move (the release's update reads no speed)
        sw._vx = sw.centroid.velocity.x;
        sw._dx = dx;
        sw.moved(dx);
    }
    // A finger that stopped before letting go (80 ms) isn't flicking. The
    // release's ungrab, with its times, comes just after `active` drops.
    onActiveChanged: {
        if (sw.active) { sw._dx = 0; sw._vx = 0; sw._still = 0; }
        else Qt.callLater(() => sw.ended(sw._dx, sw._dy, sw._still > 80 ? 0 : sw._vx));
    }
}

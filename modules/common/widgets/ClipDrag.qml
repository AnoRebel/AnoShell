import QtQuick
import qs.services

// Drags a clipboard entry or pin (Cliphist) out of the shell, onto any window
// that takes drops. Give it the row's own MouseArea as `host`: the drag starts
// once the pointer has moved 8 px with the button down and the entry's content
// is ready (decoded on demand); a click without moving stays with the row.
// The handler lives on the host, not on an item laid over the row: on Qt 6.12
// a DragHandler on an overlay item takes every click under it (the row's
// buttons and the row itself stopped working).
Item {
    id: root
    property var entry
    property Item host

    property var _mime: ({})
    property bool _ready: false
    function _reset() { root._ready = false; root._mime = ({}) }

    DragHandler {
        id: dh
        parent: root.host ?? root
        enabled: root.enabled
        target: null
        dragThreshold: 8
        acceptedButtons: Qt.LeftButton
        onActiveChanged: {
            if (dh.active) Cliphist.dragPayload(root.entry, m => { if (dh.active && m) { root._mime = m; root._ready = true } })
            else if (!root.Drag.active) root._reset()
        }
    }
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.mimeData: root._mime
    Drag.active: root._ready && dh.active
    Drag.onDragStarted: Cliphist.dragging = true
    Drag.onDragFinished: { Cliphist.dragging = false; root._reset() }
}

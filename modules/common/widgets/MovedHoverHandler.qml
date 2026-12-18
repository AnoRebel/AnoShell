import QtQuick

/**
 * A HoverHandler whose `engaged` is true only once the pointer has moved over
 * the item since reset(): a pointer resting where a surface appears (an OSD,
 * the pill's level capsule) doesn't count, it never moved there.
 */
HoverHandler {
    id: root
    readonly property bool engaged: hovered && _moved
    property bool _moved: false
    property bool _seen: false
    property point _rest
    function reset() { _moved = false; _seen = false }
    onHoveredChanged: if (!hovered) _seen = false
    readonly property point _p: point.position
    on_PChanged: {
        if (!hovered || _moved) return
        if (!_seen) { _seen = true; _rest = _p; return }
        if (Math.abs(_p.x - _rest.x) + Math.abs(_p.y - _rest.y) > 2) _moved = true
    }
}

import QtQuick
import qs.modules.common
import qs.services

/**
 * One bar module's tag (bar.dressing): declare it inside the module's slot
 * and it sits behind the module, a little wider than it, as dhrruvsharma's
 * themes put every bar module in a chip of its own. Nothing with no dressing.
 */
DressedTag {
    id: root
    property bool vertical: false
    readonly property Item host: parent

    z: -1
    anchors.centerIn: parent
    width: root.vertical ? 28 : (host?.width ?? 0) + BarDressing.tagPad
    height: root.vertical ? (host?.height ?? 0) + BarDressing.tagPad : 28
    visible: BarDressing.on && (host?.width ?? 0) > 0 && (host?.height ?? 0) > 0
    fill: Appearance?.colors.colLayer1 ?? "#2B2930"
}

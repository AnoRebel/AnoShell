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
    // Not around a module that hides itself but keeps its size (Bluetooth, Battery without one).
    visible: BarDressing.on && (host?.width ?? 0) > 0 && (host?.height ?? 0) > 0 && (host?.item?.visible ?? true)
    fill: Appearance?.colors.colLayer1 ?? "#2B2930"
    function report(): var { return { module: String(root.host?.item ?? root.host).split(/[(_]/)[0], shown: root.host?.visible ?? false, moduleVisible: root.host?.item?.visible ?? true, tag: root.visible } }
    Component.onCompleted: BarDressing.track(root, true)
    Component.onDestruction: BarDressing.track(root, false)
}

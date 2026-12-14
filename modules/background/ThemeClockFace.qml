import QtQuick
import qs.services

/**
 * The active desktop theme's clock face (DesktopThemes.clock), drawn at its
 * own size and scaled to fit, never above 1. `shown` is false while there is
 * none or it didn't load, so the clock pieces draw their own face instead.
 */
Item {
    id: root
    property date now: new Date()
    readonly property bool shown: loader.status === Loader.Ready
    // The face as drawn: { w, h, scale, accent, mono, info } (rig tests: it fits its spot, it recolours, its font).
    function drawn() {
        const i = loader.item
        return i ? { w: i.width * loader.scale, h: i.height * loader.scale, scale: loader.scale, accent: String(i.accent ?? ""), mono: String(i.mono ?? ""),
                     info: typeof i.report === "function" ? i.report() : null } : null
    }

    Loader {
        id: loader
        anchors.centerIn: parent
        source: DesktopThemes.clock?.url ?? ""
        onLoaded: if (item.hasOwnProperty("now")) item.now = Qt.binding(() => root.now)
        scale: item ? Math.min(1, root.width / Math.max(1, item.implicitWidth), root.height / Math.max(1, item.implicitHeight)) : 1
    }
}

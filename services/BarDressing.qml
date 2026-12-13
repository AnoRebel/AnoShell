pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import "desktopThemes/barDressing.js" as Geo

/**
 * BarDressing: the tag shape and workspace pips a desktop theme (or you, by
 * hand) put on the bar (bar.dressing: "" | chamfer | boxed | neon). Drawn by
 * the bar for every style: the group tags (modules/bar/BarGroup) and the
 * workspace pips and the pill's tag (WorkspacesModule). The hairline is the
 * theme's accent (Neon Noir's the second one along the cut); "" leaves the
 * bar exactly as it is.
 */
Singleton {
    id: root

    readonly property string kind: Geo.kindOf(DesktopThemes.override("bar.dressing") ?? Config.options?.bar?.dressing ?? "")
    readonly property bool on: root.kind !== ""
    readonly property color accent: DesktopThemes.accent
    readonly property color accent2: DesktopThemes.accent2
    // The tag's hairline (his borderAlpha per theme: HUD's faint, Mainframe's, Neon Noir's lit).
    readonly property color line: root.kind === "chamfer" ? Qt.rgba(Appearance.colors.colOnLayer1.r, Appearance.colors.colOnLayer1.g, Appearance.colors.colOnLayer1.b, 0.12)
        : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.kind === "neon" ? 0.8 : 0.45)
    // The mark along the cut: HUD's tick in the accent, Neon Noir's edge in the second.
    readonly property color mark: root.kind === "neon" ? root.accent2 : root.accent
    readonly property real cut: 7

    function outline(w: real, h: real, inset: real): var { return Geo.outline(root.kind, w, h, root.cut, inset) }
    function markPath(w: real, h: real, inset: real): var { return Geo.mark(root.kind, w, h, root.cut, inset) }
    // { w, h, rotation } of a pip, or null with no dressing.
    function pip(occupied: bool, vertical: bool): var { return Geo.pip(root.kind, occupied, vertical) }
}

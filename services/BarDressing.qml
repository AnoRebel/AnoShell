pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import "desktopThemes/barDressing.js" as Geo

// Ported from dhrruvsharma's HudFrame, NeonFrame and Workspaces (https://github.com/dhrruvsharma, GPL-3.0).

/**
 * BarDressing: the tag shape and workspace pips a desktop theme (or you, by
 * hand) put on the bar (bar.dressing: "" | chamfer | boxed | neon | print). Drawn by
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
    // The theme's `bar` block in theme.json (his bar look: border, borderRole, borderAlpha), while
    // the bar part is on; absent, the dressing's own defaults.
    readonly property var _look: DesktopThemes.partOn("bar") ? (DesktopThemes.current?.bar ?? null) : null
    function _role(name: string): color { return DesktopThemes.roleColor(name) }
    function _alpha(c: color, a: real): color { return Qt.rgba(c.r, c.g, c.b, a) }
    // The tag's hairline: the theme's (border 1: its role at its alpha), else his per-look defaults
    // (HUD's faint on-surface, Mainframe's accent .45, Neon Noir's lit accent .8).
    readonly property color line: root._look?.border
        ? root._alpha(root._role(root._look.borderRole ?? "accent"), root._look.borderAlpha ?? 0.4)
        : root.kind === "chamfer" ? root._alpha(Appearance.m3colors.m3onSurface, 0.3)
        : root._alpha(root.accent, root.kind === "neon" ? 0.8 : 0.45)
    // An empty workspace's pip (his: secondary, Neon Noir's on-surface at .35).
    readonly property color pipEmpty: root.kind === "neon" ? root._alpha(Appearance.m3colors.m3onSurface, 0.35) : Appearance.m3colors.m3secondary
    // The mark along the cut: HUD's tick in the accent, Neon Noir's edge in the second.
    readonly property color mark: root.kind === "neon" ? root.accent2 : root.accent
    readonly property real cut: 7
    // How much wider (and taller, vertical) a module's tag is than the module: the bar keeps its modules this much further apart (ModuleTag, BarContent).
    readonly property real tagPad: 14

    // The bar's module tags (ModuleTag), for the rig: [{ module, shown (its slot is), moduleVisible, tag }].
    property var _tags: []
    function track(tag: Item, alive: bool): void {
        const i = root._tags.indexOf(tag)
        if (alive && i < 0) root._tags.push(tag)
        else if (!alive && i >= 0) root._tags.splice(i, 1)
    }
    function tagReport(): var { return root._tags.map(t => t.report()) }

    function outline(w: real, h: real, inset: real): var { return Geo.outline(root.kind, w, h, root.cut, inset) }
    function markPath(w: real, h: real, inset: real): var { return Geo.mark(root.kind, w, h, root.cut, inset) }
    // The same shapes for a `kind` of the caller's (widget frames and art: DressedTag with its own kind and cut).
    function outlineOf(kind: string, w: real, h: real, cut: real, inset: real): var { return Geo.outline(kind, w, h, cut, inset) }
    function markOf(kind: string, w: real, h: real, cut: real, inset: real): var { return Geo.mark(kind, w, h, cut, inset) }
    // [[y, thickness]] rules across a tag (print), [] for the other kinds.
    function rulesOf(kind: string, h: real): var { return Geo.rules(kind, h) }
    // { w, h, rotation } of a pip, or null with no dressing.
    function pip(occupied: bool, vertical: bool): var { return Geo.pip(root.kind, occupied, vertical) }
}

// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (services/WorkspaceDiscService.qml), itself derived from
// zesis-shell's widgets/workspaceindicator/disc/WorkspaceDiscService.qml.
// Copyright (C) 2026 Squirrel Modeller (zesis-shell), https://github.com/zesis-shell/zesis
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common

// The workspace disc's settings (workspaceDisc.* in AnoShell's config, clamped here) and who else
// holds its corner. Upstream kept its own JSON file; here it is plain Config. Nothing in this file
// creates a window: the disc itself is modules/workspaceDisc, loaded by PanelGate only while
// workspaceDisc.enable is on.
Singleton {
    id: root

    readonly property var opts: Config.options?.workspaceDisc ?? ({})
    readonly property var corners: ["topLeft", "topRight", "bottomLeft", "bottomRight"]
    readonly property var skins: [
        { value: "cog", label: "Cog" },
        { value: "waterwheel", label: "Waterwheel" },
        { value: "gris", label: "Gris" }
    ]
    function clamp(v, lo, hi, dflt) { const n = Number(v); return Number.isFinite(n) ? Math.round(Math.max(lo, Math.min(hi, n))) : dflt }

    readonly property bool enabled: root.opts.enable ?? false
    readonly property string corner: root.corners.includes(root.opts.corner) ? root.opts.corner : "bottomRight"
    readonly property string skin: root.skins.some(s => s.value === root.opts.skin) ? root.opts.skin : "cog"
    readonly property bool expressive: root.opts.expressive ?? true
    readonly property int workSpaceAmount: root.clamp(root.opts.workSpaceAmount, 3, 10, 6)
    readonly property int minWorkSpaceAmount: root.clamp(root.opts.minWorkSpaceAmount, 1, 10, 1)
    readonly property int discRadius: root.clamp(root.opts.discRadius, 36, 96, 55)
    readonly property int peekOffset: root.clamp(root.opts.peekOffset, 6, 48, 20)
    readonly property bool autoHide: root.opts.visibility === "auto"
    readonly property int hideAfter: root.clamp(root.opts.hideAfter, 1, 120, 4)
    readonly property bool revealOnSwitch: root.opts.revealOnSwitch ?? true
    // Hidden when idle with no way back would strand it: with both reveals off the corner still wakes it.
    readonly property bool revealOnHover: (root.opts.revealOnHover ?? true) || !root.revealOnSwitch
    readonly property bool openOnSwitch: root.opts.openOnSwitch ?? false

    // Arrange mode (the rim resizes it): from Settings or `qs ipc call workspaceDisc arrange`.
    property bool arranging: false

    // Who holds a corner besides the disc: "" when it's free. Never two overlays in one corner:
    // the revolver and a hot corner with an action keep theirs, the disc steps aside.
    function takenBy(c) {
        // As PanelGate loads them (the family hosts them and their switch is on).
        if (PanelGate.enabled("anoRevolver") && (Config.options?.revolver?.corner ?? "bottomLeft") === c) return "the Corner Revolver"
        if (PanelGate.enabled("anoScreenCorners") && String(Config.options?.screenCorners?.actions?.[c] ?? "").length > 0) return "a hot corner"
        return ""
    }
    readonly property var freeCorners: root.corners.filter(c => !root.takenBy(c))
    readonly property string blocked: {
        const by = root.takenBy(root.corner)
        if (!by) return ""
        const here = `Its ${root.cornerLabel(root.corner).toLowerCase()} corner is used by ${by}`
        return root.freeCorners.length > 0 ? `${here}: the disc stays hidden until you pick a free corner.`
            : `${here}, and every other corner is taken too: clear a hot-corner action (set it to None on the Hot Corners card) or move the Corner Revolver to free one.`
    }
    // A disc that steps aside leaves arrange mode.
    onBlockedChanged: if (root.blocked) root.arranging = false
    function cornerLabel(c) { return ({ topLeft: "Top left", topRight: "Top right", bottomLeft: "Bottom left", bottomRight: "Bottom right" })[c] ?? c }

    // Moves it to a free corner (false: taken or unchanged, nothing written).
    function setCorner(c) {
        if (!root.corners.includes(c) || c === root.corner || root.takenBy(c)) return false
        Config.setNestedValue("workspaceDisc.corner", c)
        console.log("[workspaceDisc] corner saved (" + c + ")")
        return true
    }
    function setRadius(r) {
        const v = root.clamp(r, 36, 96, 55)
        if (v === root.discRadius) return
        Config.setNestedValue("workspaceDisc.discRadius", v)
        console.log("[workspaceDisc] radius saved (" + v + ")")
    }
}

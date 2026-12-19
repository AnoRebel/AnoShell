// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/WorkspaceDisc.qml and
// WorkspaceDiscWindow.qml), themselves derived from zesis-shell's widgets/workspaceindicator/disc/.
// Copyright (C) 2026 Squirrel Modeller (zesis-shell), https://github.com/zesis-shell/zesis
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * One screen's disc: a corner-anchored layer surface. It keeps to the area other layers leave (the
 * bar, the connected frame) and takes input only over the disc (and, while it is open, the corner it
 * hangs from, so the pointer can reach it without it closing). Nothing animates at rest.
 *
 * Moving and resizing need no bigger surface: a held button keeps the pointer with this surface
 * (Wayland's implicit grab) wherever it goes, so the drag reads positions past its edges. Pointer
 * positions are mapped to the screen from the corner and what the bar/frame reserve there.
 */
PanelWindow {
    id: win

    required property var modelData
    screen: win.modelData
    readonly property string screenName: win.modelData?.name ?? ""

    // ── Where ──
    readonly property string corner: WorkspaceDisc.corner
    readonly property bool onLeft: win.corner.endsWith("Left")
    readonly property bool onTop: win.corner.startsWith("top")
    readonly property real cornerAngle: ({ topLeft: 45, topRight: 135, bottomLeft: -45, bottomRight: 225 })[win.corner] ?? 225

    // ── Size: the radius, live while the rim is dragged ──
    readonly property int pad: 16
    property bool resizing: false
    property real liveRadius: 55
    readonly property real r: win.resizing ? win.liveRadius : WorkspaceDisc.discRadius
    readonly property bool arranging: WorkspaceDisc.arranging
    // While arranging it can grow to the largest size without the surface changing under the drag.
    readonly property real side: ((win.arranging || win.resizing ? 96 : win.r) + win.pad) * 2
    readonly property real peek: WorkspaceDisc.peekOffset
    readonly property real chamberSize: Math.round(win.r * 26 / 55)

    color: "transparent"
    exclusiveZone: 0 // ExclusionMode.Normal: placed clear of the bar and the frame
    WlrLayershell.namespace: "quickshell:workspaceDisc"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: win.onTop; bottom: !win.onTop; left: win.onLeft; right: !win.onLeft }
    implicitWidth: win.side
    implicitHeight: win.side

    // ── Workspaces on this screen ──
    readonly property var wsList: CompositorService.workspacesFor(win.screenName).filter(w => w.number > 0).sort((a, b) => a.number - b.number)
    readonly property int activeNumber: CompositorService.activeWorkspaceOn(win.screenName)
    readonly property var numbers: {
        if (!WorkspaceDisc.expressive) return Array.from({ length: WorkspaceDisc.workSpaceAmount }, (_, i) => i + 1)
        const ns = win.wsList.map(w => w.number)
        let next = (ns[ns.length - 1] ?? 0) + 1
        while (ns.length < WorkspaceDisc.minWorkSpaceAmount) ns.push(next++)
        return ns
    }
    readonly property int n: Math.max(1, win.numbers.length)
    readonly property int activeIndex: {
        const i = win.numbers.indexOf(win.activeNumber)
        return i >= 0 ? i : WorkspaceDisc.expressive ? 0 : Math.max(0, Math.min(win.n - 1, win.activeNumber - 1))
    }

    // ── State ──
    property bool hoverOpen: false
    property bool switchOpen: false
    property bool dragging: false
    property string target: win.corner
    property point dragPos: Qt.point(0, 0)
    property bool popupHovered: false
    property int hoveredIndex: -1
    readonly property bool expanded: win.arranging || grip.pressed || win.dragging || win.hoverOpen || win.switchOpen
    property bool awake: true
    // A sidebar open on the disc's edge covers its corner (both are top-layer surfaces, so the disc
    // could sit above it and take its clicks): the disc steps aside, input and all, while it's shown.
    readonly property string edgeName: win.onLeft ? "left" : "right"
    readonly property bool underSidebar: (GlobalStates.sidebarLeftOpen && (Config.options?.sidebar?.leftSide ?? "left") === win.edgeName)
        || (GlobalStates.sidebarRightOpen && (Config.options?.sidebar?.rightSide ?? "right") === win.edgeName)
    readonly property bool tucked: win.underSidebar || (WorkspaceDisc.autoHide && !win.awake && !win.expanded)
    readonly property int revealSize: 26
    readonly property bool settled: !moveAnim.running && !fadeAnim.running && !spin.running

    function wake() {
        win.awake = true
        if (WorkspaceDisc.autoHide) idleTimer.restart()
    }
    Connections {
        target: WorkspaceDisc
        function onAutoHideChanged() { win.wake() }
    }
    onActiveNumberChanged: {
        if (WorkspaceDisc.autoHide && WorkspaceDisc.revealOnSwitch) win.wake()
        if (WorkspaceDisc.openOnSwitch && (!WorkspaceDisc.autoHide || WorkspaceDisc.revealOnSwitch)) {
            win.switchOpen = true
            switchTimer.restart()
        }
    }
    Component.onCompleted: win.wake()
    // One-shot timers only: nothing ticks at rest.
    Timer {
        id: idleTimer
        interval: WorkspaceDisc.hideAfter * 1000
        onTriggered: { if (grip.containsMouse || win.expanded || win.popupHovered) idleTimer.restart(); else win.awake = false }
    }
    Timer { id: switchTimer; interval: 1400; onTriggered: win.switchOpen = false }
    Timer {
        id: collapseTimer
        interval: 350
        onTriggered: {
            if (grip.containsMouse || win.popupHovered) return
            win.hoverOpen = false
            win.hoveredIndex = -1
            if (WorkspaceDisc.autoHide) idleTimer.restart()
        }
    }
    // Between chambers the last one's windows stay a moment, so the pointer can reach them.
    Timer { id: lingerTimer; interval: 400; onTriggered: if (!win.popupHovered) win.hoveredIndex = -1 }
    onPopupHoveredChanged: if (!win.popupHovered) collapseTimer.restart()
    // The ring turned under a still pointer: another chamber is under it now.
    onSettledChanged: if (win.settled && grip.containsMouse && !grip.pressed) win.hoveredIndex = win.chamberAt(grip.hoverPos.x, grip.hoverPos.y)

    // ── Geometry, from the corner ──
    // The centre's distance from the corner along each axis. Closed, `peek` px of the disc show
    // out of the corner along the diagonal (the centre sits r − peek beyond it).
    readonly property real centreDist: win.tucked ? -win.r - 2 : win.expanded ? win.r + win.pad : (win.peek - win.r) / Math.SQRT2
    function fromCorner(d, alongX) { return (alongX ? !win.onLeft : !win.onTop) ? (alongX ? win.width : win.height) - d : d }
    // Where the window sits on the screen: in its corner, inside what the bar/frame reserve.
    function origin() { return PanelRegistry.windowOrigin(win) }
    function toScreen(x, y) { const o = win.origin(); return Qt.point(o.x + x, o.y + y) }
    function cornerDist(x, y) { return Math.hypot(x - win.fromCorner(0, true), y - win.fromCorner(0, false)) }
    function centre() { return Qt.point(disc.x + win.r, disc.y + win.r) }
    function chamberAt(x, y) {
        for (let i = 0; i < chambers.count; i++) {
            const c = chambers.itemAt(i)
            if (!c) continue
            const p = c.mapToItem(grip, c.width / 2, c.height / 2)
            if (Math.hypot(x - p.x, y - p.y) <= c.width / 2 + 2) return i
        }
        return -1
    }

    // ── Input: the disc only (open: and the corner it hangs from) ──
    mask: win.tucked ? (WorkspaceDisc.revealOnHover && !win.underSidebar ? revealMask : noMask) : discMask
    Region { id: noMask }
    Region {
        id: revealMask
        x: win.onLeft ? 0 : win.width - win.revealSize
        y: win.onTop ? 0 : win.height - win.revealSize
        width: win.revealSize; height: win.revealSize
    }
    Region {
        id: discMask
        shape: RegionShape.Ellipse
        x: disc.x; y: disc.y; width: disc.width; height: disc.height
        Region {
            intersection: Intersection.Combine
            readonly property real s: win.expanded ? Math.max(0, win.centreDist) : 0
            x: win.onLeft ? 0 : win.width - s
            y: win.onTop ? 0 : win.height - s
            width: s; height: s
        }
    }

    // ── The disc ──
    Item {
        id: disc
        width: 2 * win.r; height: 2 * win.r
        // Corner-relative, so the surface growing for arrange mode doesn't move it.
        property real dist: win.centreDist
        x: win.fromCorner(disc.dist, true) - win.r
        y: win.fromCorner(disc.dist, false) - win.r
        opacity: win.tucked ? 0 : 1
        Behavior on dist {
            enabled: !win.resizing
            NumberAnimation {
                id: moveAnim
                duration: AnimationConfig.scaledDuration(420)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
        }
        Behavior on opacity { NumberAnimation { id: fadeAnim; duration: AnimationConfig.scaledDuration(300) } }

        // The active workspace's chamber faces the corner's way into the screen.
        rotation: win.cornerAngle + win.activeIndex * 360 / win.n
        Behavior on rotation {
            enabled: !AnimationConfig.reducedMotion
            RotationAnimation {
                id: spin
                direction: RotationAnimation.Shortest
                duration: AnimationConfig.scaledDuration(520)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
        }

        Loader {
            id: skin
            anchors.fill: parent
            source: Qt.resolvedUrl(`skins/${({ cog: "Cog", waterwheel: "Waterwheel", gris: "Gris" })[WorkspaceDisc.skin] ?? "Cog"}.qml`)
            onLoaded: {
                skin.item.discRadius = Qt.binding(() => Math.round(win.r))
                skin.item.effectiveN = Qt.binding(() => win.n)
            }
        }

        Repeater {
            id: chambers
            model: win.n
            Item {
                id: ch
                required property int index
                readonly property int number: win.numbers[ch.index] ?? ch.index + 1
                readonly property var info: win.wsList.find(w => w.number === ch.number) ?? null
                readonly property bool isActive: ch.index === win.activeIndex
                readonly property bool hasWindows: !!ch.info?.occupied
                readonly property real angle: ch.index * 2 * Math.PI / win.n
                readonly property real orbit: skin.item?.orbitRadius ?? win.r * 30 / 55
                // A fixed count can name workspaces that don't exist yet.
                opacity: ch.info || ch.isActive ? 1 : 0.45
                width: win.chamberSize; height: win.chamberSize
                x: win.r + Math.cos(ch.angle) * ch.orbit - width / 2
                y: win.r - Math.sin(ch.angle) * ch.orbit - height / 2

                Loader {
                    anchors.fill: parent
                    rotation: (skin.item?.counterRotateChambers ?? true) ? -disc.rotation : 0
                    sourceComponent: skin.item?.chamberDelegate ?? null
                    onLoaded: {
                        item.isActive = Qt.binding(() => ch.isActive)
                        item.hasWindows = Qt.binding(() => ch.hasWindows)
                        if ("chamberAngle" in item) item.chamberAngle = Qt.binding(() => ch.index * 360 / win.n)
                    }
                }
                StyledText {
                    anchors.centerIn: parent
                    text: ch.number
                    rotation: -disc.rotation
                    font.pixelSize: Math.max(9, Math.round(win.chamberSize * 0.45))
                    font.weight: ch.isActive ? Font.Bold : Font.Normal
                    color: ch.isActive ? (skin.item?.activeNumberColor ?? Appearance.colors.colOnPrimary) : Appearance.colors.colOnLayer1
                }
            }
        }
    }

    // ── Arrange mode: the rim and its handle (out of the corner, along the diagonal) ──
    readonly property point rimDir: Qt.point(win.onLeft ? Math.SQRT1_2 : -Math.SQRT1_2, win.onTop ? Math.SQRT1_2 : -Math.SQRT1_2)
    Rectangle {
        visible: win.arranging
        x: disc.x - 3; y: disc.y - 3
        width: disc.width + 6; height: width; radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Qt.alpha(Appearance.colors.colPrimary, win.resizing ? 0.9 : 0.55)
    }
    Rectangle {
        id: knob
        visible: win.arranging
        width: 14; height: 14; radius: 7
        x: disc.x + win.r + win.rimDir.x * (win.r - 4) - 7
        y: disc.y + win.r + win.rimDir.y * (win.r - 4) - 7
        color: Appearance.colors.colPrimary
        border.width: 2
        border.color: Appearance.colors.colOnPrimary
    }

    // ── Pointer: hover, click, drag to a corner, rim resize; right-click toggles arrange mode ──
    MouseArea {
        id: grip
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: win.dragging ? Qt.ClosedHandCursor : win.hoveredIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        property point pressPos: Qt.point(0, 0)
        property point hoverPos: Qt.point(0, 0)
        property int pressedChamber: -1
        property string mode: ""
        property real r0: 0
        property real d0: 0

        onContainsMouseChanged: {
            if (grip.containsMouse) {
                collapseTimer.stop()
                win.hoverOpen = true
                win.wake()
            } else if (!grip.pressed) collapseTimer.restart()
        }
        onPressed: m => {
            if (m.button === Qt.RightButton) { WorkspaceDisc.arranging = !WorkspaceDisc.arranging; return }
            grip.pressPos = Qt.point(m.x, m.y)
            // Only once it is open does a click pick a chamber (the sliver just opens it).
            grip.pressedChamber = win.hoverOpen || win.arranging || win.switchOpen ? win.chamberAt(m.x, m.y) : -1
            const c = win.centre(), dc = Math.hypot(m.x - c.x, m.y - c.y)
            if (win.arranging && dc > win.r - 14 && dc < win.r + 8) {
                grip.mode = "resize"
                grip.r0 = win.r
                grip.d0 = win.cornerDist(m.x, m.y)
                win.liveRadius = win.r
                win.resizing = true
            } else grip.mode = "press"
        }
        onPositionChanged: m => {
            grip.hoverPos = Qt.point(m.x, m.y)
            if (!grip.pressed) {
                const i = win.expanded ? win.chamberAt(m.x, m.y) : -1
                if (i >= 0) { lingerTimer.stop(); win.hoveredIndex = i }
                else if (win.hoveredIndex >= 0 && !lingerTimer.running) lingerTimer.restart()
                return
            }
            if (grip.mode === "resize") {
                // The rim's far point moves (1 + √2) px from the corner per px of radius.
                win.liveRadius = WorkspaceDisc.clamp(grip.r0 + (win.cornerDist(m.x, m.y) - grip.d0) / (1 + Math.SQRT2), 36, 96, 55)
            } else if (grip.mode === "press") {
                if (!win.dragging && Math.hypot(m.x - grip.pressPos.x, m.y - grip.pressPos.y) < 6) return
                win.hoveredIndex = -1
                win.dragging = true
                const s = win.toScreen(m.x, m.y), sw = win.modelData?.width ?? 0, sh = win.modelData?.height ?? 0
                win.dragPos = s
                win.target = (s.y < sh / 2 ? "top" : "bottom") + (s.x < sw / 2 ? "Left" : "Right")
            }
        }
        onReleased: m => {
            if (m.button === Qt.RightButton) return
            if (grip.mode === "resize") {
                WorkspaceDisc.setRadius(win.liveRadius)
                win.resizing = false
            } else if (win.dragging) {
                WorkspaceDisc.setCorner(win.target) // a taken corner: refused, it stays
                win.dragging = false
            } else if (grip.pressedChamber >= 0) {
                CompositorService.focusWorkspace(win.numbers[grip.pressedChamber], win.screenName)
            }
            grip.mode = ""
            if (!grip.containsMouse) collapseTimer.restart()
        }
        onCanceled: {
            win.resizing = false
            win.dragging = false
            grip.mode = ""
        }
    }

    // ── An occupied chamber's windows: beside the disc, into the screen, never over it ──
    Item { id: discBox; x: disc.x; y: disc.y; width: disc.width; height: disc.height }
    Loader {
        id: popupLoader
        readonly property Item anchorItem: win.hoveredIndex >= 0 ? chambers.itemAt(win.hoveredIndex) : null
        readonly property bool wanted: !!popupLoader.anchorItem && popupLoader.anchorItem.hasWindows && win.expanded && !win.dragging && !win.resizing && !spin.running
        property int _ws: 0
        onAnchorItemChanged: if (anchorItem) _ws = anchorItem.number
        // Kept a second after the hover ends, empty, so its previews are gone before its window is.
        active: wanted || popupLinger.running
        onWantedChanged: if (!wanted && item) popupLinger.restart(); else if (wanted) popupLinger.stop()
        Timer { id: popupLinger; interval: 1000 }
        sourceComponent: DiscWindowsPopup {
            anchor.item: discBox
            shown: popupLoader.wanted
            workspace: popupLoader._ws
            output: win.screenName
            corner: win.corner
            HoverHandler { onHoveredChanged: win.popupHovered = hovered }
        }
        onActiveChanged: if (!popupLoader.active) win.popupHovered = false
    }

    // For `qs ipc call workspaceDisc layout`: screen coordinates.
    function snapshot() {
        const o = win.origin(), c = win.centre(), pt = p => [o.x + p.x, o.y + p.y]
        const norm = a => ((Math.round(a) % 360) + 360) % 360
        const act = chambers.itemAt(win.activeIndex)
        const ap = act ? act.mapToItem(grip, act.width / 2, act.height / 2) : c
        const m = win.tucked ? (WorkspaceDisc.revealOnHover && !win.underSidebar ? [revealMask.x, revealMask.y, revealMask.width, revealMask.height] : [0, 0, 0, 0])
            : [disc.x, disc.y, disc.width, disc.height]
        const ps = popupLoader.item
        return {
            screen: win.screenName, corner: win.corner, expanded: win.expanded, tucked: win.tucked, underSidebar: win.underSidebar, arranging: win.arranging,
            settled: win.settled, radius: Math.round(win.r), n: win.n, numbers: win.numbers, active: win.activeNumber,
            activeIndex: win.activeIndex, cornerAngle: norm(win.cornerAngle), faceAngle: norm(Math.atan2(ap.y - c.y, ap.x - c.x) * 180 / Math.PI),
            window: [o.x, o.y, win.width, win.height], center: pt(c),
            chambers: Array.from({ length: chambers.count }, (_, i) => { const it = chambers.itemAt(i); return it ? pt(it.mapToItem(grip, it.width / 2, it.height / 2)) : null }),
            occupied: Array.from({ length: chambers.count }, (_, i) => !!chambers.itemAt(i)?.hasWindows),
            mask: [o.x + m[0], o.y + m[1], m[2], m[3]],
            hover: grip.containsMouse ? pt(grip.hoverPos) : null, hovered: win.hoveredIndex,
            popup: ps ? { shown: ps.visible, workspace: ps.workspace, titles: ps.titles } : null,
            dragging: win.dragging, target: win.target,
            rimHandle: pt(Qt.point(c.x + win.rimDir.x * (win.r - 4), c.y + win.rimDir.y * (win.r - 4)))
        }
    }
}

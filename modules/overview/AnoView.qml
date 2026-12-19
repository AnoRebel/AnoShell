import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import Qt5Compat.GraphicalEffects
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.layouts
import qs.modules.overview
import "."
/**
 * AnoView — Compositor-agnostic window overview with 10 selectable layouts.
 * Compositor-agnostic: windows come from CompositorService.windows (leased while open).
 * Supports text filtering, keyboard navigation, random layout mode.
 */
Scope {
    id: anoView

    // Window captures go the moment it closes, so their textures are freed
    // during the closing fade, before the window is hidden (hiding a layer
    // window destroys it, and quickshell 0.3.2 on Qt 6.12.1 crashes destroying
    // one that still holds screencopy textures). The tiles show app icons for
    // that fade.
    readonly property bool capturesOn: GlobalStates.overviewOpen

    Variants {
        model: Quickshell.screens

        LazyLoader {
            id: viewLoader
            required property var modelData
            // Built in the background (incubated) and shown once ready: building
            // it synchronously on the keypress stalled its opening ~200 ms. Kept
            // for 90 s after closing (WarmKeeper), so a reopen skips the build
            // (rebuilding on every open dropped frames as it appeared).
            // Never torn down while window captures still live in it: quickshell
            // 0.3.2 (built against Qt 6.12.0, run on 6.12.1) crashes destroying a
            // window that holds screencopy textures.
            activeAsync: keeper.warm || anoView.capturesOn
            property WarmKeeper keeper: WarmKeeper { wanted: GlobalStates.overviewOpen }

            component: PanelWindow {
                id: root
                screen: viewLoader.modelData

                // Layout config
                property string layoutAlgorithm: Config.options?.overview?.layout ?? "smartgrid"
                property string lastLayoutAlgorithm: ""
                property bool animateWindows: false
                property var lastPositions: ({})

                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"
                // Stays mapped (empty, click-through) while it's built: hiding a
                // layer window destroys it, and quickshell 0.3.2 on Qt 6.12.1
                // crashed destroying one that had held window captures. Torn down
                // only by the WarmKeeper, long after the captures are gone.
                visible: true
                mask: Region { item: GlobalStates.overviewOpen ? dim : null }
                // Drawn only while open or fading out (the window itself stays mapped).
                readonly property bool _shown: GlobalStates.overviewOpen || dim.opacity > 0.01

                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.exclusiveZone: -1
                WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? 1 : 0
                WlrLayershell.namespace: "quickshell:anoview"

                // Dim background
                Rectangle {
                    id: dim
                    anchors.fill: parent
                    color: "#88000000"
                    opacity: GlobalStates.overviewOpen ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(200) } }
                }

                // Focused window key for Hero/Spiral/Satellite layouts
                function getActiveAddress() {
                    return CompositorService.windows.find(w => w.focused)?.key ?? ""
                }

                function toggleView() {
                    if (GlobalStates.overviewOpen) {
                        // Closing
                        GlobalStates.overviewOpen = false
                        root.animateWindows = false
                        root.lastPositions = {}
                    } else {
                        GlobalStates.overviewOpen = true
                    }
                }
                // The layout for this opening (Settings → AnoView layout; "random" picks a new one each
                // time). Picked on every open, however it was opened (Super+Tab goes through IPC).
                function pickLayout() {
                    if (root.layoutAlgorithm === 'random') {
                        var layouts = LayoutsManager.layoutNames.filter(l => l !== root.lastLayoutAlgorithm && l !== 'random')
                        root.lastLayoutAlgorithm = layouts[Math.floor(Math.random() * layouts.length)]
                    } else {
                        root.lastLayoutAlgorithm = root.layoutAlgorithm
                    }
                }
                onLayoutAlgorithmChanged: if (GlobalStates.overviewOpen) root.pickLayout()

                function refreshThumbs() {
                    if (!GlobalStates.overviewOpen) return
                    for (var i = 0; i < winRepeater.count; ++i) {
                        var it = winRepeater.itemAt(i)
                        if (it?.visible && it.refreshThumb) it.refreshThumb()
                    }
                }

                // Thumbnails capture once as they appear (WindowThumbnail), then
                // refresh once a second; not while the view is opening (a capture
                // landing mid-animation dropped frames, 8 a second did constantly).
                property bool settled: false
                Timer { running: GlobalStates.overviewOpen && !root.settled; interval: 400; onTriggered: root.settled = true }
                onSettledChanged: if (settled) root.refreshThumbs()   // a kept view shows fresh previews at once
                Connections {
                    target: GlobalStates
                    function onOverviewOpenChanged() {
                        if (!GlobalStates.overviewOpen) { root.settled = false; return }
                        root.pickLayout()
                        // A kept view opens like a new one: no selection, empty search.
                        exposeArea.currentIndex = -1
                        searchBox.reset()
                    }
                }
                Timer {
                    interval: 1000; repeat: true
                    running: GlobalStates.overviewOpen && root.settled
                    onTriggered: root.refreshThumbs()
                }

                // Window tracking is leased while this overview window exists
                // (built on open, released 90 s after closing).
                Component.onCompleted: { root.pickLayout(); CompositorService.acquireWindows("overview"); contentItem.visible = Qt.binding(() => root._shown) }
                Component.onDestruction: CompositorService.releaseWindows("overview")

                function activateWindow(win) {
                    GlobalStates.overviewOpen = false
                    root.animateWindows = false
                    root.lastPositions = {}
                    // After the overview gives the keyboard back: Hyprland refuses
                    // to focus a window while a layer holds it exclusively.
                    focusLater.win = win
                    focusLater.restart()
                }
                Timer {
                    id: focusLater
                    property var win: null
                    interval: 80
                    onTriggered: { CompositorService.focusWindow(win); win = null }
                }

                function closeWindow(win) { CompositorService.closeWindow(win) }

                // Every window matching the search, grouped by workspace.
                function buildWindowList(query) {
                    const q = (query || "").toLowerCase()
                    return CompositorService.windows
                        .filter(w => q.length === 0 || w.title.toLowerCase().includes(q) || w.appId.toLowerCase().includes(q))
                        .map(w => ({ win: w, width: w.width || 800, height: w.height || 600, address: w.key, workspaceId: w.workspace }))
                        .sort((a, b) => a.workspaceId - b.workspaceId)
                }

                // Main UI
                FocusScope {
                    anchors.fill: parent; focus: true

                    Keys.onPressed: event => {
                        if (!GlobalStates.overviewOpen) return
                        if (event.key === Qt.Key_Escape) { root.toggleView(); event.accepted = true; return }
                        const total = winRepeater.count; if (total <= 0) return

                        function moveH(delta) {
                            for (var s = 1; s <= total; ++s) {
                                var c = (exposeArea.currentIndex + delta * s + total) % total
                                var it = winRepeater.itemAt(c); if (it?.visible) { exposeArea.currentIndex = c; return }
                            }
                        }
                        function moveV(dir) {
                            var cur = winRepeater.itemAt(exposeArea.currentIndex)
                            if (!cur?.visible) { moveH(dir > 0 ? 1 : -1); return }
                            var cx = cur.x + cur.width / 2, cy = cur.y + cur.height / 2
                            var bestIdx = -1, bestDy = 99999999, bestDx = 99999999
                            for (var i = 0; i < total; ++i) {
                                var it = winRepeater.itemAt(i)
                                if (!it?.visible || i === exposeArea.currentIndex) continue
                                var dy = (it.y + it.height / 2) - cy
                                if (dir > 0 && dy <= 0) continue; if (dir < 0 && dy >= 0) continue
                                var absDy = Math.abs(dy), absDx = Math.abs((it.x + it.width / 2) - cx)
                                if (absDy < bestDy || (absDy === bestDy && absDx < bestDx)) { bestDy = absDy; bestDx = absDx; bestIdx = i }
                            }
                            if (bestIdx >= 0) exposeArea.currentIndex = bestIdx
                        }

                        if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) { moveH(1); event.accepted = true }
                        else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) { moveH(-1); event.accepted = true }
                        else if (event.key === Qt.Key_Down) { moveV(1); event.accepted = true }
                        else if (event.key === Qt.Key_Up) { moveV(-1); event.accepted = true }
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            var item = winRepeater.itemAt(exposeArea.currentIndex)
                            if (item) { root.activateWindow(item.hWin, item.clientInfo); event.accepted = true }
                        }
                    }

                    MouseArea { anchors.fill: parent; hoverEnabled: false; z: -1; onClicked: root.toggleView() }

                    Item {
                        anchors.fill: parent; anchors.margins: 32

                        Column {
                            id: layoutRoot
                            anchors.fill: parent; anchors.margins: 48; spacing: 20

                            Item {
                                id: exposeArea
                                width: layoutRoot.width
                                height: layoutRoot.height - searchBox.implicitHeight - layoutRoot.spacing
                                property int currentIndex: 0
                                property string searchText: ""
                                onSearchTextChanged: currentIndex = (windowLayoutModel.count > 0) ? 0 : -1

                                ScriptModel {
                                    id: windowLayoutModel
                                    property int areaW: exposeArea.width
                                    property int areaH: exposeArea.height
                                    property string query: exposeArea.searchText
                                    property string algo: root.lastLayoutAlgorithm
                                    // Depend on toplevel changes
                                    property var _dep: CompositorService.windows

                                    values: {
                                        if (areaW <= 0 || areaH <= 0) return []
                                        var wl = root.buildWindowList(query)
                                        return LayoutsManager.doLayout(algo, wl, areaW, areaH, root.getActiveAddress())
                                    }
                                }

                                Repeater {
                                    id: winRepeater
                                    model: windowLayoutModel

                                    delegate: WindowThumbnail {
                                        hWin: modelData?.win
                                        capture: anoView.capturesOn
                                        wHandle: hWin?.toplevel ?? null
                                        winKey: String(modelData?.address ?? modelData?.win?.address ?? index)
                                        thumbW: modelData?.width ?? 0
                                        thumbH: modelData?.height ?? 0
                                        clientInfo: ({})
                                        targetX: modelData?.x ?? 0
                                        targetY: modelData?.y ?? 0
                                        targetZ: (visible && exposeArea.currentIndex === index) ? 1000 : (modelData?.zIndex || 0)
                                        targetRotation: modelData?.rotation || 0
                                        hovered: visible && (exposeArea.currentIndex === index)
                                        animateWindows: root.animateWindows
                                        lastPositions: root.lastPositions
                                        order: index

                                        onActivated: root.activateWindow(hWin)
                                        onClosed: root.closeWindow(hWin)
                                    }
                                }
                            }

                            SearchBox {
                                id: searchBox
                                onTextChanged: text => { root.animateWindows = true; exposeArea.searchText = text }
                            }
                        }
                    }
                }
            }
        }
    }

    // IPC
    IpcHandler {
        target: "anoview"
        // Quickshell's IPC needs every declared argument, so the plain calls
        // take none (a `toggle(layout)` made `anoview toggle` — every Super+Tab
        // bind — fail with "too few arguments").
        function toggle(): void { GlobalStates.overviewOpen = !GlobalStates.overviewOpen }
        function open(): void { GlobalStates.overviewOpen = true }
        /// Open with a layout (saved as overview.layout).
        function openLayout(layout: string): void {
            if (layout) Config.setNestedValue("overview.layout", layout)
            GlobalStates.overviewOpen = true
        }
        function close(): void { GlobalStates.overviewOpen = false }
    }

    // Also respond to the generic overviewWorkspacesToggle IPC from companion configs
    IpcHandler {
        target: "overviewWorkspacesToggle"
        function invoke(): void { GlobalStates.overviewOpen = !GlobalStates.overviewOpen }
    }

    // GlobalShortcuts (Hyprland only)
    Loader {
        active: CompositorService.compositor === "hyprland"
        sourceComponent: Item {
            GlobalShortcut { name: "overviewToggle"; description: "Toggle AnoView"; onPressed: GlobalStates.overviewOpen = !GlobalStates.overviewOpen }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.layouts
/**
 * Task View — separate from AnoView overview.
 * Shows only windows on the CURRENT workspace, using the configured
 * task view layout. Triggered by different keybind/IPC than overview.
 * Below them, the workspaces in use as small previews, for switching.
 * Keys: Tab goes through your recent windows, on every workspace shown (one that
 * is elsewhere lights up in its workspace's preview); arrows (or hjkl) choose,
 * Down from the last row reaches the workspaces, Enter opens, 1-9 go to a workspace, Delete closes a window, Esc.
 */
Scope {
    id: root

    readonly property string layoutAlgorithm: Config.options?.taskView?.layout ?? "hero"

    // Follows the focus from the start, not from the first time a switcher asks.
    Component.onCompleted: WindowMru.ordered

    IpcHandler {
        target: "taskView"
        function toggle(): void { GlobalStates.taskViewOpen = !GlobalStates.taskViewOpen }
        function open(): void { GlobalStates.taskViewOpen = true }
        function close(): void { GlobalStates.taskViewOpen = false }
    }

    // After the view gives the keyboard back: Hyprland refuses to focus a
    // window while a layer holds it exclusively.
    function focusSoon(win) { focusLater.win = win; focusLater.restart() }
    Timer {
        id: focusLater
        property var win: null
        interval: 80
        onTriggered: { CompositorService.focusWindow(win); win = null }
    }

    CaptureLinger { id: linger; want: GlobalStates.taskViewOpen }

    Variants {
        model: Quickshell.screens

        LazyLoader {
            id: tvLoader
            required property var modelData
            active: linger.alive

            component: PanelWindow {
                id: tvRoot
                screen: tvLoader.modelData
                // Mapped, empty and click-through for a second after closing (CaptureLinger).
                visible: true
                mask: GlobalStates.taskViewOpen ? null : tvNoInput
                Region { id: tvNoInput }
                color: "transparent"
                anchors { top: true; bottom: true; left: true; right: true }
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.exclusiveZone: -1
                // The keyboard goes to the screen you're on, not to every screen's view.
                readonly property bool hasKeys: GlobalStates.taskViewOpen
                    && (!CompositorService.focusedMonitorName || CompositorService.focusedMonitorName === (tvRoot.screen?.name ?? ""))
                WlrLayershell.keyboardFocus: hasKeys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                WlrLayershell.namespace: "quickshell:taskview"

                // Window tracking is leased while this window exists (created on open).
                Component.onCompleted: { CompositorService.acquireWindows("taskView"); contentItem.visible = Qt.binding(() => linger.drawn) }
                Component.onDestruction: CompositorService.releaseWindows("taskView")

                property var lastPositions: ({})
                property bool animateWindows: false

                // Windows on this screen's visible workspace (model windows from
                // CompositorService; `win` carries the toplevel for previews).
                function getActiveAddress() {
                    return CompositorService.windows.find(w => w.focused)?.key ?? ""
                }

                function buildWindowList() {
                    return CompositorService.windowsOnOutput(tvRoot.screen?.name ?? "").map(w => ({
                        win: w, width: w.width || 800, height: w.height || 600, address: w.key
                    }))
                }

                function getCurrentWorkspaceId() {
                    const name = tvRoot.screen?.name ?? ""
                    return CompositorService.workspaces.find(w => w.active && (!name || w.output === name))?.number ?? -1
                }

                function activateWindow(win) {
                    GlobalStates.taskViewOpen = false
                    root.focusSoon(win)
                }

                // Dim backdrop
                Rectangle {
                    anchors.fill: parent; color: "#88000000"
                    opacity: GlobalStates.taskViewOpen ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(200) } }
                }

                MouseArea { anchors.fill: parent; z: -1; onClicked: GlobalStates.taskViewOpen = false }

                // ── Keyboard ────────────────────────────────────────────
                property string selKey: ""  // the chosen window ("" = the focused one)
                property int selWs: -1      // or the chosen workspace card
                readonly property var cards: taskLayoutModel.values
                // The chosen window when it is on another workspace.
                readonly property var selElse: tvRoot.selKey && !tvRoot.cards.some(c => c.win?.key === tvRoot.selKey)
                    ? CompositorService.windows.find(w => w.key === tvRoot.selKey) ?? null : null
                readonly property var selCard: {
                    if (tvRoot.selWs >= 0) return null
                    if (tvRoot.selElse) return null
                    const by = k => k ? tvRoot.cards.find(c => c.win?.key === k) : null
                    return by(tvRoot.selKey) ?? by(tvRoot.getActiveAddress()) ?? tvRoot.cards[0] ?? null
                }
                Connections {
                    target: GlobalStates
                    function onTaskViewOpenChanged() { tvRoot.selKey = ""; tvRoot.selWs = -1 }
                }
                function goTo(ws) {
                    tvRoot.selKey = ""; tvRoot.selWs = -1
                    CompositorService.focusWorkspace(ws, tvRoot.screen?.name)
                }
                // Most recent first, the one you're in at the front: a single Tab is the one before it.
                function recent() {
                    const here = workspaceStrip.shown.map(w => w.number)
                    const wins = CompositorService.windows.filter(w => here.includes(w.workspace) || tvRoot.cards.some(c => c.win?.key === w.key))
                    const place = w => { const i = WindowMru.ordered.indexOf(w.toplevel); return i < 0 ? 1e6 : i }
                    return wins.map((w, i) => [place(w), i, w]).sort((a, b) => a[0] - b[0] || a[1] - b[1]).map(x => x[2])
                }
                function step(d) {
                    const list = tvRoot.recent(), n = list.length
                    if (!n) return
                    const now = tvRoot.selElse?.key ?? tvRoot.selCard?.win?.key ?? ""
                    const i = list.findIndex(w => w.key === now)
                    tvRoot.selWs = -1
                    tvRoot.selKey = list[i < 0 ? 0 : (i + d + n) % n].key
                }
                // The nearest window that way; Down past the last goes to the workspaces.
                function move(dx, dy) {
                    const strip = workspaceStrip.shown.map(w => w.number)
                    if (tvRoot.selElse) { tvRoot.selWs = tvRoot.selElse.workspace; tvRoot.selKey = "" }
                    if (tvRoot.selWs >= 0) {
                        if (dy < 0 && tvRoot.cards.length) tvRoot.selWs = -1
                        else if (dx) tvRoot.selWs = strip[Math.max(0, Math.min(strip.length - 1, strip.indexOf(tvRoot.selWs) + dx))] ?? -1
                        return
                    }
                    const c = tvRoot.selCard
                    let best = null, bestD = Infinity
                    if (c) for (const o of tvRoot.cards) {
                        const ox = o.x + o.width / 2 - c.x - c.width / 2, oy = o.y + o.height / 2 - c.y - c.height / 2
                        const along = ox * dx + oy * dy, across = Math.abs(ox * dy) + Math.abs(oy * dx)
                        if (o === c || along < 8 || across > along * 3) continue
                        if (along + across * 2 < bestD) { best = o; bestD = along + across * 2 }
                    }
                    if (best) tvRoot.selKey = best.win?.key ?? ""
                    else if (dy > 0 && strip.length) tvRoot.selWs = strip.includes(tvRoot.getCurrentWorkspaceId()) ? tvRoot.getCurrentWorkspaceId() : strip[0]
                }
                Item {
                    id: keys
                    focus: true
                    // Hidden between uses (CaptureLinger), which drops the focus.
                    readonly property bool wanted: tvRoot.hasKeys && linger.drawn
                    onWantedChanged: if (wanted) Qt.callLater(keys.forceActiveFocus)
                    Component.onCompleted: if (wanted) Qt.callLater(keys.forceActiveFocus)
                    Keys.onPressed: event => {
                        event.accepted = true
                        switch (event.key) {
                        case Qt.Key_Escape: GlobalStates.taskViewOpen = false; break
                        case Qt.Key_Left: case Qt.Key_H: tvRoot.move(-1, 0); break
                        case Qt.Key_Right: case Qt.Key_L: tvRoot.move(1, 0); break
                        case Qt.Key_Up: case Qt.Key_K: tvRoot.move(0, -1); break
                        case Qt.Key_Down: case Qt.Key_J: tvRoot.move(0, 1); break
                        case Qt.Key_Tab: tvRoot.step(1); break
                        case Qt.Key_Backtab: tvRoot.step(-1); break
                        case Qt.Key_Delete: {
                            const w = tvRoot.selElse ?? tvRoot.selCard?.win
                            if (w) CompositorService.closeWindow(w)
                            break
                        }
                        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                            if (tvRoot.selWs >= 0) tvRoot.goTo(tvRoot.selWs)
                            else if (tvRoot.selElse) tvRoot.activateWindow(tvRoot.selElse)
                            else if (tvRoot.selCard?.win) tvRoot.activateWindow(tvRoot.selCard.win)
                            break
                        default:
                            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) tvRoot.goTo(event.key - Qt.Key_0)
                            else event.accepted = false
                        }
                    }
                }

                Item {
                    anchors { fill: parent; margins: 48 }

                    // Window layout area
                    Item {
                        id: windowArea
                        anchors { top: parent.top; left: parent.left; right: parent.right }
                        height: parent.height - workspaceStrip.height - 16

                        ScriptModel {
                            id: taskLayoutModel
                            property int areaW: windowArea.width
                            property int areaH: windowArea.height
                            property var _dep: CompositorService.windows
                            values: {
                                if (areaW <= 0 || areaH <= 0) return []
                                return LayoutsManager.doLayout(root.layoutAlgorithm, tvRoot.buildWindowList(), areaW, areaH, tvRoot.getActiveAddress())
                            }
                        }

                        Repeater {
                            model: taskLayoutModel
                            delegate: Item {
                                readonly property bool chosen: tvRoot.hasKeys ? !!tvRoot.selCard && tvRoot.selCard.win?.key === modelData.win?.key : tvItemMA.containsMouse
                                x: modelData.x; y: modelData.y
                                width: modelData.width; height: modelData.height

                                Rectangle {
                                    anchors.fill: parent; anchors.margins: -4
                                    radius: 16; color: "#44000000"; z: -1
                                }

                                Loader {
                                    anchors.fill: parent
                                    active: !!modelData.win?.toplevel && GlobalStates.taskViewOpen
                                    sourceComponent: ScreencopyView {
                                        id: tvThumb
                                        anchors.fill: parent
                                        captureSource: modelData.win?.toplevel ?? null
                                        // overview.liveThumbnails (the view only exists while open).
                                        live: {
                                            const m = Config.options?.overview?.liveThumbnails ?? "off"
                                            return m === "all" ? index < 12 : m === "hovered" && tvItemMA.containsMouse
                                        }
                                        paintCursor: false
                                        layer.enabled: true
                                        // Sized by id: the mask Rectangle has no parent, so parent.width was 0 (blank thumbnails).
                                        layer.effect: OpacityMask { maskSource: Rectangle { width: tvThumb.width; height: tvThumb.height; radius: 12 } }
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent; radius: 12; color: "transparent"
                                    border.width: parent.chosen ? 3 : 1
                                    border.color: parent.chosen ? Appearance?.colors.colPrimary ?? "#65558F" : "#44444444"
                                }

                                // Title badge
                                Rectangle {
                                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 8 }
                                    width: Math.min(titleText.implicitWidth + 16, parent.width * 0.8)
                                    height: titleText.implicitHeight + 8; radius: 10
                                    color: "#CC000000"
                                    StyledText { id: titleText; anchors.centerIn: parent; text: modelData.win?.title ?? ""; color: "white"; font.pixelSize: Appearance.font.pixelSize.smaller; elide: Text.ElideRight; width: parent.width - 12 }
                                }

                                MouseArea {
                                    id: tvItemMA; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                    // Moving the pointer moves the choice, so only one is lit.
                                    onPositionChanged: { tvRoot.selWs = -1; tvRoot.selKey = modelData.win?.key ?? "" }
                                    onClicked: event => {
                                        if (event.button === Qt.MiddleButton) {
                                            CompositorService.closeWindow(modelData.win)
                                        } else tvRoot.activateWindow(modelData.win)
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        anchors.centerIn: windowArea
                        visible: taskLayoutModel.values.length === 0
                        text: "No windows on this workspace"
                        font.pixelSize: Appearance.font.pixelSize.larger
                        color: "white"; opacity: 0.7
                    }

                    // The workspaces in use, each with its windows in
                    // miniature where they are on the screen; a click goes there.
                    Row {
                        id: workspaceStrip
                        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                        spacing: 10
                        readonly property var shown: CompositorService.workspacesFor(tvRoot.screen?.name ?? "").filter(w => w.occupied || w.active)
                        readonly property real sw: tvRoot.screen?.width ?? 1920
                        readonly property real sh: tvRoot.screen?.height ?? 1080
                        readonly property real cardW: Math.min(190, (parent.width - spacing * (shown.length - 1)) / Math.max(1, shown.length), 130 * sw / sh)
                        readonly property real cardH: cardW * sh / sw
                        Repeater {
                            model: ScriptModel { values: workspaceStrip.shown.map(w => w.number) }
                            delegate: Column {
                                id: wsCard
                                required property int modelData
                                readonly property bool here: tvRoot.getCurrentWorkspaceId() === modelData
                                readonly property bool chosen: tvRoot.hasKeys && (tvRoot.selWs === modelData || tvRoot.selElse?.workspace === modelData)
                                readonly property var wins: CompositorService.windows.filter(w => w.workspace === modelData
                                    && (!CompositorService.supports.perOutputWorkspaces || !w.output || w.output === tvRoot.screen?.name))
                                // Without the windows' places or pictures: their icons.
                                readonly property bool pictures: (CompositorService.supports.windowCapture ?? false) && (CompositorService.supports.windowGeometry ?? false)
                                spacing: 4
                                Rectangle {
                                    width: workspaceStrip.cardW; height: workspaceStrip.cardH
                                    radius: 10
                                    color: Appearance?.colors.colLayer0 ?? "#1C1B1F"
                                    Item {
                                        anchors { fill: parent; margins: 3 }
                                        clip: true
                                        Repeater {
                                            model: wsCard.pictures ? wsCard.wins : []
                                            delegate: Item {
                                                id: mini
                                                required property var modelData
                                                readonly property real k: parent.width / workspaceStrip.sw
                                                x: (modelData.x - (tvRoot.screen?.x ?? 0)) * k; y: (modelData.y - (tvRoot.screen?.y ?? 0)) * k
                                                width: modelData.width * k; height: modelData.height * k
                                                Rectangle { anchors.fill: parent; radius: 4; color: Appearance?.colors.colLayer1 ?? "#2B2930" }
                                                Loader {
                                                    anchors.fill: parent
                                                    active: !!mini.modelData.toplevel && GlobalStates.taskViewOpen
                                                    sourceComponent: ScreencopyView { captureSource: mini.modelData.toplevel; live: false; paintCursor: false }
                                                }
                                                Rectangle {
                                                    anchors.fill: parent; radius: 4; color: "transparent"
                                                    visible: tvRoot.hasKeys && tvRoot.selElse?.key === mini.modelData.key
                                                    border { width: 3; color: Appearance?.colors.colPrimary ?? "#65558F" }
                                                }
                                            }
                                        }
                                        Row {
                                            anchors.centerIn: parent
                                            visible: !wsCard.pictures
                                            spacing: 6
                                            Repeater {
                                                model: wsCard.pictures ? [] : wsCard.wins.slice(0, 4)
                                                IconImage { required property var modelData; implicitSize: 28; source: FileUtils.appIcon(modelData.appId) }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        anchors.fill: parent; radius: parent.radius; color: "transparent"
                                        border.width: wsCard.chosen ? 4 : wsCard.here || wsMA.containsMouse ? 2 : 1
                                        border.color: wsCard.chosen || wsCard.here || wsMA.containsMouse ? Appearance?.colors.colPrimary ?? "#65558F" : "#44ffffff"
                                    }
                                    MouseArea {
                                        id: wsMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: tvRoot.goTo(wsCard.modelData)
                                    }
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    readonly property var picked: tvRoot.hasKeys && tvRoot.selElse?.workspace === wsCard.modelData ? tvRoot.selElse : null
                                    width: Math.min(implicitWidth, workspaceStrip.cardW)
                                    elide: Text.ElideRight
                                    text: picked ? `${wsCard.modelData} · ${picked.title || picked.appId}` : `${wsCard.modelData}`
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: wsCard.here ? Font.DemiBold : Font.Normal
                                    color: "white"; opacity: wsCard.here ? 1 : 0.7
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

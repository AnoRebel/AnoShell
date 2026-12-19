import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Qt5Compat.GraphicalEffects
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * Alt-Tab window switcher with live thumbnails.
 * Supports MRU (most-recently-used) ordering, keyboard navigation (Tab/Shift+Tab),
 * window previews via ScreencopyView, configurable styles (list/grid/compact),
 * and search filtering. Compositor-agnostic.
 *
 * Inspired by inir AltSwitcher with simplification for ano.
 */
Scope {
    id: root

    // Config
    readonly property var opts: Config.options?.altSwitcher ?? ({})
    readonly property bool enableAnimation: opts.enableAnimation ?? true
    readonly property int animDurationMs: opts.animationDurationMs ?? 200
    readonly property bool useMRU: opts.useMostRecentFirst ?? true
    readonly property real backgroundOpacity: opts.backgroundOpacity ?? 0.85
    readonly property int scrimDim: opts.scrimDim ?? 0   // optional dim behind the switcher, off by default
    readonly property string panelAlignment: opts.panelAlignment ?? "center"
    readonly property bool compactStyle: opts.compactStyle ?? false
    readonly property int itemSize: compactStyle ? 48 : 72
    readonly property int panelWidth: compactStyle ? 400 : 500
    readonly property int maxVisible: opts.maxVisible ?? 12
    // fan (default): cards on an arc from the pill's edge; list: this panel;
    // fullscreen: the overview. Read at each opening, so a change applies to
    // the next one.
    readonly property string style: ["fan", "list", "fullscreen"].includes(opts.style) ? opts.style : "fan"
    // Opened with Alt+Tab (IPC next/prev): releasing Alt picks the window.
    property bool viaAlt: false

    // Workspace flip (fan style): going past the last window flips the deck to
    // workspace cards; going back past the first workspace flips back.
    property bool wsMode: false
    property int wsIndex: 0
    readonly property var workspaceList: CompositorService.workspaces
    onWsModeChanged: wsMode ? CompositorService.acquireWindows("altSwitcherFlip") : CompositorService.releaseWindows("altSwitcherFlip")

    // State
    property bool panelVisible: false
    property var windowSnapshot: []
    property int selectedIndex: 0
    property string searchText: ""

    readonly property var filteredWindows: {
        if (searchText.length === 0) return windowSnapshot
        const q = searchText.toLowerCase()
        return windowSnapshot.filter(w => {
            const title = (w.title ?? "").toLowerCase()
            const appId = (w.appId ?? "").toLowerCase()
            return title.includes(q) || appId.includes(q)
        })
    }

    function buildSnapshot() {
        // Shared most-recently-used order (focus history).
        const toplevels = useMRU ? WindowMru.ordered : ToplevelManager.toplevels.values
        let windows = toplevels.map(tl => ({
            toplevel: tl,
            title: tl.title ?? "",
            appId: tl.appId ?? "",
            activated: tl.activated,
        }))
        return windows.slice(0, maxVisible)
    }

    function show() {
        if (style === "fullscreen") { GlobalStates.overviewOpen = true; return }
        windowSnapshot = buildSnapshot()
        if (windowSnapshot.length === 0) return
        selectedIndex = Math.min(1, windowSnapshot.length - 1) // Start at second item (first is current)
        searchText = ""
        panelVisible = true
    }

    function _openViaAlt() {
        show()
        viaAlt = panelVisible
        // Alt already let go (quick tap): switch straight to the previous window.
        // Hyprland reports Alt down/up (_altTracked); elsewhere, a recent release.
        const released = _altTracked ? !_altDown : Date.now() - _altReleasedAt < 700
        if (viaAlt && released) activateSelected()
    }

    function hide() {
        panelVisible = false
        viaAlt = false
        wsMode = false
    }

    // Closes first, then switches once the switcher has let go of the
    // keyboard: Hyprland refuses to focus a window while a layer holds it.
    function activateSelected() {
        if (wsMode) {
            const ws = workspaceList[wsIndex]
            hide()
            if (ws) _later(() => CompositorService.focusWorkspace(ws.number, ws.output))
            return
        }
        const windows = filteredWindows
        const win = selectedIndex >= 0 && selectedIndex < windows.length ? windows[selectedIndex] : null
        hide()
        if (win?.toplevel) _later(() => CompositorService.focusWindow(win.toplevel))
    }
    property var _pending: null
    function _later(fn) { _pending = fn; focusLater.restart() }
    Timer { id: focusLater; interval: 80; onTriggered: { const f = root._pending; root._pending = null; if (f) f() } }

    // Tab wraps round the windows; only the arrow keys (flipToWs) go on past
    // the last window to the workspace cards.
    function cycleNext(flipToWs) {
        if (wsMode) { wsIndex = Math.min(wsIndex + 1, workspaceList.length - 1); return }
        const total = filteredWindows.length
        if (total <= 0) return
        if (flipToWs && style === "fan" && selectedIndex === total - 1 && workspaceList.length > 0) {
            wsIndex = Math.max(0, workspaceList.findIndex(w => w.focused))
            wsMode = true
            return
        }
        selectedIndex = (selectedIndex + 1) % total
    }

    function cyclePrev() {
        if (wsMode) {
            if (wsIndex <= 0) { wsMode = false; selectedIndex = Math.max(0, filteredWindows.length - 1) }
            else wsIndex--
            return
        }
        const total = filteredWindows.length
        if (total <= 0) return
        selectedIndex = (selectedIndex - 1 + total) % total
    }

    // IPC
    IpcHandler {
        target: "altSwitcher"
        // Not "show": `qs ipc call X show` is taken by the CLI (it lists the target).
        function open(): void { root.show() }
        function toggle(): void { if (root.panelVisible) root.hide(); else root.show() }
        function hide(): void { root.hide() }
        // Alt+Tab / Alt+Shift+Tab: open on the previous window, then cycle.
        function next(): void { if (!root.panelVisible) root._openViaAlt(); else root.cycleNext() }
        function prev(): void { if (!root.panelVisible) root._openViaAlt(); else root.cyclePrev() }
        function activate(): void { root.activateSelected() }
    }

    // Alt released (bundled hyprland.lua binds Alt_L release): pick the window
    // the Alt+Tab session selected. A quick tap can release Alt before the
    // opening IPC (a spawned process) arrives; that release is remembered.
    property real _altReleasedAt: 0
    property bool _altDown: false
    property bool _altTracked: false   // seen an Alt press: the compositor reports both edges
    function altPressed() { _altTracked = true; _altDown = true }
    function altReleased() {
        _altDown = false
        _altReleasedAt = Date.now()
        if (viaAlt && panelVisible) activateSelected()
    }
    Loader {
        active: CompositorService.compositor === "hyprland"
        sourceComponent: Item {
            // Sent by the bundled hyprland.lua key-event hook (Alt down / up).
            GlobalShortcut { name: "altDown"; description: "Alt pressed (Alt+Tab switcher)"; onPressed: root.altPressed() }
            GlobalShortcut { name: "altUp"; description: "Alt released: switch to the selected window"; onPressed: root.altReleased() }
        }
    }

    // Fan style.
    LazyLoader {
        active: root.style === "fan"
        AltSwitcherFan { switcher: root }
    }

    // The list stays mapped (empty, click-through) a second after closing, so its previews go first.
    CaptureLinger { id: listLinger; want: root.panelVisible && root.style === "list" }
    PanelWindow {
        id: switcherWindow
        visible: listLinger.alive
        mask: listLinger.want ? null : listNoInput
        Region { id: listNoInput }
        Component.onCompleted: contentItem.visible = Qt.binding(() => listLinger.drawn)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:altSwitcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.panelVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }

        // Keys can't attach to a window (only to Items): a focused Item that
        // fills it receives the window's keys.
        Item {
            anchors.fill: parent
            focus: true
            Keys.onReleased: event => { if (event.key === Qt.Key_Alt && root.viaAlt) { root.activateSelected(); event.accepted = true } }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) { root.hide(); event.accepted = true; return }
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.activateSelected(); event.accepted = true; return }
                if (event.key === Qt.Key_Tab) {
                    if (event.modifiers & Qt.ShiftModifier) root.cyclePrev()
                    else root.cycleNext()
                    event.accepted = true; return
                }
                if (event.key === Qt.Key_Up) { root.cyclePrev(); event.accepted = true; return }
                if (event.key === Qt.Key_Down) { root.cycleNext(); event.accepted = true; return }
                // Type to search
                if (event.text.length === 1 && event.text.match(/[a-zA-Z0-9 ]/)) {
                    root.searchText += event.text
                    root.selectedIndex = 0
                    event.accepted = true
                }
                if (event.key === Qt.Key_Backspace && root.searchText.length > 0) {
                    root.searchText = root.searchText.substring(0, root.searchText.length - 1)
                    root.selectedIndex = 0
                    event.accepted = true
                }
            }
        }

        // Scrim
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, root.scrimDim / 100)
            opacity: root.panelVisible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: root.animDurationMs } }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
        }

        // Switcher panel
        SurfaceMaterial {
            id: switcherPanel
            surface: "altSwitcher"
            anchors.centerIn: parent
            width: root.panelWidth
            height: Math.min(panelContent.implicitHeight + 32, switcherWindow.height * 0.7)
            radius: Appearance?.rounding.windowRounding ?? 20
            color: Qt.rgba((Appearance?.colors.colLayer0 ?? "#1C1B1F").r, (Appearance?.colors.colLayer0 ?? "#1C1B1F").g, (Appearance?.colors.colLayer0 ?? "#1C1B1F").b, root.backgroundOpacity)
            clip: true

            opacity: root.panelVisible ? 1 : 0
            scale: root.panelVisible ? 1 : 0.9
            Behavior on opacity { NumberAnimation { duration: root.animDurationMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel } }
            Behavior on scale { NumberAnimation { duration: root.animDurationMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel } }

            ColumnLayout {
                id: panelContent
                anchors { fill: parent; margins: 16 }
                spacing: 8

                // Search indicator (only when typing)
                Loader {
                    Layout.fillWidth: true
                    active: root.searchText.length > 0
                    visible: active
                    sourceComponent: Rectangle {
                        implicitHeight: 32; radius: 16
                        color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            spacing: 6
                            MaterialSymbol { text: "search"; iconSize: 16; opacity: 0.5 }
                            StyledText { text: root.searchText; font.pixelSize: Appearance.font.pixelSize.small; Layout.fillWidth: true }
                        }
                    }
                }

                // Window list
                StyledFlickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    // A Flickable has no implicit height; without this the panel
                    // sized itself to the footer and showed no rows.
                    Layout.preferredHeight: windowColumn.implicitHeight
                    contentHeight: windowColumn.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: windowColumn
                        width: parent.width; spacing: 4

                        Repeater {
                            model: root.filteredWindows

                            Rectangle {
                                id: winItem
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: windowRow.implicitHeight + 12
                                radius: Appearance?.rounding.small ?? 8

                                property bool isSelected: root.selectedIndex === index

                                color: isSelected
                                    ? Qt.rgba((Appearance?.colors.colPrimary ?? "#65558F").r, (Appearance?.colors.colPrimary ?? "#65558F").g, (Appearance?.colors.colPrimary ?? "#65558F").b, 0.2)
                                    : itemMA.containsMouse
                                        ? Appearance?.colors.colLayer1Hover ?? "#E5DFED"
                                        : "transparent"
                                border.width: isSelected ? 2 : 0
                                border.color: Appearance?.colors.colPrimary ?? "#65558F"

                                Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(100) } }

                                RowLayout {
                                    id: windowRow
                                    anchors { fill: parent; margins: 6 }
                                    spacing: 10

                                    // App icon
                                    Rectangle {
                                        width: root.itemSize; height: root.itemSize
                                        radius: Appearance?.rounding.small ?? 8
                                        color: Appearance?.colors.colLayer2 ?? "#2B2930"
                                        clip: true

                                        // Live thumbnail
                                        Loader {
                                            anchors.fill: parent
                                            active: root.panelVisible && !!modelData.toplevel && (CompositorService.supports.windowCapture ?? false)
                                            sourceComponent: ScreencopyView {
                                                anchors.fill: parent
                                                captureSource: modelData.toplevel
                                                // overview.liveThumbnails; only while the list is up.
                                                live: {
                                                    const m = Config.options?.overview?.liveThumbnails ?? "off"
                                                    return root.panelVisible && (m === "all" ? winItem.index < 12 : m === "hovered" && (winItem.isSelected || itemMA.containsMouse))
                                                }
                                                paintCursor: false
                                            }
                                        }

                                        // Fallback icon
                                        IconImage {
                                            anchors.centerIn: parent
                                            implicitWidth: root.itemSize * 0.6
                                            implicitHeight: root.itemSize * 0.6
                                            source: FileUtils.appIcon(modelData.appId)
                                            visible: !(CompositorService.supports.windowCapture && modelData.toplevel)
                                        }
                                    }

                                    // Title + app info
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 2
                                        StyledText {
                                            text: modelData.title || modelData.appId || "Unknown"
                                            font.pixelSize: root.compactStyle ? 13 : 15
                                            font.weight: isSelected ? Font.DemiBold : Font.Normal
                                            elide: Text.ElideRight; Layout.fillWidth: true
                                            color: isSelected ? Appearance?.colors.colPrimary ?? "#65558F" : Appearance?.m3colors.m3onBackground ?? "#E6E1E5"
                                        }
                                        StyledText {
                                            text: modelData.appId ?? ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.4
                                            visible: !root.compactStyle && modelData.title !== modelData.appId
                                            elide: Text.ElideRight; Layout.fillWidth: true
                                        }
                                    }

                                    // Active indicator
                                    Rectangle {
                                        visible: modelData.activated
                                        width: 8; height: 8; radius: 4
                                        color: Appearance.colors.colSuccess
                                        Layout.alignment: Qt.AlignVCenter
                                    }
                                }

                                MouseArea {
                                    id: itemMA
                                    anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.selectedIndex = index; root.activateSelected() }
                                    onEntered: root.selectedIndex = index
                                }
                            }
                        }
                    }
                }

                // Footer hint
                StyledText {
                    text: `${root.filteredWindows.length} window${root.filteredWindows.length !== 1 ? "s" : ""} • Tab/↑↓ to navigate • Enter to activate • Type to filter`
                    font.pixelSize: Appearance.font.pixelSize.smallest; opacity: 0.3
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }
    }
}

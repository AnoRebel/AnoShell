import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.launcher
import qs.services

/**
 * The launcher's list style: a centred card on the desktop (never darkened)
 * with a field, the provider results (calculator, actions, …, plugins), the
 * apps and the trailing results in one keyboard list. The query, the ranked
 * apps and home list (recents, most-used, A–Z), the results and launching are
 * the launcher core's (services/Launcher.qml); this file only draws them.
 *
 * Opens centered, focuses search input immediately. Escape to close.
 */
Scope {
    id: root
    property int selectedIndex: 0
    readonly property Providers providers: Launcher.providers
    // Filtered on every key (the live query, like the provider rows); the core
    // keeps the home list cached while closed, so opening builds no rows.
    readonly property var apps: Launcher.liveApps

    // Every way in (`search open`/`toggle`, the Super-tap, a hot corner) sets
    // GlobalStates.searchOpen; the style picks the window: this list, or the
    // stage (LauncherStage) for wheel, trie and catalogue. Switching style while
    // open hands over between them, keeping what's typed.
    readonly property bool listOpen: GlobalStates.searchOpen && Launcher.style === "list"
    function openLauncher(): void { GlobalStates.searchOpen = true }
    function toggleLauncher(): void { if (GlobalStates.searchOpen) GlobalStates.searchOpen = false; else root.openLauncher() }

    // Right-click on an app: its actions menu, at the pointer.
    // (The stage has its own, for wheel, trie and catalogue.)
    function openActions(app, x: real, y: real): void {
        if (stage.wanted) { stage.openActions(app, x, y); return }
        appMenu.app = app
        appMenu.open(x, y)
    }

    // Keyboard moves the selection; scroll the list so the selected row stays
    // in view. (Hover selects too, but the row is already under the pointer.)
    function keepVisible(item): void {
        if (!item || !appList) return
        if (root.selectedIndex === 0) { appList.contentY = 0; return } // show "Recent" too
        const y = item.mapToItem(appList.contentItem, 0, 0).y
        if (y < appList.contentY) appList.contentY = y
        else if (y + item.height > appList.contentY + appList.height)
            appList.contentY = y + item.height - appList.height
    }

    // A provider row (leading or trailing); `offset` is its place in the flat list.
    component ProviderRow: Rectangle {
        required property var modelData
        required property int index
        property int offset: 0
        readonly property bool isSelected: root.selectedIndex === index + offset
        onIsSelectedChanged: if (isSelected && !provMA.containsMouse) root.keepVisible(this)
        Layout.fillWidth: true
        implicitHeight: 44
        radius: Appearance?.rounding.small ?? 8
        color: isSelected ? Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.15)
            : provMA.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
        border.width: isSelected ? 1 : 0
        border.color: Appearance.colors.colPrimary
        RowLayout {
            anchors { fill: parent; margins: 6 }
            spacing: 10
            Item {
                implicitWidth: 32; implicitHeight: 32
                MaterialSymbol { anchors.centerIn: parent; visible: !modelData.text; text: modelData.icon ?? "bolt"; iconSize: 24; color: Appearance.colors.colPrimary }
                Text { anchors.centerIn: parent; visible: !!modelData.text; text: modelData.text ?? ""; textFormat: Text.PlainText; font.pixelSize: 24 }
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 0
                // Plain text: results carry what plugins and the clipboard give.
                StyledText { text: modelData.title ?? ""; textFormat: Text.PlainText; font.pixelSize: Appearance.font.pixelSize.small; font.weight: isSelected ? Font.DemiBold : Font.Normal; elide: Text.ElideRight; Layout.fillWidth: true }
                StyledText { text: modelData.subtitle ?? ""; textFormat: Text.PlainText; visible: text !== ""; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.45; elide: Text.ElideRight; Layout.fillWidth: true }
            }
        }
        MouseArea {
            id: provMA
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: root.activate(index + offset)
            onEntered: root.selectedIndex = index + offset
        }
    }
    // One list for keyboard navigation: leading provider results, the apps,
    // then trailing ones (emoji typed without ":", bottom plugins), so "fire"
    // + Enter still launches Firefox.
    readonly property int providerCount: providers.results.length
    readonly property int appEnd: providerCount + root.apps.length
    readonly property int totalCount: appEnd + providers.trailing.length
    // Results close the launcher through the core; the query is reset once
    // closed (closeReset): cleared now, the list would swap to the home rows
    // and change height mid-close.
    function activate(i) {
        const r = i < root.providerCount ? providers.results[i] : i >= root.appEnd ? providers.trailing[i - root.appEnd] : null
        if (r) Launcher.run(r) // false: e.g. a guarded action, stay and say why
        else Launcher.launch(root.apps[i - root.providerCount])
    }
    // The list as numbered for the keys, for `search status`.
    function itemAt(i) {
        if (i < 0 || i >= root.totalCount) return null
        if (i >= root.providerCount && i < root.appEnd) return { kind: "app", id: root.apps[i - root.providerCount]?.id ?? "" }
        const r = i < root.providerCount ? providers.results[i] : providers.trailing[i - root.appEnd]
        return { kind: "result", title: r?.title ?? "" }
    }

    Connections {
        target: GlobalStates
        function onSearchOpenChanged() {
            // The settled query too: the stage's views read it (Launcher.apps).
            if (GlobalStates.searchOpen) { closeReset.stop(); Launcher.query = ""; Launcher.settle(); root.selectedIndex = 0 }
            else { appMenu.close(); closeReset.restart() }
        }
    }
    // The field follows the core's query (the stage's field writes it too).
    Connections {
        target: Launcher
        function onQueryChanged() { if (searchInput.text !== Launcher.query) searchInput.text = Launcher.query }
    }
    onListOpenChanged: if (!listOpen) appMenu.close()

    LauncherStage { id: stage; styleId: Launcher.style }
    // Back to the home list once closed (not at the next open, where swapping
    // the list would build its rows in the opening frame).
    Timer { id: closeReset; interval: 450; onTriggered: { Launcher.query = ""; Launcher.settle(); root.selectedIndex = 0 } }

    IpcHandler {
        target: "search"
        function toggle(): void { root.toggleLauncher() }
        function open(): void { root.openLauncher() }
        function close(): void { GlobalStates.searchOpen = false }
        /// JSON: open, window (mapped), query, the selected item, the actions menu's entries.
        function status(): string {
            return JSON.stringify({
                open: GlobalStates.searchOpen, window: searchWindow.visible, query: Launcher.query,
                selected: root.itemAt(root.selectedIndex), total: root.totalCount,
                menu: stage.wanted ? stage.menuEntries() : appMenu.visible ? appMenu.entries.map(e => e.name) : [],
                // The open actions menu: its app, place and size, the window's size (null when closed).
                menuBox: stage.wanted ? stage.menuBox() : appMenu.box(),
                veiled: GlobalStates.shellVeiled,
                stage: stage.status()
            })
        }
        /// For tests: the middle of app <id> as shown in the open style, in the window's (= the
        /// output's) pixels, "x y"; "" when it isn't shown. A real right-click goes there.
        function pointOf(id: string): string {
            const found = (it, name) => {
                if (!it || !it.visible) return null
                if (it.objectName === name) return it
                for (const c of it.children) { const f = found(c, name); if (f) return f }
                return null
            }
            const it = found(stage.wanted ? stage.window?.contentItem : searchWindow.contentItem, "app:" + id)
            if (!it) return ""
            const p = it.mapToItem(null, it.width / 2, it.height / 2)
            return `${Math.round(p.x)} ${Math.round(p.y)}`
        }
        /// For tests: the actions menu of an app, as a right-click on it opens it.
        function actions(id: string): string {
            const app = Launcher.allApps.find(a => a.id === id)
            if (!app) return `error: no app "${id}"`
            root.openActions(app, searchCard.x + 40, searchCard.y + 120)
            return "ok"
        }
    }

    PanelWindow {
        id: searchWindow
        // One spring drives the open/close; the window stays mapped until the
        // card has retracted, and reversing mid-flight retargets smoothly.
        property real shown: root.listOpen ? 1 : 0
        Behavior on shown { id: shownMotion; MotionSpring { token: shownMotion.targetValue > 0.5 ? "liquid" : "settle" } }
        visible: root.listOpen || shown > 0.01
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:search"
        WlrLayershell.layer: WlrLayer.Overlay
        // A launcher surface always has the keyboard while it's open: this window until the
        // stage's has drawn its first frame (handing over to it), and again once the stage
        // has played out (handing back; LauncherStage.holdsKeys), so nothing typed during a
        // style switch falls through to the window underneath.
        WlrLayershell.keyboardFocus: GlobalStates.searchOpen && searchWindow.visible && !stage.holdsKeys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }

        // Keys can't attach to a window; the focused input forwards here.
        function handleKey(event) {
            if (event.key === Qt.Key_Escape) {
                // One press is one step (a repeated Esc would close past the menu).
                if (event.isAutoRepeat) { event.accepted = true; return }
                if (appMenu.visible) appMenu.close(); else GlobalStates.searchOpen = false
                event.accepted = true; return
            }
            // The actions menu takes the keys it uses (↑↓, Enter): none reaches the row under it.
            if (appMenu.key(event)) { event.accepted = true; return }
            // Handing over to the stage: letters still reach the query, the rows act on nothing.
            if (!root.listOpen && !(event.key === Qt.Key_Tab && (event.modifiers & Qt.ControlModifier))) return
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (root.selectedIndex < root.totalCount) root.activate(root.selectedIndex)
                event.accepted = true; return
            }
            if (event.key === Qt.Key_Tab && (event.modifiers & Qt.ControlModifier)) {
                Launcher.cycleStyle()
                event.accepted = true; return
            }
            if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) {
                root.selectedIndex = Math.min(root.selectedIndex + 1, root.totalCount - 1)
                event.accepted = true
            }
            if (event.key === Qt.Key_Up || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                root.selectedIndex = Math.max(root.selectedIndex - 1, 0)
                event.accepted = true
            }
        }

        // Click outside to close; nothing dims the desktop behind the launcher.
        MouseArea { anchors.fill: parent; onClicked: GlobalStates.searchOpen = false }

        // Search card — positioned in upper third of screen
        SurfaceMaterial {
            id: searchCard
            surface: "search"
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.15
            width: Math.min(560, parent.width * 0.65)
            height: Math.min(searchContent.implicitHeight + 32, parent.height * 0.65)
            radius: Appearance?.rounding.windowRounding ?? 20
            color: Appearance?.m3colors.m3background ?? "#1C1B1F"
            clip: true

            // Grows down from its top edge (a drop-in, not a fade): scale from the
            // top, with the content fading in once the card has some size.
            transformOrigin: Item.Top
            scale: 0.9 + 0.1 * searchWindow.shown
            opacity: Math.max(0, Math.min(1, searchWindow.shown * 1.6 - 0.2))

            ColumnLayout {
                id: searchContent
                anchors { fill: parent; margins: 16; topMargin: 20 } // the drag grip sits above the style tabs
                spacing: 12

                StyleSwitch {
                    Layout.alignment: Qt.AlignRight
                    current: Launcher.style
                    onPicked: id => Launcher.setStyle(id)
                }

                // Search input
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 48; radius: 24
                    color: Appearance?.colors.colLayer1 ?? "#E5E1EC"

                    RowLayout {
                        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                        spacing: 10
                        MaterialSymbol { text: "search"; iconSize: 24; color: Appearance?.colors.colPrimary ?? "#65558F" }
                        StyledTextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: Appearance.font.pixelSize.normal
                            // While open at all, not only in list style: a key sent as the list
                            // hands over to the stage (Ctrl+Tab, then Esc at once) still lands.
                            focus: GlobalStates.searchOpen
                            onTextChanged: { Launcher.query = text; root.selectedIndex = 0 }
                            Keys.onPressed: event => searchWindow.handleKey(event)

                            StyledText {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Search apps..."; opacity: 0.3; font.pixelSize: Appearance.font.pixelSize.normal
                                visible: !searchInput.text || searchInput.text.length === 0
                            }
                        }
                        ToolbarButton {
                            iconName: "close"; iconSize: 18
                            visible: Launcher.query.length > 0
                            onClicked: { searchInput.text = "" }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: providers.message !== ""
                    text: providers.message
                    wrapMode: Text.Wrap
                    color: Appearance.m3colors.m3error
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }

                // App list
                StyledFlickable {
                    id: appList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: Math.min(appColumn.implicitHeight, 400)
                    contentHeight: appColumn.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: appColumn
                        width: parent.width; spacing: 2

                        // Section header for recents
                        StyledText {
                            visible: Launcher.query.length === 0 && (Config.options?.search?.recentApps ?? []).length > 0
                            text: "Recent"
                            font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.4; font.weight: Font.DemiBold
                            Layout.fillWidth: true; Layout.topMargin: 4
                        }

                        // Provider results (calculator, emoji, actions, …)
                        Repeater {
                            model: providers.results
                            ProviderRow {}
                        }

                        Repeater {
                            model: root.apps

                            Rectangle {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: 44
                                radius: Appearance?.rounding.small ?? 8

                                property bool isSelected: root.selectedIndex === index + root.providerCount
                                onIsSelectedChanged: if (isSelected && !appItemMA.containsMouse) root.keepVisible(this)
                                color: isSelected
                                    ? Qt.rgba((Appearance?.colors.colPrimary ?? "#65558F").r, (Appearance?.colors.colPrimary ?? "#65558F").g, (Appearance?.colors.colPrimary ?? "#65558F").b, 0.15)
                                    : appItemMA.containsMouse ? Appearance?.colors.colLayer1Hover ?? "#E5DFED" : "transparent"
                                border.width: isSelected ? 1 : 0
                                border.color: Appearance?.colors.colPrimary ?? "#65558F"

                                RowLayout {
                                    anchors { fill: parent; margins: 6 }
                                    spacing: 10
                                    IconImage {
                                        implicitWidth: 32; implicitHeight: 32
                                        source: FileUtils.themedIcon(modelData.icon || modelData.id)
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 0
                                        StyledText {
                                            text: modelData.name ?? modelData.id ?? ""
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: isSelected ? Font.DemiBold : Font.Normal
                                            elide: Text.ElideRight; Layout.fillWidth: true
                                        }
                                        StyledText {
                                            text: modelData.comment ?? ""
                                            font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.4
                                            elide: Text.ElideRight; Layout.fillWidth: true
                                            visible: (modelData.comment ?? "").length > 0
                                        }
                                    }
                                }

                                MouseArea {
                                    id: appItemMA
                                    objectName: "app:" + modelData.id // for tests (`search pointOf`)
                                    anchors.fill: parent; hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        if (mouse.button !== Qt.RightButton) { Launcher.launch(modelData); return }
                                        const p = mapToItem(searchWindow.contentItem, mouse.x, mouse.y)
                                        root.openActions(modelData, p.x, p.y)
                                    }
                                    onEntered: root.selectedIndex = index + root.providerCount
                                }
                            }
                        }

                        // Emoji typed without ":" come after the apps.
                        Repeater {
                            model: providers.trailing
                            ProviderRow { offset: root.appEnd }
                        }

                        StyledText {
                            visible: root.totalCount === 0
                            text: providers.searchingPackages ? "Searching packages…"
                                : providers.pkgQuery.length > 0 ? "No packages found"
                                : Launcher.query.length > 0 ? "No apps found" : "No applications"
                            font.pixelSize: Appearance.font.pixelSize.small; opacity: 0.4
                            Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 20
                        }
                    }
                }

                // Footer
                StyledText {
                    text: "↑↓ Navigate • Enter to launch • Right-click for actions • Esc to close"
                    font.pixelSize: Appearance.font.pixelSize.smallest; opacity: 0.3
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }

        // Drag the card by its top edge; double-click centres it (kept for the session).
        PanelDragHandle { panelCard: searchCard; key: "search" }

        AppActionsMenu { id: appMenu }
    }

    // Super tap toggles search. The bundled binds now use a native release
    // bind (`search toggle` over IPC); these shortcuts stay for older configs
    // that still send searchToggleRelease, plus an interrupt on Ctrl/click.
    // 0.56 has no global catchall, so a combo is also recognised by its
    // effect: a long hold, or a workspace/focus change while Super was down.
    property bool _superArmed: false
    property real _superAt: 0
    property int _superWs: 0
    property var _superFocus: null
    Loader {
        active: CompositorService.compositor === "hyprland"
        sourceComponent: Item {
            GlobalShortcut {
                name: "searchToggleRelease"; description: "Toggle search (tap Super)"
                onPressed: {
                    root._superArmed = true
                    root._superAt = Date.now()
                    root._superWs = CompositorService.activeWorkspaceIndex
                    root._superFocus = ToplevelManager.activeToplevel
                }
                onReleased: {
                    const tap = root._superArmed && Date.now() - root._superAt < 500
                        && CompositorService.activeWorkspaceIndex === root._superWs
                        && ToplevelManager.activeToplevel === root._superFocus
                    root._superArmed = false
                    if (tap) root.toggleLauncher()
                }
            }
            GlobalShortcut {
                name: "searchToggleReleaseInterrupt"; description: "Cancel the Super-tap search"
                onPressed: root._superArmed = false
            }
        }
    }
}

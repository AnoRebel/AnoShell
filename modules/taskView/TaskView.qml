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
 */
Scope {
    id: root

    readonly property string layoutAlgorithm: Config.options?.taskView?.layout ?? "hero"

    IpcHandler {
        target: "taskView"
        function toggle(): void { GlobalStates.taskViewOpen = !GlobalStates.taskViewOpen }
        function open(): void { GlobalStates.taskViewOpen = true }
        function close(): void { GlobalStates.taskViewOpen = false }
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
                WlrLayershell.keyboardFocus: GlobalStates.taskViewOpen ? 1 : 0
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
                    CompositorService.focusWindow(win)
                }

                // Dim backdrop
                Rectangle {
                    anchors.fill: parent; color: "#88000000"
                    opacity: GlobalStates.taskViewOpen ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(200) } }
                }

                MouseArea { anchors.fill: parent; z: -1; onClicked: GlobalStates.taskViewOpen = false }
                Keys.onPressed: event => { if (event.key === Qt.Key_Escape) GlobalStates.taskViewOpen = false }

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
                                    border.width: tvItemMA.containsMouse ? 3 : 1
                                    border.color: tvItemMA.containsMouse ? Appearance?.colors.colPrimary ?? "#65558F" : "#44444444"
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
                                        border.width: wsCard.here || wsMA.containsMouse ? 2 : 1
                                        border.color: wsCard.here || wsMA.containsMouse ? Appearance?.colors.colPrimary ?? "#65558F" : "#44ffffff"
                                    }
                                    MouseArea {
                                        id: wsMA; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: CompositorService.focusWorkspace(wsCard.modelData, tvRoot.screen?.name)
                                    }
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: `${wsCard.modelData}`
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

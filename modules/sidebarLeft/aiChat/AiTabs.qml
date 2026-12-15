import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * The AI panel's chat tabs (inside the panel, apart from the sidebar's own tabs):
 * click to switch, drag to reorder, double-click or right-click to rename,
 * × to close (a working chat asks first), + for a new chat.
 */
RowLayout {
    id: root
    required property var view          // AiChat, for its menu
    readonly property var titles: { Ai.openVersion; return Ai.tabs.map(id => Ai.open[id]?.meta.title ?? "…") }
    property string renaming: ""
    spacing: 4

    Flickable {
        id: strip
        Layout.fillWidth: true
        implicitHeight: 32
        clip: true
        contentWidth: row.width
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        Row {
            id: row
            spacing: 4
            Repeater {
                id: rep
                model: Ai.tabs
                Rectangle {
                    id: tab
                    required property string modelData
                    required property int index
                    readonly property var chat: { Ai.openVersion; return Ai.open[modelData] ?? null }
                    readonly property bool active: Ai.current === modelData
                    // The newest message anod has (the sidebar's own notes can't be forked from).
                    readonly property string lastMid: {
                        const c = chat
                        if (!c || !c.count) return ""
                        for (let i = c.rows.count - 1; i >= 0; i--) { const m = c.byId[c.rows.get(i).mid]; if (m && !m.local) return m.mid }
                        return ""
                    }
                    width: Math.min(180, Math.max(90, label.implicitWidth + 52))
                    height: 32
                    radius: Appearance?.rounding.small ?? 8
                    color: active ? (Appearance?.colors.colSecondaryContainer ?? "#4A4458")
                        : area.containsMouse ? (Appearance?.colors.colLayer1Hover ?? "#3A3740") : (Appearance?.colors.colLayer1 ?? "#2B2930")
                    opacity: area.dragging ? 0.6 : 1
                    // Shifted along while dragged; the order changes on release.
                    transform: Translate { x: area.dragging ? area.dx : 0 }
                    z: area.dragging ? 2 : 0

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        preventStealing: dragging
                        property real x0: 0
                        property real dx: 0
                        property bool dragging: false
                        onPressed: m => { x0 = m.x; dx = 0; dragging = false }
                        onPositionChanged: m => {
                            if (!pressed || !(m.buttons & Qt.LeftButton)) return
                            dx = m.x - x0
                            if (!dragging && Math.abs(dx) > 8) dragging = true
                        }
                        onReleased: m => {
                            if (!dragging) return
                            dragging = false
                            const centre = tab.x + tab.width / 2 + dx
                            let to = 0
                            for (let i = 0; i < rep.count; i++) {
                                const t = rep.itemAt(i)
                                if (i !== tab.index && t && t.x + t.width / 2 < centre) to++
                            }
                            Ai.moveTab(tab.index, to)
                        }
                        onCanceled: dragging = false
                        onClicked: m => {
                            if (m.button === Qt.RightButton) {
                                root.view.openMenu([
                                    { label: "Rename", icon: "edit", run: () => root.renaming = tab.modelData },
                                    { label: "Fork the whole chat", icon: "call_split", run: tab.lastMid && !tab.chat.busy ? () => Ai.fork(tab.lastMid, tab.chat.cid) : null },
                                    { label: "Close", icon: "close", run: () => Ai.closeTab(tab.modelData) }
                                ], tab)
                                return
                            }
                            Ai.select(tab.modelData)
                        }
                        onDoubleClicked: root.renaming = tab.modelData
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 2 }
                        spacing: 4
                        // working / waiting / interrupted at a glance
                        Rectangle {
                            visible: (tab.chat?.state ?? "idle") !== "idle" && (tab.chat?.state ?? "") !== "stopped"
                            implicitWidth: 6; implicitHeight: 6; radius: 3
                            color: tab.chat?.state === "waiting" ? (Appearance?.colors.colTertiary ?? "#EFB8C8")
                                : tab.chat?.state === "interrupted" ? (Appearance?.colors.colError ?? "#ffb4ab") : (Appearance?.colors.colPrimary ?? "#65558F")
                        }
                        StyledText {
                            id: label
                            visible: root.renaming !== tab.modelData
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            text: tab.chat?.meta.title ?? "…"
                        }
                        StyledTextInput {
                            id: edit
                            visible: root.renaming === tab.modelData
                            Layout.fillWidth: true
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            onVisibleChanged: if (visible) { text = tab.chat?.meta.title ?? ""; selectAll(); forceActiveFocus() }
                            onAccepted: { Ai.rename(tab.modelData, text); root.renaming = "" }
                            onActiveFocusChanged: if (!activeFocus && visible) root.renaming = ""
                            Keys.onEscapePressed: root.renaming = ""
                        }
                        ToolbarButton {
                            implicitWidth: 24; implicitHeight: 24
                            iconName: "close"; iconSize: 14
                            toolTipText: "Close"
                            onClicked: Ai.closeTab(tab.modelData)
                        }
                    }
                }
            }
        }
    }

    ToolbarButton {
        implicitWidth: 32; implicitHeight: 32
        iconName: "add"; iconSize: 18
        toolTipText: "New chat"
        enabled: !Ai.creating
        onClicked: Ai.newChat({})
    }
}

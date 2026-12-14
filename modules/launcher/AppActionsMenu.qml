pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * An app's menu, opened by a right-click in any launcher style: launch it, or
 * run one of its desktop entry's own actions ([Desktop Action …], from
 * Launcher.appActions). It fills the launcher's window: open(x, y) puts the
 * menu there (kept inside), a click outside or close() (Esc) dismisses it.
 * While it's open the launcher hands it the keys first (key(event)): ↑↓ move
 * the highlight, Enter runs the highlighted entry; nothing reaches the item
 * underneath.
 */
Item {
    id: root

    property var app: null
    readonly property var entries: root.app
        ? [{ name: "Launch", icon: "", symbol: "open_in_new", run: () => Launcher.launch(root.app) }].concat(Launcher.appActions(root.app))
        : []

    anchors.fill: parent
    visible: false
    z: 100

    // The highlighted entry (keys and hover).
    property int current: 0

    function open(x: real, y: real): void {
        root.current = 0
        root.visible = true
        menu.x = Math.max(8, Math.min(x, root.width - menu.width - 8))
        menu.y = Math.max(8, Math.min(y, root.height - menu.height - 8))
    }
    function close(): void { root.visible = false }
    // For `search status`: the open menu's app, place and size, and the window's size; null when closed.
    function box(): var {
        return root.visible ? { app: root.app?.id ?? "", x: menu.x, y: menu.y, width: menu.width, height: menu.height, current: root.current, windowWidth: root.width, windowHeight: root.height } : null
    }
    // The launcher's keys while the menu is open; true when it took the key (Esc stays the
    // launcher's: one press is one step).
    function key(event): bool {
        if (!root.visible || (event.modifiers & Qt.ControlModifier)) return false // Ctrl+Tab: the style
        const n = root.entries.length
        switch (event.key) {
        case Qt.Key_Up:
        case Qt.Key_Backtab:
            root.current = (root.current - 1 + n) % n
            return true
        case Qt.Key_Down:
        case Qt.Key_Tab:
            root.current = (root.current + 1) % n
            return true
        case Qt.Key_Return:
        case Qt.Key_Enter: {
            const run = root.entries[root.current]?.run
            root.close()
            run?.()
            return true
        }
        case Qt.Key_PageUp:
        case Qt.Key_PageDown:
            return true
        }
        return false
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
    }

    Rectangle {
        id: menu
        width: 240
        height: column.implicitHeight + 12
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.12)

        ColumnLayout {
            id: column
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                Layout.margins: 6
                text: root.app?.name ?? ""
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                opacity: 0.6
                elide: Text.ElideRight
            }

            Repeater {
                model: root.entries

                Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Appearance.rounding.small
                    color: root.current === row.index ? Appearance.colors.colLayer2Hover : "transparent"

                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        spacing: 10
                        Item {
                            implicitWidth: 20
                            implicitHeight: 20
                            IconImage {
                                anchors.fill: parent
                                visible: row.modelData.icon !== ""
                                source: row.modelData.icon !== "" ? FileUtils.themedIcon(row.modelData.icon) : ""
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: row.modelData.icon === ""
                                text: row.modelData.symbol ?? "bolt"
                                iconSize: 18
                                color: Appearance.colors.colPrimary
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: row.modelData.name ?? ""
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.small
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.current = row.index
                        onClicked: {
                            const run = row.modelData.run
                            root.close()
                            run()
                        }
                    }
                }
            }
        }
    }
}

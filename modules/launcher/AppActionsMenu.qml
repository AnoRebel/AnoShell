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

    function open(x: real, y: real): void {
        root.visible = true
        menu.x = Math.max(8, Math.min(x, root.width - menu.width - 8))
        menu.y = Math.max(8, Math.min(y, root.height - menu.height - 8))
    }
    function close(): void { root.visible = false }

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
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Appearance.rounding.small
                    color: rowMouse.containsMouse ? Appearance.colors.colLayer2Hover : "transparent"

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

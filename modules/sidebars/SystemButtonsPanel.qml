import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// The controls row: uptime, reload, Settings, session. (The sidebar's header has the close button.)
RowLayout {
    spacing: 8

    Rectangle {
        implicitWidth: uptimeRow.implicitWidth + 20
        implicitHeight: uptimeRow.implicitHeight + 8
        radius: height / 2
        color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
        RowLayout {
            id: uptimeRow
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol { text: "schedule"; iconSize: 18; color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5" }
            StyledText {
                text: `Up ${DateTime.uptime}`
                font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
            }
        }
    }

    Item { Layout.fillWidth: true }

    ToolbarButton { iconName: "restart_alt"; iconSize: 18; toolTipText: "Reload shell"; onClicked: Quickshell.reload(true) }
    ToolbarButton {
        iconName: "settings"; iconSize: 18; toolTipText: "Settings"
        onClicked: { GlobalStates.sidebarLeftOpen = false; GlobalStates.sidebarRightOpen = false; GlobalStates.settingsOpen = true }
    }
    ToolbarButton {
        iconName: "power_settings_new"; iconSize: 18; toolTipText: "Session"
        onClicked: { GlobalStates.sidebarLeftOpen = false; GlobalStates.sidebarRightOpen = false; GlobalStates.sessionOpen = true }
    }
}

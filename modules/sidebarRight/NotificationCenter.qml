import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.notifications
import "."

/**
 * Compact notification center for right sidebar: notifications grouped by
 * app, each group stacked until expanded (NotificationDisplay).
 */
Rectangle {
    id: root
    // compact | regular | wide (the sidebar's width): compact drops the count.
    property string widthClass: "regular"
    implicitHeight: notifCol.implicitHeight + 20
    radius: Appearance?.rounding.normal ?? 12
    color: Appearance?.colors.colLayer1 ?? "#E5E1EC"

    ColumnLayout {
        id: notifCol
        anchors { fill: parent; margins: 10 }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: "Notifications"
                font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            StyledText {
                visible: root.widthClass !== "compact"
                text: `${Notifications.list.length}`
                font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                opacity: 0.5
            }
            ToolbarButton {
                visible: Notifications.historyEnabled
                iconName: "history"; iconSize: 16
                toolTipText: "History"
                onClicked: GlobalStates.notificationHistoryOpen = true
            }
            ToolbarButton {
                visible: Notifications.list.length > 0
                iconName: "delete_sweep"; iconSize: 16
                toolTipText: "Clear all"
                onClicked: Notifications.discardAllNotifications()
            }
        }

        NotificationDisplay {
            Layout.fillWidth: true
            compact: true
            showHeader: false
        }
    }
}

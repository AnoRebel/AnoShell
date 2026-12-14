import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    implicitHeight: calView.implicitHeight + 20
    radius: Appearance?.rounding.normal ?? 12
    color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
    CalendarView {
        id: calView
        anchors { fill: parent; margins: 10 }
    }
}

import QtQuick
import qs.modules.calendar

// Bundled piece: the calendar panel's month grid and events (CalendarEvents).
Item {
    property var ctx
    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        CalendarContent { id: content; width: flick.width } // parent is the contentItem, not the card
    }
}

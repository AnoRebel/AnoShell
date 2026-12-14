import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import "../common/panelModel.js" as PM
import "PanelRegistry.js" as Reg

// The panel being dragged, following the pointer, drawn by a sidebar window (the one the drag
// started in, and any other whose body the pointer is over, as that one may lie above it).
Rectangle {
    id: ghost
    property real originX: 0
    property real originY: 0
    property bool mine: false   // this window started the drag, or the pointer is over its body
    visible: Arrange.dragId !== "" && mine
    x: Arrange.px - originX - width / 2
    y: Arrange.py - originY - height / 2
    z: 100
    width: row.implicitWidth + 24
    height: 36
    radius: 18
    opacity: 0.92
    color: Arrange.target ? (Appearance?.colors.colPrimary ?? "#65558F") : (Appearance?.colors.colLayer3 ?? "#36343B")
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        MaterialSymbol { text: PM.ICONS[Arrange.dragId] ?? "widgets"; iconSize: 18; anchors.verticalCenter: parent.verticalCenter
            color: Arrange.target ? (Appearance?.m3colors.m3onPrimary ?? "white") : (Appearance?.colors.colOnLayer3 ?? "#E6E1E5") }
        StyledText { text: Reg.title(Arrange.dragId) ?? ""; anchors.verticalCenter: parent.verticalCenter
            color: Arrange.target ? (Appearance?.m3colors.m3onPrimary ?? "white") : (Appearance?.colors.colOnLayer3 ?? "#E6E1E5") }
    }
}

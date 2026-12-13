import QtQuick

// Rig fixture: the theme's own clock face (theme.json clock.file).
Item {
    property date now: new Date()
    implicitWidth: 200; implicitHeight: 80
    Text {
        anchors.centerIn: parent
        text: Qt.formatTime(parent.now, "hh:mm")
        font.pixelSize: 48
        color: "white"
    }
    Component.onCompleted: console.log("[test-theme clock] shown")
    Component.onDestruction: console.log("[test-theme clock] gone")
}

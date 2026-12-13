import QtQuick

// Rig fixture (scripts/dev/test-desktop-themes.sh): the layer contract, drawn once.
Item {
    id: root
    property real boot: 0
    property date now: new Date()
    property real pxScale: 1
    property bool still: false
    property color accent: "white"
    property color accent2: "white"
    property var player: null

    Rectangle {
        anchors.centerIn: parent
        width: 240 * root.pxScale; height: 2 * root.pxScale
        color: root.accent
        opacity: root.boot
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.6
        color: root.accent2
        text: Qt.formatTime(root.now, "hh:mm") + (root.player ? `  ${root.player.name} · level ${root.player.level}` : "")
    }
}

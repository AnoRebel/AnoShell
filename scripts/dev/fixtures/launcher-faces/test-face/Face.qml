import QtQuick

// Rig fixture (scripts/dev/test-launcher.sh): reads the wheel through the face contract.
Item {
    id: face
    required property var dial

    Rectangle {
        x: face.dial.cx - face.dial.radius
        y: face.dial.cy - face.dial.radius
        width: face.dial.radius * 2
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 6
        border.color: face.dial.accent
        rotation: face.dial.turn
    }
    Rectangle {
        x: face.dial.cx + face.dial.radius
        y: face.dial.cy - 3
        width: 40
        height: 6
        color: face.dial.light
    }
}

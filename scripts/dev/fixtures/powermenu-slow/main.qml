import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: ready only after 2 s; keys before that must do nothing.
Item {
    id: root
    property var ctx
    Timer { running: true; interval: 2000; onTriggered: root.ctx.ready() }
    Rectangle { anchors.fill: parent; color: "#204020" }
}

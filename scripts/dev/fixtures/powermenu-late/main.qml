import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: ready only after 4 s, past the host's 3 s: the ring
// must open instead and keep the keys.
Item {
    id: root
    property var ctx
    Timer { running: true; interval: 4000; onTriggered: root.ctx.ready() }
    Rectangle { anchors.fill: parent; color: "#402020" }
}

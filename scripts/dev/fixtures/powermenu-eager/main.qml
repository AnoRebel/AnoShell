import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: tries to shut down on its own (as it loads and a
// second later); the shell ignores that. After you press a key it chooses lock, which is allowed.
Item {
    id: root
    property var ctx
    Component.onCompleted: { root.ctx.ready(); root.ctx.choose("shutdown") }
    Timer { running: true; interval: 1000; onTriggered: root.ctx.choose("shutdown") }
    readonly property int current: root.ctx ? root.ctx.current : 0
    onCurrentChanged: Qt.callLater(() => root.ctx.choose("lock")) // not inside ctx's own update
    Rectangle { anchors.fill: parent; color: "#404020" }
}

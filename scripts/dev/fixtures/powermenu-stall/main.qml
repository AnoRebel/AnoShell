import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: ready, but throws as soon as an action is chosen and
// draws no ceremony; the shell's own timer still runs (or Esc cancels) the action.
Item {
    id: root
    property var ctx
    Component.onCompleted: root.ctx.ready()
    readonly property string chosen: root.ctx ? root.ctx.chosen : ""
    onChosenChanged: if (root.chosen) throw new Error("powertest: stalled on purpose")
    Rectangle { anchors.fill: parent; color: "#402020" }
}

import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: draws ctx's state, logs what it holds, and asks for a
// ceremony longer than the shell allows (clamped to 2500 ms).
Item {
    id: root
    property var ctx
    readonly property bool hasWorld: !!root.ctx && root.ctx.world !== ""
    onHasWorldChanged: console.log(`[powertest] world: ${root.hasWorld}`)
    Component.onCompleted: {
        console.log(`[powertest] loaded, actions: ${root.ctx.actions.map(a => a.key).join(",")}, game: ${root.ctx.game ? "level " + root.ctx.game.state.level : "none"}`)
        root.ctx.riteMs = 9999
        root.ctx.ready()
    }
    Rectangle { anchors.fill: parent; color: "#203040"; opacity: 0.8 * root.ctx.intro }
    Text {
        anchors.centerIn: parent
        color: "white"
        font.pixelSize: 32
        text: root.ctx.chosen ? `${root.ctx.chosen} ${Math.round(root.ctx.rite * 100)}%` : (root.ctx.actions[root.ctx.current]?.label ?? "")
    }
}

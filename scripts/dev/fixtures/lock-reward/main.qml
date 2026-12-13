import QtQuick

// Fixture for scripts/dev/test-game.sh: a bare field that asks for the unlock reward read-out
// (ctx.wantReward), shows the stats (ctx.wantStats) and logs what ctx.game holds.
Item {
    id: root
    property var ctx
    // ctx.game may come after the lock screen loads (anod answers asynchronously).
    readonly property string game: root.ctx.game ? "level " + root.ctx.game.state.level : "none"
    onGameChanged: console.log(`[rewardtest] game: ${root.game}`)
    Component.onCompleted: {
        root.ctx.wantStats()
        root.ctx.wantReward(3000)
        console.log(`[rewardtest] loaded, game: ${root.game}`)
    }
    Rectangle { anchors.fill: parent; color: "#202020" }
    TextInput {
        id: field
        anchors.centerIn: parent
        width: 300
        focus: true
        color: "white"
        echoMode: TextInput.Password
        onAccepted: root.ctx.submit(text)
        onTextChanged: root.ctx.reportTyped(text.length)
    }
    Text {
        anchors { top: field.bottom; horizontalCenter: parent.horizontalCenter; topMargin: 16 }
        color: "white"
        text: root.ctx.reward ? `+${root.ctx.reward.xp} XP` : ""
    }
}

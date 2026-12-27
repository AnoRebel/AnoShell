import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** One volume: a mute button, the name (when it has one) and the slider. */
ColumnLayout {
    id: root
    property var node: null // PwNode; the caller keeps it tracked
    property var player: null // or a phone's player (KDE Connect), which has a volume but no mute
    property string name: ""
    readonly property bool usable: root.player ? root.player.volumeSupported && root.player.canControl : !!root.node?.audio
    readonly property bool muted: root.node?.audio?.muted ?? false
    readonly property real level: (root.player ? root.player.volume : root.node?.audio?.volume) ?? 0

    function setLevel(v) {
        if (root.player) { phoneSends.wanted = v; if (!phoneSends.running) phoneSends.start(); phoneAnswers.restart(); return }
        if (!root.node?.audio) return
        if (root.muted) root.node.audio.muted = false
        if (root.node === Audio.sink) Audio.setSinkVolume(v)
        else root.node.audio.volume = v
    }
    // Every change goes over the network: a drag sends at most ten a second, the last one always.
    Timer { id: phoneSends; property real wanted: 0; interval: 100; onTriggered: if (root.usable) root.player.volume = wanted }
    // The phone reports its new volume a moment later; until then the slider stays where it was put.
    Timer { id: phoneAnswers; interval: 1500 }
    spacing: 0

    StyledText {
        visible: root.name !== ""
        Layout.fillWidth: true
        Layout.leftMargin: 8
        text: root.name
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smaller
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        ToolbarButton {
            implicitWidth: 32; implicitHeight: 32
            iconName: root.player ? "smartphone" : root.muted ? "volume_off" : root.level < 0.5 ? "volume_down" : "volume_up"
            iconSize: 20
            toolTipText: root.player ? "" : root.muted ? "Unmute" : "Mute"
            enabled: !root.player && root.usable
            onClicked: root.node.audio.muted = !root.muted
        }
        StyledSlider {
            id: bar
            Layout.fillWidth: true
            configuration: StyledSlider.Configuration.XS
            handleHeight: 22
            opacity: root.muted ? 0.4 : 1
            enabled: root.usable
            stopIndicatorValues: []
            onMoved: root.setLevel(value)
            Binding { target: bar; property: "value"; when: !bar.pressed && !phoneAnswers.running; value: Math.min(1, root.level); restoreMode: Binding.RestoreNone }
        }
        StyledText {
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
            text: `${Math.round((root.player ? bar.value : root.level) * 100)}%`
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }
}

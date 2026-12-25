import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** One volume: a mute button, the name (when it has one) and the slider. */
ColumnLayout {
    id: root
    property var node: null // PwNode; the caller keeps it tracked
    property string name: ""
    readonly property bool muted: root.node?.audio?.muted ?? false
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
            iconName: root.muted ? "volume_off" : (root.node?.audio?.volume ?? 0) < 0.5 ? "volume_down" : "volume_up"
            iconSize: 20
            toolTipText: root.muted ? "Unmute" : "Mute"
            enabled: !!root.node?.audio
            onClicked: root.node.audio.muted = !root.muted
        }
        StyledSlider {
            id: bar
            Layout.fillWidth: true
            configuration: StyledSlider.Configuration.XS
            handleHeight: 22
            opacity: root.muted ? 0.4 : 1
            enabled: !!root.node?.audio
            stopIndicatorValues: []
            onMoved: if (root.node?.audio) root.node.audio.volume = value
            Binding { target: bar; property: "value"; when: !bar.pressed; value: Math.min(1, root.node?.audio?.volume ?? 0); restoreMode: Binding.RestoreNone }
        }
        StyledText {
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
            text: `${Math.round((root.node?.audio?.volume ?? 0) * 100)}%`
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }
}

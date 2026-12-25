import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** Where the sound goes, how loud each app is, and EasyEffects' presets. */
StyledFlickable {
    id: root
    contentHeight: col.implicitHeight
    clip: true
    // A node's volume is only known, and settable, while it is tracked.
    PwObjectTracker { objects: Audio.outputAppNodes }
    Component.onCompleted: EasyEffects.refresh()

    component Heading: StyledText {
        Layout.topMargin: 6
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.DemiBold
        color: Appearance.colors.colSubtext
    }

    ColumnLayout {
        id: col
        width: parent.width - 8
        spacing: 4

        Heading { text: "Plays on"; Layout.topMargin: 0 }
        AudioDevicePicker { Layout.fillWidth: true; outputs: true }

        Heading { text: "Apps" }
        StyledText {
            visible: Audio.outputAppNodes.length === 0
            text: "No app is playing sound"
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
        }
        Repeater {
            model: Audio.outputAppNodes
            MediaVolumeRow {
                required property var modelData
                Layout.fillWidth: true
                node: modelData
                name: {
                    const app = Audio.appNodeDisplayName(modelData)
                    const what = modelData?.properties?.["media.name"] ?? ""
                    return what && what !== app ? `${app} · ${what}` : app
                }
            }
        }

        Heading { visible: effects.visible; text: "Effects" }
        ColumnLayout {
            id: effects
            visible: EasyEffects.enabled && EasyEffects.available
            Layout.fillWidth: true
            spacing: 4
            Flow {
                Layout.fillWidth: true
                spacing: 4
                GroupButton {
                    iconName: "block"; label: "None"
                    toggled: EasyEffects.bypassed
                    onClicked: EasyEffects.setBypass(true)
                }
                Repeater {
                    model: EasyEffects.presets
                    GroupButton {
                        required property string modelData
                        label: modelData
                        toggled: !EasyEffects.bypassed && modelData === EasyEffects.currentPreset
                        onClicked: { if (EasyEffects.bypassed) EasyEffects.setBypass(false); EasyEffects.loadPreset(modelData) }
                    }
                }
            }
        }
    }
}

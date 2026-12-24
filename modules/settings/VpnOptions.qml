import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The common options of `netbird up` / `tailscale up` as boxes and short
 * fields (services/vpnOptions.js KNOWN). Each change is saved at once and used
 * the next time the VPN connects; `changed()` says so.
 */
ColumnLayout {
    id: root
    signal changed
    spacing: 10

    readonly property var groups: VPN.knownOptions

    component Check: RippleButton {
        id: box
        required property var modelData
        readonly property bool on: VPN.upOptions.set[modelData.flag] ?? modelData.def ?? false
        Layout.fillWidth: true
        Layout.preferredWidth: 1 // equal columns
        implicitHeight: boxText.implicitHeight + 12
        Accessible.role: Accessible.CheckBox
        Accessible.name: modelData.label
        Accessible.checked: on
        onClicked: { VPN.setOption(modelData.flag, !on); root.changed() }
        contentItem: RowLayout {
            spacing: 8
            MaterialSymbol {
                text: box.on ? "check_box" : "check_box_outline_blank"
                fill: box.on ? 1 : 0
                iconSize: 20
                color: box.on ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
            ColumnLayout {
                id: boxText
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    text: box.modelData.label
                    wrapMode: Text.Wrap
                }
                StyledText {
                    Layout.fillWidth: true
                    text: box.modelData.hint ? `${box.modelData.flag}\n${box.modelData.hint}` : box.modelData.flag
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    Repeater {
        model: root.groups
        delegate: ColumnLayout {
            id: group
            required property var modelData
            Layout.fillWidth: true
            spacing: 4
            StyledText {
                visible: group.modelData.title !== ""
                text: group.modelData.title
                font.weight: Font.DemiBold
                color: Appearance.colors.colSubtext
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 6
                rowSpacing: 2
                Repeater {
                    model: group.modelData.items.filter(x => !x.ask)
                    delegate: Check {}
                }
            }
            Repeater {
                model: group.modelData.items.filter(x => x.ask)
                delegate: ConfigRow {
                    id: askRow
                    required property var modelData
                    readonly property string saved: String(VPN.upOptions.set[modelData.flag] ?? "")
                    label: modelData.label
                    sublabel: modelData.flag
                    ConfigTextInput {
                        id: field
                        Layout.preferredWidth: 260; Layout.minimumWidth: 260; Layout.maximumWidth: 260
                        placeholderText: askRow.modelData.ask
                        Binding on text { when: !field.inputFocused; value: askRow.saved; restoreMode: Binding.RestoreNone }
                        onEditingFinished: if (text.trim() !== askRow.saved) { VPN.setOption(askRow.modelData.flag, text.trim()); root.changed() }
                    }
                }
            }
        }
    }
}

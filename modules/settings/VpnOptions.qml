import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The common options of `netbird up` / `tailscale up` as boxes and short
 * fields (services/vpnOptions.js KNOWN), showing what the VPN uses now. Each
 * change is saved at once and used the next time the VPN connects; until then it
 * is marked, and `changed()` says so.
 */
ColumnLayout {
    id: root
    signal changed(string flag)
    spacing: 10

    readonly property var groups: VPN.knownOptions

    // Read again while this is on screen: a terminal may change them too.
    Timer {
        running: root.visible && (root.Window.window?.visible ?? false)
        interval: 10000; repeat: true; triggeredOnStart: true
        onTriggered: VPN.readActive()
    }
    function note(item) {
        const now = VPN.activeOptions[item.flag]
        return VPN.pendingOptions.includes(item.flag) ? `Not in use yet: ${typeof now === "boolean" ? (now ? "on" : "off") : now} now`
            : item.silent && VPN.activeKnown && VPN.upOptions.set[item.flag] === undefined ? "NetBird doesn't say whether this is on" : ""
    }

    component Check: RippleButton {
        id: box
        required property var modelData
        readonly property bool on: VPN.optionValue(modelData) === true
        Layout.fillWidth: true
        Layout.preferredWidth: 1 // equal columns
        implicitHeight: boxText.implicitHeight + 12
        Accessible.role: Accessible.CheckBox
        Accessible.name: modelData.label
        Accessible.checked: on
        onClicked: { VPN.setOption(modelData.flag, !on); root.changed(modelData.flag) }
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
                    text: [box.modelData.flag, box.modelData.hint, root.note(box.modelData)].filter(x => x).join("\n")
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
                    readonly property string shown: String(VPN.optionValue(modelData))
                    label: modelData.label
                    sublabel: [modelData.flag, root.note(modelData)].filter(x => x).join(" · ")
                    ConfigTextInput {
                        id: field
                        Layout.preferredWidth: 260; Layout.minimumWidth: 260; Layout.maximumWidth: 260
                        placeholderText: askRow.modelData.ask
                        Binding on text { when: !field.inputFocused; value: askRow.shown; restoreMode: Binding.RestoreNone }
                        onEditingFinished: if (text.trim() !== askRow.shown) { VPN.setOption(askRow.modelData.flag, text.trim()); root.changed(askRow.modelData.flag) }
                    }
                }
            }
        }
    }
}

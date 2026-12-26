import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * WifiNetworkPicker — inline list of nearby Wi-Fi networks with click-to-connect.
 *
 * Revealed by the Wi-Fi quick-toggle chevron. Lists Network.friendlyWifiNetworks
 * (active first, then by signal strength), shows a lock badge for secured APs,
 * and a rescan button. Clicking a network connects to it: open and saved networks
 * at once, a secured one with no saved profile after its password, asked inline.
 * A row can be left out of the list (network.hiddenNetworks), names can be covered
 * (network.maskNames) and a network that doesn't broadcast its name joined by typing it.
 */
Rectangle {
    id: root

    radius: Appearance?.rounding.normal ?? 12
    color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
    implicitHeight: col.implicitHeight + 20

    // Its host says when it's out of sight: a password prompt left open there
    // is cancelled, as when the picker goes (an unpinned bar popout).
    property bool shown: true
    function _dropPrompt() { if (Network.join.phase === "password") Network.cancelJoin() }
    onShownChanged: if (!shown) { root._dropPrompt(); root.addingHidden = false; root.showLeftOut = false }
    Component.onDestruction: root._dropPrompt()

    function strengthIcon(s) {
        return s > 83 ? "signal_wifi_4_bar"
            : s > 67 ? "network_wifi"
            : s > 50 ? "network_wifi_3_bar"
            : s > 33 ? "network_wifi_2_bar"
            : s > 17 ? "network_wifi_1_bar"
            : "signal_wifi_0_bar"
    }

    ColumnLayout {
        id: col
        anchors { fill: parent; margins: 10 }
        spacing: 6

        // Header: title + rescan
        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: "Wi-Fi networks"
                font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                font.weight: Font.DemiBold
                color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
                Layout.fillWidth: true
            }
            ToolbarButton {
                implicitWidth: 28; implicitHeight: 28
                iconName: Network.maskNames ? "visibility_off" : "visibility"; iconSize: 18
                toolTipText: Network.maskNames ? "Show network names" : "Cover network names with dots"
                onClicked: Config.setNestedValue("network.maskNames", !Network.maskNames)
            }
            RippleButton {
                implicitWidth: 28; implicitHeight: 28
                buttonRadius: Appearance?.rounding.full ?? 9999
                colBackground: "transparent"
                colBackgroundHover: Appearance?.colors.colLayer2 ?? "#2B2930"
                releaseAction: () => Network.rescanWifi()
                contentItem: MaterialSymbol {
                    text: "refresh"; iconSize: 18
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
                    rotation: Network.wifiScanning ? 360 : 0
                    Behavior on rotation { enabled: Network.wifiScanning && AnimationConfig.continuous; RotationAnimation { duration: AnimationConfig.scaledDuration(900); loops: Animation.Infinite } }
                }
                StyledToolTip { text: "Rescan" }
            }
        }

        // Empty / disabled states
        StyledText {
            Layout.fillWidth: true
            visible: !Network.wifiEnabled
            text: "Wi-Fi is off"
            opacity: 0.6
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
        }
        StyledText {
            Layout.fillWidth: true
            visible: Network.wifiEnabled && Network.friendlyWifiNetworks.length === 0
            text: Network.wifiScanning ? "Scanning…" : "No networks found"
            opacity: 0.6
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
        }

        // Network list. The network being joined shows a spinner and its state
        // (Network.join): connecting, its password prompt (a secured network with
        // no saved profile, or a refused password), or why it failed.
        Repeater {
            model: Network.wifiEnabled ? Network.friendlyWifiNetworks : []
            delegate: Rectangle {
                id: netRow
                required property var modelData
                readonly property bool joining: Network.join.ssid === modelData.ssid && Network.join.phase === "joining"
                readonly property bool asking: Network.join.ssid === modelData.ssid && Network.join.phase === "password"
                readonly property bool failed: Network.join.ssid === modelData.ssid && Network.join.phase === "failed"
                readonly property string statusLine: Network.joinStatus(modelData.ssid)
                Layout.fillWidth: true
                implicitHeight: rowCol.implicitHeight
                radius: Appearance?.rounding.small ?? 8
                color: modelData.active
                    ? Qt.rgba((Appearance?.colors.colPrimary?.r ?? 0.4), (Appearance?.colors.colPrimary?.g ?? 0.33), (Appearance?.colors.colPrimary?.b ?? 0.56), 0.18)
                    : (rowHover.hovered || asking ? (Appearance?.colors.colLayer2 ?? "#2B2930") : "transparent")
                Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(150) } }

                HoverHandler { id: rowHover }

                ColumnLayout {
                    id: rowCol
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: netRow.statusLine ? 48 : 40
                        Layout.leftMargin: 8; Layout.rightMargin: 8
                        spacing: 8

                        MaterialSymbol {
                            text: root.strengthIcon(modelData.strength); iconSize: 20
                            fill: modelData.active ? 1 : 0
                            color: modelData.active ? (Appearance?.colors.colPrimary ?? "#65558F") : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                text: rowHover.hovered ? modelData.ssid : Network.shownName(modelData.ssid)
                                font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                                font.weight: modelData.active ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                                color: modelData.active ? (Appearance?.colors.colPrimary ?? "#65558F") : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                            }
                            StyledText {
                                Layout.fillWidth: true
                                visible: netRow.statusLine !== ""
                                text: netRow.statusLine
                                elide: Text.ElideRight
                                font.pixelSize: Appearance?.font.pixelSize.smallest ?? 11
                                color: netRow.failed || (netRow.asking && Network.join.reason) ? (Appearance?.colors.colError ?? "#F2B8B5") : (Appearance?.colors.colSubtext ?? "#CAC4D0")
                            }
                        }
                        MaterialSymbol {
                            visible: netRow.joining || netRow.asking
                            text: "progress_activity"; iconSize: 16
                            color: Appearance?.colors.colPrimary ?? "#65558F"
                            RotationAnimation on rotation { running: (netRow.joining || netRow.asking) && AnimationConfig.continuous; from: 0; to: 360; duration: AnimationConfig.scaledDuration(900) || 900; loops: Animation.Infinite }
                        }
                        MaterialSymbol {
                            visible: modelData.isSecure && !netRow.joining && !netRow.asking
                            text: "lock"; iconSize: 14
                            color: Appearance?.colors.colSubtext ?? "#CAC4D0"
                        }
                        ToolbarButton {
                            visible: !modelData.active && !netRow.joining && !netRow.asking && rowHover.hovered
                            implicitWidth: 26; implicitHeight: 26
                            iconName: "playlist_remove"; iconSize: 16
                            toolTipText: "Leave out of this list"
                            onClicked: Network.hideNetwork(modelData.ssid)
                        }
                        MaterialSymbol {
                            visible: modelData.active
                            text: "check"; iconSize: 16
                            color: Appearance?.colors.colPrimary ?? "#65558F"
                        }
                    }

                    // The password prompt, under its network.
                    RowLayout {
                        visible: netRow.asking
                        Layout.fillWidth: true
                        Layout.leftMargin: 8; Layout.rightMargin: 8; Layout.bottomMargin: 8
                        spacing: 6
                        StyledTextInput {
                            id: pwField
                            Layout.fillWidth: true
                            boxed: true
                            echoMode: TextInput.Password
                            onAccepted: netRow.submit()
                            Keys.onEscapePressed: Network.cancelJoin()
                        }
                        RippleButton {
                            implicitHeight: 28
                            leftPadding: 10; rightPadding: 10
                            buttonRadius: height / 2
                            buttonText: "Connect"
                            enabled: pwField.text.length > 0
                            onClicked: netRow.submit()
                        }
                        ToolbarButton {
                            iconName: "close"; iconSize: 16
                            toolTipText: "Cancel"
                            onClicked: Network.cancelJoin()
                        }
                    }
                }
                function submit() {
                    const pw = pwField.text
                    pwField.text = ""
                    if (pw !== "") Network.connectToWifiNetworkWithPassword(modelData, pw)
                }
                onAskingChanged: if (asking) { pwField.text = ""; pwField.forceActiveFocus() }

                MouseArea {
                    id: netMouse
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 40
                    z: -1
                    enabled: !netRow.joining
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (modelData.active) Network.disconnectWifiNetwork()
                        else if (netRow.asking) Network.cancelJoin()
                        else Network.connectToWifiNetwork(modelData)
                    }
                }
            }
        }

        // Networks left out of the list, folded.
        FooterRow {
            visible: Network.wifiEnabled && Network.hiddenNearby.length > 0
            symbol: root.showLeftOut ? "expand_less" : "expand_more"
            label: `${root.showLeftOut ? "Fold" : "Show"} left-out networks (${Network.hiddenNearby.length})`
            onClicked: root.showLeftOut = !root.showLeftOut
        }
        Repeater {
            model: Network.wifiEnabled && root.showLeftOut ? Network.hiddenNearby : []
            delegate: RowLayout {
                id: outRow
                required property var modelData
                Layout.fillWidth: true
                Layout.leftMargin: 8; Layout.rightMargin: 8
                spacing: 8
                HoverHandler { id: outHover }
                MaterialSymbol { text: root.strengthIcon(outRow.modelData?.strength ?? 0); iconSize: 18; opacity: 0.6; color: Appearance.colors.colOnLayer1 }
                StyledText {
                    Layout.fillWidth: true
                    text: outHover.hovered ? (outRow.modelData?.ssid ?? "") : Network.shownName(outRow.modelData?.ssid ?? "")
                    opacity: 0.7
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer1
                }
                ToolbarButton {
                    implicitWidth: 28; implicitHeight: 28
                    iconName: "playlist_add"; iconSize: 16
                    toolTipText: "Put back in the list"
                    onClicked: Network.unhideNetwork(outRow.modelData.ssid)
                }
            }
        }

        // A network that doesn't broadcast its name.
        FooterRow {
            visible: Network.wifiEnabled && !root.addingHidden
            symbol: "add"
            label: "Join a hidden network…"
            onClicked: { root.addingHidden = true; hiddenForm.focusName() }
        }
        HiddenNetworkForm {
            id: hiddenForm
            Layout.fillWidth: true
            Layout.leftMargin: 8; Layout.rightMargin: 8
            visible: Network.wifiEnabled && root.addingHidden
            onDone: root.addingHidden = false
        }
    }

    property bool showLeftOut: false
    property bool addingHidden: false
    // Found while joining: its row in the list asks and reports from here on.
    readonly property bool hiddenFound: Network.hiddenJoinSsid !== "" && Network.wifiNetworks.some(a => a.ssid === Network.hiddenJoinSsid)
    onHiddenFoundChanged: if (hiddenFound) addingHidden = false

    component FooterRow: RippleButton {
        id: footer
        property string symbol: ""
        property string label: ""
        Layout.fillWidth: true
        implicitHeight: 32
        buttonRadius: Appearance.rounding.small
        contentItem: RowLayout {
            spacing: 8
            MaterialSymbol { text: footer.symbol; iconSize: 18; color: Appearance.colors.colSubtext }
            StyledText { Layout.fillWidth: true; text: footer.label; elide: Text.ElideRight; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colSubtext }
        }
    }
}

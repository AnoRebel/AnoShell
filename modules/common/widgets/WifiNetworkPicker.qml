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
    onShownChanged: if (!shown) root._dropPrompt()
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
                    : (netMouse.containsMouse || asking ? (Appearance?.colors.colLayer2 ?? "#2B2930") : "transparent")
                Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(150) } }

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
                                text: modelData.ssid || "(hidden)"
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
                    hoverEnabled: true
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
    }
}

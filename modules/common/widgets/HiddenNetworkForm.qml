import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services

/**
 * Joins a Wi-Fi network that doesn't broadcast its name: the name, a password
 * (empty for an open network) and Connect. The state is Network.join, as for
 * any other network.
 */
ColumnLayout {
    id: root
    signal done()

    readonly property bool mine: Network.hiddenJoinSsid !== "" && Network.join.ssid === Network.hiddenJoinSsid
    readonly property bool joining: mine && Network.join.phase === "joining"
    readonly property string problem: {
        if (Network.hiddenNameError(nameField.text)) return Network.hiddenNameError(nameField.text)
        if (!mine || joining) return ""
        if (Network.join.reason === "Out of range") return "No network with that name answered. Check the spelling: capitals count"
        return Network.join.reason || (Network.join.phase === "password" ? "It needs a password" : "")
    }
    spacing: 6

    property bool _sent: false
    function submit(): void {
        if (nameField.text === "" || joining || Network.hiddenNameError(nameField.text)) return
        const pw = pwField.text
        pwField.text = ""
        root._sent = false // a corrected name drops the last try: that isn't "joined"
        Network.joinHidden(nameField.text, pw)
        root._sent = true
        if (!root.mine) root._finish() // in the list after all: its row carries on
    }
    function _finish(): void { root._sent = false; nameField.text = ""; pwField.text = ""; root.done() }
    function focusName(): void { nameField.forceActiveFocus() }
    // Refused: straight back to the field to correct.
    onJoiningChanged: if (!joining && mine && _sent) (Network.join.phase === "password" ? pwField : nameField).forceActiveFocus()
    // Joined (or dropped): nothing left to do here.
    onMineChanged: if (!mine && _sent) root._finish()

    StyledTextInput {
        id: nameField
        Layout.fillWidth: true
        boxed: true
        readOnly: root.joining // not disabled: that drops the keyboard focus
        onAccepted: pwField.forceActiveFocus()
        Keys.onEscapePressed: root.done()
        StyledText {
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            visible: nameField.text === ""
            text: "Network name"
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        StyledTextInput {
            id: pwField
            Layout.fillWidth: true
            boxed: true
            readOnly: root.joining
            echoMode: TextInput.Password
            onAccepted: root.submit()
            Keys.onEscapePressed: root.done()
            StyledText {
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                visible: pwField.text === ""
                text: "Password (empty if open)"
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
        RippleButton {
            implicitHeight: 28
            leftPadding: 10; rightPadding: 10
            buttonRadius: height / 2
            buttonText: root.joining ? "Connecting…" : "Connect"
            enabled: nameField.text !== "" && !root.joining
            onClicked: root.submit()
        }
    }
    StyledText {
        Layout.fillWidth: true
        visible: root.problem !== ""
        text: root.problem
        wrapMode: Text.WordWrap
        font.pixelSize: Appearance.font.pixelSize.smallest
        color: Appearance.colors.colError
    }
}

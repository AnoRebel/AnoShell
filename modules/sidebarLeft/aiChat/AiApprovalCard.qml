import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * A pending approval (anod's Approval {id, options, detail}) in its chat.
 * Shows everything: the full command, or the path and the whole diff, or the
 * tool's request; long content scrolls inside the card, nothing is cut.
 * Keys (the card focused, or the chat's input while empty): Enter = allow
 * once, Esc = deny; "allow for this chat" needs Ctrl+Enter or a click.
 * Only the answers anod offers are shown; Deny always is.
 */
Rectangle {
    id: root
    property var approval: ({})
    property string engine: ""
    property bool first: false
    readonly property var options: approval?.options ?? ["deny"]
    readonly property var d: approval?.detail ?? null
    readonly property string who: ({ http: "The model", pi: "pi", acp: "Your agent" })[engine] ?? "The agent"
    readonly property string body: {
        if (d === null || d === undefined) return ""
        if (typeof d === "string") return d
        if (d.command) return String(d.command)
        if (d.path) return String(d.path) + (d.diff ? "\n\n" + String(d.diff) : d.content ? "\n\n" + String(d.content) : "")
        if (d.text) return String(d.text)
        return JSON.stringify(d, null, 2)
    }
    readonly property string title: d?.title ? String(d.title)
        : d?.command ? `${who} wants to run a command`
        : d?.path && (d?.diff || d?.content) ? `${who} wants to change a file`
        : d?.path ? `${who} wants to read a file`
        : body ? `${who} wants to use a tool` : `${who} asked for something it can't show`

    implicitHeight: col.implicitHeight + 20
    radius: Appearance?.rounding.normal ?? 12
    color: Appearance?.colors.colLayer1 ?? "#2B2930"
    border.width: activeFocus || first ? 2 : 1
    border.color: activeFocus || first ? (Appearance?.colors.colTertiary ?? "#EFB8C8") : (Appearance?.colors.colOutlineVariant ?? "#49454F")
    activeFocusOnTab: true

    function answer(a) { if (a === "deny" || root.options.indexOf(a) >= 0) Ai.approve(root.approval.id, a) }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) root.answer("deny")
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.answer(event.modifiers & Qt.ControlModifier ? "chat" : "once")
        else return
        event.accepted = true
    }
    MouseArea { anchors.fill: parent; onClicked: root.forceActiveFocus() }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MaterialSymbol { text: "gpp_maybe"; iconSize: 20; color: Appearance?.colors.colTertiary ?? "#EFB8C8" }
            StyledText { Layout.fillWidth: true; wrapMode: Text.Wrap; text: root.title; font.weight: Font.DemiBold }
        }
        StyledText {
            visible: !!root.d?.note
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.d?.note ?? ""
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colSubtext ?? "#999"
        }

        // The full request: wraps anywhere (no line hides off to the side), scrolls when tall.
        Rectangle {
            visible: root.body !== ""
            Layout.fillWidth: true
            implicitHeight: Math.min(bodyText.implicitHeight + 16, 260)
            radius: Appearance?.rounding.small ?? 8
            color: Appearance?.colors.colLayer2 ?? "#2B2930"
            Flickable {
                id: flick
                anchors { fill: parent; margins: 8 }
                clip: true
                contentHeight: bodyText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: StyledScrollBar { policy: flick.contentHeight > flick.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded }
                TextEdit {
                    id: bodyText
                    width: flick.width - 10
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    textFormat: TextEdit.PlainText
                    text: root.body
                    font.family: Appearance?.font.family.mono ?? "monospace"
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    color: Appearance?.m3colors.m3onBackground ?? "#E6E1E5"
                    selectionColor: Appearance?.colors.colPrimary ?? "#65558F"
                }
            }
        }
        StyledText {
            visible: bodyText.implicitHeight + 16 > 260
            text: "Scroll to see all of it"
            font.pixelSize: Appearance?.font.pixelSize.smallest ?? 10
            color: Appearance?.colors.colSubtext ?? "#999"
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6
            RippleButton {
                visible: root.options.indexOf("once") >= 0
                buttonText: "Allow once (Enter)"
                implicitHeight: 32
                buttonRadius: Appearance?.rounding.small ?? 8
                toggled: true
                onClicked: root.answer("once")
            }
            RippleButton {
                visible: root.options.indexOf("chat") >= 0
                buttonText: "Allow for this chat (Ctrl+Enter)"
                implicitHeight: 32
                buttonRadius: Appearance?.rounding.small ?? 8
                colBackground: Appearance?.colors.colSecondaryContainer ?? "#4A4458"
                onClicked: root.answer("chat")
            }
            RippleButton {
                buttonText: "Deny (Esc)"
                implicitHeight: 32
                buttonRadius: Appearance?.rounding.small ?? 8
                colBackground: Appearance?.colors.colErrorContainer ?? "#93000A"
                onClicked: root.answer("deny")
            }
        }
    }
}

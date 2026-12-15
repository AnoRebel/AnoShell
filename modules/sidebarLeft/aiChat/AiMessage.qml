import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * One message of a chat (AiMessageData). Replies show their thinking folded
 * away, a "stopped" mark when cut short and the error under what arrived.
 * Tool steps are one folded line each ("Ran `ls`"); plans are a list.
 * "Fork from here" opens a new tab with the chat up to this message.
 */
Item {
    id: root
    property var messageData: null
    property var chat: null
    readonly property var m: messageData
    readonly property bool isTool: m?.role === "tool"
    readonly property bool isNote: m?.role === "interface"
    readonly property bool canFork: !!m && !m.local && (m.role === "user" || m.role === "assistant")
        && !(chat?.busy ?? true) && chat?.meta.engine !== "acp" && m.state !== "streaming"
    property bool expanded: false
    implicitHeight: loader.implicitHeight

    Loader {
        id: loader
        width: parent.width
        sourceComponent: !root.m ? null : root.isTool ? (root.m.kind === "plan" ? planView : toolView) : root.isNote ? noteView : bubble
    }

    // ── A reply or your message ──
    Component {
        id: bubble
        Rectangle {
            implicitHeight: col.implicitHeight + 14
            radius: Appearance?.rounding.normal ?? 12
            color: root.m.role === "user" ? (Appearance?.colors.colLayer1 ?? "#E5E1EC") : (Appearance?.colors.colSecondaryContainer ?? "#E8DEF8")
            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                spacing: 3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MaterialSymbol { iconSize: 16; color: Appearance?.colors.colSubtext ?? "#999"; text: root.m.role === "user" ? "person" : "neurology" }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                        color: Appearance?.colors.colSubtext ?? "#999"
                        text: root.m.role === "user" ? "You" : (root.m.model || root.chat?.meta.model || "Assistant")
                    }
                    StyledText {
                        visible: root.m.state === "stopped" || root.m.state === "error"
                        text: root.m.state === "stopped" ? "stopped" : "error"
                        font.pixelSize: Appearance?.font.pixelSize.smallest ?? 10
                        color: root.m.state === "error" ? (Appearance?.colors.colError ?? "#ffb4ab") : (Appearance?.colors.colSubtext ?? "#999")
                    }
                    AiMessageControlButton {
                        visible: root.canFork
                        buttonIcon: "call_split"
                        onClicked: Ai.fork(root.m.mid, root.chat.cid)
                        StyledToolTip { text: "Fork from here (a new tab with the chat up to this message)" }
                    }
                    AiMessageControlButton {
                        id: copyBtn
                        visible: root.m.content.length > 0
                        buttonIcon: activated ? "inventory" : "content_copy"
                        onClicked: { Quickshell.clipboardText = root.m.content; activated = true }
                        onHoveredChanged: if (!hovered) activated = false
                        StyledToolTip { text: "Copy" }
                    }
                }

                // Thinking, folded away.
                RippleButton {
                    visible: root.m.thinking.length > 0
                    Layout.fillWidth: true
                    implicitHeight: 26
                    buttonRadius: Appearance?.rounding.small ?? 8
                    onClicked: root.expanded = !root.expanded
                    contentItem: RowLayout {
                        spacing: 4
                        MaterialSymbol { text: root.expanded ? "expand_more" : "chevron_right"; iconSize: 16 }
                        StyledText {
                            Layout.fillWidth: true
                            text: root.m.state === "streaming" && !root.m.content ? "Thinking…" : "Thinking"
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            color: Appearance?.colors.colSubtext ?? "#999"
                        }
                    }
                }
                StyledText {
                    visible: root.expanded && root.m.thinking.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    wrapMode: Text.Wrap
                    text: root.m.thinking
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    color: Appearance?.colors.colSubtext ?? "#999"
                }
                StyledText {
                    visible: root.m.state === "streaming" && !root.m.content && !root.m.thinking
                    text: "Waiting for the reply…"
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    opacity: 0.6
                }
                MessageTextBlock {
                    Layout.fillWidth: true
                    visible: root.m.content.length > 0
                    segmentContent: root.m.content
                    messageData: root.m
                }
                StyledText {
                    visible: root.m.state === "error" && root.m.error.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.m.error
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    color: Appearance?.colors.colError ?? "#ffb4ab"
                }
            }
        }
    }

    // ── The sidebar's own notes (anod's interface messages, model notes, command answers) ──
    Component {
        id: noteView
        RowLayout {
            spacing: 6
            MaterialSymbol {
                Layout.alignment: Qt.AlignTop
                iconSize: 14
                text: root.m.state === "error" || root.m.kind === "error" ? "error" : "info"
                color: root.m.state === "error" || root.m.kind === "error" ? (Appearance?.colors.colError ?? "#ffb4ab") : (Appearance?.colors.colSubtext ?? "#999")
            }
            MessageTextBlock {
                Layout.fillWidth: true
                segmentContent: root.m.content
                messageData: root.m
            }
        }
    }

    // ── A tool step: one folded line ──
    Component {
        id: toolView
        ColumnLayout {
            id: toolCol
            spacing: 2
            readonly property var d: root.m.data ?? {}
            readonly property string line: d.title ? String(d.title)
                : d.command ? `Ran \`${String(d.command).split("\n")[0]}\``
                : d.path ? `${d.name ?? "Used"} ${d.path}` : String(d.name ?? "Tool step")
            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 26
                buttonRadius: Appearance?.rounding.small ?? 8
                onClicked: root.expanded = !root.expanded
                contentItem: RowLayout {
                    spacing: 4
                    MaterialSymbol { text: root.expanded ? "expand_more" : "chevron_right"; iconSize: 16 }
                    MaterialSymbol { text: "build"; iconSize: 14; color: Appearance?.colors.colSubtext ?? "#999" }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: toolCol.line + (toolCol.d.status ? ` · ${toolCol.d.status}` : "")
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                        color: Appearance?.colors.colSubtext ?? "#999"
                    }
                }
            }
            StyledText {
                visible: root.expanded
                Layout.fillWidth: true
                Layout.leftMargin: 20
                wrapMode: Text.WrapAnywhere
                text: JSON.stringify(root.m.data, null, 2)
                font.family: Appearance?.font.family.mono ?? "monospace"
                font.pixelSize: Appearance?.font.pixelSize.smallest ?? 10
                color: Appearance?.colors.colSubtext ?? "#999"
            }
        }
    }

    // ── A plan ──
    Component {
        id: planView
        Rectangle {
            implicitHeight: planCol.implicitHeight + 12
            radius: Appearance?.rounding.small ?? 8
            color: Appearance?.colors.colLayer1 ?? "#2B2930"
            ColumnLayout {
                id: planCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                spacing: 2
                StyledText { text: "Plan"; font.weight: Font.DemiBold; font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12 }
                Repeater {
                    model: Array.isArray(root.m.data) ? root.m.data : (root.m.data?.entries ?? root.m.data?.steps ?? [])
                    StyledText {
                        required property var modelData
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        readonly property string st: typeof modelData === "object" ? String(modelData.status ?? "") : ""
                        text: (st === "completed" || st === "done" ? "☑ " : "☐ ") + (typeof modelData === "object" ? String(modelData.content ?? modelData.text ?? modelData.title ?? "") : String(modelData))
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    }
                }
            }
        }
    }
}

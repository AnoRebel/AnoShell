import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import QtQuick

/**
 * A finished message's text: markdown paragraphs, and fenced code blocks in
 * monospace with a copy button. A plain Column with fixed widths (wrapped text
 * in nested layouts can renegotiate its size without end).
 */
Column {
    id: root
    property string segmentContent: ""
    property var messageData

    // [{code: bool, lang, text}]: text between fences, and each fence's body. An
    // unclosed fence (a stopped reply) runs to the end.
    function segments(s) {
        const out = []
        const re = /^```([\w+-]*)[ \t]*\n([\s\S]*?)(?:^```[ \t]*$\n?|(?![\s\S]))/gm
        let at = 0, m
        while ((m = re.exec(s)) !== null) {
            if (m.index > at) out.push({ code: false, lang: "", text: s.slice(at, m.index) })
            out.push({ code: true, lang: m[1], text: m[2].replace(/\n$/, "") })
            at = re.lastIndex
            if (m[0].length === 0) re.lastIndex++
        }
        if (at < s.length) out.push({ code: false, lang: "", text: s.slice(at) })
        return out.filter(p => p.code || p.text.trim().length)
    }

    spacing: 4

    Repeater {
        model: root.segments(root.segmentContent)

        Loader {
            required property var modelData
            width: root.width
            sourceComponent: modelData.code ? codeBlock : textBlock

            Component {
                id: textBlock
                StyledText {
                    width: root.width
                    text: modelData.text
                    wrapMode: Text.Wrap
                    textFormat: Text.MarkdownText
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    color: root.messageData?.role === "interface"
                        ? Appearance?.colors.colSubtext ?? "#888"
                        : Appearance?.m3colors.m3onBackground ?? "#E6E1E5"
                    onLinkActivated: link => DefaultApps.launch(["xdg-open", link])
                }
            }

            Component {
                id: codeBlock
                Rectangle {
                    width: root.width
                    implicitHeight: codeText.implicitHeight + 32
                    radius: Appearance?.rounding.small ?? 8
                    color: Appearance?.colors.colLayer2 ?? "#2B2930"

                    Row {
                        anchors { top: parent.top; right: parent.right; margins: 4 }
                        spacing: 4
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.lang || "code"
                            font.pixelSize: Appearance?.font.pixelSize.smallest ?? 11
                            opacity: 0.5
                        }
                        RippleButton {
                            implicitWidth: 24; implicitHeight: 24
                            buttonRadius: 12
                            colBackground: "transparent"
                            onClicked: Quickshell.clipboardText = modelData.text
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "content_copy"; iconSize: 14
                                color: Appearance?.colors.colSubtext ?? "#888"
                            }
                        }
                    }

                    StyledText {
                        id: codeText
                        x: 8; y: 24
                        width: parent.width - 16
                        text: modelData.text
                        wrapMode: Text.WrapAnywhere
                        font.family: Appearance?.font.family.mono ?? "monospace"
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13
                        color: Appearance?.m3colors.m3onBackground ?? "#E6E1E5"
                    }
                }
            }
        }
    }
}

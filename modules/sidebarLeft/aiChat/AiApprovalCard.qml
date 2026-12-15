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
 * Enter and Ctrl+Enter do nothing for 700 ms after a card comes to the front
 * or into view, nor when held down (Ai.cardKeyOk); Esc always works.
 * Only the answers anod offers are shown; Deny always is. Behind the security
 * wall a command card may also offer "Run outside the sandbox (once)": click
 * only, never Enter, never remembered.
 * detail (anod/internal/ai/approve.Rules.Card): kind (command|read|write|edit|tool),
 * title?, note?, then command | path + diff/content | text; other fields as lines.
 */
Rectangle {
    id: root
    property var approval: ({})
    property string engine: ""
    property bool first: false
    readonly property var options: approval?.options ?? ["deny"]
    readonly property var d: approval?.detail ?? null
    readonly property bool outsideOffered: options.indexOf("outside") >= 0
    readonly property string who: ({ http: "The model", pi: "pi", acp: "Your agent" })[engine] ?? "The agent"
    // An argv list shows as one shell-quoted line (what would run), never comma-joined.
    function shellQuote(a) {
        const w = String(a)
        return /^[A-Za-z0-9_@%+=:,.\/-]+$/.test(w) ? w : "'" + w.replace(/'/g, "'\\''") + "'"
    }
    // A list stored in a QML var reads back as a sequence, not an Array: test the shape.
    function isList(v) { return v !== null && typeof v === "object" && typeof v.length === "number" }
    readonly property string commandText: d?.command === undefined || d?.command === null ? ""
        : root.isList(d.command) ? Array.from(d.command).map(root.shellQuote).join(" ") : String(d.command)
    readonly property var known: ["title", "kind", "private", "command", "path", "diff", "content", "text", "note"]
    // Every other field (cwd, env names, tool, …) as "name: value" lines under the request.
    readonly property string extras: {
        if (!d || typeof d !== "object" || root.isList(d) || !(d.command || d.path || d.text)) return ""
        return Object.keys(d).filter(k => root.known.indexOf(k) < 0 && d[k] !== null && d[k] !== undefined && d[k] !== "")
            .map(k => `${k}: ${root.isList(d[k]) ? Array.from(d[k]).join(", ") : typeof d[k] === "object" ? JSON.stringify(d[k]) : String(d[k])}`).join("\n")
    }
    readonly property string body: {
        if (d === null || d === undefined) return ""
        if (typeof d === "string") return d
        if (root.commandText) return root.commandText
        if (d.path) return String(d.path) + (d.diff ? "\n\n" + String(d.diff) : d.content ? "\n\n" + String(d.content) : "")
        if (d.text) return String(d.text)
        return JSON.stringify(d, null, 2)
    }
    readonly property string title: d?.title ? String(d.title)
        : d?.kind === "read" && d?.private ? `${who} wants to read private files (${d.private})`
        : d?.kind === "read" ? `${who} wants to read outside your folders`
        : d?.kind === "write" ? `${who} wants to write a file`
        : d?.kind === "edit" ? `${who} wants to change a file`
        : d?.kind === "tool" && d?.tool ? `${who} wants to use ${d.tool}`
        : root.commandText ? `${who} wants to run a command`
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
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { if (Ai.cardKeyOk(event)) root.answer(event.modifiers & Qt.ControlModifier ? "chat" : "once") }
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
            visible: root.extras !== ""
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            text: root.extras
            font.family: Appearance?.font.family.mono ?? "monospace"
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colSubtext ?? "#999"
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
        // Behind the security wall: a command may run outside the sandbox, this once.
        // Click only (no key), never remembered.
        StyledText {
            visible: root.outsideOffered
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "Allow once runs it inside the sandbox. Outside, it runs on your desktop with all your rights."
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colSubtext ?? "#999"
        }
        RippleButton {
            visible: root.outsideOffered
            buttonText: "Run outside the sandbox (once)"
            implicitHeight: 32
            buttonRadius: Appearance?.rounding.small ?? 8
            colBackground: Appearance?.colors.colTertiaryContainer ?? "#633B48"
            onClicked: root.answer("outside")
        }
    }
}

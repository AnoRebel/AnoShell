import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * Conversations: anod's chat index (ai.chats), searchable, grouped by engine
 * and folder, newest first. Picking one opens it in a tab (or switches to it).
 */
Rectangle {
    id: root
    radius: Appearance?.rounding.normal ?? 12
    color: Appearance?.colors.colLayer1 ?? "#2B2930"
    property string query: ""
    onVisibleChanged: if (visible) { query = ""; search.text = ""; search.forceActiveFocus() }

    function _home(p) {
        const h = Quickshell.env("HOME") ?? ""
        return h && String(p).startsWith(h) ? "~" + String(p).slice(h.length) : String(p)
    }
    // Rows: a header per group (engine · folder; groups in order of their newest chat), then its chats.
    readonly property var rows: {
        const q = root.query.trim().toLowerCase()
        const engines = { http: "HTTP", pi: "pi", acp: "Agent" }
        const groups = []
        const byKey = {}
        for (const c of Ai.chats) {
            if (q && !(c.title ?? "").toLowerCase().includes(q) && !(c.model ?? "").toLowerCase().includes(q)) continue
            const key = `${c.engine}\n${c.folder}`
            if (!byKey[key]) { byKey[key] = { label: `${engines[c.engine] ?? c.engine} · ${root._home(c.folder)}`, chats: [] }; groups.push(byKey[key]) }
            byKey[key].chats.push(c)
        }
        const out = []
        for (const g of groups) { out.push({ header: g.label }); for (const c of g.chats) out.push({ chat: c }) }
        return out
    }
    readonly property var rowsShown: rows.map(r => r.header ? `# ${r.header}` : r.chat.title)

    // Over the chat: clicks and the wheel stop here.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }

    ColumnLayout {
        anchors { fill: parent; margins: 8 }
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            StyledText { text: "Conversations"; font.weight: Font.DemiBold; Layout.fillWidth: true }
            ToolbarButton { implicitWidth: 28; implicitHeight: 28; iconName: "close"; iconSize: 16; toolTipText: "Close"; onClicked: Ai.sessionsOpen = false }
        }
        StyledTextInput {
            id: search
            boxed: true
            Layout.fillWidth: true
            Layout.preferredWidth: -1
            onTextChanged: root.query = text
            Keys.onEscapePressed: Ai.sessionsOpen = false
            Keys.onReturnPressed: { const first = root.rows.find(r => r.chat); if (first) Ai.openChat(first.chat.id) }
            StyledText {
                visible: !search.text
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                text: "Search by name or model"
                color: Appearance?.colors.colSubtext ?? "#999"
                font.pixelSize: search.font.pixelSize
            }
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            model: root.rows
            boundsBehavior: Flickable.StopAtBounds
            delegate: Loader {
                required property var modelData
                width: ListView.view.width
                sourceComponent: modelData.header ? headerRow : chatRow
                property var row: modelData
            }
            StyledText {
                visible: !root.rows.length
                anchors.centerIn: parent
                text: Ai.chats.length ? "Nothing matches" : "No conversations yet"
                opacity: 0.6
            }
        }
    }

    Component {
        id: headerRow
        StyledText {
            topPadding: 6
            text: parent.row.header
            elide: Text.ElideMiddle
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            font.weight: Font.DemiBold
            color: Appearance?.colors.colSubtext ?? "#999"
        }
    }
    Component {
        id: chatRow
        RippleButton {
            id: btn
            readonly property var c: parent.row.chat
            readonly property bool isOpen: Ai.tabs.indexOf(c.id) >= 0
            implicitHeight: 40
            buttonRadius: Appearance?.rounding.small ?? 8
            colBackground: isOpen ? (Appearance?.colors.colSecondaryContainer ?? "#4A4458") : "transparent"
            onClicked: Ai.openChat(c.id)
            contentItem: RowLayout {
                spacing: 8
                MaterialSymbol { text: btn.c.mode === "work" ? "construction" : "chat"; iconSize: 16; Layout.leftMargin: 6 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: btn.c.title; font.pixelSize: Appearance?.font.pixelSize.small ?? 14 }
                    StyledText {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: [btn.c.model || "no model", new Date(btn.c.updated * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat),
                            btn.c.state !== "idle" ? btn.c.state : ""].filter(x => x).join(" · ")
                        font.pixelSize: Appearance?.font.pixelSize.smallest ?? 10
                        color: Appearance?.colors.colSubtext ?? "#999"
                    }
                }
            }
        }
    }
}

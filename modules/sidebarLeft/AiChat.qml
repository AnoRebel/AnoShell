import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.sidebarLeft.aiChat
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * The `ai` sidebar panel: chats from anod (services/Ai.qml) as tabs, a header
 * (engine, mode, model, conversations, stats, new chat), the messages with
 * pending approval cards, and the input. Enter sends, Shift+Enter is a new
 * line, "/" lists the commands. While a chat waits on an approval, Enter
 * allows once, Ctrl+Enter allows for the chat and Esc denies.
 */
Item {
    id: root
    property bool sidebarShown: false   // bound by PanelSlot: the sidebar holding this is open
    property string widthClass: "regular"
    readonly property bool shownNow: root.sidebarShown && root.visible
    readonly property var chat: Ai.currentChat
    readonly property bool busy: root.chat?.busy ?? false
    readonly property var approvals: root.chat?.approvals ?? []
    // The move card's text (/cd on a started chat): what happens, before anything does.
    function moveText(meta, folder) {
        const what = meta?.engine === "pi"
            ? "pi forks this conversation into that folder and carries on there with everything said so far; the copy in the old folder stays as it was."
            : meta?.engine === "acp" ? "Your agent starts a new session in that folder, and AnoShell hands it the conversation so far as text."
            : "The chat carries on there."
        return `Move "${meta?.title ?? "this chat"}" to ${folder}? ${what} Nothing changes until you choose Move it.`
    }
    property real padding: 4

    Component.onCompleted: Ai.register(root, true)
    Component.onDestruction: Ai.register(root, false)
    onFocusChanged: focus => { if (focus) input.forceActiveFocus() }
    // Opening the sidebar on this panel puts the cursor in the message field.
    onShownNowChanged: { if (shownNow) { Qt.callLater(() => input.forceActiveFocus()); root.armCard(); root.takeDraft() } }
    // Text handed over by another part of the shell (Ai.draftText).
    function takeDraft() {
        if (!root.shownNow || Ai.draft === "") return
        const t = Ai.draft
        Ai.draft = ""
        input.text = input.text.trim() ? `${input.text}\n${t}` : t
        input.cursorPosition = input.length
    }
    Connections { target: Ai; function onDraftChanged() { root.takeDraft() } }
    // A card's Enter waits 700 ms after it becomes the front card or comes into view.
    readonly property string frontCard: root.approvals.length ? root.approvals[0].id : ""
    onFrontCardChanged: root.armCard()
    function armCard() { Ai.cardArmedAt = Date.now() + 700 }

    // ── A small menu (new chat, models, a tab's actions) ──
    property var menuItems: []      // [{ label, icon, run, checked? }]
    property bool menuOpen: false
    readonly property string _current: Ai.current
    on_CurrentChanged: root.menuOpen = false
    // A long menu (a provider's models) gets a search box; `keep: true` items always show.
    property string menuQuery: ""
    readonly property bool menuSearchable: root.menuItems.length > 8
    readonly property var menuShown: {
        const words = root.menuQuery.toLowerCase().split(/\s+/).filter(w => w)
        if (!words.length) return root.menuItems
        return root.menuItems.filter(i => i.keep || words.every(w => String(i.label).toLowerCase().includes(w)))
    }
    function openMenu(items, anchorItem) {
        root.menuQuery = ""
        menuSearch.text = ""
        root.menuItems = items
        if (items.length > 8) Qt.callLater(() => menuSearch.forceActiveFocus())
        const p = anchorItem.mapToItem(root, 0, anchorItem.height)
        menu.x = Math.max(6, Math.min(root.width - menu.width - 6, p.x + anchorItem.width - menu.width))
        menu.y = Math.max(6, Math.min(p.y + 4, root.height - menu.height - 6))
        root.menuOpen = true
    }

    function openNew() { Ai.loadAgents(); header.openNew() }
    function openModels() {
        if ((!Ai.models.length || Ai.modelsEngine !== Ai.pickerEngine) && !Ai.modelsLoading) Ai.loadModels(false)
        header.openModels()
    }

    function submit() {
        const text = input.text
        if (!text.trim()) return
        if (Ai.creating && !Ai.currentChat) return   // the first chat is still starting: keep the text
        input.text = ""   // setting the text resets the undo history: Ctrl+Z can't bring back a /key
        Ai.input(text)
        list.toEnd()
    }

    // For the rig test (`ai state`): what the panel shows.
    function dump() {
        return {
            header: header.summary, stats: stats.visible, stop: stopBtn.visible, send: sendBtn.visible && sendBtn.enabled,
            banner: banner.visible ? bannerText.text : "", placeholder: placeholder.visible,
            sessions: sessions.item ? sessions.item.rowsShown : null, cards: root.approvals.length, cardTexts: list.footerItem ? list.footerItem.bodies() : [], menu: root.menuOpen ? root.menuItems.map(i => i.label) : null,
            tabs: tabs.titles, messageRows: list.count, interrupted: root.chat?.state === "interrupted", inputEnabled: input.enabled, inputLength: input.length, canUndo: input.canUndo,
            statsRows: stats.item ? stats.item.rows.reduce((o, r) => { o[r[0]] = r[1]; return o }, {}) : null
        }
    }

    ColumnLayout {
        anchors { fill: parent; margins: root.padding }
        spacing: root.padding

        AiTabs {
            id: tabs
            Layout.fillWidth: true
            visible: Ai.available && Ai.tabs.length > 0
            view: root
        }

        AiHeader {
            id: header
            Layout.fillWidth: true
            visible: Ai.available
            view: root
        }

        Loader {
            id: stats
            Layout.fillWidth: true
            active: Ai.available && Ai.showStats && root.chat !== null
            visible: active
            sourceComponent: AiStats { chat: root.chat }
        }

        // anod down, a problem with no chat to show it in, or "close a working chat?"
        Rectangle {
            id: banner
            Layout.fillWidth: true
            visible: !Ai.available || Ai.notice !== "" || Ai.closeAsk !== ""
            implicitHeight: bannerCol.implicitHeight + 16
            radius: Appearance?.rounding.small ?? 8
            color: !Ai.available || Ai.notice ? (Appearance?.colors.colErrorContainer ?? "#93000A") : (Appearance?.colors.colSecondaryContainer ?? "#4A4458")
            ColumnLayout {
                id: bannerCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 8 }
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialSymbol { text: !Ai.available ? "cloud_off" : Ai.closeAsk ? "help" : "error"; iconSize: 18 }
                    StyledText {
                        id: bannerText
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                        text: !Ai.available ? "anod (AnoShell's background service) isn't running, so AI chat can't work right now. It reconnects on its own when anod starts."
                            : Ai.closeAsk && Ai.askKind === "move" ? root.moveText(Ai.open[Ai.closeAsk]?.meta, Ai.askFolder)
                            : Ai.closeAsk ? `"${Ai.open[Ai.closeAsk]?.meta.title ?? "This chat"}" is still working. ${Ai.askKind === "clear" ? "Stop the reply and start over?" : "Close it and stop the reply?"}`
                            : Ai.notice
                    }
                    ToolbarButton {
                        visible: Ai.available && Ai.notice !== "" && Ai.closeAsk === ""
                        iconName: "close"; iconSize: 16; implicitWidth: 28; implicitHeight: 28
                        toolTipText: "Dismiss"
                        onClicked: Ai.notice = ""
                    }
                }
                RowLayout {
                    visible: Ai.closeAsk !== ""
                    Layout.alignment: Qt.AlignRight
                    spacing: 6
                    RippleButton {
                        buttonText: Ai.askKind === "move" ? "Keep it here" : "Keep it"
                        implicitHeight: 30
                        buttonRadius: Appearance?.rounding.small ?? 8
                        onClicked: Ai.answerAsk(false)
                    }
                    RippleButton {
                        buttonText: Ai.askKind === "move" ? "Move it" : Ai.askKind === "clear" ? "Stop and start over" : "Stop and close"
                        implicitHeight: 30
                        buttonRadius: Appearance?.rounding.small ?? 8
                        colBackground: Ai.askKind === "move" ? (Appearance?.colors.colPrimaryContainer ?? "#4F378B") : (Appearance?.colors.colErrorContainer ?? "#93000A")
                        onClicked: Ai.answerAsk(true)
                    }
                }
            }
        }

        // Messages, with the chat's pending approvals under them.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                anchors.fill: parent
                clip: true
                spacing: 6
                visible: Ai.available && root.chat !== null
                model: root.chat?.rows ?? null
                boundsBehavior: Flickable.StopAtBounds
                // Follows a streaming reply while you're at the bottom.
                property bool follow: true
                onMovementEnded: follow = atYEnd
                onContentHeightChanged: if (follow) Qt.callLater(toEnd)
                function toEnd() { follow = true; positionViewAtEnd() }
                onModelChanged: Qt.callLater(toEnd)
                ScrollBar.vertical: StyledScrollBar {
                    // Dragging the bar is a move too: it stops following, and letting go at the end resumes.
                    onPressedChanged: list.follow = !pressed && list.atYEnd
                }

                delegate: AiMessage {
                    required property string mid
                    width: list.width
                    messageData: root.chat?.byId[mid] ?? null
                    chat: root.chat
                }
                footer: Column {
                    width: list.width
                    function bodies() { const out = []; for (let i = 0; i < cards.count; i++) { const c = cards.itemAt(i); if (c) out.push({ title: c.title, body: c.body, extras: c.extras, outside: c.outsideOffered }) } return out }
                    topPadding: cards.count || interrupted.visible ? 6 : 0
                    spacing: 6
                    // anod restarted mid-turn: say so instead of leaving a reply hanging.
                    StyledText {
                        id: interrupted
                        visible: root.chat?.state === "interrupted"
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "This turn was cut off when anod restarted. Send a message to go on."
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                        color: Appearance?.colors.colSubtext ?? "#999"
                    }
                    Repeater {
                        id: cards
                        model: root.approvals
                        AiApprovalCard {
                            required property var modelData
                            required property int index
                            width: list.width
                            approval: modelData
                            engine: root.chat?.meta.engine ?? ""
                            first: index === 0
                        }
                    }
                }
            }
            ScrollEdgeFade { target: list }

            // Nothing open yet.
            ColumnLayout {
                id: placeholder
                visible: Ai.available && root.chat === null && !sessions.visible
                anchors.centerIn: parent
                width: parent.width - 24
                spacing: 8
                MaterialSymbol { text: "neurology"; iconSize: 48; color: Appearance?.colors.colPrimary ?? "#65558F"; Layout.alignment: Qt.AlignHCenter }
                StyledText { text: "AI chat"; font.pixelSize: Appearance?.font.pixelSize.huger ?? 22; font.weight: Font.DemiBold; Layout.alignment: Qt.AlignHCenter }
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    opacity: 0.6
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    text: Ai.creating ? "Starting a chat…" : "Type a message to start a chat, or open an earlier one from Conversations. \"/\" lists the commands."
                }
                RippleButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: Ai.chats.length > 0
                    buttonText: "Conversations"
                    implicitHeight: 32
                    buttonRadius: Appearance?.rounding.small ?? 8
                    onClicked: { Ai.sessionsOpen = true; Ai.refreshChats() }
                }
            }

            Loader {
                id: sessions
                anchors.fill: parent
                active: Ai.available && Ai.sessionsOpen
                visible: active
                sourceComponent: AiSessions {}
            }
        }

        // Command suggestions
        Flow {
            Layout.fillWidth: true
            visible: input.text.startsWith("/") && input.text.indexOf(" ") < 0
            spacing: 4
            Repeater {
                model: parent.visible ? Ai.commands.filter(c => c.name.startsWith(input.text.substring(1))) : []
                RippleButton {
                    required property var modelData
                    buttonText: `/${modelData.name}`
                    buttonRadius: Appearance?.rounding.verysmall ?? 4
                    implicitHeight: 26
                    colBackground: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"
                    onClicked: { input.text = `/${modelData.name} `; input.cursorPosition = input.text.length; input.forceActiveFocus() }
                    StyledToolTip { text: modelData.description }
                }
            }
        }

        // Input
        Rectangle {
            Layout.fillWidth: true
            radius: Appearance?.rounding.normal ?? 12
            color: Appearance?.colors.colLayer2 ?? "#2B2930"
            implicitHeight: Math.max(inputRow.implicitHeight + 10, 45)

            RowLayout {
                id: inputRow
                anchors { fill: parent; margins: 5 }
                spacing: 0

                StyledTextArea {
                    id: input
                    Layout.fillWidth: true
                    enabled: Ai.available
                    wrapMode: TextArea.Wrap
                    padding: 10
                    placeholderText: root.approvals.length ? (root.approvals[0].options.indexOf("chat") >= 0 ? "Enter: allow once · Ctrl+Enter: for this chat · Esc: deny"
                            : root.approvals[0].options.indexOf("once") >= 0 ? "Enter: allow once · Esc: deny" : "Esc: deny")
                        : root.busy ? "Working… (Stop to cut it short)" : "Message… \"/\" for commands"
                    background: null

                    Keys.onPressed: event => {
                        const enter = event.key === Qt.Key_Enter || event.key === Qt.Key_Return
                        // A pending approval takes the keys while the field is empty.
                        if (root.approvals.length && input.text === "" && (enter || event.key === Qt.Key_Escape)) {
                            const a = root.approvals[0]
                            event.accepted = true
                            if (enter && !Ai.cardKeyOk(event)) return
                            if (event.key === Qt.Key_Escape) Ai.approve(a.id, "deny")
                            else if (event.modifiers & Qt.ControlModifier) { if (a.options.indexOf("chat") >= 0) Ai.approve(a.id, "chat") }
                            else if (a.options.indexOf("once") >= 0) Ai.approve(a.id, "once")
                            event.accepted = true
                            return
                        }
                        if (!enter) {
                            if (event.key === Qt.Key_PageUp) { list.flick(0, 1500); event.accepted = true }
                            else if (event.key === Qt.Key_PageDown) { list.flick(0, -1500); event.accepted = true }
                            return
                        }
                        if (event.modifiers & Qt.ShiftModifier) input.insert(input.cursorPosition, "\n")
                        else root.submit()
                        event.accepted = true
                    }
                }

                RippleButton {
                    id: stopBtn
                    visible: root.busy
                    Layout.alignment: Qt.AlignTop
                    Layout.rightMargin: 5
                    implicitWidth: 40; implicitHeight: 40
                    buttonRadius: Appearance?.rounding.small ?? 8
                    colBackground: Appearance?.colors.colErrorContainer ?? "#93000A"
                    onClicked: Ai.stop()
                    contentItem: MaterialSymbol { horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; iconSize: 22; text: "stop"; fill: 1 }
                    StyledToolTip { text: "Stop (keeps what arrived)" }
                }
                RippleButton {
                    id: sendBtn
                    visible: !root.busy
                    Layout.alignment: Qt.AlignTop
                    Layout.rightMargin: 5
                    implicitWidth: 40; implicitHeight: 40
                    buttonRadius: Appearance?.rounding.small ?? 8
                    enabled: Ai.available && input.text.length > 0
                    toggled: enabled
                    onClicked: root.submit()
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        iconSize: 22
                        color: sendBtn.enabled ? Appearance?.m3colors.m3onPrimary ?? "white" : Appearance?.colors.colOnLayer2Disabled ?? "#666"
                        text: "arrow_upward"
                    }
                }
            }
        }
    }

    // Click outside the menu closes it.
    MouseArea { anchors.fill: parent; visible: root.menuOpen; onClicked: root.menuOpen = false }
    Rectangle {
        id: menu
        visible: root.menuOpen
        z: 10
        width: Math.min(280, root.width - 12)
        height: Math.min(menuCol.implicitHeight + (root.menuSearchable ? menuSearch.height + 6 : 0) + 8, root.height * 0.6)
        radius: Appearance?.rounding.normal ?? 12
        color: Appearance?.colors.colLayer2 ?? "#2B2930"
        border.width: 1
        border.color: Appearance?.colors.colOutlineVariant ?? "#49454F"
        StyledTextInput {
            id: menuSearch
            visible: root.menuSearchable
            boxed: true
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
            onTextChanged: root.menuQuery = text
            Keys.onEscapePressed: root.menuOpen = false
            Keys.onReturnPressed: {
                const first = root.menuShown.find(i => i.run && !i.keep)
                if (first) { root.menuOpen = false; Qt.callLater(first.run) }
            }
            StyledText {
                visible: !menuSearch.text
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                text: `Search ${root.menuItems.length} items`
                color: Appearance?.colors.colSubtext ?? "#999"
                font.pixelSize: menuSearch.font.pixelSize
            }
        }
        Flickable {
            anchors { fill: parent; margins: 4; topMargin: root.menuSearchable ? menuSearch.height + 10 : 4 }
            clip: true
            contentHeight: menuCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: menuCol
                width: parent.width
                Repeater {
                    model: root.menuShown
                    RippleButton {
                        required property var modelData
                        width: menuCol.width
                        implicitHeight: 34
                        enabled: !!modelData.run
                        buttonRadius: Appearance?.rounding.small ?? 6
                        onClicked: { root.menuOpen = false; const run = modelData.run; Qt.callLater(run) }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: modelData.icon ?? ""; iconSize: 18; Layout.leftMargin: 6; fill: modelData.checked ? 1 : 0 }
                            StyledText {
                                text: modelData.label; Layout.fillWidth: true; elide: Text.ElideMiddle
                                opacity: modelData.run ? 1 : 0.6
                                font.weight: modelData.checked ? Font.DemiBold : Font.Normal
                            }
                        }
                    }
                }
            }
        }
    }
}

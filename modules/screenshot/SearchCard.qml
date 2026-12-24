import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Search a picture's text (services/ScreenSearch.qml): pick, open, paste or
 * drop an image or a link, correct the text read from it, then search the web
 * or hand it to the AI.
 */
Scope {
    id: root
    readonly property var sources: [
        { id: "region", icon: "screenshot_region", label: "Region", key: "Ctrl+1" },
        { id: "window", icon: "select_window", label: "Window", key: "Ctrl+2" },
        { id: "screen", icon: "desktop_windows", label: "Screen", key: "Ctrl+3" },
        { id: "all", icon: "fullscreen", label: "All screens", key: "Ctrl+4" },
        { id: "file", icon: "folder_open", label: "File", key: "Ctrl+O" },
        { id: "paste", icon: "content_paste", label: "Paste", key: "Ctrl+V" }
    ]

    PanelWindow {
        id: win
        readonly property bool up: ScreenSearch.open && !Screenshot.preparing && !Screenshot.busy
        visible: up || card.opacity > 0.01
        screen: Quickshell.screens.find(s => s.name === CompositorService.focusedMonitorName) ?? Quickshell.screens[0]
        color: "transparent"
        exclusionMode: ExclusionMode.Normal
        WlrLayershell.namespace: "quickshell:screenSearch"
        WlrLayershell.layer: WlrLayer.Overlay
        // It holds the keyboard while there is text to edit, while you point at it and
        // for its first seconds; otherwise other windows can have it.
        property bool grab: false
        WlrLayershell.keyboardFocus: !up || ScreenSearch.choosing || ScreenSearch.passive ? WlrKeyboardFocus.None
            : grab || hover.hovered || field.text !== "" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        onUpChanged: {
            if (up) { grab = true; ungrab.restart(); field.forceActiveFocus(); idle.restart() }
            else idle.stop()
        }
        Timer { id: ungrab; interval: 8000; onTriggered: win.grab = false }
        // The whole screen (only the card takes the pointer), so the card can be moved.
        anchors { top: true; bottom: true; left: true; right: true }
        mask: Region { x: card.x; y: card.y; width: card.width; height: card.height }

        Connections {
            target: ScreenSearch
            function onOpenChanged() { if (ScreenSearch.open) field.text = "" }
            function onGotText(text) { field.text = text; field.selectAll(); field.forceActiveFocus() }
        }
        // It never stays in the way: 15 s after the last edit, a minute while empty.
        Timer {
            id: idle
            interval: field.text !== "" && !ScreenSearch.passive ? 15000 : 60000
            onTriggered: if (hover.hovered || drop.containsDrag || ScreenSearch.busy || ScreenSearch.choosing) restart(); else ScreenSearch.close()
        }

        SurfaceMaterial {
            id: card
            surface: "screenshot"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 24
            width: 500
            height: col.implicitHeight + 24
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainer
            opacity: win.up ? 1 : 0
            transform: Translate { y: win.up ? 0 : -24; Behavior on y { MotionSpring { token: "settle" } } }
            // Out at once before a capture, so it isn't in the picture.
            Behavior on opacity { enabled: !Screenshot.preparing && !Screenshot.busy; Anim {} }
            HoverHandler {
                id: hover
                property point from
                onHoveredChanged: { from = point.position; if (win.up) idle.restart() }
                // Moved, not just under a card that opened there by itself.
                onPointChanged: if (hovered && ScreenSearch.passive && Math.hypot(point.position.x - from.x, point.position.y - from.y) > 6) { ScreenSearch.passive = false; field.forceActiveFocus() }
            }

            DropArea {
                id: drop
                anchors.fill: parent
                onEntered: drag => {
                    if (drag.hasUrls || drag.hasText) drag.accept(Qt.CopyAction); else drag.accepted = false
                }
                onDropped: d => {
                    // A picture dragged out of a web page: its link needn't look like one.
                    const picture = /<img\b/i.test(d.html) || Array.from(d.formats).some(f => /^image\/|moz-file-promise/.test(f))
                    if (d.hasUrls && d.urls.length) ScreenSearch.take(d.urls[0], picture)
                    else if (d.hasText) ScreenSearch.take(d.text)
                    d.accept(Qt.CopyAction)
                }
            }

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    StyledText { Layout.fillWidth: true; text: "Search a picture"; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer1 }
                    ToolbarButton { iconName: "close"; iconSize: 18; toolTipText: "Close (Esc)"; onClicked: ScreenSearch.close() }
                }

                // Where the picture comes from.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: root.sources
                        delegate: RippleButton {
                            id: src
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 10
                            implicitHeight: 54
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colLayer2
                            enabled: !ScreenSearch.busy && !ScreenSearch.choosing
                            Accessible.name: modelData.label
                            onClicked: ScreenSearch.from(modelData.id)
                            contentItem: ColumnLayout {
                                spacing: 0
                                MaterialSymbol { Layout.alignment: Qt.AlignHCenter; text: src.modelData.icon; iconSize: 20; color: Appearance.colors.colOnLayer1 }
                                StyledText { Layout.alignment: Qt.AlignHCenter; text: src.modelData.label; font.pixelSize: Appearance.font.pixelSize.smallest; color: Appearance.colors.colSubtext }
                            }
                            StyledToolTip { text: src.modelData.key; visible: src.hovered }
                        }
                    }
                }

                // The picture, once there is one.
                Rectangle {
                    visible: ScreenSearch.image !== ""
                    Layout.fillWidth: true
                    Layout.preferredHeight: 110
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    clip: true
                    Image {
                        anchors.fill: parent; anchors.margins: 4
                        source: ScreenSearch.image ? "file://" + ScreenSearch.image.split("/").map(encodeURIComponent).join("/") : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true; cache: false
                        sourceSize.width: 960
                    }
                }

                // Each piece of text found: click one (or All) to work on it below,
                // or copy, search or ask about it right here.
                ListView {
                    id: list
                    visible: ScreenSearch.blocks.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(contentHeight, 176)
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: ScreenSearch.blocks.length ? ["", ...ScreenSearch.blocks] : []
                    delegate: Rectangle {
                        id: block
                        required property string modelData
                        required property int index
                        readonly property bool all: index === 0
                        readonly property string whole: all ? ScreenSearch.allText : modelData
                        width: list.width
                        height: 34
                        radius: Appearance.rounding.small
                        color: field.text === whole ? Appearance.colors.colLayer2 : blockHover.hovered ? Appearance.colors.colLayer1 : "transparent"
                        HoverHandler { id: blockHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { field.text = block.whole; field.forceActiveFocus() } }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 2 }
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: block.all ? `All ${ScreenSearch.blocks.length} pieces of text` : block.modelData
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: block.all ? Font.DemiBold : Font.Normal
                                color: Appearance.colors.colOnLayer1
                            }
                            ToolbarButton { implicitWidth: 30; implicitHeight: 30; iconName: "content_copy"; iconSize: 16; toolTipText: "Copy"; onClicked: ScreenSearch.copy(block.whole) }
                            ToolbarButton { implicitWidth: 30; implicitHeight: 30; iconName: ScreenSearch.linkIn(block.whole) ? "open_in_new" : "search"; iconSize: 16; toolTipText: ScreenSearch.linkIn(block.whole) ? "Open link" : "Search online"; onClicked: ScreenSearch.search(block.whole) }
                            ToolbarButton { visible: ScreenSearch.ai; implicitWidth: 30; implicitHeight: 30; iconName: "auto_awesome"; iconSize: 16; toolTipText: "Ask the AI"; onClicked: ScreenSearch.askAi("", block.whole) }
                        }
                    }
                }

                // The text; also where you type, or drop onto.
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(44, Math.min(140, field.implicitHeight + 20))
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    border.width: drop.containsDrag ? 2 : 1
                    border.color: drop.containsDrag || field.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                    Flickable {
                        id: flick
                        anchors.fill: parent; anchors.margins: 10
                        contentHeight: field.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        TextEdit {
                            id: field
                            width: flick.width
                            height: Math.max(implicitHeight, flick.height)
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            selectByMouse: true
                            color: Appearance.colors.colOnLayer1
                            selectionColor: Appearance.colors.colPrimary
                            selectedTextColor: Appearance.m3colors.m3onPrimary
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.small
                            onTextChanged: { ScreenSearch.text = text; if (win.up) idle.restart() }
                            Keys.onPressed: e => {
                                const ctrl = e.modifiers & Qt.ControlModifier
                                e.accepted = true
                                if (e.key === Qt.Key_Escape) ScreenSearch.close()
                                else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) ScreenSearch.search(field.text)
                                else if (ctrl && e.key >= Qt.Key_1 && e.key <= Qt.Key_4) ScreenSearch.from(root.sources[e.key - Qt.Key_1].id)
                                else if (ctrl && e.key === Qt.Key_O) ScreenSearch.from("file")
                                else if (ctrl && e.key === Qt.Key_V && field.text === "") ScreenSearch.from("paste")
                                else e.accepted = false
                            }
                        }
                    }
                    StyledText {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                        visible: field.text === ""
                        elide: Text.ElideRight
                        text: drop.containsDrag ? "Drop it here" : ScreenSearch.busy ? ScreenSearch.note : "Drop or paste an image or a link, or type"
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: ScreenSearch.note !== "" && !ScreenSearch.busy
                    text: ScreenSearch.note
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: field.text.trim() !== ""
                    spacing: 4
                    RippleButton {
                        implicitHeight: 34; buttonRadius: 17
                        toggled: true
                        buttonText: ScreenSearch.linkIn(field.text) ? "Open link" : "Search online"
                        onClicked: ScreenSearch.search(field.text)
                    }
                    Item { Layout.fillWidth: true }
                    ToolbarButton { iconName: "content_copy"; iconSize: 18; toolTipText: "Copy"; onClicked: ScreenSearch.copy(field.text) }
                    ToolbarButton { iconName: "note_add"; iconSize: 18; toolTipText: "Add to note"; onClicked: ScreenSearch.note = Notepad.appendText(field.text) ? "Added to the note" : "Turn on the notepad or the scratchpad first (Settings → Sidebars)" }
                }
                // The AI, when it can be used.
                RowLayout {
                    Layout.fillWidth: true
                    visible: ScreenSearch.ai && field.text.trim() !== ""
                    spacing: 4
                    Repeater {
                        model: ScreenSearch.aiActions
                        delegate: RippleButton {
                            id: act
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 10
                            implicitHeight: 34; buttonRadius: 17
                            colBackground: Appearance.colors.colLayer2
                            Accessible.name: `AI: ${modelData.label}`
                            onClicked: ScreenSearch.askAi(modelData.words, field.text)
                            contentItem: RowLayout {
                                spacing: 6
                                Item { Layout.fillWidth: true }
                                MaterialSymbol { text: act.modelData.icon; iconSize: 16; color: Appearance.colors.colPrimary }
                                StyledText { text: act.modelData.label; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer1 }
                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                }
            }
        }

        PanelDragHandle { panelCard: card; key: "screenSearch" }
    }

    IpcHandler {
        target: "screenSearch"
        function toggle(): void { ScreenSearch.toggle() }
        function open(): void { ScreenSearch.show() }
        function close(): void { ScreenSearch.close() }
        // region | window | screen | all | file | paste, without the first step.
        function from(source: string): string { return ScreenSearch.from(source) ? "ok" : "unknown source" }
        // A link, a file:// address or text, as if dropped on the card.
        function take(what: string): string { return ScreenSearch.takeScripted(what) }
        // A file `anos lookup` wrote (use that command, not this).
        function piped(path: string): string { return ScreenSearch.piped(path) }
        function state(): string { return JSON.stringify({ open: ScreenSearch.open, up: win.up, busy: ScreenSearch.busy, text: field.text, note: ScreenSearch.note, image: ScreenSearch.image, focus: field.activeFocus, blocks: ScreenSearch.blocks, ai: ScreenSearch.ai, drag: drop.containsDrag, passive: ScreenSearch.passive, x: card.x, y: card.y }) }
    }
}

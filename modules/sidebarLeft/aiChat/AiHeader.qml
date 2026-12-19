import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * The current chat's header: engine · mode, its model (click: pick another,
 * from ai.models), the folder of a work chat, then Conversations, the stats
 * toggle and "new chat" (engine and mode).
 */
Rectangle {
    id: root
    required property var view          // AiChat, for its menu
    readonly property var meta: Ai.currentChat?.meta ?? null
    readonly property string engineName: ({ http: "HTTP", pi: "pi", acp: "Agent" })[meta?.engine] ?? (meta?.engine ?? "")
    readonly property string summary: meta ? [engineName, meta.mode, meta.model || ({ pi: "pi's default model", acp: "no agent" })[meta.engine] || "no model"].concat(meta.mode === "work" ? [meta.folder] : []).concat(meta.mode === "work" ? [root.wall ? "sandbox" : "safety net"] : root.chatOnly ? ["chat only"] : []).join(" · ") : ""
    // An ACP agent in chat mode: AnoShell refuses its requests, but its own built-in tools may run (in an empty folder).
    readonly property bool chatOnly: meta?.engine === "acp" && meta?.mode !== "work"
    // A work chat behind the security wall (ai.protection "wall"; "sandbox" is its older name).
    readonly property bool wall: meta?.mode === "work" && (meta?.protection === "wall" || meta?.protection === "sandbox")
    implicitHeight: row.implicitHeight + 8
    radius: Appearance?.rounding.small ?? 8
    color: Appearance?.colors.colLayer2 ?? "#2B2930"

    function _home(p) {
        const h = Quickshell.env("HOME") ?? ""
        return h && String(p).startsWith(h) ? "~" + String(p).slice(h.length) : String(p)
    }
    function openModels() {
        const items = []
        const cur = root.meta?.model ?? ""
        if (Ai.modelsEngine !== Ai.pickerEngine && !Ai.modelsLoading) Ai.loadModels(false)
        if (Ai.modelsLoading) items.push({ label: "Listing models…", icon: "hourglass_top" })
        else if (Ai.modelsError) items.push({ label: Ai.modelsError, icon: "error" })
        else if (!Ai.models.length) items.push({ label: Ai.modelsEngine === "pi" ? "No models: log pi in (pi auth in a terminal)"
            : Ai.modelsEngine === "acp" ? "No agents: set one up in Settings → Services → AI: your agents"
            : "No models: add a provider key (/key) or start Ollama", icon: "info" })
        for (const m of Ai.models)
            items.push({ label: m, icon: m === cur ? "check_circle" : "neurology", checked: m === cur,
                run: m === cur || Ai.currentChat?.busy ? null : () => Ai.currentChat ? Ai.setModel(m) : Ai.newChat({ model: m }) })
        items.push({ label: "Refresh the list", icon: "refresh", keep: true, run: () => { Ai.loadModels(true); Qt.callLater(root.openModels) } })
        root.view.openMenu(items, modelBtn)
    }
    // The new-chat menu: HTTP, pi, then each ACP agent (chat and work).
    function openNew() {
        const items = [
            { label: "Chat (HTTP provider)", icon: "chat", run: () => Ai.newChat({ engine: "http", mode: "chat" }) },
            { label: "Chat (pi)", icon: "chat", run: () => Ai.newChat({ engine: "pi", mode: "chat" }) },
            { label: "Work (pi), safety net", icon: "construction", run: () => Ai.newChat({ engine: "pi", mode: "work", protection: "net" }) },
            { label: "Work (pi), sandbox", icon: "shield", run: () => Ai.newChat({ engine: "pi", mode: "work", protection: "wall" }) }
        ]
        for (const a of Ai.agents) items.push(
            { label: `Chat (${a})`, icon: "smart_toy", run: () => Ai.newChat({ engine: "acp", mode: "chat", model: a }) },
            { label: `Work (${a}), safety net`, icon: "construction", run: () => Ai.newChat({ engine: "acp", mode: "work", model: a, protection: "net" }) },
            { label: `Work (${a}), sandbox`, icon: "shield", run: () => Ai.newChat({ engine: "acp", mode: "work", model: a, protection: "wall" }) })
        if (!Ai.agents.length) items.push({ label: "Your agent: none set up (Settings → Services → AI: your agents)", icon: "info" })
        root.view.openMenu(items, newBtn)
    }
    // A list that arrives while its menu is open fills it in.
    Connections {
        target: Ai
        function onAgentsChanged() { if (root.view.menuOpen && root.view.menuItems.some(i => i.label === "Chat (HTTP provider)")) root.openNew() }
    }
    Connections {
        target: Ai
        function onModelsChanged() { if (root.view.menuOpen && root.view.menuItems.some(i => i.label === "Refresh the list")) root.openModels() }
        function onModelsLoadingChanged() { if (root.view.menuOpen && root.view.menuItems.some(i => i.label === "Refresh the list")) root.openModels() }
    }

    RowLayout {
        id: row
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 4 }
        spacing: 4

        StyledText {
            visible: root.meta !== null
            text: `${root.engineName} · ${root.meta?.mode ?? ""}${root.meta?.mode === "work" ? (root.wall ? " · sandbox" : " · safety net") : root.chatOnly ? " · chat only" : ""}`
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colSubtext ?? "#999"
        }
        RippleButton {
            id: modelBtn
            Layout.fillWidth: true
            Layout.minimumWidth: 60
            implicitHeight: 30
            buttonRadius: Appearance?.rounding.small ?? 8
            onClicked: root.view.openModels()
            contentItem: RowLayout {
                spacing: 4
                MaterialSymbol { text: "neurology"; iconSize: 16; Layout.leftMargin: 4; color: Appearance?.colors.colPrimary ?? "#65558F" }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    text: root.meta ? (root.meta.model || ({ pi: "pi's default model", acp: "No agent (set one up)" })[root.meta.engine] || "No model (add a key)") : "Model"
                }
                MaterialSymbol { text: "expand_more"; iconSize: 16 }
            }
            StyledToolTip { text: "Model for this chat" }
        }
        StyledText {
            visible: root.meta?.mode === "work"
            Layout.maximumWidth: 120
            elide: Text.ElideLeft
            text: root._home(root.meta?.folder ?? "")
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            color: Appearance?.colors.colSubtext ?? "#999"
        }
        ToolbarButton {
            implicitWidth: 30; implicitHeight: 30
            iconName: "forum"; iconSize: 18
            iconFill: Ai.sessionsOpen ? 1 : 0
            colBackground: Ai.sessionsOpen ? (Appearance?.colors.colSecondaryContainer ?? "#4A4458") : "transparent"
            toolTipText: "Conversations"
            onClicked: { Ai.sessionsOpen = !Ai.sessionsOpen; if (Ai.sessionsOpen) Ai.refreshChats() }
        }
        ToolbarButton {
            implicitWidth: 30; implicitHeight: 30
            iconName: "query_stats"; iconSize: 18
            iconFill: Ai.showStats ? 1 : 0
            colBackground: Ai.showStats ? (Appearance?.colors.colSecondaryContainer ?? "#4A4458") : "transparent"
            toolTipText: Ai.showStats ? "Hide stats" : "Show stats"
            onClicked: Ai.toggleStats()
        }
        ToolbarButton {
            id: newBtn
            implicitWidth: 30; implicitHeight: 30
            iconName: "add_comment"; iconSize: 18
            toolTipText: "New chat…"
            enabled: !Ai.creating
            onClicked: { Ai.loadAgents(); root.openNew() }
        }
    }
}

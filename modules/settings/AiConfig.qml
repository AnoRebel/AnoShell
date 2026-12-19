import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."

// Settings → Services → AI: the AI sidebar's cards. Config is written here;
// anod reports what only it knows (ai.providers: key set or not, cached model
// lists; ai.status: pi and the security wall) and keeps the keys (ai.setKey).
// A key is sent once and never shown again.
ColumnLayout {
    id: page
    spacing: 16

    component Caption: StyledText {
        Layout.preferredWidth: 72
        color: Appearance.colors.colSubtext
        font.pixelSize: Appearance.font.pixelSize.smaller
    }

    readonly property var ai: Config.options?.ai ?? ({})
    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property var configured: Array.from(page.ai.providers ?? [])
    property var providers: []      // ai.providers rows
    property var status: null       // ai.status: { pi, sandbox }
    property var agents: []         // ACP agents anod knows (ai.harnesses + presets on PATH)
    property var notes: ({})        // provider id → last test/key result
    property var tested: ({})       // provider id → models from its last Test (local servers aren't cached)
    readonly property var presetIds: Ai.presetIds

    // Providers shown: those in ai.providers, plus presets that have a key
    // (a key migrated from the old client works before it is listed).
    readonly property var shown: {
        if (!page.providers.length) return page.configured.map(p => Object.assign({ configured: true, needsKey: true, hasKey: false, models: [] }, p))
        return page.providers.filter(p => p.configured || (p.needsKey && p.hasKey))
    }
    readonly property var allModels: {
        const out = []
        for (const p of page.providers) if (p.hasKey) for (const m of p.models) out.push(`${p.id}/${m}`)
        for (const id in page.tested) for (const m of page.tested[id]) if (!out.includes(m)) out.push(m)
        return out
    }

    function refresh() {
        if (!Anod.available) return
        Anod.call("ai.providers", {}, (r, e) => { if (!e) page.providers = r ?? [] })
        Anod.call("ai.status", {}, (r, e) => { if (!e) page.status = r }, 30000)
        Anod.call("ai.models", { engine: "acp" }, (r, e) => { if (!e) page.agents = r ?? [] })
    }
    // anod reads ai.* from the config file: ask again once it is written
    Timer { id: refreshSoon; interval: 800; onTriggered: page.refresh() }
    Component.onCompleted: refresh()
    Connections { target: Anod; function onAvailableChanged() { page.refresh() } }

    function note(id, text) { const n = Object.assign({}, page.notes); n[id] = text; page.notes = n }
    function setKey(id, key) {
        Anod.call("ai.setKey", { provider: id, key: key }, (r, e) => {
            page.note(id, e ? (e.message ?? "couldn't save the key") : (key ? "Key saved." : "Key removed."))
            page.refresh()
        })
    }
    function test(id) {
        page.note(id, "Asking for its models…")
        Anod.call("ai.models", { engine: "http", provider: id, refresh: true }, (r, e) => {
            page.note(id, e ? (e.message ?? "no answer") : `Works: ${(r ?? []).length} models.`)
            const t = Object.assign({}, page.tested); t[id] = e ? [] : (r ?? []); page.tested = t
            page.refresh()
        }, 60000)
    }
    function saveProviders(list) { Config.setNestedValue("ai.providers", list); refreshSoon.restart() }
    function addProvider(p) {
        if (page.configured.some(x => x.id === p.id)) return
        page.saveProviders(page.configured.concat([{ id: p.id, type: p.type, name: p.name, baseUrl: p.baseUrl }]))
    }
    function addCustom() {
        let n = 1
        while (page.configured.some(x => x.id === `custom-${n}`)) n++
        page.saveProviders(page.configured.concat([{ id: `custom-${n}`, type: "openai", name: `Custom ${n}`, baseUrl: "" }]))
    }
    function setProviderField(id, key, value) {
        page.saveProviders(page.configured.map(x => x.id === id ? Object.assign({}, x, { [key]: value }) : x))
    }
    function removeProvider(id) {
        Anod.call("ai.setKey", { provider: id, key: "" }, () => {})
        page.saveProviders(page.configured.filter(x => x.id !== id))
    }

    // ═══ Defaults ═══
    SettingsCard {
        icon: "neurology"
        title: "AI chat"
        subtitle: "What a new chat in the sidebar's AI tab starts with: engine, mode, model, temperature, system prompt"
        configKeys: ["ai.defaultEngine", "ai.defaultMode", "ai.defaultModel", "ai.temperature", "ai.systemPrompt"]

        NoticeBox {
            visible: !Anod.available
            Layout.fillWidth: true
            level: "warning"
            text: "anod isn't running, so AI chat is unavailable. Settings here are kept and used once it runs."
        }

        ConfigRow {
            label: "Default engine"
            configKey: "ai.defaultEngine"
            sublabel: "HTTP: chat with a provider below (an API key or a local server). pi: the pi coding agent, with its own logins. Your agent: an outside (ACP) agent like Claude Code or Gemini."
            ChoiceRow {
                model: [{ value: "http", label: "HTTP provider", icon: "cloud" }, { value: "pi", label: "pi", icon: "terminal" }, { value: "acp", label: "Your agent", icon: "smart_toy" }]
                current: page.ai.defaultEngine ?? "http"
                onChose: value => Config.setNestedValue("ai.defaultEngine", value)
            }
        }
        ConfigRow {
            label: "Default mode"
            configKey: "ai.defaultMode"
            sublabel: "Chat: talk only. Work: the agent reads, edits and runs commands, and asks you first (HTTP chats are always chat)."
            ChoiceRow {
                model: [{ value: "chat", label: "Chat", icon: "chat" }, { value: "work", label: "Work", icon: "construction" }]
                current: page.ai.defaultMode ?? "chat"
                onChose: value => Config.setNestedValue("ai.defaultMode", value)
            }
        }

        ConfigRow {
            label: "Default AI model"
            configKey: "ai.defaultModel"
            sublabel: "For HTTP chats: provider/model. Pick one from your providers' lists or type any id. Empty: the first usable model (anod says which)."
        }
        ConfigTextInput {
            id: modelInput
            Layout.fillWidth: true
            placeholderText: "e.g. openai/gpt-4.1-mini (type to search the lists)"
            text: page.ai.defaultModel ?? ""
            onEditingFinished: if (text !== (page.ai.defaultModel ?? "")) Config.setNestedValue("ai.defaultModel", text.trim())
        }
        Repeater {
            model: {
                const q = modelInput.text.trim().toLowerCase()
                if (!modelInput.inputFocused) return []
                return page.allModels.filter(m => !q || m.toLowerCase().includes(q)).slice(0, 8)
            }
            RippleButton {
                id: hit
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: 30
                focusPolicy: Qt.NoFocus // the field keeps focus, so the list stays until the click lands
                onClicked: { modelInput.text = hit.modelData; Config.setNestedValue("ai.defaultModel", hit.modelData) }
                contentItem: StyledText { text: hit.modelData; leftPadding: 10; elide: Text.ElideRight; font.family: Appearance.font.family.mono }
            }
        }
        StyledText {
            visible: Anod.available && page.allModels.length === 0
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "No model lists yet: add a provider and its key below, then Test."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }

        ConfigSlider {
            label: "Temperature"
            configKey: "ai.temperature"
            sublabel: "HTTP chats: 0 = the same answer each time, 2 = very creative"
            from: 0; to: 2; stepSize: 0.1
            value: page.ai.temperature ?? 0.5
            onValueChanged: Config.setNestedValue("ai.temperature", value)
            valueText: `${value.toFixed(1)}`
        }
        ColumnLayout {
            spacing: 4
            Layout.fillWidth: true
            StyledText { text: "System prompt (HTTP chats)"; font.pixelSize: Appearance.font.pixelSize.small }
            StyledTextArea {
                Layout.fillWidth: true
                Layout.preferredHeight: 90
                text: page.ai.systemPrompt ?? ""
                onEditingFinished: Config.setNestedValue("ai.systemPrompt", text)
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }

    // ═══ Providers ═══
    SettingsCard {
        icon: "key"
        title: "AI chat providers"
        subtitle: "Where HTTP chats go: add a provider, paste its API key, test the connection, refresh its models"
        configKeys: ["ai.providers"]

        Repeater {
            model: page.shown
            ColumnLayout {
                id: prov
                required property var modelData
                readonly property bool preset: page.presetIds.includes(prov.modelData.id)
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialSymbol {
                        text: prov.modelData.hasKey ? "check_circle" : "key_off"
                        iconSize: 20
                        color: prov.modelData.hasKey ? Appearance.colors.colSuccess : Appearance.colors.colSubtext
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 0
                        StyledText { text: prov.modelData.name || prov.modelData.id; Layout.fillWidth: true; elide: Text.ElideRight }
                        StyledText {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: [!prov.modelData.needsKey ? "no key needed" : prov.modelData.hasKey ? "key set" : "no key",
                                   prov.modelData.models?.length ? `${prov.modelData.models.length} models` : "",
                                   prov.modelData.baseUrl ?? ""].filter(s => s).join(" · ")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smallest
                        }
                    }
                    RippleButton {
                        implicitHeight: 30; buttonRadius: 15
                        enabled: Anod.available
                        onClicked: page.test(prov.modelData.id)
                        contentItem: RowLayout {
                            spacing: 4
                            MaterialSymbol { text: "sync"; iconSize: 16; Layout.leftMargin: 8 }
                            StyledText { text: "Test"; Layout.rightMargin: 8; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        StyledToolTip { text: "Test the connection and refresh its model list" }
                    }
                    RippleButton {
                        visible: prov.modelData.needsKey && prov.modelData.hasKey
                        implicitWidth: 30; implicitHeight: 30; buttonRadius: 15
                        onClicked: page.setKey(prov.modelData.id, "")
                        contentItem: MaterialSymbol { text: "key_off"; iconSize: 18; horizontalAlignment: Text.AlignHCenter }
                        StyledToolTip { text: "Remove the key" }
                    }
                    RippleButton {
                        implicitWidth: 30; implicitHeight: 30; buttonRadius: 15
                        onClicked: page.removeProvider(prov.modelData.id)
                        contentItem: MaterialSymbol { text: "close"; iconSize: 18; horizontalAlignment: Text.AlignHCenter }
                        StyledToolTip { text: "Remove this provider and its key" }
                    }
                }
                ConfigTextInput {
                    visible: prov.modelData.needsKey !== false
                    Layout.fillWidth: true
                    echoMode: TextInput.Password
                    placeholderText: prov.modelData.hasKey ? "API key: paste a new one to replace it (Enter saves)" : "API key: paste it here (Enter saves)"
                    onEditingFinished: if (text.trim()) { page.setKey(prov.modelData.id, text.trim()); text = "" }
                }
                RowLayout {
                    visible: !prov.preset && prov.modelData.configured
                    Layout.fillWidth: true
                    spacing: 6
                    ConfigTextInput {
                        Layout.fillWidth: true
                        placeholderText: "Base URL, e.g. https://llm.example/v1 or http://192.168.1.5:11434/v1"
                        text: prov.modelData.baseUrl ?? ""
                        onEditingFinished: if (text !== (prov.modelData.baseUrl ?? "")) page.setProviderField(prov.modelData.id, "baseUrl", text.trim())
                    }
                    ChoiceRow {
                        model: [{ value: "openai", label: "OpenAI-style" }, { value: "anthropic", label: "Anthropic" }, { value: "gemini", label: "Gemini" }]
                        current: prov.modelData.type ?? "openai"
                        onChose: value => page.setProviderField(prov.modelData.id, "type", value)
                    }
                }
                StyledText {
                    visible: (page.notes[prov.modelData.id] ?? "").length > 0
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.notes[prov.modelData.id] ?? ""
                    color: (page.notes[prov.modelData.id] ?? "").startsWith("Works") || (page.notes[prov.modelData.id] ?? "").startsWith("Key") ? Appearance.colors.colSubtext : Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
        }
        EmptyState {
            visible: page.shown.length === 0
            Layout.fillWidth: true
            icon: "key"
            title: "No providers yet"
            hint: "Add one below. Ollama and LM Studio on this computer work without a key."
        }
        ConfigRow {
            label: "Add a provider"
            sublabel: "Its address is filled in; then paste its key"
        }
        ChoiceRow {
            Layout.fillWidth: true
            model: page.presetIds.filter(id => !page.configured.some(x => x.id === id))
                .map(id => ({ value: id, label: (page.providers.find(p => p.id === id)?.name) ?? id, icon: "add" }))
                .concat([{ value: "", label: "Custom", icon: "add" }])
            current: null
            onChose: value => {
                if (!value) { page.addCustom(); return }
                const p = page.providers.find(x => x.id === value)
                page.addProvider(p ?? { id: value, type: "openai", name: value, baseUrl: "" })
            }
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Keys are kept by anod in your data folder (anoshell/secrets, readable only by you), never in the config file. A key is never shown again; /key <provider> <key> in the chat works too."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
    }

    // ═══ pi ═══
    SettingsCard {
        id: piCard
        icon: "terminal"
        title: "pi"
        subtitle: "The pi coding agent for AI chats: found or not, its version, logging in, the AnoShell skill, and which of your pi extensions work chats load"
        configKeys: ["ai.piProgram", "ai.piChatExtensions", "ai.piExtensions"]

        readonly property var pi: page.status?.pi ?? null
        readonly property var turnedOn: Array.from(page.ai.piExtensions ?? [])
        readonly property var extList: {
            const l = Array.from(pi?.extensions ?? [])
            for (const x of turnedOn) if (!l.includes(x)) l.push(x)
            return l
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MaterialSymbol {
                text: piCard.pi?.found ? "check_circle" : "error"
                iconSize: 20
                color: piCard.pi?.found ? Appearance.colors.colSuccess : Appearance.colors.colSubtext
            }
            StyledText {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: !piCard.pi ? "Checking for pi…"
                    : piCard.pi.found ? `pi ${piCard.pi.version || "(version unknown)"} found at ${piCard.pi.path}`
                    : "pi isn't installed (AnoShell looks on PATH and in ~/.local/bin). It's optional: HTTP chats and your own agents work without it."
            }
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Log in: open pi in a terminal and type /login, then pick a provider. pi keeps its own logins; AnoShell never reads them."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        RowLayout {
            visible: piCard.pi !== null
            Layout.fillWidth: true
            spacing: 8
            MaterialSymbol {
                text: piCard.pi?.skill ? "link" : "link_off"
                iconSize: 18
                color: Appearance.colors.colSubtext
            }
            StyledText {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: piCard.pi?.skill ? "The AnoShell skill is linked for pi, so it knows how to manage this shell."
                    : "The AnoShell skill isn't linked for pi: run the installer again (it links the agent skill for agents that are set up)."
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }

        ConfigRow {
            label: "pi program"
            configKey: "ai.piProgram"
            sublabel: "Which pi AnoShell runs: pi, pi-bolt, or the full path of another build. Used from the next chat (and model list) on."
            ColumnLayout {
                spacing: 4
                readonly property string prog: page.ai.piProgram ?? "pi"
                ChoiceRow {
                    model: [{ value: "pi", label: "pi", icon: "terminal" }, { value: "pi-bolt", label: "pi-bolt", icon: "bolt" }]
                    current: parent.prog === "pi" || parent.prog === "pi-bolt" ? parent.prog : ""
                    onChose: value => { piPath.text = ""; Config.setNestedValue("ai.piProgram", value) }
                }
                ConfigTextInput {
                    id: piPath
                    Layout.preferredWidth: 260
                    placeholderText: parent.prog !== "pi" && parent.prog !== "pi-bolt" ? parent.prog : "Another build: its full path"
                    onEditingFinished: if (text.trim()) Config.setNestedValue("ai.piProgram", text.trim())
                }
            }
        }
        ConfigSwitch {
            label: "Use my pi extensions and skills in chat"
            configKey: "ai.piChatExtensions"
            sublabel: "Off: pi chat runs plain (no extensions, skills or context files). On: they load in pi chat, with any models only they provide."
            checked: page.ai.piChatExtensions ?? false
            onCheckedChanged: if (checked !== (page.ai.piChatExtensions ?? false)) Config.setNestedValue("ai.piChatExtensions", checked)
        }

        ConfigRow {
            label: "pi extensions in work chats"
            sublabel: "Off by default: work chats load only AnoShell's approval extension. Turn on the ones you want as well."
        }
        NoticeBox {
            Layout.fillWidth: true
            level: "warning"
            text: "An extension runs inside pi with your permissions: it can read your files, run commands and change what pi does, around AnoShell's approval cards. Turn on only extensions you trust."
        }
        Repeater {
            model: piCard.extList
            RowLayout {
                id: ext
                required property string modelData
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    Layout.fillWidth: true; elide: Text.ElideMiddle
                    text: ext.modelData.replace(page.home + "/", "~/")
                    font.family: Appearance.font.family.mono
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
                StyledSwitch {
                    checked: piCard.turnedOn.includes(ext.modelData)
                    onToggled: Config.setNestedValue("ai.piExtensions", checked
                        ? piCard.turnedOn.concat([ext.modelData]) : piCard.turnedOn.filter(x => x !== ext.modelData))
                }
            }
        }
        StyledText {
            visible: piCard.pi !== null && piCard.extList.length === 0
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "No pi extensions found (pi's extensions folder and its settings' packages and extensions)."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
    }

    // ═══ Harnesses ═══
    SettingsCard {
        id: agentCard
        icon: "smart_toy"
        title: "AI: your agents (harnesses)"
        subtitle: "Outside coding agents the sidebar talks to over ACP (Claude Code, Gemini, Codex, OpenCode, or your own command)"
        configKeys: ["ai.harnesses"]

        readonly property var list: Array.from(page.ai.harnesses ?? [])
        function save(l) {
            // a secret name no agent uses any more: its saved value (secrets/ai-env-<name>) goes too
            const names = x => x.flatMap(h => (h.envSecrets ?? []).map(n => String(n).toLowerCase()))
            const kept = names(l)
            for (const n of new Set(names(agentCard.list)))
                if (kept.indexOf(n) < 0) Anod.call("ai.setKey", { provider: "env-" + n, key: "" }, () => {})
            Config.setNestedValue("ai.harnesses", l); refreshSoon.restart()
        }
        function set(i, key, value) { agentCard.save(agentCard.list.map((x, j) => j === i ? Object.assign({}, x, { [key]: value }) : x)) }
        function words(s) { return String(s).split(/[\s,]+/).filter(w => w) }
        // command (a string or a list) and args as one line of words; quoted when needed
        function commandLine(h) {
            const q = w => /[\s"'\\$`]/.test(w) ? `'${w.replace(/'/g, "'\\''")}'` : w
            const argv = (Array.isArray(h.command) ? h.command.map(q) : [h.command ?? ""]).concat((h.args ?? []).map(q))
            return argv.filter(w => w).join(" ")
        }

        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: page.agents.length ? `Ready to use: ${page.agents.join(", ")}. Agents AnoShell knows are added when they are on PATH; add your own below.`
                : "None found yet. AnoShell knows claude-code-acp, gemini, codex-acp and opencode when they are on PATH; add your own below."
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "An outside agent decides for itself what it asks you about: AnoShell shows its questions and answers them, but can't make it ask. In chat mode AnoShell refuses the agent's requests; the agent's own built-in tools may still run, in an empty folder. In work mode it gets files and a terminal only through AnoShell's cards; it never gets \"allow always\"."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }

        Repeater {
            model: agentCard.list
            ColumnLayout {
                id: h
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 4
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance.colors.colOutlineVariant; opacity: 0.3 }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8; rowSpacing: 4
                    Caption { text: "Name" }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        ConfigTextInput {
                            Layout.fillWidth: true
                            text: h.modelData.name ?? ""
                            onEditingFinished: if (text !== (h.modelData.name ?? "")) agentCard.set(h.index, "name", text.trim())
                        }
                        RippleButton {
                            implicitWidth: 30; implicitHeight: 30; buttonRadius: 15
                            onClicked: agentCard.save(agentCard.list.filter((x, j) => j !== h.index))
                            contentItem: MaterialSymbol { text: "close"; iconSize: 18; horizontalAlignment: Text.AlignHCenter }
                            StyledToolTip { text: "Remove this agent" }
                        }
                    }
                    Caption { text: "Command" }
                    ConfigTextInput {
                        Layout.fillWidth: true
                        placeholderText: "The command and its arguments, e.g. my-agent --acp (quotes work; no shell)"
                        text: agentCard.commandLine(h.modelData)
                        onEditingFinished: if (text !== agentCard.commandLine(h.modelData))
                            agentCard.save(agentCard.list.map((x, j) => j === h.index ? Object.assign({}, x, { command: text.trim(), args: [] }) : x))
                    }
                    Caption { text: "Secrets" }
                    ConfigTextInput {
                        Layout.fillWidth: true
                        placeholderText: "Variable names it gets from your saved secrets, e.g. MY_AGENT_KEY"
                        text: (h.modelData.envSecrets ?? []).join(" ")
                        onEditingFinished: agentCard.set(h.index, "envSecrets", agentCard.words(text))
                    }
                    Caption { text: "Writable" }
                    ConfigTextInput {
                        Layout.fillWidth: true
                        placeholderText: "Its own folders it may write inside the security wall, e.g. ~/.my-agent/sessions/"
                        text: (h.modelData.stateDirs ?? []).join(" ")
                        onEditingFinished: agentCard.set(h.index, "stateDirs", agentCard.words(text).filter(w => w.startsWith("~/")))
                    }
                }
                Repeater {
                    model: h.modelData.envSecrets ?? []
                    ConfigTextInput {
                        id: sec
                        required property string modelData
                        Layout.leftMargin: 80
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        placeholderText: `Value of ${sec.modelData}: paste it (Enter saves; never shown again)`
                        onEditingFinished: if (text.trim()) {
                            const name = sec.modelData
                            Anod.call("ai.setKey", { provider: "env-" + name.toLowerCase(), key: text.trim() }, (r, e) => page.note("env:" + name, e ? e.message : `${name} saved.`))
                            text = ""
                        }
                    }
                }
            }
        }
        RippleButton {
            implicitHeight: 32; buttonRadius: 16
            onClicked: {
                let n = 1
                while (agentCard.list.some(x => x.id === `agent-${n}`)) n++
                agentCard.save(agentCard.list.concat([{ id: `agent-${n}`, name: `My agent ${n}`, command: "", args: [], envSecrets: [], stateDirs: [] }]))
            }
            contentItem: RowLayout {
                spacing: 4
                MaterialSymbol { text: "add"; iconSize: 18; Layout.leftMargin: 10 }
                StyledText { text: "Add an agent"; Layout.rightMargin: 12 }
            }
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            visible: Object.keys(page.notes).some(k => k.startsWith("env:"))
            text: Object.keys(page.notes).filter(k => k.startsWith("env:")).map(k => page.notes[k]).join(" ")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
    }

    // ═══ Protection ═══
    SettingsCard {
        id: protCard
        icon: "shield"
        title: "AI work mode protection"
        subtitle: "Work chats: a safety net of approval cards, or the security wall (a bubblewrap sandbox as well); sensitive files"
        configKeys: ["ai.protection", "ai.sensitivePaths"]

        readonly property var sb: page.status?.sandbox ?? null
        readonly property var paths: Array.from(page.ai.sensitivePaths ?? [])

        ConfigRow {
            label: "Protection for new work chats"
            configKey: "ai.protection"
            sublabel: "The new-chat menu can pick either for one chat"
            ChoiceRow {
                model: [{ value: "net", label: "Safety net", icon: "back_hand" }, { value: "wall", label: "Security wall", icon: "shield" }]
                current: page.ai.protection ?? "net"
                onChose: value => Config.setNestedValue("ai.protection", value)
            }
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Safety net: every command, write and edit waits for your Allow on a card. It is a safety net, not a wall: a determined model can get around the rules (a script that does more than it says, a file that runs later). Read each command before you allow it."
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        StyledText {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Security wall: the same cards, and the agent runs in a sandbox: your home and the system read-only, only the chat's project folder writable, your secrets, SSH and browser profiles hidden, no desktop sockets. The network stays on, including services on this computer (dev servers, Ollama). It needs a project folder (/cd in the chat), not your home. Git and the project files the agent writes can still run later, when you use the folder outside: review the changes first. Claude Code may not work inside (its ~/.claude.json is read-only there): use the safety net for it. pi gets a throwaway copy of its own folder inside: a login it refreshes there is discarded, so you may have to log in to pi again (pi auth)."
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        RippleButton {
            implicitHeight: 30; buttonRadius: 15
            onClicked: Qt.openUrlExternally("https://github.com/AnoRebel/AnoShell#system-integration-dependency-map")
            contentItem: RowLayout {
                spacing: 4
                MaterialSymbol { text: "open_in_new"; iconSize: 16; Layout.leftMargin: 10 }
                StyledText { text: "What the wall keeps out, and what it doesn't (README)"; Layout.rightMargin: 12; font.pixelSize: Appearance.font.pixelSize.smaller }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MaterialSymbol {
                text: !protCard.sb ? "hourglass_empty" : protCard.sb.available ? "check_circle" : "error"
                iconSize: 20
                color: protCard.sb?.available ? Appearance.colors.colSuccess : Appearance.colors.colSubtext
            }
            StyledText {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: !protCard.sb ? "Checking the sandbox…"
                    : (protCard.sb.available ? "The wall can go up here" : `The wall can't go up here: ${protCard.sb.problem}`)
                      + ` (bubblewrap ${protCard.sb.bwrap ? "installed" : "not installed"}; Landlock ABI ${protCard.sb.landlockAbi}, needs ${protCard.sb.minAbi}).`
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }

        ConfigRow {
            label: "Sensitive files"
            configKey: "ai.sensitivePaths"
            sublabel: "Reads here always ask, even inside your home, and are never remembered. ~/ paths (a folder covers what's in it, * matches) or bare names matched anywhere (.env). AnoShell's own secrets always count."
            RippleButton {
                implicitHeight: 30; buttonRadius: 15
                onClicked: Config.resetToDefault("ai.sensitivePaths")
                contentItem: StyledText { text: "Reset"; leftPadding: 10; rightPadding: 10; font.pixelSize: Appearance.font.pixelSize.smaller }
                StyledToolTip { text: "Back to the default list" }
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: protCard.paths
                RippleButton {
                    id: chip
                    required property string modelData
                    required property int index
                    implicitHeight: 28; buttonRadius: 14
                    onClicked: Config.setNestedValue("ai.sensitivePaths", protCard.paths.filter((x, j) => j !== chip.index))
                    contentItem: RowLayout {
                        spacing: 2
                        StyledText { text: chip.modelData; Layout.leftMargin: 10; font.family: Appearance.font.family.mono; font.pixelSize: Appearance.font.pixelSize.smaller }
                        MaterialSymbol { text: "close"; iconSize: 14; Layout.rightMargin: 6 }
                    }
                    StyledToolTip { text: "Remove" }
                }
            }
        }
        ConfigTextInput {
            Layout.fillWidth: true
            placeholderText: "Add a path, e.g. ~/.kube or secrets.json"
            iconAction: "add"
            function add() {
                const v = text.trim()
                if (v && !protCard.paths.includes(v)) Config.setNestedValue("ai.sensitivePaths", protCard.paths.concat([v]))
                text = ""
            }
            onIconClicked: add()
            onEditingFinished: add()
        }
    }

    // ═══ Approval rules (text) ═══
    SettingsCard {
        icon: "gavel"
        title: "AI approval rules"
        subtitle: "When a work chat asks you to approve commands, reads, writes and edits (the rules, not settings)"
        configKeys: []

        Repeater {
            model: [
                "Reads inside your home or the chat's folder go ahead (links followed to where they point); reads elsewhere, and of sensitive files, ask.",
                "Every command, write and edit asks. So does any other tool.",
                "A command with sudo, doas, pkexec or su always asks and is never remembered.",
                "\"Allow for this chat\" is for plain build, test and read commands only (pi's, or an outside agent's): that exact command, in this chat, until it closes. Outside agents' other requests get only allow once or deny.",
                "A card with nothing to show can only be denied.",
                "Keys: Enter allows once, Esc denies, Ctrl+Enter (or a click) allows for the chat.",
                "No shell for 10 minutes (AnoShell closed): waiting cards are denied and the turn stops."
            ]
            RowLayout {
                id: rule
                required property string modelData
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol { text: "check_small"; iconSize: 18; Layout.alignment: Qt.AlignTop; color: Appearance.colors.colSubtext }
                StyledText { Layout.fillWidth: true; wrapMode: Text.Wrap; text: rule.modelData; font.pixelSize: Appearance.font.pixelSize.smaller }
            }
        }
    }
}

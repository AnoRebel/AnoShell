import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.settings

/**
 * Welcome — the first-run wizard (spec onboarding-ux). Shown once on a fresh
 * config (no user changes, onboarding.seen false); `anos welcome` or Settings
 * → Home runs it again. Every choice previews live on the real shell through
 * Config.preview (nothing written); Finish keeps them, Skip writes only
 * onboarding.seen. Display and cursor use the Settings controls themselves.
 * AI only picks the engine (keys stay in Settings → Services → AI); the last
 * step lists the main binds from the running compositor's set.
 */
Scope {
    id: root

    property bool open: false
    property int step: 0
    property var choices: ({})        // dotted key → value, previewed live
    // Every key a step can pick (IPC choose accepts only these).
    readonly property var keys: ["panelFamily", "bar.style", "anoSpot.position", "bars.0.edge", "appearance.look",
        "appearance.colors.darkMode", "desktopTheme.id", "search.style", "sidebar.leftSide", "sidebar.rightSide",
        "background.wallpaperDir", "ai.defaultEngine"]
    readonly property var steps: ["Welcome", "Panels", "Bar", "Look", "Desktop theme", "Launcher", "Sidebars",
        "Wallpapers", "Display & cursor", "AI", "Keybinds", "Where things are"]
    readonly property string stepName: steps[step]
    // keybinds.active (anod): what the running compositor binds, as the cheatsheet reads it.
    property var bindInfo: null
    // The main shell binds "Where things are" lists: target method → what it opens.
    readonly property var mainBinds: [
        { ipc: "search toggle", label: "Launcher" }, { ipc: "settings toggle", label: "Settings" },
        { ipc: "sidebarLeft toggle", label: "AI & notifications sidebar" }, { ipc: "sidebarRight toggle", label: "Controls sidebar" },
        { ipc: "cheatsheet toggle", label: "Every keybind (cheatsheet)" }
    ]
    function chordFor(ipc) {
        const b = (root.bindInfo?.binds ?? []).find(b => b.action === "shell" && !b.submap && (b.args ?? []).join(" ") === ipc)
        return b?.chord ?? ""
    }

    // First start: the user config is still empty.
    Connections {
        target: Config
        function onReadyChanged() { root.maybeStart() }
    }
    Connections {
        target: Anod
        function onAvailableChanged() { if (root.open) root.fetchBinds() }
    }
    Component.onCompleted: maybeStart()
    function maybeStart() {
        if (Config.ready && !(Config.options.onboarding?.seen ?? false) && !Config.hasUserOverrides) root.start()
    }

    property bool rerun: false        // opened again after the first time (onboarding.seen)
    // The AI step's lit choice: a first run starts on Not now (""), a rerun on the engine you have.
    readonly property string aiShown: "ai.defaultEngine" in root.choices ? root.choices["ai.defaultEngine"]
        : root.rerun ? (Config.options.ai?.defaultEngine ?? "http") : ""
    function start() {
        if (root.open) Config.cancelPreview()
        root.rerun = Config.options.onboarding?.seen ?? false
        root.choices = {}
        root.step = 0
        root.open = true
        root.fetchBinds()
    }
    function fetchBinds() {
        root.bindInfo = null
        if (Anod.available) Anod.call("keybinds.active", { compositor: CompositorService.compositor }, r => { root.bindInfo = r ?? null })
    }
    // choose(key, value) previews one more key; value undefined drops the key again.
    function choose(key, value) {
        const c = Object.assign({}, root.choices)
        if (value === undefined) delete c[key]
        else c[key] = value
        root.choices = c
        if (Object.keys(c).length) Config.preview(c)
        else Config.cancelPreview()
    }
    function value(key, fallback) {
        if (key in root.choices) return root.choices[key]
        const keys = key.split(".")
        let v = Config.options
        for (const k of keys) v = v?.[k]
        return v ?? fallback
    }
    function next() { if (root.step === root.steps.length - 1) root.finish(); else root.step++ }
    function back() { if (root.step > 0) root.step-- }
    function openSettings(page) {
        GlobalStates.settingsPage = SettingsRegistry.pages.findIndex(p => p.name === page)
        GlobalStates.settingsOpen = true
    }
    function finish() {
        Config.commitPreview()
        Config.setNestedValue("onboarding.seen", true)
        root.open = false
    }
    function skip() {
        Config.cancelPreview()
        Config.setNestedValue("onboarding.seen", true)
        root.open = false
    }

    IpcHandler {
        target: "welcome"
        function open(): void { root.start() }
        function close(): void { root.skip() }
        function next(): void { if (root.open) root.next() }
        function back(): void { if (root.open) root.back() }
        // choose <key> <JSON value>: a pick, as a click on the open step would make it; null drops the key.
        function choose(key: string, json: string): string {
            if (!root.open) return "error: the wizard isn't open"
            if (!root.keys.includes(key)) return `error: not a welcome key: ${key}`
            let v
            try { v = JSON.parse(json) } catch (e) { return `error: not JSON: ${json}` }
            root.choose(key, v ?? undefined)
            return "ok"
        }
        function state(): string {
            return JSON.stringify({ open: root.open, step: root.step, name: root.stepName, count: root.steps.length,
                choices: root.choices, previewing: Config.previewing, aiShown: root.aiShown,
                binds: root.mainBinds.map(m => ({ label: m.label, chord: root.chordFor(m.ipc) })) })
        }
    }

    LazyLoader {
        active: root.open
        component: PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === CompositorService.focusedMonitorName) ?? Quickshell.screens[0]
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "quickshell:welcome"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            // Only the card takes input: the shell behind stays live to look at.
            mask: Region { item: card }

            SurfaceMaterial {
                id: card
                surface: "welcome"
                anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 32 }
                width: Math.min(520, parent.width - 64)
                // Fits the step, up to 520 px; a longer step scrolls inside.
                height: Math.min(parent.height - 64, 520, column.implicitHeight + 40)
                radius: Appearance.rounding.large
                color: Appearance.m3colors.m3surfaceContainer
                focus: true
                Keys.onEscapePressed: root.skip()
                Keys.onReturnPressed: root.next()

                ColumnLayout {
                    id: column
                    anchors { fill: parent; margins: 20 }
                    spacing: 14

                    // Step dots
                    RowLayout {
                        spacing: 6
                        Repeater {
                            model: root.steps.length
                            delegate: Rectangle {
                                required property int index
                                width: index === root.step ? 22 : 8; height: 8; radius: 4
                                color: index <= root.step ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
                                Behavior on width { NumberAnimation { duration: AnimationConfig.scaledDuration(180) } }
                            }
                        }
                        Item { Layout.fillWidth: true }
                        StyledText { text: `${root.step + 1} / ${root.steps.length}`; color: Appearance.colors.colSubtext }
                    }
                    StyledText {
                        text: root.stepName
                        font.pixelSize: Appearance.font.pixelSize.huge
                        font.weight: Font.DemiBold
                    }

                    StyledFlickable {
                        id: flick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: body.implicitHeight
                        clip: true
                        contentHeight: body.implicitHeight
                        Connections {
                            target: root
                            function onStepChanged() { flick.contentY = 0 }
                        }

                        ColumnLayout {
                            id: body
                            width: flick.width
                            spacing: 14

                            // ── Steps ──────────────────────────────────────
                            StyledText {
                                visible: root.stepName === "Welcome"
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: "A few choices to set AnoShell up. Each one shows on your shell as you pick it; nothing is saved until Finish. Skip keeps the defaults, and Settings → Home runs this again."
                            }
                            ChoiceRow {
                                visible: root.stepName === "Panels"
                                Layout.fillWidth: true
                                compact: false
                                model: [
                                    { value: "ano", label: "Ano (full)", icon: "auto_awesome" },
                                    { value: "hefty", label: "Hefty", icon: "view_quilt" },
                                    { value: "clean", label: "Clean", icon: "crop_square" },
                                    { value: "minimal", label: "Minimal", icon: "remove" }
                                ]
                                current: root.value("panelFamily", "ano")
                                onChose: v => root.choose("panelFamily", v)
                            }
                            ColumnLayout {
                                visible: root.stepName === "Bar"
                                spacing: 10
                                ChoiceRow {
                                    compact: false
                                    model: [{ value: "pill", label: "The pill", icon: "view_compact_alt" }, { value: "classic", label: "Full bar", icon: "dock_to_bottom" }]
                                    current: root.value("bar.style", "pill")
                                    onChose: v => root.choose("bar.style", v)
                                }
                                ChoiceRow {
                                    compact: false
                                    readonly property string key: root.value("bar.style", "pill") === "pill" ? "anoSpot.position" : "bars.0.edge"
                                    model: ["top", "bottom", "left", "right"].map(e => ({ value: e, label: e[0].toUpperCase() + e.slice(1) }))
                                    current: root.value(key, key === "anoSpot.position" ? "bottom" : "top")
                                    onChose: v => root.choose(key, v)
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Look"
                                spacing: 10
                                ChoiceRow {
                                    compact: false
                                    model: [
                                        { value: "liquid", label: "Liquid", icon: "water_drop" }, { value: "ink", label: "Ink", icon: "ink_pen" },
                                        { value: "neotech", label: "Neo-tech", icon: "memory" }, { value: "clay", label: "Clay", icon: "category" }
                                    ]
                                    current: root.value("appearance.look", "")
                                    onChose: v => root.choose("appearance.look", v)
                                }
                                ChoiceRow {
                                    compact: false
                                    model: [{ value: true, label: "Dark", icon: "dark_mode" }, { value: false, label: "Light", icon: "light_mode" }]
                                    current: root.value("appearance.colors.darkMode", true)
                                    onChose: v => root.choose("appearance.colors.darkMode", v)
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Desktop theme"
                                spacing: 10
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "A whole-desktop look over your settings: windows, bar, desktop, clock, lock screen and power menu change together. None keeps your own; turning a theme off later brings back exactly what you had."
                                }
                                ChoiceRow {
                                    Layout.fillWidth: true
                                    compact: false
                                    // The same list as Settings → Appearance → Desktop theme.
                                    model: [{ value: "", label: "None", icon: "block" }].concat(DesktopThemes.registry.list.map(e => ({ value: e.id, label: e.name, icon: e.manifest.icon || "wallpaper" })))
                                    current: root.value("desktopTheme.id", "")
                                    onChose: v => root.choose("desktopTheme.id", v)
                                }
                                StyledText {
                                    visible: text !== ""
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    color: Appearance.colors.colSubtext
                                    text: DesktopThemes.current?.tagline ?? ""
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Launcher"
                                spacing: 10
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "How AnoShell's launcher lays out apps. List: rows on a card. Wheel: a turning dial. Trie: branches by letter. Cards: drawers of index cards."
                                }
                                ChoiceRow {
                                    Layout.fillWidth: true
                                    compact: false
                                    model: [
                                        { value: "list", label: "List", icon: "list" }, { value: "wheel", label: "Wheel", icon: "donut_large" },
                                        { value: "trie", label: "Trie", icon: "account_tree" }, { value: "catalogue", label: "Cards", icon: "style" }
                                    ]
                                    current: root.value("search.style", "list")
                                    onChose: v => root.choose("search.style", v)
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Sidebars"
                                spacing: 10
                                StyledText { text: "AI & notifications sidebar opens from" }
                                ChoiceRow {
                                    compact: false
                                    model: [{ value: "left", label: "Left", icon: "align_horizontal_left" }, { value: "right", label: "Right", icon: "align_horizontal_right" }]
                                    current: root.value("sidebar.leftSide", "left")
                                    onChose: v => root.choose("sidebar.leftSide", v)
                                }
                                StyledText { text: "Controls sidebar opens from" }
                                ChoiceRow {
                                    compact: false
                                    model: [{ value: "left", label: "Left", icon: "align_horizontal_left" }, { value: "right", label: "Right", icon: "align_horizontal_right" }]
                                    current: root.value("sidebar.rightSide", "right")
                                    onChose: v => root.choose("sidebar.rightSide", v)
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    color: Appearance.colors.colSubtext
                                    text: "Both on one edge: opening one closes the other."
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Wallpapers"
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "The folder the wallpaper picker deals from (and Wallhaven saves to). Empty: Wallpapers in your Pictures folder."
                                }
                                ConfigTextInput {
                                    Layout.fillWidth: true
                                    placeholderText: FileUtils.trimFileProtocol(Directories.wallpaperDir)
                                    text: root.value("background.wallpaperDir", "")
                                    onEditingFinished: root.choose("background.wallpaperDir", text.trim())
                                }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Display & cursor"
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "Monitors: arrangement, scale and profiles are in Settings → Displays (a change there asks to keep it, and goes back by itself if you don't). The cursor applies right away:"
                                }
                                RippleButton { buttonText: "Open Settings → Displays"; onClicked: root.openSettings("Displays") }
                                CursorCard { Layout.fillWidth: true }
                            }
                            ColumnLayout {
                                visible: root.stepName === "AI"
                                spacing: 10
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "Optional. The AI sidebar can chat with a provider (Plain chat) or run the pi coding agent with its own logins. Keys and providers are set in Settings → Services → AI, never here. Not now changes nothing."
                                }
                                ChoiceRow {
                                    Layout.fillWidth: true
                                    compact: false
                                    model: [{ value: "http", label: "Plain chat", icon: "chat" }, { value: "pi", label: "pi", icon: "terminal" }, { value: "", label: "Not now", icon: "schedule" }]
                                    // A first run starts on Not now; a rerun shows the engine you have.
                                    current: root.aiShown
                                    // Only the engine: the mode (chat, or your work mode) stays as it is.
                                    onChose: v => root.choose("ai.defaultEngine", v === "" ? undefined : v)
                                }
                                StyledText {
                                    visible: root.rerun
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    color: Appearance.colors.colSubtext
                                    text: `Now: ${({ http: "plain chat", pi: "pi", acp: "your agent" })[Config.options.ai?.defaultEngine ?? "http"] ?? Config.options.ai?.defaultEngine}, ${Config.options.ai?.defaultMode ?? "chat"} mode.`
                                }
                                RippleButton { buttonText: "Open Settings → Services"; onClicked: root.openSettings("Services") }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Keybinds"
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: !Anod.available ? "Keybinds are checked through anod, which isn't running."
                                        : !root.bindInfo ? "Checking your binds…"
                                        : `${CompositorService.compositor}: ${root.bindInfo.binds.length} binds. ` + (root.bindInfo.unbound.length
                                            ? `${root.bindInfo.unbound.length} AnoShell actions have no key yet (the cheatsheet lists them; Settings → Keybinds can bind them).`
                                            : "Every AnoShell action has a key.")
                                }
                                RippleButton { buttonText: "Open Settings → Keybinds"; onClicked: root.openSettings("Keybinds") }
                            }
                            ColumnLayout {
                                visible: root.stepName === "Where things are"
                                spacing: 6
                                Repeater {
                                    model: root.mainBinds
                                    delegate: RowLayout {
                                        id: bindRow
                                        required property var modelData
                                        readonly property string chord: root.chordFor(modelData.ipc)
                                        Layout.fillWidth: true
                                        StyledText { Layout.fillWidth: true; text: bindRow.modelData.label }
                                        StyledText {
                                            text: bindRow.chord || (Anod.available && !root.bindInfo ? "…" : "no key")
                                            font.family: Appearance.font.family.monospace
                                            color: bindRow.chord ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                        }
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: "Panels: the pencil at the top of a sidebar moves, resizes and hides its panels. Bar: drag a module or a group along the bar; right-click a group to resize it or customize the bar."
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    color: Appearance.colors.colSubtext
                                    text: "Settings → Home → Run welcome again brings this back."
                                }
                            }
                        }
                    }

                    // ── Navigation ─────────────────────────────────
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        RippleButton { buttonText: "Skip"; onClicked: root.skip() }
                        Item { Layout.fillWidth: true }
                        RippleButton { visible: root.step > 0; buttonText: "Back"; onClicked: root.back() }
                        RippleButton {
                            toggled: true
                            buttonText: root.step === root.steps.length - 1 ? "Finish" : "Next"
                            onClicked: root.next()
                        }
                    }
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import "."

/**
 * Services settings — elaborate AI model configuration, weather service,
 * resource monitor, brightness device, and clipboard config.
 */
ColumnLayout {
    spacing: 16

    // ResourceUsage polls only while a visible consumer holds a lease.
    ServiceLease { service: ResourceUsage; name: "settingsServices"; active: true }

    SettingsPageHeader {
        title: "Services"
        subtitle: "AI, Startup applications, GameMode, Performance mode, Updates, PowerProfiles, Network, VPN, NightLight, Lyrics, Calendar, Resources, Brightness, Weather, Recording, Screen sharing, Drives"
        configRoots: [
            "ai", "autostart", "gameMode", "performance", "updates.enable", "updates.intervalMin", "updates.command", "musicRecognition", "powerProfiles", "network", "vpn", "kdeConnect",
            "nightLight", "location", "lyrics", "calendar", "resources", "light",
            "shell", "weather", "recording", "sharePicker", "screenFilter", "drives"
        ]
    }

    // ═══ Removable drives ═══
    SettingsCard {
        icon: "usb"
        title: "Removable drives"
        subtitle: "USB sticks and SD cards: the bar's \"drives\" module mounts, opens and ejects them"
        configKeys: ["drives"]

        ConfigSwitch {
            label: "Notify when a drive is plugged in"
            configKey: "drives.notify"
            sublabel: "Also when it's safe to remove after Eject, or when an action fails"
            checked: Config.options?.drives?.notify ?? true
            onCheckedChanged: Config.setNestedValue("drives.notify", checked)
        }
    }

    // ═══ Screen recording ═══
    SettingsCard {
        icon: "screen_record"
        title: "Screen recording"
        subtitle: "Which recorder to use, audio, and where recordings go"
        configKeys: ["recording"]

        ConfigRow {
            label: "Recorder"
            configKey: "recording.backend"
            sublabel: RecorderStatus.available
                ? `Using ${RecorderStatus.backend}` + ((Config.options?.recording?.backend ?? "auto") === "auto" ? " (auto: first installed)" : "")
                : "No recorder installed"
            ChoiceRow {
                model: [{ value: "auto", label: "Auto", icon: "auto_mode" }].concat(RecorderStatus.known.map(b => ({
                    value: b, label: b.replace("-screen-recorder", "-sr"), icon: "videocam",
                    enabled: RecorderStatus.installed.includes(b)
                })))
                current: Config.options?.recording?.backend ?? "auto"
                onChose: value => Config.setNestedValue("recording.backend", value)
            }
        }

        // Nothing installed: what to install, and why each.
        NoticeBox {
            visible: !RecorderStatus.available
            Layout.fillWidth: true
            iconName: "download"
            level: "warning"
            text: "Install one of: " + RecorderStatus.suggestions.map(x => `${x.name} (${x.why})`).join("; ") + ". Then reopen Settings."
        }
        StyledText {
            visible: RecorderStatus.available && RecorderStatus.installed.length < RecorderStatus.known.length
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.6
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: "Also available: " + RecorderStatus.suggestions.filter(x => !RecorderStatus.installed.includes(x.name)).map(x => `${x.name} — ${x.why}`).join("; ")
        }

        ConfigRow {
            label: "Audio"
            configKey: "recording.audioSource"
            sublabel: RecorderStatus.audioSource === "both" && RecorderStatus.backend !== "gpu-screen-recorder"
                ? "Both: mixed through a temporary sink while recording, removed afterwards"
                : "What you hear, your microphone, or both"
            ChoiceRow {
                model: [
                    { value: "none", label: "None", icon: "volume_off" },
                    { value: "system", label: "System", icon: "volume_up" },
                    { value: "mic", label: "Mic", icon: "mic" },
                    { value: "both", label: "Both", icon: "graphic_eq" }
                ]
                current: RecorderStatus.audioSource
                onChose: value => Config.setNestedValue("recording.audioSource", value)
            }
        }
        ConfigRow {
            label: "Frame rate"
            configKey: "recording.fps"
            ChoiceRow {
                model: [30, 60, 120].map(f => ({ value: f, label: `${f} fps` }))
                current: RecorderStatus.fps
                onChose: value => Config.setNestedValue("recording.fps", value)
            }
        }
        ConfigRow {
            label: "Folder"
            configKey: "recording.dir"
            sublabel: "Empty: ~/Videos"
            ConfigTextInput {
                Layout.preferredWidth: 240
                placeholderText: "~/Videos"
                text: Config.options?.recording?.dir ?? ""
                onEditingFinished: Config.setNestedValue("recording.dir", text.trim())
            }
        }
    }

    // ═══ Screen sharing (Hyprland) ═══
    SettingsCard {
        id: shareCard
        visible: CompositorService.compositor === "hyprland"
        icon: "screen_share"
        title: "Screen sharing"
        subtitle: "AnoShell's picker when an app asks to share a screen, window or region"
        configKeys: ["sharePicker"]

        // `anos share-pick status`: ano | other | stock | missing, then the path set.
        property string xdph: ""
        property string xdphPath: ""
        property string installLog: ""
        readonly property string picker: `${Directories.shellRoot}/scripts/share-picker`
        // ano may live outside xdph's (and the shell's) PATH: ~/.local/bin by default.
        readonly property string _ano: 'A=$(command -v anos || echo "$HOME/.local/bin/anos"); exec "$A" share-pick'
        Component.onCompleted: if (visible) xdphStatus.running = true
        Process {
            id: xdphStatus
            command: ["sh", "-c", `${shareCard._ano} status`]
            stdout: StdioCollector {
                onStreamFinished: {
                    const t = text.trim()
                    const i = t.indexOf(" ")
                    shareCard.xdph = i < 0 ? t : t.slice(0, i)
                    shareCard.xdphPath = i < 0 ? "" : t.slice(i + 1)
                }
            }
        }
        Process {
            id: xdphInstall
            // The picker path goes in as an argument, never into the command line.
            command: ["sh", "-c", `${shareCard._ano} install --picker "$1"`, "sh", shareCard.picker]
            stdout: StdioCollector { onStreamFinished: shareCard.installLog = text.trim() }
            stderr: StdioCollector { onStreamFinished: if (text.trim()) shareCard.installLog = text.trim() }
            onExited: xdphStatus.running = true
        }

        ConfigSwitch {
            label: "Use AnoShell's picker"
            configKey: "sharePicker.enable"
            sublabel: "Screens and windows with live previews, or a region you drag out. Off: the stock hyprland-share-picker answers"
            checked: Config.options?.sharePicker?.enable ?? true
            onCheckedChanged: Config.setNestedValue("sharePicker.enable", checked)
        }
        NoticeBox {
            Layout.fillWidth: true
            iconName: shareCard.xdph === "ano" ? "check_circle" : "info"
            level: shareCard.xdph === "ano" ? "info" : "warning"
            text: shareCard.xdph === "ano" ? "xdph.conf points at AnoShell's picker."
                : shareCard.xdph === "other" ? `xdph.conf uses another picker: ${shareCard.xdphPath}. The button below replaces it (after a backup).`
                : shareCard.xdph === "" ? "Checking ~/.config/hypr/xdph.conf… (needs the anos command)"
                : "The portal (xdg-desktop-portal-hyprland) only shows this picker once ~/.config/hypr/xdph.conf names it: screencopy { custom_picker_binary = … }. Settings writes that only when you press the button, and backs the file up first."
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            RippleButton {
                visible: shareCard.xdph !== "ano"
                enabled: !xdphInstall.running
                toggled: true
                buttonText: "Set in xdph.conf"
                onClicked: xdphInstall.running = true
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.6
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: shareCard.installLog || "Then restart the portal (systemctl --user restart xdg-desktop-portal-hyprland) or log in again. Undo: restore the xdph.conf.bak-* file."
            }
        }
    }

    // ═══ AI (its own cards: AiConfig.qml) ═══
    AiConfig { Layout.fillWidth: true }

    // ═══ Resources Monitor ═══
    SettingsCard {
        id: resCard
        icon: "monitor_heart"
        title: "Resources Monitor"
        advanced: true // hidden unless Settings shows advanced options (search still finds it)
        subtitle: "CPU, RAM, GPU, network: sampling rate, history and which GPU"
        configKeys: ["resources"]
        // The GPUs anod finds (gpu.cards); asked again after a choice so it applies at once.
        property var gpuCards: []
        function loadCards() { Anod.call("gpu.cards", {}, res => { if (Array.isArray(res)) gpuCards = res }) }
        Component.onCompleted: loadCards()

        // Live mini-dashboard
        RowLayout {
            Layout.fillWidth: true; spacing: 16
            Repeater {
                model: [
                    { label: "CPU", value: ResourceUsage.cpuUsage, text: `${Math.round(ResourceUsage.cpuUsage * 100)}%` },
                    { label: "RAM", value: ResourceUsage.memoryUsedPercentage, text: ResourceUsage.kbToGbString(ResourceUsage.memoryUsed) },
                ].concat(ResourceUsage.gpuPresent && !isNaN(ResourceUsage.gpuUsage)
                    ? [{ label: "GPU", value: ResourceUsage.gpuUsage, text: `${Math.round(ResourceUsage.gpuUsage * 100)}%` }] : [])
                ColumnLayout {
                    required property var modelData
                    spacing: 4; Layout.fillWidth: true
                    CircularProgress { implicitSize: 36; lineWidth: 3; value: modelData.value; Layout.alignment: Qt.AlignHCenter }
                    StyledText { text: modelData.text; font.pixelSize: Appearance.font.pixelSize.smaller; font.family: Appearance?.font.family.mono ?? "monospace"; Layout.alignment: Qt.AlignHCenter }
                    StyledText { text: modelData.label; font.pixelSize: Appearance.font.pixelSize.smallest; opacity: 0.4; Layout.alignment: Qt.AlignHCenter }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"; opacity: 0.2 }

        ConfigSlider {
            label: "Update interval"
            configKey: "resources.updateInterval"
            sublabel: "How often CPU, RAM, GPU and network figures are sampled (by anod; while something shows them)"
            from: 500; to: 10000; stepSize: 500
            value: Config.options?.resources?.updateInterval ?? 3000
            onValueChanged: Config.setNestedValue("resources.updateInterval", Math.round(value))
            valueText: Format.formatDuration(value)
        }

        ConfigSlider {
            label: "History length"
            configKey: "resources.historyLength"
            sublabel: "Number of data points stored for graph display"
            from: 10; to: 180; stepSize: 10
            value: Config.options?.resources?.historyLength ?? 60
            onValueChanged: Config.setNestedValue("resources.historyLength", Math.round(value))
            valueText: `${Math.round(value)} pts`
        }

        // Which GPU the figures show, when there are several.
        ConfigRow {
            label: "GPU shown"
            configKey: "resources.gpuCard"
            sublabel: "Automatic picks the discrete GPU"
            visible: resCard.gpuCards.length > 1
        }
        ChoiceRow {
            Layout.fillWidth: true
            visible: resCard.gpuCards.length > 1
            model: [{ value: "", label: "Automatic", icon: "auto_awesome" }].concat(
                resCard.gpuCards.map(c => ({ value: c.card, label: `${c.vendor} · ${c.card}`, icon: c.integrated ? "memory" : "developer_board" })))
            current: Config.options?.resources?.gpuCard ?? ""
            onChose: value => { Config.setNestedValue("resources.gpuCard", value); Qt.callLater(resCard.loadCards) }
        }
        StyledText {
            Layout.fillWidth: true
            visible: resCard.gpuCards.length > 0
            text: resCard.gpuCards.map(c => `${c.shown ? "Shown: " : ""}${c.name}${c.note ? " (" + c.note + ")" : ""}`).join("\n")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }

    // ═══ Brightness Device ═══
    SettingsCard {
        icon: "brightness_6"
        title: "Brightness"
        advanced: true // hidden unless Settings shows advanced options (search still finds it)
        subtitle: "Backlight device override"
        configKeys: ["light"]

        ConfigRow {
            label: "Device name"
            configKey: "light.device"
            sublabel: "Leave empty for auto-detect. Use 'brightnessctl -l' to list devices."
            StyledTextInput {
                boxed: true
                text: Config.options?.light?.device ?? ""
                onEditingFinished: Config.setNestedValue("light.device", text)
                Layout.preferredWidth: 200
                font.family: Appearance?.font.family.mono ?? "monospace"
            }
        }
    }

    AutostartCard {}

    // ═══ GameMode ═══
    SettingsCard {
        icon: "videogame_asset"
        title: "GameMode"
        subtitle: "Follows gamemoded (games started with gamemoderun or libgamemode) over D-Bus, without polling and without starting it. Needs `gamemode`."
        configKeys: ["gameMode"]

        ConfigSwitch {
            id: gmEnable
            label: "Bar indicator"
            sublabel: "Show a gaming icon in the bar while a game holds GameMode"
            configKey: "gameMode.enable"
            checked: Config.options?.gameMode?.enable ?? false
            onCheckedChanged: Config.setNestedValue("gameMode.enable", checked)
        }

        ConfigRow {
            label: "Status"
            sublabel: GameMode.active ? `Active · ${GameMode.clientCount} client(s)` : "No game holds GameMode"
            StyledText {
                text: GameMode.active ? "●" : "○"
                color: GameMode.active
                    ? (Appearance?.colors.colPrimary ?? "#a6e3a1")
                    : Qt.rgba(1, 1, 1, 0.3)
                font.pixelSize: Appearance.font.pixelSize.larger
            }
        }
    }

    // ═══ Performance mode ═══
    SettingsCard {
        icon: "speed"
        title: "Performance mode"
        subtitle: "Frees the GPU and CPU for a game: pauses the shell's animations, blur, shadows and audio visualisers, puts the desktop pieces away, polls resources less often, and holds notification popups (they still reach the notification centre). On Hyprland it can also turn off the compositor's animations, blur, shadows, gaps and rounding, putting them back as they were after."
        configKeys: ["performance"]

        ConfigRow {
            label: "Now"
            sublabel: GameMode.performance ? `On: ${GameMode.performanceReason}`
                : GameMode.refused ? "Off by hand until the game or app closes" : "Off"
            RippleButton {
                buttonText: GameMode.performance ? "Turn off" : "Turn on"
                toggled: GameMode.performance
                onClicked: GameMode.toggle()
            }
        }
        ConfigSwitch {
            label: "While a game holds GameMode"
            configKey: "performance.onGameMode"
            checked: Config.options?.performance?.onGameMode ?? true
            onCheckedChanged: Config.setNestedValue("performance.onGameMode", checked)
        }
        ConfigSwitch {
            label: "While a window is fullscreen"
            sublabel: "Videos and presentations count too"
            configKey: "performance.onFullscreen"
            checked: Config.options?.performance?.onFullscreen ?? false
            onCheckedChanged: Config.setNestedValue("performance.onFullscreen", checked)
        }
        ConfigRow {
            label: "While these apps are open"
            configKey: "performance.apps"
            sublabel: "App ids, comma-separated; * and ? match anything, case doesn't matter (e.g. steam_app_*, blender)"
            StyledTextInput {
                boxed: true
                text: (Config.options?.performance?.apps ?? []).join(", ")
                onEditingFinished: Config.setNestedValue("performance.apps", text.split(",").map(s => s.trim()).filter(s => s.length > 0))
                Layout.fillWidth: true
            }
        }
        ConfigSwitch {
            label: "Pause animations"
            configKey: "performance.stopAnimations"
            checked: Config.options?.performance?.stopAnimations ?? true
            onCheckedChanged: Config.setNestedValue("performance.stopAnimations", checked)
        }
        ConfigSwitch {
            label: "Pause blur"
            configKey: "performance.stopBlur"
            checked: Config.options?.performance?.stopBlur ?? true
            onCheckedChanged: Config.setNestedValue("performance.stopBlur", checked)
        }
        ConfigSwitch {
            label: "Pause audio visualisers"
            configKey: "performance.stopVisualizers"
            checked: Config.options?.performance?.stopVisualizers ?? true
            onCheckedChanged: Config.setNestedValue("performance.stopVisualizers", checked)
        }
        ConfigSwitch {
            label: "Hold notification popups"
            configKey: "performance.holdPopups"
            checked: Config.options?.performance?.holdPopups ?? true
            onCheckedChanged: Config.setNestedValue("performance.holdPopups", checked)
        }
        ConfigSwitch {
            label: "Turn off shadows"
            configKey: "performance.stopShadows"
            checked: Config.options?.performance?.stopShadows ?? true
            onCheckedChanged: Config.setNestedValue("performance.stopShadows", checked)
        }
        ConfigSwitch {
            label: "Put desktop pieces away"
            configKey: "performance.hidePieces"
            checked: Config.options?.performance?.hidePieces ?? true
            onCheckedChanged: Config.setNestedValue("performance.hidePieces", checked)
        }
        ConfigSwitch {
            label: "Read CPU, memory and network less often"
            configKey: "performance.slowPolling"
            checked: Config.options?.performance?.slowPolling ?? true
            onCheckedChanged: Config.setNestedValue("performance.slowPolling", checked)
        }
        ConfigSlider {
            label: "Read them every"
            configKey: "performance.pollInterval"
            enabled: Config.options?.performance?.slowPolling ?? true
            from: 2000; to: 30000; stepSize: 1000
            value: Config.options?.performance?.pollInterval ?? 10000
            onValueChanged: Config.setNestedValue("performance.pollInterval", Math.round(value))
            valueText: `${Math.round(value / 1000)} s`
        }
        // Hyprland's own options, put back exactly as they were after (services/hyprperf.js).
        Repeater {
            model: CompositorService.isHyprland ? [
                { key: "hyprAnimations", label: "Hyprland: turn off animations", def: true },
                { key: "hyprBlur", label: "Hyprland: turn off blur", def: true },
                { key: "hyprShadows", label: "Hyprland: turn off shadows", def: true },
                { key: "hyprGaps", label: "Hyprland: no gaps", def: false },
                { key: "hyprRounding", label: "Hyprland: square corners", def: false },
                { key: "hyprTearing", label: "Hyprland: allow tearing", def: false,
                  sub: "Only for windows with an immediate window rule (lower latency, may tear)" }] : []
            delegate: ConfigSwitch {
                required property var modelData
                label: modelData.label
                sublabel: modelData.sub ?? ""
                configKey: `performance.${modelData.key}`
                checked: Config.options?.performance?.[modelData.key] ?? modelData.def
                onCheckedChanged: if (checked !== (Config.options?.performance?.[modelData.key] ?? modelData.def))
                    Config.setNestedValue(`performance.${modelData.key}`, checked)
            }
        }
    }

    // ═══ Package updates ═══
    SettingsCard {
        icon: "system_update_alt"
        title: "Package updates"
        subtitle: "Counts pending updates (checkupdates, plus paru/yay -Qua for the AUR) and shows them in the bar module \"updates\". The shell never updates by itself: clicking opens the update in your terminal. Needs `pacman-contrib`."
        configKeys: ["updates.enable", "updates.intervalMin", "updates.command"]

        ConfigSwitch {
            label: "Check for updates"
            configKey: "updates.enable"
            checked: Config.options?.updates?.enable ?? false
            onCheckedChanged: Config.setNestedValue("updates.enable", checked)
        }
        ConfigSlider {
            label: "Check every"
            configKey: "updates.intervalMin"
            from: 15; to: 720; stepSize: 15
            enabled: Config.options?.updates?.enable ?? false
            value: Config.options?.updates?.intervalMin ?? 120
            onValueChanged: Config.setNestedValue("updates.intervalMin", Math.round(value))
            valueText: Math.round(value) >= 60 ? `${(Math.round(value) / 60).toFixed(Math.round(value) % 60 ? 1 : 0)} h` : `${Math.round(value)} min`
        }
        ConfigRow {
            label: "Update command"
            configKey: "updates.command"
            sublabel: "Runs in your terminal. Empty: paru/yay -Syu, else sudo pacman -Syu"
            ConfigTextInput {
                Layout.fillWidth: true
                Layout.preferredWidth: 240
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                placeholderText: DefaultApps.aurHelper ? `${DefaultApps.aurHelper} -Syu` : "sudo pacman -Syu"
                text: Config.options?.updates?.command ?? ""
                onEditingFinished: Config.setNestedValue("updates.command", text.trim())
            }
        }
        ConfigRow {
            label: "Now"
            sublabel: !(Config.options?.updates?.enable ?? false) ? "Not checking"
                : Updates.checking ? "Checking…"
                : Updates.error ? `Couldn't check: ${Updates.error}`
                : Updates.lastChecked ? `${Updates.count} pending (${Updates.aurCount} AUR)` : "First check a minute after start"
            RippleButton {
                buttonText: "Check now"
                enabled: (Config.options?.updates?.enable ?? false) && !Updates.checking
                onClicked: Updates.check()
            }
        }
    }

    // ═══ Music recognition ═══
    SettingsCard {
        icon: "music_note"
        title: "Music recognition"
        subtitle: "\"What's playing?\" from the quick toggles or `qs -c ano ipc call musicRecognition recognize`: records a few seconds, asks songrec (which uses Shazam's unofficial service), then deletes the recording. Needs `songrec` and PipeWire (pw-record)."
        configKeys: ["musicRecognition"]

        ConfigSwitch {
            label: "Enable"
            configKey: "musicRecognition.enable"
            checked: Config.options?.musicRecognition?.enable ?? false
            onCheckedChanged: Config.setNestedValue("musicRecognition.enable", checked)
        }
        ConfigRow {
            label: "Listen to"
            configKey: "musicRecognition.source"
            ChoiceRow {
                model: [{ value: "output", label: "What's playing", icon: "speaker" }, { value: "mic", label: "Microphone", icon: "mic" }]
                current: Config.options?.musicRecognition?.source ?? "output"
                onChose: value => Config.setNestedValue("musicRecognition.source", value)
            }
        }
        ConfigSlider {
            label: "Listen for"
            configKey: "musicRecognition.seconds"
            from: 4; to: 20; stepSize: 1
            value: Config.options?.musicRecognition?.seconds ?? 8
            onValueChanged: Config.setNestedValue("musicRecognition.seconds", Math.round(value))
            valueText: `${Math.round(value)} s`
        }
    }

    // ═══ Power Profiles ═══
    SettingsCard {
        icon: "battery_saver"
        title: "Power profiles"
        subtitle: "Restores the last-active power-profiles-daemon profile on shell start. Requires `power-profiles-daemon`."
        configKeys: ["powerProfiles"]

        StyledText {
            visible: PowerProfilePersistence.checked && !PowerProfilePersistence.available
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "power-profiles-daemon isn't installed or running, so there are no profiles to switch."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
        }
        ConfigSwitch {
            visible: PowerProfilePersistence.available
            label: "Restore on start"
            configKey: "powerProfiles.restoreOnStart"
            sublabel: "When off, power-profiles-daemon decides at boot"
            checked: Config.options?.powerProfiles?.restoreOnStart ?? true
            onCheckedChanged: Config.setNestedValue("powerProfiles.restoreOnStart", checked)
        }

        ConfigRow {
            visible: PowerProfilePersistence.available
            label: "Active profile"
            sublabel: "Persists across reboots when restore-on-start is on"

            RowLayout {
                spacing: 4

                Repeater {
                    model: ({
                        // Filter performance out when the daemon doesn't expose it
                        list: PowerProfiles.hasPerformanceProfile
                            ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
                            : [PowerProfile.PowerSaver, PowerProfile.Balanced]
                    }).list

                    RippleButton {
                        required property int modelData
                        readonly property string label: modelData === PowerProfile.PowerSaver
                            ? "Power saver"
                            : modelData === PowerProfile.Balanced
                                ? "Balanced"
                                : "Performance"
                        readonly property string symbol: modelData === PowerProfile.PowerSaver
                            ? "battery_saver"
                            : modelData === PowerProfile.Balanced
                                ? "balance"
                                : "rocket_launch"
                        implicitHeight: 28
                        buttonRadius: 8
                        toggled: PowerProfiles.profile === modelData
                        colBackgroundToggled: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"
                        contentItem: RowLayout {
                            spacing: 4
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            MaterialSymbol { text: symbol; iconSize: 14 }
                            StyledText { text: label; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        onClicked: PowerProfiles.profile = modelData
                    }
                }
            }
        }
    }

    // ═══ Location ═══
    SettingsCard {
        icon: "location_on"
        title: "Location"
        subtitle: "Where you are, for the weather, night light's sunset-to-sunrise schedule and the sun and moon of the Bioma pieces"
        configKeys: ["location"]

        ConfigSwitch {
            label: "Use my location"
            configKey: "location.enable"
            sublabel: "Off: nothing is looked up; the weather uses its own city setting"
            checked: Config.options?.location?.enable ?? true
            onCheckedChanged: if (checked !== (Config.options?.location?.enable ?? true)) Config.setNestedValue("location.enable", checked)
        }
        ConfigRow {
            label: "Find it"
            configKey: "location.mode"
            enabled: Config.options?.location?.enable ?? true
            sublabel: Location.valid ? `${Location.city ? Location.city + " · " : ""}${Location.latitude.toFixed(3)}, ${Location.longitude.toFixed(3)} · from ${({ geoclue: "GeoClue", wifi: "Wi-Fi nearby", ip: "your IP address", manual: "what you set" })[Location.source] ?? Location.source}`
                : Location.problem
            ChoiceRow {
                model: [{ value: "auto", label: "Automatically", icon: "my_location" }, { value: "manual", label: "Set it myself", icon: "edit_location" }]
                current: Config.options?.location?.mode ?? "auto"
                onChose: value => Config.setNestedValue("location.mode", value)
            }
        }
        StyledText {
            visible: (Config.options?.location?.mode ?? "auto") === "auto"
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: "Automatically: GeoClue (Wi-Fi or GPS, needs the geoclue service), else the Wi-Fi networks around you (below), else your IP address through ip-api.com, which gives your city, roughly."
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
        ConfigSwitch {
            visible: (Config.options?.location?.mode ?? "auto") === "auto"
            label: "Use nearby Wi-Fi networks"
            configKey: "location.wifi"
            sublabel: "When GeoClue gives nothing: sends the hardware addresses and signal strengths of the access points around you (not their names) to beaconDB, which may not cover your area yet"
            checked: Config.options?.location?.wifi ?? true
            onCheckedChanged: if (checked !== (Config.options?.location?.wifi ?? true)) Config.setNestedValue("location.wifi", checked)
        }
        ConfigRow {
            visible: (Config.options?.location?.mode ?? "auto") === "manual"
            label: "City"
            configKey: "location.city"
            sublabel: "The name shown, and what the weather looks up if no coordinates are set"
            ConfigTextInput {
                Layout.preferredWidth: 180
                text: Config.options?.location?.city ?? ""
                onEditingFinished: Config.setNestedValue("location.city", text.trim())
            }
        }
        ConfigRow {
            visible: (Config.options?.location?.mode ?? "auto") === "manual"
            label: "Latitude"
            configKey: "location.latitude"
            sublabel: "Decimal degrees, north positive (e.g. -6.8)"
            ConfigTextInput {
                Layout.preferredWidth: 110
                text: String(Config.options?.location?.latitude ?? 0)
                validator: t => (isFinite(Number(t)) && Math.abs(Number(t)) <= 90) ? "" : "-90 to 90"
                onEditingFinished: if (valid && text) Config.setNestedValue("location.latitude", Number(text))
            }
        }
        ConfigRow {
            visible: (Config.options?.location?.mode ?? "auto") === "manual"
            label: "Longitude"
            configKey: "location.longitude"
            sublabel: "Decimal degrees, east positive (e.g. 39.3)"
            ConfigTextInput {
                Layout.preferredWidth: 110
                text: String(Config.options?.location?.longitude ?? 0)
                validator: t => (isFinite(Number(t)) && Math.abs(Number(t)) <= 180) ? "" : "-180 to 180"
                onEditingFinished: if (valid && text) Config.setNestedValue("location.longitude", Number(text))
            }
        }
    }

    // ═══ Night Light ═══
    SettingsCard {
        icon: "nightlight"
        title: "Night light"
        subtitle: "Warms the screen at night (hyprsunset on Hyprland, wlsunset elsewhere): now, or on a schedule. Plus eye-care screen filters."
        configKeys: ["nightLight", "screenFilter"]

        ConfigRow {
            label: "Screen filter"
            configKey: "screenFilter.mode"
            sublabel: ScreenFilters.supported ? "Grayscale, sepia, high contrast, or colour correction for protan/deutan/tritan vision"
                : `Not available on ${CompositorService.compositor}: it has no screen shader`
            enabled: ScreenFilters.supported
            ChoiceRow {
                compact: false
                model: ScreenFilters.modes.map(m => ({ value: m.id, label: m.label, icon: m.icon }))
                current: ScreenFilters.mode
                onChose: value => ScreenFilters.set(value)
            }
        }

        ConfigSwitch {
            label: "On now"
            configKey: "nightLight.enable"
            sublabel: "The same switch as the night light toggle in the bar, pill and sidebar. Holds the night temperature over any schedule."
            checked: NightLight.enabled
            onCheckedChanged: if (checked !== NightLight.enabled) Config.setNestedValue("nightLight.enable", checked)
        }

        ConfigRow {
            label: "Automatic"
            configKey: "nightLight.schedule"
            sublabel: NightLight.schedule === "sun" ? "Warm from sunset to sunrise where you are"
                : NightLight.schedule === "times" ? "Warm between the times you set"
                : "Only when you turn it on"
            ChoiceRow {
                model: [
                    { value: "off", label: "Off", icon: "block" },
                    { value: "sun", label: "Sunset to sunrise", icon: "wb_twilight" },
                    { value: "times", label: "Set times", icon: "schedule" }
                ]
                current: NightLight.schedule
                onChose: value => Config.setNestedValue("nightLight.schedule", value)
            }
        }

        ConfigRow {
            visible: NightLight.schedule === "times"
            label: "From"
            configKey: "nightLight.start"
            sublabel: "24-hour time, HH:mm"
            ConfigTextInput {
                Layout.preferredWidth: 90
                placeholderText: "20:00"
                text: NightLight.start
                validator: t => NightLight.validTime(t) ? "" : "Use HH:mm, e.g. 20:00"
                onEditingFinished: if (valid && text) Config.setNestedValue("nightLight.start", text)
            }
        }
        ConfigRow {
            visible: NightLight.schedule === "times"
            label: "Until"
            configKey: "nightLight.end"
            sublabel: "24-hour time, HH:mm"
            ConfigTextInput {
                Layout.preferredWidth: 90
                placeholderText: "07:00"
                text: NightLight.end
                validator: t => NightLight.validTime(t) ? "" : "Use HH:mm, e.g. 07:00"
                onEditingFinished: if (valid && text) Config.setNestedValue("nightLight.end", text)
            }
        }
        ConfigSlider {
            visible: NightLight.schedule === "times"
            label: "Fade"
            configKey: "nightLight.fade"
            sublabel: "How long the change from day to night (and back) takes"
            from: 0; to: 120; stepSize: 5
            value: NightLight.fade
            onValueChanged: Config.setNestedValue("nightLight.fade", Math.round(value))
            valueText: `${Math.round(value)} min`
        }

        StyledText {
            visible: NightLight.schedule === "sun"
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: Location.valid ? `Sunset and sunrise for ${Location.city || `${Location.latitude.toFixed(2)}, ${Location.longitude.toFixed(2)}`} (Location card above)`
                : `${Location.problem}: set your location in the Location card above; until then the schedule waits`
            color: Location.valid ? Appearance.colors.colSubtext : Appearance.colors.colWarning
            font.pixelSize: Appearance.font.pixelSize.smaller
        }

        ConfigSlider {
            label: "Night temperature"
            configKey: "nightLight.nightTemp"
            sublabel: "Lower = warmer / more orange"
            from: 2500; to: 6500; stepSize: 100
            value: NightLight.nightTemp
            onValueChanged: Config.setNestedValue("nightLight.nightTemp", Math.round(value))
            valueText: `${Math.round(value)}K`
        }

        ConfigSlider {
            visible: NightLight.scheduled
            label: "Day temperature"
            configKey: "nightLight.dayTemp"
            sublabel: "Outside the night hours (6500K is neutral)"
            from: 4000; to: 6500; stepSize: 100
            value: NightLight.dayTemp
            onValueChanged: Config.setNestedValue("nightLight.dayTemp", Math.round(value))
            valueText: `${Math.round(value)}K`
        }

        ConfigSlider {
            label: "Gamma"
            configKey: "nightLight.gamma"
            sublabel: "Brightness curve while it's on; 1.0 leaves it as is"
            from: 0.5; to: 1.5; stepSize: 0.05
            value: NightLight.gamma
            onValueChanged: Config.setNestedValue("nightLight.gamma", Math.round(value * 100) / 100)
            valueText: value.toFixed(2)
        }

        ConfigRow {
            visible: NightLight.perMonitor
            label: "Monitors"
            configKey: "nightLight.outputs"
            sublabel: NightLight.outputs.length ? "Only the ones picked" : "All of them (pick some to limit it)"
            ChoiceRow {
                model: Quickshell.screens.map(sc => ({ value: sc.name, label: sc.name, icon: "monitor" }))
                current: NightLight.outputs
                onChose: value => {
                    const o = NightLight.outputs.slice(), i = o.indexOf(value)
                    if (i >= 0) o.splice(i, 1); else o.push(value)
                    Config.setNestedValue("nightLight.outputs", o)
                }
            }
        }
    }

    // ═══ Network panel ═══
    SettingsCard {
        icon: "hub"
        title: "Network panel"
        subtitle: "What the bar's network and Bluetooth icons (and the sidebar's Wi-Fi / Bluetooth chevrons) open"
        configKeys: ["network.panelStyle"]

        ConfigRow {
            label: "Network panel style"
            configKey: "network.panelStyle"
            sublabel: (Config.options?.network?.panelStyle ?? "classic") === "orbit"
                ? "Orbit: the animated Network Orbit panel (Wi-Fi, Bluetooth, Ethernet, VPN tabs)"
                : "Classic: the inline network and device pickers"
            ChoiceRow {
                model: [
                    { value: "classic", label: "Classic", icon: "list" },
                    { value: "orbit", label: "Orbit", icon: "hub", enabled: PanelGate.hosted("anoNetworkOrbit") }
                ]
                current: Config.options?.network?.panelStyle ?? "classic"
                onChose: value => Config.setNestedValue("network.panelStyle", value)
            }
        }
    }

    // ═══ Wi-Fi: hidden networks, covered names, hotspot ═══
    SettingsCard {
        id: wifiCard
        icon: "wifi_lock"
        title: "Wi-Fi privacy and hotspot"
        subtitle: "Cover network names, leave networks out of the list, join one that doesn't show its name, and set up this computer's hotspot"
        configKeys: ["network.maskNames", "network.hiddenNetworks", "network.hotspot"]

        ConfigSwitch {
            label: "Cover network names"
            configKey: "network.maskNames"
            sublabel: "Dots instead of Wi-Fi names in the bar, sidebar, lock screen and lists, for screenshots and screen sharing; point at one to read it"
            checked: Network.maskNames
            onCheckedChanged: if (checked !== Network.maskNames) Config.setNestedValue("network.maskNames", checked)
        }

        ConfigRow {
            label: "Left-out networks"
            configKey: "network.hiddenNetworks"
            sublabel: Network.hiddenNames.length ? "Not shown in the Wi-Fi lists. Remove one here to see it again"
                : "None. Point at a network in the sidebar's Wi-Fi list to leave it out"
        }
        Repeater {
            model: Network.hiddenNames
            delegate: RowLayout {
                id: outRow
                required property string modelData
                Layout.fillWidth: true
                HoverHandler { id: outHover }
                StyledText {
                    Layout.fillWidth: true
                    text: outHover.hovered ? outRow.modelData : Network.shownName(outRow.modelData)
                    elide: Text.ElideRight
                }
                ToolbarButton { iconName: "playlist_add"; toolTipText: "Put back in the lists"; onClicked: Network.unhideNetwork(outRow.modelData) }
            }
        }

        ConfigRow {
            label: "Join a hidden network"
            sublabel: Network.wifiEnabled ? "For a network that doesn't show its name. Its security type is found by itself; it's saved and reconnects like any other"
                : "Turn Wi-Fi on first"
        }
        HiddenNetworkForm {
            Layout.fillWidth: true
            enabled: Network.wifiEnabled
        }

        ConfigRow {
            label: "Hotspot name"
            configKey: "network.hotspot.ssid"
            sublabel: Network.hiddenNameError(hotspotName.text) || "What other devices look for. Changes apply the next time the hotspot starts"
            StyledTextInput {
                id: hotspotName
                boxed: true
                text: Config.options?.network?.hotspot?.ssid ?? ""
                onEditingFinished: if (text && !Network.hiddenNameError(text)) Config.setNestedValue("network.hotspot.ssid", text)
                Layout.preferredWidth: 200
            }
        }
        ConfigRow {
            label: "Hotspot password"
            configKey: "network.hotspot.password"
            sublabel: hotspotPw.valid ? "8 to 63 characters; empty makes one up when the hotspot first starts" : "Not saved: it needs 8 to 63 characters"
            StyledTextInput {
                id: hotspotPw
                readonly property bool valid: text === "" || /^[ -~]{8,63}$/.test(text)
                boxed: true
                echoMode: pwEye.on ? TextInput.Normal : TextInput.Password
                text: Config.options?.network?.hotspot?.password ?? ""
                onEditingFinished: if (valid) Config.setNestedValue("network.hotspot.password", text)
                Layout.preferredWidth: 200
            }
            ToolbarButton {
                id: pwEye
                property bool on: false
                iconName: on ? "visibility_off" : "visibility"
                toolTipText: on ? "Hide the password" : "Show the password"
                onClicked: on = !on
            }
        }
        ConfigSwitch {
            label: "Hide the hotspot's name"
            configKey: "network.hotspot.hidden"
            sublabel: "Other devices don't see it in their list and have to type the name. It keeps the list tidy rather than safe: the password is what protects it"
            checked: Config.options?.network?.hotspot?.hidden ?? false
            onCheckedChanged: if (checked !== (Config.options?.network?.hotspot?.hidden ?? false)) Config.setNestedValue("network.hotspot.hidden", checked)
        }
    }

    // ═══ Network Usage ═══
    SettingsCard {
        icon: "monitoring"
        title: "Network usage tracking"
        advanced: true // hidden unless Settings shows advanced options (search still finds it)
        subtitle: "Polls /proc/net/dev for per-interface bandwidth. Powers sparkline widgets when consumed by a UI surface."
        configKeys: ["network.usage"]

        ConfigSwitch {
            id: nuEnable
            label: "Enable"
            configKey: "network.usage.enable"
            checked: Config.options?.network?.usage?.enable ?? false
            onCheckedChanged: Config.setNestedValue("network.usage.enable", checked)
        }

        ConfigSlider {
            label: "Poll interval"
            configKey: "network.usage.intervalMs"
            from: 250; to: 5000; stepSize: 250
            enabled: nuEnable.checked
            value: Config.options?.network?.usage?.intervalMs ?? 1000
            onValueChanged: Config.setNestedValue("network.usage.intervalMs", Math.round(value))
            valueText: Format.formatDuration(value)
        }

        ConfigSlider {
            label: "History length"
            configKey: "network.usage.historyLength"
            sublabel: "Number of samples kept for sparkline display"
            from: 10; to: 120; stepSize: 5
            enabled: nuEnable.checked
            value: Config.options?.network?.usage?.historyLength ?? 30
            onValueChanged: Config.setNestedValue("network.usage.historyLength", Math.round(value))
            valueText: `${Math.round(value)} pts`
        }
    }

    // ═══ KDE Connect ═══
    SettingsCard {
        icon: "smartphone"
        title: "KDE Connect"
        subtitle: "Your phone's battery in the bar (module \"Phone\"), ring, ping, clipboard and files; needs kdeconnectd running · off by default"
        configKeys: ["kdeConnect"]

        ConfigSwitch {
            label: "Enable KDE Connect"
            configKey: "kdeConnect.enable"
            sublabel: !(Config.options?.kdeConnect?.enable ?? false) ? "Off: nothing runs"
                : KdeConnect.daemon === "hung" ? "kdeconnectd is running but not answering: restart it"
                : KdeConnect.daemon === "missing" ? "kdeconnectd isn't running (start it from your compositor's autostart)"
                : `${KdeConnect.devices.filter(d => d.paired).length} paired · ${KdeConnect.devices.filter(d => d.paired && d.reachable).length} reachable`
            checked: Config.options?.kdeConnect?.enable ?? false
            onCheckedChanged: Config.setNestedValue("kdeConnect.enable", checked)
        }
        ConfigRow {
            label: "Device"
            configKey: "kdeConnect.device"
            sublabel: "The one the bar shows and actions go to"
            visible: KdeConnect.devices.filter(d => d.paired).length > 1
            ChoiceRow {
                model: [{ value: "", label: "First reachable", icon: "smartphone" }].concat(KdeConnect.devices.filter(d => d.paired).map(d => ({ value: d.id, label: d.name, icon: "smartphone" })))
                current: Config.options?.kdeConnect?.device ?? ""
                onChose: value => Config.setNestedValue("kdeConnect.device", value)
            }
        }
    }

    // ═══ VPN ═══
    SettingsCard {
        icon: "vpn_key"
        title: "VPN"
        subtitle: "Connection status + control for tailscale, netbird, warp, wireguard, or a custom CLI. "
        configKeys: ["vpn"]

        ConfigSwitch {
            id: vpnEnable
            label: "Enable VPN service"
            configKey: "vpn.enable"
            sublabel: "When off, no provider CLI is queried regardless of `providers` content"
            checked: Config.options?.vpn?.enable ?? true
            onCheckedChanged: Config.setNestedValue("vpn.enable", checked)
        }

        ConfigSwitch {
            label: "Notify on state change"
            configKey: "vpn.notifyOnChange"
            sublabel: "A notification when the VPN connects, disconnects or can't connect"
            enabled: vpnEnable.checked
            checked: Config.options?.vpn?.notifyOnChange ?? true
            onCheckedChanged: Config.setNestedValue("vpn.notifyOnChange", checked)
        }

        ConfigRow {
            label: "Provider"
            configKey: "vpn.providers"
            sublabel: vpnEnable.checked && VPN.enabled
                ? `${VPN.picked ? "" : "Using "}${VPN.currentConfig?.displayName ?? VPN.providerName}: ${VPN.status.state}${VPN.status.reason ? " (" + VPN.status.reason + ")" : ""}`
                : "Automatic uses the VPN that is connected, or the only one installed"
            ChoiceRow {
                enabled: vpnEnable.checked
                model: {
                    const known = ["netbird", "tailscale", "wireguard", "warp"], label = { netbird: "NetBird", tailscale: "Tailscale", wireguard: "WireGuard", warp: "WARP" }
                    const yours = VPN.providers.filter(p => typeof p === "object" && p.name && !known.includes(p.name)).map(p => p.name)
                    return [{ value: "", label: "Automatic", icon: "autorenew" }].concat(known.concat(yours).map(n => ({ value: n, label: label[n] ?? n, icon: "vpn_key" })))
                }
                current: VPN.picked
                onChose: value => VPN.useProvider(value)
            }
        }

        // NetBird's server, read from NetBird itself: the same one its CLI and window use.
        ConfigRow {
            id: nbServer
            visible: VPN.enabled && VPN.providerName === "netbird"
            label: "NetBird server"
            searchable: true
            sublabel: !VPN.netbirdServer ? "NetBird hasn't reported its server yet"
                : nbUrl.text.trim() !== VPN.netbirdServer && !VPN.validServer(nbUrl.text.trim()) ? "Enter a full address, like https://netbird.example.com:443"
                : "The management server of the active profile. Changing it reconnects, and you may have to log in"
            RowLayout {
                spacing: 6
                ConfigTextInput {
                    id: nbUrl
                    Layout.preferredWidth: 260; Layout.minimumWidth: 260
                    placeholderText: "https://api.netbird.io:443"
                    // Follows NetBird (a change made in the CLI too), except while you type.
                    Binding on text { when: !nbUrl.inputFocused && !nbApply.offered; value: VPN.netbirdServer; restoreMode: Binding.RestoreNone }
                }
                RippleButton {
                    id: nbApply
                    property bool offered: false
                    Connections {
                        target: nbUrl
                        function onTextChanged() { nbApply.offered = nbUrl.inputFocused && nbUrl.text.trim() !== VPN.netbirdServer }
                    }
                    visible: offered
                    enabled: VPN.validServer(nbUrl.text.trim()) && !VPN.connecting && !VPN.netbirdNetworksBusy
                    buttonText: "Use"
                    onClicked: if (VPN.setNetBirdServer(nbUrl.text.trim())) offered = false
                }
            }
        }

        VpnOptions {
            visible: VPN.enabled && VPN.takesOptions
            Layout.fillWidth: true
            onChanged: flag => { upRow.note = ""; if (VPN.activeOptions[flag] === undefined) upRow.stale = VPN.connected } // no telling whether it is in use
        }

        ConfigRow {
            visible: VPN.enabled && VPN.providerName === "wireguard"
            label: "WireGuard tunnel"
            searchable: true
            sublabel: !VPN.validTunnel(wgName.text.trim()) ? "Letters, digits and _ = + . - only, up to 15"
                : `Uses /etc/wireguard/${wgName.text.trim()}.conf. wg-quick takes no options: they are set in that file`
            ConfigTextInput {
                id: wgName
                Layout.preferredWidth: 260; Layout.minimumWidth: 260; Layout.maximumWidth: 260
                placeholderText: "wg0"
                Binding on text { when: !wgName.inputFocused; value: VPN.interfaceName; restoreMode: Binding.RestoreNone }
                onEditingFinished: if (VPN.validTunnel(text.trim()) && text.trim() !== VPN.interfaceName) VPN.setProviderFields({ interface: text.trim() })
            }
        }

        // What `up` is run with besides those. A whole command can be pasted: its setup key,
        // server and sudo go to their own rows.
        ConfigRow {
            id: upRow
            property string note: ""
            property bool stale: false // saved, but connected with the old ones
            property bool offered: false // typed, not saved yet
            Connections {
                target: upField
                function onTextChanged() { if (upField.inputFocused) upRow.offered = upField.text.trim() !== VPN.upText }
            }
            Connections {
                target: VPN
                function onProviderNameChanged() { upRow.offered = false; upRow.note = ""; upRow.stale = false }
            }
            visible: VPN.enabled && VPN.takesOptions
            label: "Other options"
            searchable: true
            sublabel: upRow.note !== "" ? upRow.note
                : VPN.connected && upRow.stale ? "Saved · applied when you reconnect"
                : VPN.connected && VPN.pendingOptions.length ? `${VPN.pendingOptions.length} change${VPN.pendingOptions.length === 1 ? "" : "s"} saved · applied when you reconnect`
                : `Anything else for \`${VPN.providerName} up\`. Paste your whole command to fill in everything here`
                    + (VPN.activeOthers.length ? `. Also on now: ${VPN.activeOthers.join(" ")}` : "")
            function save() {
                const o = VPN.parseOptions(upField.text)
                if (o.error) { upRow.note = o.error; return }
                VPN.setTyped(o.args, o.whole)
                if (o.admin) VPN.setProviderFields({ admin: true })
                upRow.offered = false
                upField.text = VPN.upText
                upRow.stale = VPN.connected && o.args.length > 0 && (VPN.upOptions.extra.length > 0 || !VPN.activeKnown)
                const extra = []
                if (o.admin) extra.push("connects as administrator")
                if (o.server && o.server !== VPN.netbirdServer) { nbUrl.text = o.server; nbApply.offered = true; extra.push("press Use to change the server") }
                upRow.note = ["Saved"].concat(extra, upRow.stale || (VPN.connected && VPN.pendingOptions.length) ? ["applies when you reconnect"] : []).join(" · ")
                if (o.setupKey) VPN.setSetupKey(o.setupKey, err => upRow.note = err ? `Options saved, but not the setup key: ${err}` : upRow.note + " · setup key saved apart")
            }
            RowLayout {
                spacing: 6
                ConfigTextInput {
                    id: upField
                    Layout.preferredWidth: 260; Layout.minimumWidth: 260
                    placeholderText: "--option value …"
                    Binding on text { when: !upField.inputFocused && !upRow.offered; value: VPN.upText; restoreMode: Binding.RestoreNone }
                }
                RippleButton { visible: upRow.offered; buttonText: "Save"; onClicked: upRow.save() }
                RippleButton {
                    visible: !upRow.offered && VPN.connected && (upRow.stale || VPN.pendingOptions.length > 0)
                    enabled: !VPN.connecting
                    buttonText: "Reconnect"
                    onClicked: { VPN.reconnect(); upRow.note = ""; upRow.stale = false }
                }
            }
        }

        ConfigRow {
            visible: VPN.enabled && VPN.takesOptions
            label: "Connect as administrator"
            searchable: true
            sublabel: VPN.connectError ? `Last connect failed: ${VPN.connectError}`
                : VPN.adminNeeded ? (VPN.providerName === "tailscale" ? "Needed: Tailscale asks for it unless you are its \"User allowed without sudo\"" : "Needed for your changes: you will be asked for your password when you connect")
                : VPN.upAdmin ? "Asks for your password each time. Your options don't need it now"
                : VPN.activeOptions["--allow-server-ssh"] === true ? "Not needed now: NetBird already has your SSH options. You are asked only when a change needs it"
                : "Asks for your password only when a change needs it"
            ChoiceRow {
                model: [{ value: false, label: "When needed", icon: "autorenew" }, { value: true, label: "Always", icon: "admin_panel_settings" }]
                current: VPN.upAdmin
                onChose: value => VPN.setProviderFields({ admin: value })
            }
        }

        ConfigRow {
            id: keyRow
            property string note: ""
            visible: VPN.enabled && VPN.providerName === "netbird"
            label: "NetBird setup key"
            searchable: true
            sublabel: keyRow.note !== "" ? keyRow.note
                : VPN.hasSetupKey ? "Saved in a file only you can read, never in config.json. Save an empty field to remove it"
                : "Optional: joins this computer to your network without a browser login. Never kept in config.json"
            ConfigTextInput {
                id: keyField
                Layout.preferredWidth: 260
                echoMode: TextInput.Password
                placeholderText: VPN.hasSetupKey ? "•••••• (saved)" : "Paste key"
                iconAction: "save"
                onIconClicked: {
                    const value = text.trim()
                    VPN.setSetupKey(value, err => { keyRow.note = err || (value ? "Key saved" : "Key removed"); if (!err) keyField.text = "" })
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: vpnHelp.implicitHeight + 16
            radius: Appearance?.rounding.small ?? 8
            color: Appearance?.colors.colLayer2 ?? "#3a3845"
            border.width: 1
            border.color: Appearance?.colors.colOutlineVariant ?? "#44444466"
            ColumnLayout {
                id: vpnHelp
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    text: "Custom providers are added to vpn.providers in config.json, then picked above: { name, enabled, connectCmd, disconnectCmd, interface, displayName }."
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    wrapMode: Text.Wrap
                    opacity: 0.75
                }
                RippleButton {
                    implicitHeight: 28
                    buttonRadius: Appearance?.rounding.small ?? 6
                    contentItem: RowLayout {
                        spacing: 6
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        MaterialSymbol { text: "edit"; iconSize: 14 }
                        StyledText { text: "Open config.json"; font.pixelSize: Appearance.font.pixelSize.smaller }
                    }
                    onClicked: DefaultApps.launch(["xdg-open", Directories.userConfigPath])
                }
            }
        }
    }

    // ═══ NetworkManager VPNs ═══
    SettingsCard {
        icon: "vpn_lock"
        title: "NetworkManager VPNs"
        subtitle: "VPN and WireGuard connections set up in NetworkManager (nm-connection-editor, `nmcli connection import`): on or off. The bar's network icon shows a small shield while one is on."

        StyledText {
            visible: Network.vpnConnections.length === 0
            text: "No VPN or WireGuard connections in NetworkManager"
            font.pixelSize: Appearance.font.pixelSize.smaller
            opacity: 0.6
        }

        Repeater {
            model: Network.vpnConnections
            ConfigRow {
                required property var modelData
                label: modelData.name
                sublabel: `${modelData.type === "wireguard" ? "WireGuard" : "VPN"} · ${Network.vpnBusy === modelData.uuid ? "working…" : (modelData.state || "off")}`
                StyledSwitch {
                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                    enabled: Network.vpnBusy === ""
                    checked: modelData.state !== ""
                    onToggled: Network.setVpnActive(modelData.uuid, checked)
                }
            }
        }

        NoticeBox {
            visible: Network.vpnError.length > 0
            level: "error"
            text: Network.vpnError
        }
    }

    // ═══ Calendar (external sync) ═══
    SettingsCard {
        icon: "event"
        title: "Calendar sync"
        subtitle: "Subscribe to ICS/iCal feeds (Google Calendar, work calendars, public schedules). Events appear wherever the calendar surface is rendered."
        configKeys: ["calendar"]

        ConfigSwitch {
            id: calEnable
            label: "Enable"
            configKey: "calendar.externalSync.enable"
            checked: Config.options?.calendar?.externalSync?.enable ?? false
            onCheckedChanged: Config.setNestedValue("calendar.externalSync.enable", checked)
        }

        ConfigSlider {
            label: "Refresh interval"
            configKey: "calendar.externalSync.refreshMinutes"
            from: 5; to: 240; stepSize: 5
            enabled: calEnable.checked
            value: Config.options?.calendar?.externalSync?.refreshMinutes ?? 15
            onValueChanged: Config.setNestedValue("calendar.externalSync.refreshMinutes", Math.round(value))
            valueText: `${Math.round(value)} min`
        }

        ConfigRow {
            label: "Sources"
            sublabel: {
                const n = (Config.options?.calendar?.externalSync?.sources ?? []).length;
                return n === 0
                    ? "No feeds configured. Add iCal/CalDAV URLs to calendar.externalSync.sources in config.json."
                    : `${n} feed${n === 1 ? "" : "s"} configured · ${CalendarSync.events.length} events loaded`;
            }
            RowLayout {
                spacing: 8
                StyledText {
                    text: CalendarSync.fetching ? "syncing…" : (CalendarSync.ready ? "ready" : "idle")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    opacity: 0.6
                    font.family: Appearance?.font.family.mono ?? "monospace"
                }
                RippleButton {
                    implicitHeight: 28
                    buttonRadius: Appearance?.rounding.small ?? 6
                    contentItem: RowLayout {
                        spacing: 6
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        MaterialSymbol { text: "edit"; iconSize: 14 }
                        StyledText { text: "Open config.json"; font.pixelSize: Appearance.font.pixelSize.smaller }
                    }
                    onClicked: DefaultApps.launch(["xdg-open", Directories.userConfigPath])
                }
            }
        }
    }

    // ═══ Lyrics ═══
    SettingsCard {
        icon: "lyrics"
        title: "Lyrics"
        subtitle: "Synchronized lyrics for the active media player. Reads local .lrc files, falls back to LRCLIB and NetEase online sources."
        configKeys: ["lyrics"]

        ConfigSwitch {
            id: lyEnable
            label: "Enable"
            configKey: "lyrics.enable"
            checked: Config.options?.lyrics?.enable ?? false
            onCheckedChanged: Config.setNestedValue("lyrics.enable", checked)
        }

        ConfigSwitch {
            label: "Visible by default"
            configKey: "lyrics.visible"
            sublabel: "When off, surfaces start collapsed and the user has to toggle"
            enabled: lyEnable.checked
            checked: Config.options?.lyrics?.visible ?? true
            onCheckedChanged: Config.setNestedValue("lyrics.visible", checked)
        }

        // Backend picker (Auto / Local / LRCLIB / NetEase)
        ConfigRow {
            label: "Backend"
            configKey: "lyrics.backend"
            sublabel: {
                const b = Config.options?.lyrics?.backend ?? "Auto";
                if (b === "Local")   return "Local files only — no network calls";
                if (b === "LRCLIB")  return "Online via lrclib.net (open public corpus)";
                if (b === "NetEase") return "Online via music.163.com (Chinese-music coverage)";
                return "Auto: local file → LRCLIB → NetEase";
            }
            enabled: lyEnable.checked

            ChoiceRow {
                compact: false
                itemSpacing: 4
                model: [
                    { value: "Auto", label: "Auto", icon: "auto_awesome" },
                    { value: "Local", label: "Local", icon: "folder" },
                    { value: "LRCLIB", label: "LRCLIB", icon: "cloud" },
                    { value: "NetEase", label: "NetEase", icon: "language" }
                ]
                current: Config.options?.lyrics?.backend ?? "Auto"
                onChose: value => Config.setNestedValue("lyrics.backend", value)
            }
        }

        ConfigRow {
            label: "Lyrics directory"
            configKey: "lyrics.dir"
            sublabel: "Path for local .lrc files. Supports `~` expansion."
            enabled: lyEnable.checked
            StyledTextInput {
                boxed: true
                text: Config.options?.lyrics?.dir ?? "~/.config/anoshell/lyrics"
                onEditingFinished: Config.setNestedValue("lyrics.dir", text.trim())
                Layout.preferredWidth: 220
                font.family: Appearance?.font.family.mono ?? "monospace"
            }
        }
    }

    // ═══ Shell ═══
    SettingsCard {
        icon: "terminal"
        title: "Shell"
        advanced: true // hidden unless Settings shows advanced options (search still finds it)
        subtitle: "Which shell ano scripts run under. Auto detects from $SHELL; override here when you want bash scripts to run under a specific interpreter."
        configKeys: ["shell"]

        ConfigRow {
            label: "Preferred shell"
            configKey: "shell.preferred"
            sublabel: `Detected from $SHELL: ${ShellExec.detected}. Active: ${ShellExec.current}.`

            RowLayout {
                spacing: 4
                Repeater {
                    model: ["", "bash", "zsh", "fish", "nushell"]
                    RippleButton {
                        required property string modelData
                        implicitHeight: 26
                        buttonRadius: 6
                        toggled: (Config.options?.shell?.preferred ?? "") === modelData
                        colBackgroundToggled: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"
                        contentItem: StyledText {
                            text: modelData === "" ? "Auto" : modelData
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                        }
                        onClicked: Config.setNestedValue("shell.preferred", modelData)
                    }
                }
            }
        }
    }
}

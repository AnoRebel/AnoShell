import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import "."

/**
 * About page with elaborate user profile card (avatar + icon picker),
 * shell info, system details, and credits.
 */
ColumnLayout {
    id: root
    spacing: 16

    property bool _confirmingResetAll: false

    // Asks the host (overlay or standalone window) to show another page.
    signal pageRequested(int index)

    // The lease: the player card's live stats are pushed only while Home is on screen.
    property bool _leased: false
    function _lease(on) {
        if (on === root._leased) return
        root._leased = on
        Game.hold(on)
        console.log(`[home] lease ${on ? "on" : "off"}`)
    }
    onVisibleChanged: root._lease(visible)
    Component.onCompleted: root._lease(visible)
    Component.onDestruction: root._lease(false)

    SettingsPageHeader {
        title: "Home"
        subtitle: "Quick settings, your profile, the shell, your system and credits"
        configRoots: ["user"]
    }

    // ═══ AnoShell update waiting (Settings → Updates has the rest) ═══
    UpdateOfferCard {
        compact: true
        onOpenUpdates: root.pageRequested(SettingsRegistry.pages.findIndex(p => p.name === "Updates"))
    }

    // ═══ Player card ═══
    // A glance at the game (no anod, no card); click for the Player page.
    Rectangle {
        visible: Game.profile !== null
        Layout.fillWidth: true
        implicitHeight: playerCardCol.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1
        border.width: Appearance.borders.width
        border.color: Appearance.borders.color

        ColumnLayout {
            id: playerCardCol
            anchors { fill: parent; margins: 12 }
            spacing: 10
            PlayerSummary { showStreak: false; avatarSize: 72 }
            StatBars { live: Game.live }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            readonly property bool swipeThrough: true   // the whole card is a link: the Style Book still swipes from it
            onClicked: root.pageRequested(SettingsRegistry.pages.findIndex(p => p.name === "Player"))
        }
    }

    // ═══ Quick settings ═══
    // The few things people change most, so Home is useful on its own; each
    // also lives on its own page (search finds them by plain words).
    SettingsCard {
        icon: "bolt"
        title: "Quick settings"
        subtitle: "The things you change most; everything else is a page away or a search away (Ctrl+K)"
        configKeys: ["appearance.colors.darkMode", "appearance.lookTextures", "appearance.radius.enable", "appearance.fonts.scale", "settings.style"]
        collapsible: false

        ConfigRow {
            label: "Mode"
            configKey: "appearance.colors.darkMode"
            sublabel: "Dark or light shell"
            ChoiceRow {
                model: [{ value: "dark", label: "Dark", icon: "dark_mode" }, { value: "light", label: "Light", icon: "light_mode" }]
                current: (Config.options?.appearance?.colors?.darkMode ?? true) ? "dark" : "light"
                onChose: value => Wallpapers.pickColors({ mode: value })
            }
        }
        ConfigSwitch {
            label: "Patterns on surfaces"
            configKey: "appearance.lookTextures"
            sublabel: "Off: plain colour everywhere"
            checked: Config.options?.appearance?.lookTextures ?? true
            onCheckedChanged: Config.setNestedValue("appearance.lookTextures", checked)
        }
        ConfigSwitch {
            label: "Rounded corners"
            configKey: "appearance.radius.enable"
            sublabel: "Off: square corners (sizes per place: Appearance → Corners)"
            checked: Config.options?.appearance?.radius?.enable ?? true
            onCheckedChanged: Config.setNestedValue("appearance.radius.enable", checked)
        }
        ConfigSlider {
            label: "Text size"
            configKey: "appearance.fonts.scale"
            from: 0.8; to: 1.4; stepSize: 0.05
            value: Config.options?.appearance?.fonts?.scale ?? 1
            onValueChanged: Config.setNestedValue("appearance.fonts.scale", Math.round(value * 20) / 20)
            valueText: `${Math.round(value * 100)}%`
        }
        ConfigRow {
            label: "Settings style"
            configKey: "settings.style"
            sublabel: "Pages: this window. Book: the Style Book, a book of chapters dressed by your desktop theme (←/→ turn, 1–9 chapters, Ctrl+K finds a setting)"
            ChoiceRow {
                model: [{ value: "pages", label: "Pages", icon: "view_sidebar" }, { value: "book", label: "Book", icon: "menu_book" }]
                current: Config.options?.settings?.style ?? "pages"
                onChose: value => Config.setNestedValue("settings.style", value)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            RippleButton { buttonText: "Change wallpaper"; onClicked: GlobalStates.wallpaperSelectorOpen = true }
        }
    }

    // ═══ User Profile ═══
    SettingsCard {
        icon: "person"
        title: "User Profile"
        subtitle: "Avatar, display name, and account settings"
        configKeys: ["user"]
        collapsible: false

        // Profile card with large avatar + greeting
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 140
            radius: Appearance?.rounding.normal ?? 12
            color: Appearance?.colors.colLayer2 ?? "#2B2930"
            clip: true

            // Subtle gradient overlay
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba((Appearance?.colors.colPrimary ?? "#65558F").r, (Appearance?.colors.colPrimary ?? "#65558F").g, (Appearance?.colors.colPrimary ?? "#65558F").b, 0.12) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            RowLayout {
                anchors { fill: parent; margins: 16 }
                spacing: 20

                // Avatar with change overlay
                Item {
                    Layout.preferredWidth: 96
                    Layout.preferredHeight: 96

                    // Border ring
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: 3
                        border.color: Appearance?.colors.colPrimary ?? "#65558F"
                    }

                    // Avatar image with circular clip
                    Item {
                        anchors.centerIn: parent
                        width: 86; height: 86

                        Rectangle {
                            id: avatarMask
                            anchors.fill: parent
                            radius: width / 2
                            visible: false
                        }

                        Image {
                            id: avatarImg
                            anchors.fill: parent
                            source: `file://${Directories.userAvatarPath}`
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false // Don't cache so it updates when changed
                            sourceSize: Qt.size(192, 192)
                            visible: false

                            onStatusChanged: {
                                // ~/.face, then AccountsService, then ~/.face.icon; none: the fallback below
                                // (never round again: that retried twice a frame for as long as Home was open).
                                if (status === Image.Error) {
                                    const s = String(source)
                                    if (s.indexOf(Directories.userAvatarPathFaceIcon) >= 0) return
                                    source = s.indexOf(Directories.userAvatarPathAccountsService) >= 0
                                        ? `file://${Directories.userAvatarPathFaceIcon}` : `file://${Directories.userAvatarPathAccountsService}`
                                }
                            }
                        }

                        OpacityMask {
                            anchors.fill: parent
                            source: avatarImg
                            maskSource: avatarMask
                            visible: avatarImg.status === Image.Ready
                        }

                        // Fallback
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
                            visible: avatarImg.status !== Image.Ready

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "person"
                                iconSize: 42
                                color: Appearance?.colors.colPrimary ?? "#65558F"
                            }
                        }
                    }

                    // Hover overlay for change
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "#99000000"
                        opacity: avatarHover.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(150) } }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2
                            MaterialSymbol { text: "photo_camera"; iconSize: 22; color: "white"; Layout.alignment: Qt.AlignHCenter }
                            StyledText { text: "Change"; font.pixelSize: Appearance.font.pixelSize.smallest; color: "white"; Layout.alignment: Qt.AlignHCenter }
                        }
                    }

                    MouseArea {
                        id: avatarHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: avatarPicker.running = true
                    }
                }

                // Greeting + user info
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        id: greetingText
                        // _tick is incremented every minute by the timer
                        // below — referencing it makes Qt re-evaluate the
                        // expression so the greeting stays current across
                        // midnight without a full re-render.
                        property int _tick: 0
                        Timer {
                            interval: 60_000
                            repeat: true
                            running: true
                            onTriggered: greetingText._tick++
                        }
                        text: {
                            greetingText._tick // bind tracker
                            const hour = new Date().getHours()
                            if (hour < 5) return "Good Night"
                            if (hour < 12) return "Good Morning"
                            if (hour < 18) return "Good Afternoon"
                            return "Good Evening"
                        }
                        font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                        color: Appearance?.colors.colPrimary ?? "#65558F"
                    }
                    StyledText {
                        text: Quickshell.env("USER") || "user"
                        font.pixelSize: Appearance?.font.pixelSize.huger ?? 28
                        font.weight: Font.Bold
                        font.capitalization: Font.Capitalize
                    }
                    StyledText {
                        text: `${Quickshell.env("HOSTNAME") || "localhost"} • ${CompositorService.compositor}`
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                        opacity: 0.5
                    }
                }

                // Quick action buttons
                ColumnLayout {
                    spacing: 4
                    ToolbarButton { iconName: "lock"; iconSize: 20; toolTipText: "Lock screen"; onClicked: Quickshell.execDetached(["loginctl", "lock-session"]) }
                    ToolbarButton { iconName: "manage_accounts"; iconSize: 20; toolTipText: "Manage account"; onClicked: DefaultApps.launch(["xdg-open", "settings://users"]) }
                }
            }
        }

        // Avatar file picker process (uses zenity)
        Process {
            id: avatarPicker
            command: ["zenity", "--file-selection", "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.bmp", "--title=Choose Avatar Image"]
            stdout: StdioCollector {
                id: avatarPickerOutput
                onStreamFinished: {
                    const path = avatarPickerOutput.text.trim()
                    if (path.length > 0) {
                        // Path as an argument, never interpolated into the script.
                        avatarCopyProc.command = ["sh", "-c", 'cp -- "$1" ~/.face && cp -- "$1" ~/.face.icon', "sh", path]
                        avatarCopyProc.running = true
                    }
                }
            }
        }

        Process {
            id: avatarCopyProc
            onExited: (exitCode, exitStatus) => {
                if (exitCode === 0) {
                    // Force reload by toggling source
                    avatarImg.source = ""
                    avatarImg.source = `file://${Directories.userAvatarPath}`
                    Quickshell.execDetached(["notify-send", "Avatar Updated", "Your profile picture has been changed", "-a", "Ano Shell"])
                }
            }
        }

        // Custom avatar path override
        ConfigRow {
            label: "Custom avatar path"
            configKey: "user.avatarPath"
            sublabel: "Override ~/.face with a custom path (leave empty for default)"
            StyledTextInput {
                boxed: true
                text: Config.options?.user?.avatarPath ?? ""
                onEditingFinished: Config.setNestedValue("user.avatarPath", text)
                Layout.fillWidth: true
                font.family: Appearance?.font.family.mono ?? "monospace"
                font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            }
        }
    }

    // ═══ Shell Info ═══
    SettingsCard {
        icon: "terminal"
        title: "Ano Shell"
        subtitle: "A comprehensive QuickShell desktop shell"
        collapsible: false
        configKeys: []

        // Logo area
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 80
            Layout.alignment: Qt.AlignHCenter

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol { text: "terminal"; iconSize: 48; color: Appearance?.colors.colPrimary ?? "#65558F"; Layout.alignment: Qt.AlignHCenter }
                StyledText {
                    text: "Ano Shell"
                    font.pixelSize: Appearance?.font.pixelSize.huger ?? 24
                    font.weight: Font.Bold
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }
    }

    // ═══ System Details ═══
    SettingsCard {
        icon: "computer"
        title: "System Details"
        subtitle: "Runtime environment and paths"
        configKeys: []

        Repeater {
            model: [
                { label: "Compositor", value: CompositorService.compositor },
                { label: "Daemon (anod)", value: Anod.available ? `connected · ${Anod.version}`
                    : Anod.error || "not running: wallpaper pipeline and hooks unavailable (see docs/anod.md)" },
                { label: "Shell root", value: Directories.shellRoot },
                { label: "Config file", value: Directories.userConfigPath },
                { label: "Uptime", value: DateTime.uptime },
                { label: "User", value: Quickshell.env("USER") || "unknown" },
                { label: "Hostname", value: Quickshell.env("HOSTNAME") || Quickshell.env("HOST") || "localhost" },
                { label: "Desktop", value: Quickshell.env("XDG_CURRENT_DESKTOP") || "unknown" },
                { label: "Session", value: Quickshell.env("XDG_SESSION_TYPE") || "unknown" },
            ]

            RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 12
                StyledText {
                    text: modelData.label
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    opacity: 0.5
                    Layout.preferredWidth: 140 // fits "Daemon (anod)"
                }
                StyledText {
                    text: modelData.value
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    font.family: Appearance?.font.family.mono ?? "monospace"
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
            }
        }
    }

    PresetsCard {}

    // ═══ Errors ═══
    // QML warnings and errors the running shell logged since it started
    // (services/ShellErrors.qml). Shown as plain text: log lines can carry
    // anything a package printed.
    SettingsCard {
        id: errorsCard
        icon: "bug_report"
        title: "Errors"
        subtitle: ShellErrors.count === 0 ? "No QML warnings or errors since the shell started"
            : `${ShellErrors.total} warning${ShellErrors.total === 1 ? "" : "s"} and errors since the shell started`
            + (ShellErrors.errors ? ` (${ShellErrors.errors} error${ShellErrors.errors === 1 ? "" : "s"})` : "")
        configKeys: []
        expanded: ShellErrors.count > 0

        // Refreshed while the card is shown, never in the background.
        onVisibleChanged: if (visible) ShellErrors.refresh()
        Component.onCompleted: ShellErrors.refresh()
        Timer { interval: 10000; repeat: true; running: errorsCard.visible && errorsCard.expanded; onTriggered: ShellErrors.refresh() }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                color: ShellErrors.error ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: ShellErrors.error || (ShellErrors.log ? `From ${ShellErrors.log}` : "")
                    + (ShellErrors.dropped ? `\nShowing the newest ${ShellErrors.entries.length}; ${ShellErrors.dropped} older ones are left out.` : "")
            }
            RippleButtonWithIcon {
                iconName: "refresh"
                buttonText: ShellErrors.loading ? "Reading…" : "Refresh"
                enabled: !ShellErrors.loading
                onClicked: ShellErrors.refresh()
            }
            RippleButtonWithIcon {
                visible: ShellErrors.entries.length > 0
                iconName: "content_copy"
                buttonText: "Copy"
                onClicked: Quickshell.clipboardText = ShellErrors.entries.slice().reverse()
                    .map(e => `${e.level} ${e.category}${e.count > 1 ? ` ×${e.count}` : ""} (${e.last}): ${e.message}`).join("\n")
            }
        }

        Repeater {
            // newest first
            model: ShellErrors.entries.slice().reverse()
            delegate: Rectangle {
                id: errRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: errCol.implicitHeight + 12
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer2
                ColumnLayout {
                    id: errCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 10; rightMargin: 10 }
                    spacing: 2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            text: errRow.modelData.level === "ERROR" ? "Error" : "Warning"
                            font.weight: Font.DemiBold
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: errRow.modelData.level === "ERROR" ? Appearance.m3colors.m3error : Appearance.colors.colWarning
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            text: `${errRow.modelData.category} · ${String(errRow.modelData.last).slice(11, 19)}`
                                + (errRow.modelData.count > 1 ? ` · ×${errRow.modelData.count} since ${String(errRow.modelData.first).slice(11, 19)}` : "")
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 8
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        text: String(errRow.modelData.message)
                    }
                }
            }
        }
    }

    // ═══ Reset everything ═══
    // Global "wipe the user delta" — only visible when at least one key
    // has been overridden. Two-step inline confirmation, no modal.
    Loader {
        Layout.fillWidth: true
        active: Config.hasUserOverrides
        visible: active
        sourceComponent: Rectangle {
            implicitHeight: resetCol.implicitHeight + 24
            radius: Appearance?.rounding.normal ?? 12
            color: Appearance?.m3colors.m3errorContainer ?? "#5C1A1A"
            opacity: 0.85

            ColumnLayout {
                id: resetCol
                anchors { fill: parent; margins: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    MaterialSymbol {
                        text: "warning"; iconSize: 22
                        color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText {
                            text: "Reset every setting"
                            font.pixelSize: Appearance?.font.pixelSize.normal ?? 16
                            font.weight: Font.DemiBold
                            color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                        }
                        StyledText {
                            text: "Wipes ~/.config/anoshell/config.json. Bundled defaults take over for every key."
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            opacity: 0.8
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                            color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                        }
                    }

                    // Pre-confirm button
                    RippleButton {
                        visible: !root._confirmingResetAll
                        implicitHeight: 32
                        buttonRadius: Appearance?.rounding.small ?? 8
                        contentItem: StyledText {
                            text: "Reset all"
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13
                            color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                            font.weight: Font.DemiBold
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                        }
                        onClicked: root._confirmingResetAll = true
                    }
                }

                // Confirm row — slides in below when armed
                RowLayout {
                    Layout.fillWidth: true
                    visible: root._confirmingResetAll
                    spacing: 8

                    StyledText {
                        text: "Are you sure? This can't be undone."
                        Layout.fillWidth: true
                        font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13
                        color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                    }

                    RippleButton {
                        implicitHeight: 28
                        buttonRadius: Appearance?.rounding.small ?? 8
                        contentItem: StyledText {
                            text: "Cancel"
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                            color: Appearance?.m3colors.m3onErrorContainer ?? "#F9DEDC"
                        }
                        onClicked: root._confirmingResetAll = false
                    }

                    RippleButton {
                        implicitHeight: 28
                        buttonRadius: Appearance?.rounding.small ?? 8
                        colBackground: Appearance?.m3colors.m3error ?? "#F2B8B5"
                        contentItem: StyledText {
                            text: "Wipe everything"
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            font.weight: Font.DemiBold
                            color: Appearance?.m3colors.m3onError ?? "#601410"
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                        }
                        onClicked: {
                            Config.resetAllToDefaults();
                            root._confirmingResetAll = false;
                        }
                    }
                }
            }
        }
    }

    // ═══ Backup & restore ═══
    BackupCard {}

    // ═══ Features ═══
    SettingsCard {
        icon: "star"
        title: "Features"
        subtitle: "What this shell can do"
        configKeys: []

        GridLayout {
            Layout.fillWidth: true
            columns: 2; columnSpacing: 12; rowSpacing: 8

            Repeater {
                model: [
                    { icon: "dock_to_bottom", text: "Multi-bar on any edge" },
                    { icon: "overview", text: "10 overview layouts" },
                    { icon: "neurology", text: "AI Chat (3 providers)" },
                    { icon: "notifications", text: "Persistent notifications" },
                    { icon: "palette", text: "Material You theming" },
                    { icon: "image", text: "Wallpaper rotation" },
                    { icon: "bluetooth_connected", text: "Bluetooth + WiFi" },
                    { icon: "music_note", text: "MPRIS media controls" },
                    { icon: "keyboard", text: "XKB layout indicator" },
                    { icon: "monitor_heart", text: "System resource monitor" },
                    { icon: "thermostat", text: "Weather + GPS" },
                    { icon: "settings", text: "Full settings GUI" },
                ]

                RowLayout {
                    required property var modelData
                    spacing: 6
                    MaterialSymbol { text: modelData.icon; iconSize: 16; color: Appearance?.colors.colPrimary ?? "#65558F" }
                    StyledText { text: modelData.text; font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12 }
                }
            }
        }
    }

    // ═══ Credits ═══
    SettingsCard {
        icon: "groups"
        title: "Credits & Sources"
        subtitle: "Built from patterns across the QuickShell community"
        configKeys: []

        Repeater {
            model: [
                { name: "@rebels (end-4)", desc: "Base architecture, MD3 theme, panel families" },
                { name: "@hyprview", desc: "10 workspace overview layout algorithms" },
                { name: "@inir", desc: "Compositor detection, Niri IPC, enhanced panels" },
                { name: "@ilyamiro", desc: "Weather, media, battery, network widget designs" },
                { name: "@caelestia", desc: "Animation system patterns" },
                { name: "@noctalia-shell", desc: "Settings module patterns" },
                { name: "@end-4 (ii)", desc: "AI chat service and sidebar integration" },
            ]

            RowLayout {
                required property var modelData
                Layout.fillWidth: true; spacing: 12
                Rectangle {
                    width: 6; height: 6; radius: 3
                    color: Appearance?.colors.colPrimary ?? "#65558F"
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 6
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    StyledText { text: modelData.name; font.pixelSize: Appearance?.font.pixelSize.small ?? 14; font.weight: Font.DemiBold }
                    StyledText { text: modelData.desc; font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12; opacity: 0.5; wrapMode: Text.Wrap; Layout.fillWidth: true }
                }
            }
        }
    }
}

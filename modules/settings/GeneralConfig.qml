import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import "."

/**
 * General settings — elaborate with collapsible cards, detailed controls,
 * visual indicators, and comprehensive audio/battery/time/notification config.
 */
ColumnLayout {
    id: page
    spacing: 16
    property bool confirmEeReset: false

    // A list to pick one name from (EasyEffects presets), in the shell's colours.
    component NameBox: ComboBox {
        id: box
        property string current: ""
        signal picked(string name)
        Layout.preferredWidth: 260
        currentIndex: model.indexOf(current)
        displayText: current || "None loaded"
        enabled: model.length > 0
        onActivated: idx => { if (model[idx] !== current) box.picked(model[idx]) }
        delegate: ItemDelegate {
            required property var modelData
            required property int index
            width: box.width
            contentItem: StyledText { text: modelData; elide: Text.ElideRight; font.pixelSize: Appearance.font.pixelSize.small }
            highlighted: box.highlightedIndex === index
            background: Rectangle {
                color: parent.highlighted || parent.hovered ? Appearance.colors.colLayer2Hover : "transparent"
                radius: Appearance.rounding.small
            }
        }
        contentItem: StyledText {
            leftPadding: 10
            text: box.displayText
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Appearance.font.pixelSize.small
            opacity: box.current ? 1 : 0.6
        }
        background: Rectangle {
            implicitHeight: 34
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }
        popup.background: Rectangle {
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }
    }

    // configRoots match this page's setNestedValue writes — `sounds.battery`
    // dotted because ModulesConfig owns `sounds.theme`.
    SettingsPageHeader {
        title: "General"
        subtitle: "Audio, battery, time, notifications, scrolling, sounds"
        configRoots: ["audio", "battery", "time", "notifications", "interactions", "sounds.battery", "sounds.volume",
            "sounds.login", "sounds.notifications", "sounds.panels", "sounds.alerts", "sounds.alertThreshold", "sounds.alertGap",
            "session", "polkit", "lock"]
    }

    // ═══ Audio ═══
    SettingsCard {
        icon: "volume_up"
        title: "Audio"
        subtitle: "Volume protection, system sounds, and audio behavior"
        configKeys: ["audio"]

        // Current volume indicator
        RowLayout {
            Layout.fillWidth: true; spacing: 12
            CircularProgress {
                implicitSize: 48; lineWidth: 3
                value: Audio.sink?.audio?.volume ?? 0
                colPrimary: (Audio.sink?.audio?.volume ?? 0) > 1 ? Appearance?.m3colors.m3error ?? "#BA1A1A" : Appearance?.colors.colPrimary ?? "#65558F"
            }
            ColumnLayout {
                spacing: 2
                StyledText {
                    text: `${Math.round((Audio.sink?.audio?.volume ?? 0) * 100)}%`
                    font.pixelSize: Appearance?.font.pixelSize.large ?? 18
                    font.weight: Font.Bold
                    font.family: Appearance?.font.family.numbers ?? "monospace"
                }
                StyledText {
                    text: Audio.sink?.audio?.muted ? "Muted" : (Audio.friendlyDeviceName(Audio.sink) ?? "Default sink")
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    opacity: 0.5
                    elide: Text.ElideRight
                    Layout.maximumWidth: 200
                }
            }
            Item { Layout.fillWidth: true }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"; opacity: 0.2 }

        ConfigRow {
            label: "Output device"
            searchable: true
            sublabel: "Where sound plays"
            AudioDevicePicker { Layout.fillWidth: false; Layout.preferredWidth: 420; outputs: true }
        }
        ConfigRow {
            label: "Input device"
            searchable: true
            sublabel: "The microphone apps record from"
            AudioDevicePicker { Layout.fillWidth: false; Layout.preferredWidth: 420; outputs: false; inputs: true }
        }

        ConfigSwitch {
            label: "EasyEffects quick toggle"
            configKey: "audio.easyEffects.enable"
            sublabel: EasyEffects.enabled && !EasyEffects.available
                ? "EasyEffects isn't running: start it (e.g. its service mode) and the toggle appears"
                : "Bypass and output presets in the quick toggles, through EasyEffects' own command line. Needs `easyeffects`"
            checked: Config.options?.audio?.easyEffects?.enable ?? false
            onCheckedChanged: Config.setNestedValue("audio.easyEffects.enable", checked)
        }

        ConfigSwitch {
            label: "Volume protection (Earbang guard)"
            configKey: "audio.protection.enable"
            sublabel: "Blocks sudden volume jumps that could damage hearing"
            checked: Config.options?.audio?.protection?.enable ?? false
            onCheckedChanged: Config.setNestedValue("audio.protection.enable", checked)
        }

        ConfigSlider {
            label: "Max allowed increase per step"
            configKey: "audio.protection.maxAllowedIncrease"
            sublabel: "Maximum % the volume can jump in a single change"
            from: 1; to: 50; stepSize: 1
            value: Config.options?.audio?.protection?.maxAllowedIncrease ?? 10
            onValueChanged: Config.setNestedValue("audio.protection.maxAllowedIncrease", Math.round(value))
            valueText: `${Math.round(value)}%`
        }

        ConfigSlider {
            label: "Hard volume limit"
            configKey: "audio.protection.maxAllowed"
            sublabel: "Absolute maximum volume percentage (pavucontrol allows up to 153%)"
            from: 50; to: 200; stepSize: 5
            value: Config.options?.audio?.protection?.maxAllowed ?? 100
            onValueChanged: Config.setNestedValue("audio.protection.maxAllowed", Math.round(value))
            valueText: `${Math.round(value)}%`
        }
    }

    // ═══ EasyEffects ═══ (with the quick toggle on; all through its command line)
    SettingsCard {
        visible: EasyEffects.enabled
        icon: "graphic_eq"
        title: "EasyEffects"
        subtitle: "Bypass, presets, audio sharing and microphone monitoring, through EasyEffects' own command line (never its files). Needs `easyeffects`"
        configKeys: []
        onVisibleChanged: { if (visible) EasyEffects.refresh(); else page.confirmEeReset = false }
        Component.onCompleted: EasyEffects.refresh()
        Connections {
            target: EasyEffects
            function onAvailableChanged() { if (!EasyEffects.available) page.confirmEeReset = false }
        }

        StyledText {
            visible: !EasyEffects.available
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.small
            opacity: 0.7
            text: "EasyEffects isn't running. Open it below, or start it in the background with `easyeffects --service-mode` (from your compositor's autostart, or its own \"Start on login\" option), then these controls appear."
        }
        ConfigRow {
            visible: EasyEffects.available
            label: "Bypass all effects"
            sublabel: "Sound passes through untouched; the presets stay as they are"
            StyledSwitch { checked: EasyEffects.bypassed; onToggled: EasyEffects.setBypass(checked) }
        }
        ConfigRow {
            visible: EasyEffects.available
            label: "Output preset"
            sublabel: `The effects on what you hear (${EasyEffects.presets.length} presets)`
            NameBox { model: EasyEffects.presets; current: EasyEffects.currentPreset; onPicked: name => EasyEffects.loadPreset(name) }
        }
        ConfigRow {
            visible: EasyEffects.available
            label: "Input preset"
            sublabel: EasyEffects.inputPresets.length ? "The effects on your microphone" : "No input presets: make one in EasyEffects"
            NameBox { model: EasyEffects.inputPresets; current: EasyEffects.currentInputPreset; onPicked: name => EasyEffects.loadInputPreset(name) }
        }
        ConfigRow {
            visible: EasyEffects.available && EasyEffects.audioSharing !== null
            label: "Audio sharing"
            sublabel: "Share the processed output with other apps (e.g. a call or a recording)"
            StyledSwitch { checked: EasyEffects.audioSharing === true; onToggled: EasyEffects.setAudioSharing(checked) }
        }
        ConfigRow {
            visible: EasyEffects.available && EasyEffects.micMonitoring !== null
            label: "Microphone monitoring"
            sublabel: "Hear your processed microphone in your output"
            StyledSwitch { checked: EasyEffects.micMonitoring === true; onToggled: EasyEffects.setMicMonitoring(checked) }
        }
        RowLayout {
            spacing: 8
            RippleButton {
                buttonText: EasyEffects.available ? "Open EasyEffects" : "Start EasyEffects"
                onClicked: EasyEffects.openWindow()
            }
            RippleButton {
                visible: EasyEffects.available && !page.confirmEeReset
                buttonText: "Reset…"
                onClicked: page.confirmEeReset = true
            }
            RippleButton {
                visible: EasyEffects.available && page.confirmEeReset
                buttonText: "Reset every EasyEffects setting"
                onClicked: { page.confirmEeReset = false; EasyEffects.reset() }
            }
            RippleButton {
                visible: EasyEffects.available && page.confirmEeReset
                buttonText: "Cancel"
                onClicked: page.confirmEeReset = false
            }
        }
    }

    // ═══ Sound effects ═══
    SettingsCard {
        icon: "music_note"
        title: "Sound effects"
        subtitle: "Short sounds for logging in, notifications, panels and alerts, played with pw-play. All off until you turn them on. Needs `pipewire` (pw-play)."
        configKeys: ["sounds.volume", "sounds.login", "sounds.notifications", "sounds.panels", "sounds.alerts", "sounds.alertThreshold", "sounds.alertGap"]

        ConfigSlider {
            label: "Volume"
            configKey: "sounds.volume"
            sublabel: "For every sound effect and the battery sounds, under the system volume"
            from: 0; to: 100; stepSize: 5
            value: Math.round((Config.options?.sounds?.volume ?? 0.6) * 100)
            onValueChanged: Config.setNestedValue("sounds.volume", Math.round(value) / 100)
            valueText: `${Math.round(value)}%`
        }
        ConfigRow {
            label: "Try it"
            sublabel: "Plays the notification sound at this volume"
            RippleButton {
                buttonText: "Play"
                onClicked: Sounds.play("notification")
            }
        }
        ConfigSwitch {
            label: "When the desktop first appears"
            configKey: "sounds.login"
            sublabel: "Once per session, not when the shell restarts"
            checked: Config.options?.sounds?.login ?? false
            onCheckedChanged: Config.setNestedValue("sounds.login", checked)
        }
        ConfigSwitch {
            label: "Notifications"
            configKey: "sounds.notifications"
            sublabel: "An app's own sound (sound-name, sound-file) plays instead; apps that ask for silence get none. Nothing plays while popups are held."
            checked: Config.options?.sounds?.notifications ?? false
            onCheckedChanged: Config.setNestedValue("sounds.notifications", checked)
        }
        ConfigSwitch {
            label: "Panels opening and closing"
            configKey: "sounds.panels"
            sublabel: "Sidebars, launcher, overview, control panel and the other panels"
            checked: Config.options?.sounds?.panels ?? false
            onCheckedChanged: Config.setNestedValue("sounds.panels", checked)
        }
        ConfigSwitch {
            label: "Alerts"
            configKey: "sounds.alerts"
            sublabel: "CPU or memory use going over the limit below, or the battery reaching its critical level while unplugged"
            checked: Config.options?.sounds?.alerts ?? false
            onCheckedChanged: Config.setNestedValue("sounds.alerts", checked)
        }
        ConfigSlider {
            label: "Alert above"
            configKey: "sounds.alertThreshold"
            enabled: Config.options?.sounds?.alerts ?? false
            from: 50; to: 100; stepSize: 5
            value: Config.options?.sounds?.alertThreshold ?? 90
            onValueChanged: Config.setNestedValue("sounds.alertThreshold", Math.round(value))
            valueText: `${Math.round(value)}%`
        }
        ConfigSlider {
            label: "Quiet time between alerts"
            configKey: "sounds.alertGap"
            sublabel: "How long a value must stay under the limit before it can sound again"
            enabled: Config.options?.sounds?.alerts ?? false
            from: 0; to: 1800; stepSize: 30
            value: Config.options?.sounds?.alertGap ?? 300
            onValueChanged: Config.setNestedValue("sounds.alertGap", Math.round(value))
            valueText: Math.round(value) >= 60 ? `${(Math.round(value) / 60).toFixed(Math.round(value) % 60 ? 1 : 0)} min` : `${Math.round(value)} s`
        }
    }

    // ═══ Battery ═══
    SettingsCard {
        icon: "battery_full"
        title: "Battery"
        subtitle: "Warning thresholds, auto-suspend, and power notifications"
        configKeys: ["battery", "sounds.battery"]
        visible: Battery.available

        // Live battery indicator
        RowLayout {
            Layout.fillWidth: true; spacing: 12
            CircularProgress {
                implicitSize: 56; lineWidth: 4
                value: Battery.percentage
                colPrimary: Battery.isLow && !Battery.isCharging ? Appearance?.m3colors.m3error ?? "#BA1A1A"
                    : Battery.isCharging ? Appearance.colors.colSuccess : Appearance?.colors.colPrimary ?? "#65558F"
            }
            ColumnLayout {
                spacing: 2
                RowLayout {
                    spacing: 4
                    StyledText {
                        text: `${Math.round(Battery.percentage * 100)}%`
                        font.pixelSize: Appearance?.font.pixelSize.huger ?? 24
                        font.weight: Font.Bold
                        font.family: Appearance?.font.family.numbers ?? "monospace"
                    }
                    MaterialSymbol {
                        text: Battery.isCharging ? "bolt" : ""
                        iconSize: 20; fill: 1; visible: Battery.isCharging
                        color: Appearance.colors.colSuccess
                    }
                }
                StyledText {
                    text: Battery.isCharging ? "Charging" : "On battery"
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    opacity: 0.5
                }
            }
            Item { Layout.fillWidth: true }
            // Health indicator
            ColumnLayout {
                spacing: 2; visible: Battery.health > 0
                StyledText { text: "Health"; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.4; Layout.alignment: Qt.AlignHCenter }
                StyledText {
                    text: `${Math.round(Battery.health)}%`
                    font.pixelSize: Appearance?.font.pixelSize.normal ?? 16
                    font.weight: Font.DemiBold
                    font.family: Appearance?.font.family.numbers ?? "monospace"
                    color: Battery.health > 80 ? Appearance.colors.colSuccess : Battery.health > 50 ? Appearance.colors.colWarning : Appearance?.m3colors.m3error ?? "#BA1A1A"
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"; opacity: 0.2 }

        ConfigSlider {
            label: "Low battery warning"
            configKey: "battery.low"
            sublabel: "Show notification when battery drops below this level"
            from: 5; to: 50; stepSize: 5
            value: Config.options?.battery?.low ?? 20
            onValueChanged: Config.setNestedValue("battery.low", Math.round(value))
            valueText: `${Math.round(value)}%`
        }

        ConfigSlider {
            label: "Critical battery warning"
            configKey: "battery.critical"
            sublabel: "Urgent notification with sound"
            from: 3; to: 30; stepSize: 1
            value: Config.options?.battery?.critical ?? 10
            onValueChanged: Config.setNestedValue("battery.critical", Math.round(value))
            valueText: `${Math.round(value)}%`
        }

        ConfigSlider {
            label: "Auto-suspend threshold"
            configKey: "battery.suspend"
            sublabel: "System suspends automatically below this level"
            from: 1; to: 15; stepSize: 1
            value: Config.options?.battery?.suspend ?? 5
            onValueChanged: Config.setNestedValue("battery.suspend", Math.round(value))
            valueText: `${Math.round(value)}%`
        }

        ConfigSwitch {
            label: "Enable automatic suspend"
            configKey: "battery.automaticSuspend"
            sublabel: "Suspend the system when battery reaches the threshold above"
            checked: Config.options?.battery?.automaticSuspend ?? false
            onCheckedChanged: Config.setNestedValue("battery.automaticSuspend", checked)
        }

        ConfigSlider {
            label: "Full battery notification"
            configKey: "battery.full"
            sublabel: "Notify to unplug when charged above this level"
            from: 80; to: 100; stepSize: 1
            value: Config.options?.battery?.full ?? 100
            onValueChanged: Config.setNestedValue("battery.full", Math.round(value))
            valueText: `${Math.round(value)}%`
        }

        // Threshold-ordering check — these only make sense when
        // suspend < critical < low. Surfaces a warning if the user has
        // set them out of order.
        NoticeBox {
            readonly property int _low: Config.options?.battery?.low ?? 20
            readonly property int _critical: Config.options?.battery?.critical ?? 10
            readonly property int _suspend: Config.options?.battery?.suspend ?? 5
            readonly property bool _ordered: _suspend <= _critical && _critical <= _low
            visible: !_ordered
            iconName: "warning"
            text: `Threshold ordering looks off: suspend (${_suspend}%) ≤ critical (${_critical}%) ≤ low (${_low}%) is recommended.`
        }

        ConfigSwitch {
            label: "Battery sounds"
            configKey: "sounds.battery"
            sublabel: "Play sounds for charging, low battery, and full events"
            checked: Config.options?.sounds?.battery ?? true
            onCheckedChanged: Config.setNestedValue("sounds.battery", checked)
        }
    }

    // ═══ Time & Clock ═══
    SettingsCard {
        icon: "schedule"
        title: "Time & Clock"
        subtitle: "Clock format, date format, and second precision"
        configKeys: ["time"]

        // Live clock preview
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 56
            radius: Appearance?.rounding.small ?? 8
            color: Appearance?.colors.colLayer2 ?? "#2B2930"

            RowLayout {
                anchors.centerIn: parent; spacing: 12
                StyledText {
                    text: DateTime.time
                    font.pixelSize: Appearance?.font.pixelSize.huger ?? 28
                    font.weight: Font.Bold
                    font.family: Appearance?.font.family.numbers ?? "monospace"
                }
                StyledText {
                    text: "•"; font.pixelSize: Appearance.font.pixelSize.huge; opacity: 0.3
                }
                StyledText {
                    text: DateTime.longDate
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    opacity: 0.6
                }
            }
        }

        // Live-preview row for each format input — small text on the
        // right shows what the format actually renders against `now`.
        component TimeFormatRow: ConfigRow {
            id: tfRow
            property string formatKey: ""
            property string defaultValue: ""
            property int inputWidth: 120
            // Re-render the preview every minute for time formats; the
            // calling code can override with a faster timer if needed.
            // For day/month formats one-second precision is overkill.
            readonly property string previewText: {
                const fmt = (Config.options?.time?.[tfRow.formatKey] ?? tfRow.defaultValue)
                return Qt.locale().toString(new Date(), fmt)
            }

            RowLayout {
                spacing: 8
                StyledTextInput {
                    boxed: true
                    text: Config.options?.time?.[tfRow.formatKey] ?? tfRow.defaultValue
                    onEditingFinished: Config.setNestedValue(`time.${tfRow.formatKey}`, text)
                    Layout.preferredWidth: tfRow.inputWidth
                    font.family: Appearance?.font.family.mono ?? "monospace"
                }
                StyledText {
                    text: "→ " + tfRow.previewText
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    opacity: 0.7
                    elide: Text.ElideRight
                    Layout.maximumWidth: 220
                }
            }
        }

        TimeFormatRow {
            label: "Time format"
            sublabel: "Qt format: hh:mm (24h), h:mm AP (12h), hh:mm:ss (with seconds)"
            formatKey: "format"
            defaultValue: "hh:mm"
        }

        TimeFormatRow {
            label: "Short date format"
            formatKey: "shortDateFormat"
            defaultValue: "dd/MM"
        }

        TimeFormatRow {
            label: "Long date format"
            formatKey: "dateFormat"
            inputWidth: 180
            defaultValue: "dddd, dd/MM"
        }

        ConfigSwitch {
            label: "Second precision"
            configKey: "time.secondPrecision"
            sublabel: "Update clock every second (slightly more CPU usage)"
            checked: Config.options?.time?.secondPrecision ?? false
            onCheckedChanged: Config.setNestedValue("time.secondPrecision", checked)
        }
    }

    // ═══ Notifications ═══
    SettingsCard {
        icon: "notifications"
        title: "Notifications"
        subtitle: "Popup behavior, timeout, and sounds"
        configKeys: ["notifications"]

        // Notifications and the OSD in miniature: drag them where you want them.
        NotificationPreview { Layout.fillWidth: true }
        StyledText {
            Layout.fillWidth: true
            text: "Drag the notifications to a corner or an edge, their side handle to change their width, or the volume bar up or down."
            wrapMode: Text.Wrap
            color: Appearance?.colors.colSubtext ?? "#CAC4D0"
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
        }

        // Where popups appear: click a spot on the miniature screen.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            readonly property string current: Config.options?.notifications?.position ?? "topRight"
            id: notifPos
            StyledText {
                text: "Popup position"
                font.pixelSize: Appearance?.font.pixelSize.small ?? 14
            }
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 200; implicitHeight: 120
                radius: 8
                color: Appearance?.colors.colLayer2 ?? "#2B2930"
                border.width: 1
                border.color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"
                StyledText { anchors.centerIn: parent; text: "Screen"; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.3 }
                Repeater {
                    model: [
                        { pos: "topLeft", x: 8, y: 8 }, { pos: "topCenter", x: 76, y: 8 }, { pos: "topRight", x: 144, y: 8 },
                        { pos: "bottomLeft", x: 8, y: 96 }, { pos: "bottomCenter", x: 76, y: 96 }, { pos: "bottomRight", x: 144, y: 96 }
                    ]
                    Rectangle {
                        required property var modelData
                        readonly property bool on: notifPos.current === modelData.pos
                        x: modelData.x; y: modelData.y; width: 48; height: 16
                        radius: 5
                        color: on ? Appearance?.colors.colPrimary ?? "#65558F" : "transparent"
                        border.width: 1
                        border.color: on ? Appearance?.colors.colPrimary ?? "#65558F" : Appearance?.colors.colOutlineVariant ?? "#44444488"
                        opacity: on ? 1 : 0.4
                        Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(200) } }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Config.setNestedValue("notifications.position", modelData.pos)
                        }
                    }
                }
            }
        }

        ConfigSlider {
            label: "Auto-dismiss timeout"
            configKey: "notifications.timeout"
            sublabel: "How long popup notifications stay visible"
            from: 1000; to: 30000; stepSize: 1000
            value: Config.options?.notifications?.timeout ?? 7000
            onValueChanged: Config.setNestedValue("notifications.timeout", Math.round(value))
            valueText: Format.formatDuration(value)
        }

        ConfigSwitch {
            label: "Silent mode"
            configKey: "notifications.silent"
            sublabel: "No popups — notifications still go to the history"
            checked: Config.options?.notifications?.silent ?? false
            onCheckedChanged: Config.setNestedValue("notifications.silent", checked)
        }

        ConfigSlider {
            label: "Popups on screen"
            configKey: "notifications.maxVisible"
            sublabel: "Newest popups shown at once; older ones wait in the history"
            from: 1; to: 10; stepSize: 1
            value: Config.options?.notifications?.maxVisible ?? 5
            onValueChanged: Config.setNestedValue("notifications.maxVisible", Math.round(value))
            valueText: `${Math.round(value)}`
        }

        // Per-app rules as a list: every app that has notified (from the
        // history) plus any already given a rule; blocked apps never reach the
        // history, so the rule lists keep them here.
        ConfigRow {
            id: appRules
            label: "Per-app"
            configKey: "notifications.silentApps"
            sublabel: "Silent: kept in the history, no popup. Blocked: dropped."
            property var extra: [] // typed in below, not yet given a rule
            function _list(v) { return typeof v === "string" ? (v ? [v] : []) : Array.from(v ?? []) }
            readonly property var silent: appRules._list(Config.options?.notifications?.silentApps)
            readonly property var blocked: appRules._list(Config.options?.notifications?.blockedApps)
            readonly property var apps: {
                const seen = {}, out = []
                const add = n => { const k = String(n ?? "").trim(); if (k && !seen[k.toLowerCase()]) { seen[k.toLowerCase()] = true; out.push(k) } }
                for (const n of Notifications.list) add(n.appName)
                appRules.silent.forEach(add); appRules.blocked.forEach(add); appRules.extra.forEach(add)
                return out.sort((a, b) => a.localeCompare(b))
            }
            // What's listed: those matching the search, otherwise the first
            // few (the ones with a rule first) until "Show all".
            readonly property int brief: 5
            property bool showAll: false
            readonly property var matching: {
                const q = ruleFind.text.trim().toLowerCase()
                if (q) return appRules.apps.filter(a => a.toLowerCase().includes(q))
                const ruled = a => appRules.ruleOf(a) === "normal" ? 1 : 0
                return appRules.apps.slice().sort((a, b) => ruled(a) - ruled(b) || a.localeCompare(b))
            }
            readonly property var listed: appRules.showAll || ruleFind.text.trim() ? appRules.matching : appRules.matching.slice(0, appRules.brief)
            function ruleOf(app) {
                const k = app.toLowerCase(), has = l => l.some(a => String(a).trim().toLowerCase() === k)
                return has(appRules.blocked) ? "blocked" : has(appRules.silent) ? "silent" : "normal"
            }
            function setRule(app, rule) {
                const k = app.toLowerCase(), drop = l => l.filter(a => String(a).trim().toLowerCase() !== k)
                Config.setNestedValue("notifications.silentApps", rule === "silent" ? drop(appRules.silent).concat([app]) : drop(appRules.silent))
                Config.setNestedValue("notifications.blockedApps", rule === "blocked" ? drop(appRules.blocked).concat([app]) : drop(appRules.blocked))
            }

            // Filters the list; Enter adds an app that hasn't notified yet.
            StyledTextInput {
                id: ruleFind
                boxed: true
                Layout.preferredWidth: 260
                onAccepted: {
                    const n = text.trim()
                    if (n && !appRules.apps.some(a => a.toLowerCase() === n.toLowerCase())) appRules.extra = appRules.extra.concat([n])
                }
                StyledText {
                    anchors.fill: parent
                    text: "Find or add an app…"
                    opacity: 0.45
                    visible: parent.text.length === 0
                    font.pixelSize: parent.font.pixelSize
                    leftPadding: parent.leftPadding
                    topPadding: parent.topPadding
                }
            }
        }
        // The apps, across the card: one short row each.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                visible: appRules.listed.length === 0
                Layout.fillWidth: true
                text: ruleFind.text.trim() ? `No app called “${ruleFind.text.trim()}” has notified yet. Press Enter to add it.` : "No app has sent a notification yet"
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
                wrapMode: Text.Wrap
            }
            Repeater {
                model: appRules.listed
                RowLayout {
                    id: ruleRow
                    required property string modelData
                    readonly property string rule: appRules.ruleOf(modelData)
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        text: ruleRow.modelData
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                    StyledText {
                        text: ({ silent: "Silent", blocked: "Blocked" })[ruleRow.rule] ?? ""
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                    ChoiceRow {
                        compact: true
                        itemSpacing: 2
                        model: [{ value: "normal", label: "Normal", icon: "notifications" },
                                { value: "silent", label: "Silent", icon: "notifications_paused" },
                                { value: "blocked", label: "Blocked", icon: "block" }]
                        current: ruleRow.rule
                        onChose: value => appRules.setRule(ruleRow.modelData, value)
                    }
                }
            }
            RippleButton {
                visible: !ruleFind.text.trim() && appRules.apps.length > appRules.brief
                buttonText: appRules.showAll ? "Show fewer" : `Show all ${appRules.apps.length} apps`
                onClicked: appRules.showAll = !appRules.showAll
            }
        }

        // See where and how long a popup shows with these settings.
        RippleButton {
            buttonText: "Send a test notification"
            onClicked: Quickshell.execDetached(["notify-send", "-a", "AnoShell", "Test notification",
                "This is where notifications appear, and how long they stay."])
        }
    }

    // ═══ Notification history ═══
    SettingsCard {
        id: historyCard
        icon: "history"
        title: "Notification history"
        subtitle: "Every notification you receive, kept after you dismiss it: searchable, with how long and where it's kept"
        configKeys: ["notifications.history"]
        readonly property var hcfg: Config.options?.notifications?.history
        property var stats: ({})
        function refreshStats() { Anod.call("notifhistory.stats", null, res => historyCard.stats = res ?? {}) }
        Component.onCompleted: refreshStats()
        Connections {
            target: Anod
            function onAvailableChanged() { historyCard.refreshStats() }
            function onEvent(name, data) { if (name === "notifhistory_changed") historyCard.refreshStats() }
        }

        ConfigSwitch {
            label: "Keep a history"
            configKey: "notifications.history.enable"
            sublabel: Anod.available ? `${historyCard.stats.count ?? 0} kept, ${((historyCard.stats.bytes ?? 0) / 1048576).toFixed(1)} MB in ${historyCard.stats.files ?? 0} file(s)`
                : "Needs anod (start the shell with \"anos start\"); without it nothing is kept"
            checked: historyCard.hcfg?.enable ?? true
            onCheckedChanged: if (checked !== (historyCard.hcfg?.enable ?? true)) Config.setNestedValue("notifications.history.enable", checked)
        }
        ConfigRow {
            label: "Folder"
            configKey: "notifications.history.path"
            enabled: historyCard.hcfg?.enable ?? true
            sublabel: (historyCard.stats.error ?? "") !== "" ? `Can't write there: ${historyCard.stats.error}`
                : `Empty: ~/.local/share/anoshell/notifications. Old files stay where they were. Now: ${historyCard.stats.dir ?? "…"}`
            ConfigTextInput {
                Layout.preferredWidth: 220
                text: historyCard.hcfg?.path ?? ""
                onEditingFinished: { Config.setNestedValue("notifications.history.path", text.trim()); historyCard.refreshStats() }
            }
        }
        ConfigSlider {
            label: "Keep for"
            configKey: "notifications.history.keepDays"
            sublabel: "Older notifications are deleted; 0 keeps them forever"
            enabled: historyCard.hcfg?.enable ?? true
            from: 0; to: 365; stepSize: 1
            value: historyCard.hcfg?.keepDays ?? 30
            onValueChanged: Config.setNestedValue("notifications.history.keepDays", Math.round(value))
            valueText: Math.round(value) === 0 ? "Forever" : `${Math.round(value)} days`
        }
        ConfigSlider {
            label: "At most"
            configKey: "notifications.history.maxEntries"
            sublabel: "The oldest go first past this; 0 has no limit"
            enabled: historyCard.hcfg?.enable ?? true
            from: 0; to: 50000; stepSize: 500
            value: historyCard.hcfg?.maxEntries ?? 5000
            onValueChanged: Config.setNestedValue("notifications.history.maxEntries", Math.round(value))
            valueText: Math.round(value) === 0 ? "No limit" : `${Math.round(value)} notifications`
        }
        ConfigSlider {
            label: "New file after"
            configKey: "notifications.history.rotateSizeMB"
            sublabel: "The history file is rotated past this size; 0 never rotates"
            enabled: historyCard.hcfg?.enable ?? true
            from: 0; to: 100; stepSize: 1
            value: historyCard.hcfg?.rotateSizeMB ?? 5
            onValueChanged: Config.setNestedValue("notifications.history.rotateSizeMB", Math.round(value))
            valueText: Math.round(value) === 0 ? "Never" : `${Math.round(value)} MB`
        }
        ConfigSlider {
            label: "Rotated files kept"
            configKey: "notifications.history.rotateKeep"
            sublabel: "Older rotated files are deleted (still searchable while kept)"
            enabled: (historyCard.hcfg?.enable ?? true) && (historyCard.hcfg?.rotateSizeMB ?? 5) > 0
            from: 0; to: 20; stepSize: 1
            value: historyCard.hcfg?.rotateKeep ?? 5
            onValueChanged: Config.setNestedValue("notifications.history.rotateKeep", Math.round(value))
            valueText: `${Math.round(value)}`
        }
        ConfigRow {
            label: "Never keep"
            configKey: "notifications.history.excludeApps"
            sublabel: "App names or desktop entries, comma-separated: shown as usual, never written to the history"
            enabled: historyCard.hcfg?.enable ?? true
            ConfigTextInput {
                Layout.preferredWidth: 220
                text: Array.from(historyCard.hcfg?.excludeApps ?? []).join(", ")
                onEditingFinished: Config.setNestedValue("notifications.history.excludeApps", text.split(",").map(t => t.trim()).filter(t => t !== ""))
            }
        }
        RippleButton {
            buttonText: "Open the history"
            enabled: Anod.available
            onClicked: GlobalStates.notificationHistoryOpen = true
        }
    }

    // ═══ Session ═══
    SettingsCard {
        icon: "power_settings_new"
        title: "Session"
        subtitle: "Confirmation for logout and shutdown"
        configKeys: ["session"]

        ConfigSwitch {
            label: "Press twice to log out"
            configKey: "session.confirmLogout"
            sublabel: "Off: a single click logs out"
            checked: Config.options?.session?.confirmLogout ?? true
            onCheckedChanged: Config.setNestedValue("session.confirmLogout", checked)
        }

        ConfigSwitch {
            label: "Press twice to shut down"
            configKey: "session.confirmShutdown"
            sublabel: "Off: a single click powers off"
            checked: Config.options?.session?.confirmShutdown ?? true
            onCheckedChanged: Config.setNestedValue("session.confirmShutdown", checked)
        }
    }

    // ═══ Password prompt (polkit) ═══
    SettingsCard {
        icon: "admin_panel_settings"
        title: "Password prompt"
        subtitle: "AnoShell asks for your password when an app needs permission (polkit)"
        configKeys: ["polkit"]

        ConfigSwitch {
            label: "Use AnoShell's password prompt"
            configKey: "polkit.enable"
            sublabel: !PolkitAuth.wanted ? "Off: another agent (or none) answers polkit"
                : PolkitAuth.registered ? "Active: AnoShell answers polkit in this session"
                : PolkitAuth.otherAgent ? "Another agent already answers in this session, so AnoShell's stays quiet"
                : "Registering…"
            checked: Config.options?.polkit?.enable ?? true
            onCheckedChanged: Config.setNestedValue("polkit.enable", checked)
        }
        ConfigSwitch {
            enabled: PolkitAuth.wanted
            label: "Blur behind the prompt"
            configKey: "polkit.blur"
            sublabel: "Off (default): only dims the screen; the bundled compositor configs leave quickshell:polkitPlain unblurred"
            checked: Config.options?.polkit?.blur ?? false
            onCheckedChanged: Config.setNestedValue("polkit.blur", checked)
        }
        NoticeBox {
            visible: PolkitAuth.wanted && PolkitAuth.otherAgent
            Layout.fillWidth: true
            iconName: "info"
            text: "polkit takes one agent per session. To use AnoShell's, stop the other one (e.g. remove hyprpolkitagent from your compositor's autostart, or `systemctl --user stop hyprpolkitagent`), then press Retry."
        }
        RippleButton {
            visible: PolkitAuth.wanted && PolkitAuth.otherAgent
            buttonText: "Retry"
            onClicked: PolkitAuth.retry()
        }
    }

    // ═══ Lock screen ═══
    SettingsCard {
        icon: "lock"
        title: "Lock screen"
        subtitle: (Config.options?.lock?.locker ?? "shell") === "shell"
            ? "AnoShell locks the session (its lock bind, loginctl lock-session, the session menu, idle tools)"
            : "Another locker locks the session; AnoShell's lock screens can still be previewed"
        configKeys: ["lock"]

        ConfigRow {
            label: "Locker"
            configKey: "lock.locker"
            sublabel: "Who locks the session. " + ((Config.options?.lock?.locker ?? "shell") === "external"
                ? "`qs -c ano ipc call lock lock` runs the command below"
                : CompositorService.compositor === "hyprland" ? "Your own Hyprland config may still bind hyprlock: point the bind and hypridle's lock_cmd at `qs -c ano ipc call lock lock` (docs/lockscreens.md)"
                : "AnoShell, through the session lock protocol; if the compositor refuses, you're told and nothing stays locked")
            ChoiceRow {
                model: [{ value: "shell", label: "AnoShell", icon: "lock" }, { value: "external", label: "External", icon: "open_in_new" }]
                current: Config.options?.lock?.locker ?? "shell"
                onChose: value => Config.setNestedValue("lock.locker", value)
            }
        }
        ConfigRow {
            label: "External locker"
            configKey: "lock.externalCommand"
            visible: (Config.options?.lock?.locker ?? "shell") === "external"
            ConfigTextInput {
                Layout.preferredWidth: 220
                text: Config.options?.lock?.externalCommand ?? "hyprlock"
                onEditingFinished: Config.setNestedValue("lock.externalCommand", text.trim())
            }
        }
        ConfigRow {
            label: "Lock screen"
            configKey: "lock.screen"
            sublabel: LockScreens.selected !== "default" && !LockScreens.current
                ? `"${LockScreens.selected}" doesn't load (${LockScreens.registry.errorsOf(LockScreens.selected).join("; ")}): the built-in one is used`
                : "More in Settings → Atelier → Lock screens, or make your own (docs/lockscreens.md)"
            ChoiceRow {
                model: [{ value: "default", label: "AnoShell", icon: "lock" }].concat(LockScreens.list.map(e => ({ value: e.id, label: e.name, icon: "style" })))
                current: LockScreens.selected
                onChose: value => LockScreens.select(value)
            }
        }
        ConfigRow {
            label: "Lock intro"
            configKey: "lock.intro"
            sublabel: AnimationConfig.reducedMotion ? "Skipped while reduced motion is on" : "Played as the screen locks (under a second)"
            ChoiceRow {
                model: [{ value: "none", label: "None", icon: "block" }, { value: "waves", label: "Waves", icon: "waves" },
                        { value: "padlock", label: "Padlock", icon: "lock" }, { value: "portal", label: "Portal", icon: "radio_button_unchecked" }]
                current: Config.options?.lock?.intro ?? "none"
                onChose: value => Config.setNestedValue("lock.intro", value)
            }
        }
        // The chosen lock screen in miniature; one that supports layouts is arranged here by dragging
        // its elements (lock.layouts).
        LockPreview { Layout.fillWidth: true }
        StyledText {
            Layout.fillWidth: true
            readonly property string lid: LockScreens.selected !== "default" && LockScreens.current ? LockScreens.selected : "default"
            text: LockScreens.supportsLayout(lid)
                ? "Drag an element anywhere; click one and drag its round handle to resize it. Edit layout opens the full-screen editor (turn, opacity, add and remove, grid, undo)."
                : "This lock screen keeps its own layout."
            wrapMode: Text.Wrap
            color: Appearance?.colors.colSubtext ?? "#CAC4D0"
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
        }
        RowLayout {
            spacing: 8
            readonly property string lid: LockScreens.selected !== "default" && LockScreens.current ? LockScreens.selected : "default"
            RippleButton {
                buttonText: "Preview full screen"
                onClicked: LockScreens.preview(LockScreens.selected)
            }
            RippleButton {
                buttonText: "Edit layout"
                visible: LockScreens.supportsLayout(parent.lid)
                onClicked: LockScreens.editLayout(parent.lid)
            }
            RippleButton {
                buttonText: "Reset layout"
                visible: LockScreens.arranged(parent.lid)
                onClicked: LockScreens.saveLayout(parent.lid, [])
            }
        }
        ConfigSwitch {
            label: "Fingerprint unlock"
            configKey: "lock.fingerprint.enable"
            sublabel: "Touch the reader instead of typing, when fprintd has your print (fprintd-enroll). The password always works too; after 3 failed scans only the password does"
            checked: Config.options?.lock?.fingerprint?.enable ?? false
            onCheckedChanged: Config.setNestedValue("lock.fingerprint.enable", checked)
        }
        ConfigSwitch {
            label: "Notifications on the lock screen"
            configKey: "lock.notifications.enable"
            sublabel: "The built-in lock screen lists the ones that arrive while locked"
            checked: Config.options?.lock?.notifications?.enable ?? false
            onCheckedChanged: Config.setNestedValue("lock.notifications.enable", checked)
        }
        ConfigSwitch {
            label: "Status row"
            configKey: "lock.statusRow.enable"
            sublabel: "Battery and network above the password field"
            checked: Config.options?.lock?.statusRow?.enable ?? false
            onCheckedChanged: Config.setNestedValue("lock.statusRow.enable", checked)
        }
        ConfigSwitch {
            label: "On-screen keyboard"
            configKey: "lock.osk.enable"
            checked: Config.options?.lock?.osk?.enable ?? false
            onCheckedChanged: Config.setNestedValue("lock.osk.enable", checked)
        }
        ConfigSwitch {
            label: "Dim when idle"
            configKey: "lock.dim.enable"
            sublabel: "Darkens the lock screen after 30 s without input"
            checked: Config.options?.lock?.dim?.enable ?? true
            onCheckedChanged: Config.setNestedValue("lock.dim.enable", checked)
        }
    }

    // ═══ Interactions ═══
    SettingsCard {
        icon: "touch_app"
        title: "Scrolling & Interactions"
        configKeys: ["interactions"]
        subtitle: "Touchpad and mouse scroll speed"

        ConfigSwitch {
            label: "Faster touchpad scrolling"
            configKey: "interactions.scrolling.fasterTouchpadScroll"
            sublabel: "Enhanced scroll speed for high-res touchpads"
            checked: Config.options?.interactions?.scrolling?.fasterTouchpadScroll ?? false
            onCheckedChanged: Config.setNestedValue("interactions.scrolling.fasterTouchpadScroll", checked)
        }

        ConfigSlider {
            label: "Touchpad scroll factor"
            configKey: "interactions.scrolling.touchpadScrollFactor"
            from: 10; to: 300; stepSize: 10
            value: Config.options?.interactions?.scrolling?.touchpadScrollFactor ?? 100
            onValueChanged: Config.setNestedValue("interactions.scrolling.touchpadScrollFactor", Math.round(value))
            valueText: `${Math.round(value)}`
        }

        ConfigSlider {
            label: "Mouse scroll factor"
            configKey: "interactions.scrolling.mouseScrollFactor"
            from: 10; to: 200; stepSize: 10
            value: Config.options?.interactions?.scrolling?.mouseScrollFactor ?? 50
            onValueChanged: Config.setNestedValue("interactions.scrolling.mouseScrollFactor", Math.round(value))
            valueText: `${Math.round(value)}`
        }
    }
}

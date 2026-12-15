import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.sidebars
import "."
import "../common/panelModel.js" as PanelModel
import "../sidebars/PanelRegistry.js" as PanelDefs

/**
 * Sidebar configuration — elaborate with widget enable/disable,
 * behavior tuning, and preview indicators.
 */
ColumnLayout {
    spacing: 16

    SettingsPageHeader {
        title: "Sidebars"
        subtitle: "Behavior, panels and tabs, widths, sliders"
        configRoots: ["sidebar", "notepad", "todo", "pomodoro", "stickyNotes", "screenTime", "scratchpad", "clock"]
    }

    // ═══ Sidebar Behavior ═══
    SettingsCard {
        icon: "speed"
        title: "Sidebar Behavior"
        subtitle: "Animation, loading, and dismissal settings"
        configKeys: ["sidebar.instantOpen", "sidebar.keepLeftSidebarLoaded", "sidebar.keepRightSidebarLoaded"]

        ConfigSwitch {
            label: "Instant open (skip animation)"
            configKey: "sidebar.instantOpen"
            sublabel: "Sidebars appear immediately without slide-in transition"
            checked: Config.options?.sidebar?.instantOpen ?? false
            onCheckedChanged: Config.setNestedValue("sidebar.instantOpen", checked)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ConfigSwitch {
                Layout.fillWidth: true
                label: "Keep AI & notifications sidebar loaded"
                configKey: "sidebar.keepLeftSidebarLoaded"
                sublabel: "Off: built when you open it and freed 90 s after you close it (about 60 MB). On: always in memory"
                checked: Config.options?.sidebar?.keepLeftSidebarLoaded ?? false
                onCheckedChanged: Config.setNestedValue("sidebar.keepLeftSidebarLoaded", checked)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ConfigSwitch {
                Layout.fillWidth: true
                label: "Keep controls sidebar loaded"
                configKey: "sidebar.keepRightSidebarLoaded"
                sublabel: "Off: built when you open it and freed 90 s after you close it (about 90 MB). On: always in memory"
                checked: Config.options?.sidebar?.keepRightSidebarLoaded ?? false
                onCheckedChanged: Config.setNestedValue("sidebar.keepRightSidebarLoaded", checked)
            }
        }
    }

    // ═══ Which edge each sidebar opens from ═══
    SettingsCard {
        icon: "swap_horiz"
        title: "Sidebar Side"
        subtitle: "Open each sidebar from the left or the right edge of the screen. If both use the same edge, opening one closes the other"
        configKeys: ["sidebar.leftSide", "sidebar.rightSide"]

        StyledText {
            text: "AI & notifications sidebar opens from"
            color: Appearance.colors.colOnLayer1
        }
        ChoiceRow {
            Layout.fillWidth: true
            model: [
                { value: "left", label: "Left", icon: "align_horizontal_left" },
                { value: "right", label: "Right", icon: "align_horizontal_right" }
            ]
            current: Config.options?.sidebar?.leftSide ?? "left"
            onChose: v => Config.setNestedValue("sidebar.leftSide", v)
        }
        StyledText {
            text: "Controls sidebar opens from"
            color: Appearance.colors.colOnLayer1
        }
        ChoiceRow {
            Layout.fillWidth: true
            model: [
                { value: "left", label: "Left", icon: "align_horizontal_left" },
                { value: "right", label: "Right", icon: "align_horizontal_right" }
            ]
            current: Config.options?.sidebar?.rightSide ?? "right"
            onChose: v => Config.setNestedValue("sidebar.rightSide", v)
        }
    }

    // ═══ Panels: the same layout as the sidebars' edit mode, as a list ═══
    SettingsCard {
        id: panelsCard
        icon: "view_sidebar"
        title: "Sidebar Panels"
        subtitle: "Move panels between the sidebars and their tabs, hide them on the shelf, and set each sidebar's width. Or press a sidebar's pencil and drag them there"
        configKeys: ["sidebar.panels", "sidebar.panelSizes", "sidebar.leftWidth", "sidebar.rightWidth"]

        readonly property var model: Arrange.model
        // The menu: [{ label, icon, run }] shown under the button that opened it.
        property var menuItems: []
        function showMenu(items, btn) {
            menuItems = items
            const p = btn.mapToItem(panelsCard, 0, btn.height)
            panelMenu.x = Math.max(0, Math.min(panelsCard.width - panelMenu.width, p.x + btn.width - panelMenu.width))
            panelMenu.y = p.y + 2
            panelMenu.visible = true
        }
        function panelMenu(id, side, tab, btn) {
            const items = []
            panelsCard.model[side].tabs.forEach((t, i) => { if (i !== tab) items.push({ label: "Move to " + t.name, icon: t.icon, run: () => Arrange.toTab(id, side, i) }) })
            items.push({ label: "In a new tab", icon: "add", run: () => Arrange.toNewTab(id, side) })
            items.push({ label: side === "left" ? "Move to the controls sidebar" : "Move to the AI & notifications sidebar", icon: "swap_horiz", run: () => Arrange.toSide(id, Arrange.other(side)) })
            items.push({ label: "To the shelf (hidden)", icon: "inventory_2", run: () => Arrange.toShelf(id) })
            showMenu(items, btn)
        }

        Repeater {
            model: [{ side: "left", label: "AI & notifications sidebar" }, { side: "right", label: "Controls sidebar" }]
            ColumnLayout {
                id: sideCol
                required property var modelData
                readonly property string side: modelData.side
                Layout.fillWidth: true
                spacing: 6

                StyledText { text: sideCol.modelData.label; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer1 }
                StyledText {
                    visible: !panelsCard.model[sideCol.side].tabs.length
                    text: "No panels: add some from the shelf below"
                    font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext
                }
                Repeater {
                    model: panelsCard.model[sideCol.side].tabs
                    ColumnLayout {
                        id: tabCol
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            MaterialSymbol { text: tabCol.modelData.icon; iconSize: 18; color: Appearance.colors.colPrimary }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 30
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colLayer2
                                TextInput {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Appearance.colors.colOnLayer2
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    maximumLength: 24
                                    selectByMouse: true
                                    text: tabCol.modelData.name
                                    Accessible.name: "Tab name"
                                    onEditingFinished: if (text !== tabCol.modelData.name) Arrange.renameTab(sideCol.side, tabCol.index, text)
                                }
                            }
                            ToolbarButton { iconName: "arrow_upward"; iconSize: 16; toolTipText: "Tab earlier"; enabled: tabCol.index > 0; onClicked: Arrange.moveTab(sideCol.side, tabCol.index, tabCol.index - 1) }
                            ToolbarButton { iconName: "arrow_downward"; iconSize: 16; toolTipText: "Tab later"; enabled: tabCol.index < panelsCard.model[sideCol.side].tabs.length - 1; onClicked: Arrange.moveTab(sideCol.side, tabCol.index, tabCol.index + 1) }
                            ToolbarButton { iconName: "delete"; iconSize: 16; toolTipText: "Remove the tab (its panels go to the shelf)"; onClicked: Arrange.removeTab(sideCol.side, tabCol.index) }
                        }
                        Repeater {
                            model: tabCol.modelData.panels
                            RowLayout {
                                id: panelRow
                                required property string modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.leftMargin: 26
                                spacing: 4
                                MaterialSymbol { text: PanelModel.ICONS[panelRow.modelData] ?? "widgets"; iconSize: 16; color: Appearance.colors.colOnLayer1 }
                                StyledText { text: PanelDefs.title(panelRow.modelData); Layout.fillWidth: true; color: Appearance.colors.colOnLayer1 }
                                ToolbarButton { iconName: "keyboard_arrow_up"; iconSize: 16; toolTipText: "Up"; enabled: panelRow.index > 0; onClicked: Arrange.toTab(panelRow.modelData, sideCol.side, tabCol.index, panelRow.index - 1) }
                                ToolbarButton { iconName: "keyboard_arrow_down"; iconSize: 16; toolTipText: "Down"; enabled: panelRow.index < tabCol.modelData.panels.length - 1; onClicked: Arrange.toTab(panelRow.modelData, sideCol.side, tabCol.index, panelRow.index + 2) }
                                ToolbarButton { id: moveBtn; iconName: "more_vert"; iconSize: 16; toolTipText: "Move to…"; onClicked: panelsCard.panelMenu(panelRow.modelData, sideCol.side, tabCol.index, moveBtn) }
                            }
                        }
                    }
                }
                ConfigSlider {
                    Layout.fillWidth: true
                    label: "Width"
                    configKey: sideCol.side === "left" ? "sidebar.leftWidth" : "sidebar.rightWidth"
                    from: 320; to: Math.max(330, Math.min(640, Arrange.maxWidth)); stepSize: 10
                    value: Arrange.widthOf(sideCol.side)
                    // Written only when you move it: the shown value may be capped (both sidebars open on
                    // opposite edges), and that cap mustn't overwrite the saved width.
                    onMoved: Config.setNestedValue(configKey, Math.round(value))
                    valueText: `${Math.round(value)} px`
                }
            }
        }

        StyledText { text: "Shelf (not shown)"; font.weight: Font.DemiBold; color: Appearance.colors.colOnLayer1 }
        Repeater {
            model: panelsCard.model.shelf
            RowLayout {
                id: shelfRow
                required property string modelData
                Layout.fillWidth: true
                Layout.leftMargin: 8
                spacing: 4
                MaterialSymbol { text: PanelModel.ICONS[shelfRow.modelData] ?? "widgets"; iconSize: 16; color: Appearance.colors.colOnLayer1 }
                StyledText { text: PanelDefs.title(shelfRow.modelData); Layout.fillWidth: true; color: Appearance.colors.colOnLayer1 }
                ToolbarButton {
                    id: addBtn; iconName: "add"; iconSize: 16; toolTipText: "Add to…"
                    onClicked: panelsCard.showMenu([
                        { label: "The AI & notifications sidebar", icon: "view_sidebar", run: () => Arrange.toSide(shelfRow.modelData, "left") },
                        { label: "The controls sidebar", icon: "view_sidebar", run: () => Arrange.toSide(shelfRow.modelData, "right") }
                    ], addBtn)
                }
            }
        }
        NoticeBox {
            Layout.fillWidth: true
            iconName: "info"
            text: "Screen time, Pomodoro, To-do and Notepad show only while they're turned on (Productivity, below); Media only while something plays."
        }

        // The menu, over the card; a click elsewhere on the card closes it.
        MouseArea {
            parent: panelsCard
            anchors.fill: parent
            visible: panelMenu.visible
            z: 9
            onClicked: panelMenu.visible = false
        }
        Rectangle {
            id: panelMenu
            parent: panelsCard
            visible: false
            z: 10
            width: 280
            height: menuCol.implicitHeight + 8
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
            Column {
                id: menuCol
                anchors { fill: parent; margins: 4 }
                Repeater {
                    model: panelsCard.menuItems
                    RippleButton {
                        required property var modelData
                        width: menuCol.width
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.small
                        onClicked: { panelMenu.visible = false; const run = modelData.run; Qt.callLater(run) }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: modelData.icon; iconSize: 18; Layout.leftMargin: 6 }
                            StyledText { text: modelData.label; Layout.fillWidth: true; elide: Text.ElideRight }
                        }
                    }
                }
            }
        }
    }

    // ═══ System info style + Bubble Monitor ═══
    SettingsCard {
        icon: "bubble_chart"
        title: "System Info Style"
        subtitle: "How the controls sidebar's system section looks, and the full-screen Bubble Monitor"
        configKeys: ["sidebar.right.systemInfo", "bubbleMonitor"]

        ChoiceRow {
            Layout.fillWidth: true
            model: [
                { value: "gauges", label: "Gauges", icon: "speed" },
                { value: "graphs", label: "Graphs", icon: "water" },
                { value: "rings", label: "Rings", icon: "donut_large" },
                { value: "bubble", label: "Bubble", icon: "bubble_chart" }
            ]
            current: Config.options?.sidebar?.right?.systemInfo?.style ?? "gauges"
            onChose: v => Config.setNestedValue("sidebar.right.systemInfo.style", v)
        }
        ChoiceRow {
            Layout.fillWidth: true
            model: [
                { value: "processes", label: "Processes", icon: "memory" },
                { value: "apps", label: "Apps", icon: "apps" }
            ]
            current: Config.options?.bubbleMonitor?.mode ?? "processes"
            onChose: v => Config.setNestedValue("bubbleMonitor.mode", v)
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Bubbles show the busiest processes, or open apps with their processes added up. They need anod (\"anos start\")."
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colSubtext
        }
        ConfigSwitch {
            label: "Bubble sounds"
            configKey: "bubbleMonitor.sound"
            sublabel: "A soft knock when bubbles collide in the Bubble Monitor (at the sound effects volume)"
            checked: Config.options?.bubbleMonitor?.sound ?? false
            onCheckedChanged: Config.setNestedValue("bubbleMonitor.sound", checked)
        }
        RippleButtonWithIcon {
            iconName: "open_in_full"
            buttonText: "Open the Bubble Monitor"
            onClicked: { GlobalStates.bubbleMonitorOrigin = Qt.point(-1, -1); GlobalStates.bubbleMonitorOpen = true }
        }
    }

    // ═══ Quick Sliders ═══
    SettingsCard {
        icon: "tune"
        title: "Quick Sliders"
        configKeys: ["sidebar.quickSliders"]
        // Sub-toggles only matter when the parent "Quick Sliders" widget
        // is enabled. Disable them visually rather than hide so the page
        // doesn't reflow when the parent toggle flips.
        readonly property bool _parentEnabled: Arrange.whereIs("quickSliders").side !== "shelf"
        subtitle: _parentEnabled
            ? "Configure which sliders appear in the controls sidebar"
            : "Put the Sliders panel in a sidebar (Sidebar Panels, above) to use these"
        enabled: _parentEnabled

        ConfigSwitch {
            label: "Show brightness slider"
            configKey: "sidebar.quickSliders.showBrightness"
            checked: Config.options?.sidebar?.quickSliders?.showBrightness ?? true
            onCheckedChanged: Config.setNestedValue("sidebar.quickSliders.showBrightness", checked)
        }

        ConfigSwitch {
            label: "Show volume slider"
            configKey: "sidebar.quickSliders.showVolume"
            checked: Config.options?.sidebar?.quickSliders?.showVolume ?? true
            onCheckedChanged: Config.setNestedValue("sidebar.quickSliders.showVolume", checked)
        }

        ConfigSwitch {
            label: "Show microphone slider"
            configKey: "sidebar.quickSliders.showMic"
            sublabel: "Additional slider for microphone input volume"
            checked: Config.options?.sidebar?.quickSliders?.showMic ?? false
            onCheckedChanged: Config.setNestedValue("sidebar.quickSliders.showMic", checked)
        }
    }

    // ═══ Productivity ═══
    SettingsCard {
        icon: "task_alt"
        title: "Productivity"
        subtitle: "Notepad, to-do and pomodoro in the controls sidebar; a sticky note on the desktop · all off by default"
        configKeys: ["notepad", "todo", "pomodoro", "stickyNotes", "screenTime", "scratchpad"]

        ConfigSwitch {
            label: "Notepad"; configKey: "notepad.enable"
            sublabel: "Tabs of text, kept in ~/.local/share/anoshell/notepad.json"
            checked: Config.options?.notepad?.enable ?? false
            onCheckedChanged: Config.setNestedValue("notepad.enable", checked)
        }
        ConfigSwitch {
            label: "To-do"; configKey: "todo.enable"
            sublabel: "Synced both ways with a todo.txt you can edit anywhere"
            checked: Config.options?.todo?.enable ?? false
            onCheckedChanged: Config.setNestedValue("todo.enable", checked)
        }
        ConfigSwitch {
            label: "Scratchpad & Pins"; configKey: "scratchpad.enable"
            sublabel: "Notes, to-do, clipboard and calendar in one panel that grows from the pill (Super+Y), with pinned commands and a prompt; uses the notepad and to-do even when they're off here"
            checked: Config.options?.scratchpad?.enable ?? false
            onCheckedChanged: Config.setNestedValue("scratchpad.enable", checked)
        }
        ConfigRow {
            visible: Config.options?.todo?.enable ?? false
            label: "todo.txt"; configKey: "todo.file"
            sublabel: "Empty: ~/.local/share/anoshell/todo.txt"
            StyledTextInput {
                boxed: true
                text: Config.options?.todo?.file ?? ""
                onEditingFinished: Config.setNestedValue("todo.file", text.trim())
                Layout.fillWidth: true
            }
        }
        ConfigSwitch {
            label: "Pomodoro and stopwatch"; configKey: "pomodoro.enable"
            sublabel: "Separate from Focus Time: no Do Not Disturb, no tracking"
            checked: Config.options?.pomodoro?.enable ?? false
            onCheckedChanged: Config.setNestedValue("pomodoro.enable", checked)
        }
        Repeater {
            model: [
                { key: "focusMinutes", label: "Focus", from: 5, to: 90 },
                { key: "breakMinutes", label: "Short break", from: 1, to: 30 },
                { key: "longBreakMinutes", label: "Long break", from: 5, to: 60 },
                { key: "cyclesBeforeLongBreak", label: "Focus sessions before a long break", from: 2, to: 8 }
            ]
            delegate: ConfigSlider {
                required property var modelData
                visible: Config.options?.pomodoro?.enable ?? false
                label: modelData.label
                configKey: `pomodoro.${modelData.key}`
                from: modelData.from; to: modelData.to; stepSize: 1
                value: Config.options?.pomodoro?.[modelData.key] ?? modelData.from
                onValueChanged: Config.setNestedValue(`pomodoro.${modelData.key}`, Math.round(value))
                valueText: modelData.key.endsWith("Minutes") ? `${Math.round(value)} min` : `${Math.round(value)}`
            }
        }
        ConfigSwitch {
            label: "Screen time"; configKey: "screenTime.enable"
            sublabel: "Time per app and window title, kept only on this machine (needs anod); idle and locked time isn't counted"
            checked: Config.options?.screenTime?.enable ?? false
            onCheckedChanged: Config.setNestedValue("screenTime.enable", checked)
        }
        ConfigSlider {
            visible: Config.options?.screenTime?.enable ?? false
            label: "Idle after"; configKey: "screenTime.idleSeconds"
            sublabel: "No input this long (and nothing playing) stops the count"
            from: 30; to: 600; stepSize: 30
            value: Config.options?.screenTime?.idleSeconds ?? 120
            onValueChanged: Config.setNestedValue("screenTime.idleSeconds", Math.round(value))
            valueText: Format.formatDuration(value * 1000)
        }
        ConfigSlider {
            visible: Config.options?.screenTime?.enable ?? false
            label: "Keep"; configKey: "screenTime.keepDays"
            sublabel: "Older days are deleted"
            from: 7; to: 365; stepSize: 1
            value: Config.options?.screenTime?.keepDays ?? 30
            onValueChanged: Config.setNestedValue("screenTime.keepDays", Math.round(value))
            valueText: `${Math.round(value)} days`
        }
        ConfigSlider {
            visible: Config.options?.screenTime?.enable ?? false
            label: "Daily limit"; configKey: "screenTime.dailyLimitMinutes"
            sublabel: "A notification when today's total reaches it (nothing is blocked)"
            from: 0; to: 720; stepSize: 15
            value: Config.options?.screenTime?.dailyLimitMinutes ?? 0
            onValueChanged: Config.setNestedValue("screenTime.dailyLimitMinutes", Math.round(value))
            valueText: Math.round(value) === 0 ? "off" : Format.formatDuration(value * 60000)
        }
        // Per-app limits: { appId: minutes }.
        ColumnLayout {
            id: appLimitsBox
            visible: Config.options?.screenTime?.enable ?? false
            Layout.fillWidth: true
            spacing: 4
            readonly property var limits: Config.options?.screenTime?.appLimits ?? ({})
            function setLimit(app, min) {
                const l = JSON.parse(JSON.stringify(appLimitsBox.limits))
                if (min > 0) l[app] = min; else delete l[app]
                Config.setNestedValue("screenTime.appLimits", l)
            }
            StyledText { text: "App limits"; font.weight: Font.DemiBold }
            Repeater {
                model: Object.keys(appLimitsBox.limits)
                delegate: RowLayout {
                    required property string modelData
                    Layout.fillWidth: true
                    StyledText { Layout.fillWidth: true; text: `${modelData} — ${appLimitsBox.limits[modelData]} min a day`; elide: Text.ElideRight }
                    RippleButtonWithIcon { iconName: "delete"; buttonText: "Remove"; onClicked: appLimitsBox.setLimit(modelData, 0) }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ConfigTextInput { id: limitApp; Layout.fillWidth: true; placeholderText: "App id (as in the screen time card, e.g. firefox)" }
                ConfigTextInput { id: limitMin; Layout.preferredWidth: 90; placeholderText: "minutes" }
                RippleButton {
                    buttonText: "Add"
                    enabled: /^[A-Za-z0-9._-]+$/.test(limitApp.text.trim()) && parseInt(limitMin.text, 10) > 0
                    onClicked: { appLimitsBox.setLimit(limitApp.text.trim(), Math.min(1440, parseInt(limitMin.text, 10))); limitApp.text = ""; limitMin.text = "" }
                }
            }
        }
        ConfigSwitch {
            label: "Sticky note"; configKey: "stickyNotes.enable"
            sublabel: "On the desktop, kept in ~/.local/share/anoshell/sticky.md"
            checked: Config.options?.stickyNotes?.enable ?? false
            onCheckedChanged: Config.setNestedValue("stickyNotes.enable", checked)
        }
        ConfigSwitch {
            visible: Config.options?.stickyNotes?.enable ?? false
            label: "Click-through"; configKey: "stickyNotes.clickThrough"
            sublabel: "Clicks go to the windows below (its pin turns this off)"
            checked: Config.options?.stickyNotes?.clickThrough ?? false
            onCheckedChanged: Config.setNestedValue("stickyNotes.clickThrough", checked)
        }
    }

    // ═══ Clock ═══
    SettingsCard {
        icon: "alarm"
        title: "Clock"
        subtitle: "Alarms, world clocks, timer and stopwatch · middle-click the bar clock, or qs ipc call clock toggle"
        configKeys: ["clock"]

        ConfigSwitch {
            label: "Alarm sound"; configKey: "clock.alarmSound"
            sublabel: "Alarms and the timer play a sound (the sound theme's alarm-clock-elapsed) even though other shell sounds are off"
            checked: Config.options?.clock?.alarmSound ?? true
            onCheckedChanged: Config.setNestedValue("clock.alarmSound", checked)
        }
        ConfigSlider {
            label: "Snooze"; configKey: "clock.snoozeMinutes"
            from: 1; to: 30; stepSize: 1
            value: Config.options?.clock?.snoozeMinutes ?? 10
            onValueChanged: Config.setNestedValue("clock.snoozeMinutes", Math.round(value))
            valueText: `${Math.round(value)} min`
        }
        ConfigSlider {
            label: "Ring for"; configKey: "clock.ringMinutes"
            sublabel: "An unanswered alarm then stops and leaves a \"Missed alarm\" notification"
            from: 1; to: 30; stepSize: 1
            value: Config.options?.clock?.ringMinutes ?? 5
            onValueChanged: Config.setNestedValue("clock.ringMinutes", Math.round(value))
            valueText: `${Math.round(value)} min`
        }
        ConfigSwitch {
            label: "Next alarm on the lock screen"; configKey: "clock.showOnLock"
            checked: Config.options?.clock?.showOnLock ?? true
            onCheckedChanged: Config.setNestedValue("clock.showOnLock", checked)
        }
    }
}

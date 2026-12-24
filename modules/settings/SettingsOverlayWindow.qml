import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.settings
import "."
/**
 * The Settings overlay window and its pages. Loaded by SettingsOverlay on
 * first open and released after it has been closed for a while, so none of
 * this (window + every page type) is compiled at shell startup.
 */
PanelWindow {
    id: settingsPanel
    // settings.style = book (or `settings book` once): the Style Book instead of the card.
    readonly property bool bookMode: GlobalStates.settingsBook
    // Mapped until the card's exit animation ends (closing used to unmap at once),
    // or the book has shut.
    visible: GlobalStates.settingsOpen || (bookMode ? (bookLoader.item?.showing ?? false) : settingsCard.opacity > 0.01)

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // Non-modal: no scrim, input only on the card (clicks elsewhere reach
    // your windows), keyboard focus when you interact with it.
    mask: Region {  // geometry: an item region keeps the scale-in size
        x: settingsPanel._book ? settingsPanel._book.area.x : settingsCard.x
        y: settingsPanel._book ? settingsPanel._book.area.y : settingsCard.y
        width: settingsPanel._book ? settingsPanel._book.area.width : settingsCard.width
        height: settingsPanel._book ? settingsPanel._book.area.height : settingsCard.height
    }
    readonly property Item _book: settingsPanel.bookMode ? bookLoader.item : null
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }

    // Settings card
    PanelDragHandle { panelCard: settingsCard; key: "settings" }

    SurfaceMaterial {
        id: settingsCard
        surface: "settings"
        anchors.centerIn: parent
        visible: !settingsPanel.bookMode
        width: Math.min(900, parent.width * 0.85)
        height: Math.min(700, parent.height * 0.85)
        radius: Appearance?.rounding.windowRounding ?? 20
        color: Appearance?.m3colors.m3background ?? "#1C1B1F"
        border.width: Appearance.borders.width
        border.color: Appearance.borders.color
        clip: true

        opacity: GlobalStates.settingsOpen ? 1 : 0
        scale: GlobalStates.settingsOpen ? 1 : 0.92
        Behavior on opacity { id: opacityMotion; NumberAnimation { duration: AnimationConfig.scaledDuration(250); easing.type: Easing.BezierSpline; easing.bezierCurve: (opacityMotion.targetValue > 0.5 ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.emphasizedAccel) } }
        Behavior on scale { id: scaleMotion; NumberAnimation { duration: AnimationConfig.scaledDuration(250); easing.type: Easing.BezierSpline; easing.bezierCurve: (scaleMotion.targetValue > 0.96 ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.emphasizedAccel) } }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Navigation rail: no fill of its own, so the card's colour and
            // pattern run under both sides (a flat block here broke them).
            Item {
                Layout.fillHeight: true
                Layout.preferredWidth: 200

                ColumnLayout {
                    anchors { fill: parent; margins: 10 }
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 10
                        StyledText {
                            text: "Settings"
                            font.pixelSize: Appearance?.font.pixelSize.huger ?? 22
                            font.weight: Font.Bold
                            Layout.fillWidth: true
                        }
                        RippleButton {
                            implicitWidth: 32; implicitHeight: 32
                            buttonRadius: 16
                            contentItem: MaterialSymbol { text: "close"; iconSize: 20; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                            onClicked: GlobalStates.settingsOpen = false
                            StyledToolTip { text: "Close (Esc)" }
                        }
                    }

                    SettingsSearchButton { Layout.bottomMargin: 6 }

                    // The pages scroll when they don't fit (14 of them were
                    // taller than the card, hiding the last one and Reload).
                    StyledFlickable {
                        id: navFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: navColumn.implicitHeight
                        clip: true
                        // Keep the current page's entry in view.
                        function reveal() {
                            const b = navRepeater.itemAt(GlobalStates.settingsPage)
                            if (!b || navFlick.height <= 0) return
                            const max = Math.max(0, navFlick.contentHeight - navFlick.height)
                            if (b.y < navFlick.contentY) navFlick.contentY = Math.max(0, b.y - 8)
                            else if (b.y + b.height > navFlick.contentY + navFlick.height)
                                navFlick.contentY = Math.min(max, b.y + b.height - navFlick.height + 8)
                        }
                        Connections { target: GlobalStates; function onSettingsPageChanged() { Qt.callLater(navFlick.reveal) } }
                        onHeightChanged: Qt.callLater(navFlick.reveal)
                        ColumnLayout {
                            id: navColumn
                            width: parent.width
                            spacing: 4
                            Repeater {
                                id: navRepeater
                                model: SettingsRegistry.pages

                                RippleButton {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: 40
                                    buttonRadius: Appearance?.rounding.small ?? 8
                                    toggled: GlobalStates.settingsPage === index
                                    colBackgroundToggled: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"

                                    contentItem: RowLayout {
                                        anchors { leftMargin: 12; rightMargin: 12 }
                                        spacing: 8
                                        MaterialSymbol {
                                            text: modelData.icon; iconSize: 20
                                            fill: GlobalStates.settingsPage === index ? 1 : 0
                                            color: GlobalStates.settingsPage === index ? Appearance?.m3colors.m3onSecondaryContainer : Appearance?.m3colors.m3onBackground
                                        }
                                        StyledText {
                                            text: modelData.name
                                            font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                                            Layout.fillWidth: true
                                        }
                                        SettingsErrorBadge { visible: modelData.name === "Home" && count > 0 }
                                    }

                                    onClicked: GlobalStates.settingsPage = index
                                }
                            }
                        }
                    }


                    // Reload button
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        buttonRadius: Appearance?.rounding.small ?? 8
                        contentItem: RowLayout {
                            spacing: 6
                            MaterialSymbol { text: "restart_alt"; iconSize: 18 }
                            StyledText { text: "Reload Shell"; font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13 }
                        }
                        onClicked: Quickshell.reload(true)
                    }
                }
            }

            // Content area
            StyledFlickable {
                id: pageFlickable
                Layout.fillWidth: true
                Layout.fillHeight: true
                Connections { target: GlobalStates; function onSettingsPageChanged() { pageFlickable.jumpTo(0) } }
                // Inside the card's edge, so a page is cut (and fades) clear
                // of the border instead of running into it.
                Layout.topMargin: 10
                Layout.bottomMargin: 10
                contentHeight: contentColumn.implicitHeight
                clip: true

                ColumnLayout {
                    id: contentColumn
                    width: parent.width
                    anchors.margins: 20

                    Connections {
                        target: pageLoader.item
                        ignoreUnknownSignals: true
                        function onPageRequested(index) { GlobalStates.settingsPage = index }
                    }
                    Loader {
                        id: pageLoader
                        active: !settingsPanel.bookMode
                        Layout.fillWidth: true
                        Layout.margins: 20
                        Layout.topMargin: 10
                        sourceComponent: {
                            switch (SettingsRegistry.pages[GlobalStates.settingsPage]?.name) {
                                case "General": return generalPage
                                case "Modules": return modulesPage
                                case "Bar": return barPage
                                case "Dock": return dockPage
                                case "Sidebars": return sidebarsPage
                                case "AnoSpot": return anoSpotPage
                                case "Appearance": return appearancePage
                                case "Overview": return overviewPage
                                case "Services": return servicesPage
                                case "Displays": return displaysPage
                                case "Keybinds": return keybindsPage
                                case "Atelier": return atelierPage
                                case "Actions": return actionsPage
                                case "Updates": return updatesPage
                                case "Home": return aboutPage
                                case "Player": return playerPage
                                default: return generalPage
                            }
                        }
                    }
                }
            }
        }

        // ── Ctrl+K command palette ──────────────────────────────
        // Anchored over the settings card so the scrim covers the
        // whole panel without bleeding outside it.
        // Over the book in book mode: it turns to the setting itself.
        SettingsCommandPalette {
            parent: settingsPanel._book ? settingsPanel._book.paletteHost : settingsCard
            anchors.fill: parent
            currentPage: GlobalStates.settingsPage
            pageCount: SettingsRegistry.pages.length
            flickable: settingsPanel._book ? null : pageFlickable
            activePageItem: settingsPanel._book ? null : pageLoader.item
            focusReturn: settingsPanel._book ?? keyHandler
            onPageRequested: idx => GlobalStates.settingsPage = idx
            onEntryChosen: (key, idx) => settingsPanel._book?.reveal(key, idx)
        }
    }

    // Esc wherever focus is inside the window (the handler below only hears
    // keys while it holds focus itself): the palette first, then Settings.
    Shortcut {
        sequence: "Escape"
        autoRepeat: false
        enabled: GlobalStates.settingsOpen
        onActivated: {
            if (GlobalStates.settingsCommandPaletteOpen) GlobalStates.settingsCommandPaletteOpen = false
            else GlobalStates.settingsOpen = false
        }
    }

    // Shared keyboard navigation: Up/Down/Tab through pages, Ctrl+1..9
    // jump-to-page, Esc closes. Lives behind the visible card so it
    // doesn't intercept clicks but still receives focus when the panel
    // is open (WlrKeyboardFocus.Exclusive grants the panel the focus
    // chain).
    SettingsKeyHandler {
        id: keyHandler
        anchors.fill: parent
        focus: settingsPanel.visible
        currentPage: GlobalStates.settingsPage
        pageCount: SettingsRegistry.pages.length
        onPageRequested: idx => GlobalStates.settingsPage = idx
        onCloseRequested: GlobalStates.settingsOpen = false
        onUndone: key => undoToast.show(key ? `Undone: ${key}` : "Nothing to undo")

        // The Style Book, inside the key handler so the keys it leaves (Ctrl+K,
        // Ctrl+Z, typing to search) reach Settings' own handling.
        Loader {
            id: bookLoader
            anchors.fill: parent
            active: settingsPanel.bookMode
            source: Qt.resolvedUrl("book/Book.qml")
        }
    }
    SettingsToast { id: undoToast }
    // `settings bookState` (the rig test): which style, the book's place and what's on its page.
    function bookState(): var {
        return Object.assign({ loaded: true, mode: settingsPanel.bookMode ? "book" : "pages", open: GlobalStates.settingsOpen,
            shown: settingsPanel.visible, alive: 0 }, settingsPanel._book?.state() ?? {})
    }
    // Changes made while Settings is open can be undone (Ctrl+Z).
    // (_held makes it count once, however the change signals arrive.)
    readonly property bool _undoOpen: GlobalStates.settingsOpen
    property bool _held: false
    function _syncUndo() { if (_undoOpen !== _held) { _held = _undoOpen; Config.holdUndo(_held) } }
    on_UndoOpenChanged: _syncUndo()
    Component.onCompleted: _syncUndo()
    Component.onDestruction: if (_held) Config.holdUndo(false)

    // ═══════════════════════════════════════
    // Page components
    // ═══════════════════════════════════════

    Component {
        id: generalPage
        GeneralConfig {}
    }
    Component {
        id: modulesPage
        ModulesConfig {}
    }
    Component {
        id: barPage
        BarConfig {}
    }
    Component {
        id: dockPage
        DockConfig {}
    }
    Component {
        id: sidebarsPage
        SidebarsConfig {}
    }
    Component {
        id: anoSpotPage
        AnoSpotConfig {}
    }
    Component {
        id: appearancePage
        AppearanceConfig {}
    }
    Component {
        id: overviewPage
        OverviewConfig {}
    }
    Component {
        id: servicesPage
        ServicesConfig {}
    }
    Component {
        id: displaysPage
        DisplaysPage {}
    }
    Component {
        id: keybindsPage
        KeybindsPage {}
    }
    Component {
        id: atelierPage
        AtelierPage {}
    }
    Component {
        id: actionsPage
        ActionsPage {}
    }
    Component {
        id: aboutPage
        AboutPage {}
    }
    Component {
        id: updatesPage
        UpdatesPage {}
    }
    Component {
        id: playerPage
        PlayerPage {}
    }
}

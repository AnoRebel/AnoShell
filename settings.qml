//@ pragma UseQApplication
//@ pragma AppId anoshell-settings
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import "modules/common"
import "modules/common/widgets"
import "modules/settings"
import "services"

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

/**
 * Standalone settings window — launched separately from the shell via:
 *   qs -n -p ~/.config/quickshell/ano/settings.qml
 *
 * Uses the same config pages as the overlay (GeneralConfig, BarConfig, DockConfig, etc.)
 * but in a native ApplicationWindow instead of a layer-shell PanelWindow.
 * This allows editing settings even when the shell is not running.
 */
ShellRoot {
    id: settingsRoot

    // `anos atelier [type]` starts this with ANO_SETTINGS_PAGE=atelier ANO_ATELIER_TAB=<type>.
    property int currentPage: Quickshell.env("ANO_SETTINGS_PAGE") === "atelier" ? Math.max(0, SettingsRegistry.pages.findIndex(p => p.name === "Atelier")) : 0
    Component.onCompleted: {
        const tab = Quickshell.env("ANO_ATELIER_TAB") ?? ""
        if (Atelier.types.some(t => t.id === tab)) Atelier.tab = tab
        LockScreens.remote = true // the preview is the shell's, not this window's
    }

    readonly property var pages: SettingsRegistry.pages
    onCurrentPageChanged: { pageFlickable.jumpTo(0); Qt.callLater(navFlick.reveal) }


    FloatingWindow {
        id: settingsWindow
        visible: true
        title: "Ano Shell Settings"
        color: Appearance?.m3colors.m3background ?? "#1C1B1F"

        implicitWidth: 960
        implicitHeight: 720

        // Shared keyboard navigation: Up/Down/Tab through pages, Ctrl+1..9
        // jump-to-page, Esc closes the window. focus: true so the handler
        // gets the activeFocusItem when the window opens.
        SettingsKeyHandler {
            id: keyHandler
            anchors.fill: parent
            focus: true
            currentPage: settingsRoot.currentPage
            pageCount: settingsRoot.pages.length
            onPageRequested: idx => settingsRoot.currentPage = idx
            onCloseRequested: Qt.quit()
            onUndone: key => undoToast.show(key ? `Undone: ${key}` : "Nothing to undo")
            Component.onCompleted: Config.holdUndo(true) // Ctrl+Z for changes made here
        }
        SettingsToast { id: undoToast }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ─── Navigation rail ──────────────────────────────────────
            Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: 220
                color: Appearance?.colors.colLayer1 ?? "#2B2930"

                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 4

                    // Title
                    RowLayout {
                        Layout.bottomMargin: 12; spacing: 8
                        MaterialSymbol { text: "settings"; iconSize: 28; color: Appearance?.colors.colPrimary ?? "#65558F" }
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
                            onClicked: Qt.quit()
                            StyledToolTip { text: "Close (Esc)" }
                        }
                    }

                    SettingsSearchButton { Layout.bottomMargin: 6 }

                    // The pages scroll when they don't fit (as in the overlay):
                    // they pushed Reload and Close below the window's edge.
                    StyledFlickable {
                        id: navFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: navColumn.implicitHeight
                        clip: true
                        // Keep the current page's entry in view.
                        function reveal() {
                            const b = navRepeater.itemAt(settingsRoot.currentPage)
                            if (!b || navFlick.height <= 0) return
                            const max = Math.max(0, navFlick.contentHeight - navFlick.height)
                            if (b.y < navFlick.contentY) navFlick.contentY = Math.max(0, b.y - 8)
                            else if (b.y + b.height > navFlick.contentY + navFlick.height)
                                navFlick.contentY = Math.min(max, b.y + b.height - navFlick.height + 8)
                        }
                        onHeightChanged: Qt.callLater(navFlick.reveal)
                        ColumnLayout {
                            id: navColumn
                            width: parent.width
                            spacing: 4
                            Repeater {
                                id: navRepeater
                                model: settingsRoot.pages

                                RippleButton {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: 42
                                    buttonRadius: Appearance?.rounding.small ?? 8
                                    toggled: settingsRoot.currentPage === index
                                    colBackgroundToggled: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"

                                    contentItem: RowLayout {
                                        anchors { leftMargin: 14; rightMargin: 14 }
                                        spacing: 10
                                        MaterialSymbol {
                                            text: modelData.icon; iconSize: 20
                                            fill: settingsRoot.currentPage === index ? 1 : 0
                                            color: settingsRoot.currentPage === index
                                                ? Appearance?.m3colors.m3onSecondaryContainer ?? "#1D1B20"
                                                : Appearance?.m3colors.m3onBackground ?? "#E6E1E5"
                                        }
                                        StyledText {
                                            text: modelData.name
                                            font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                                            font.weight: settingsRoot.currentPage === index ? Font.DemiBold : Font.Normal
                                            Layout.fillWidth: true
                                        }
                                        SettingsErrorBadge { visible: modelData.name === "Home" && count > 0 }
                                    }

                                    onClicked: settingsRoot.currentPage = index
                                }
                            }
                        }
                    }

                    // Reload shell button
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        buttonRadius: Appearance?.rounding.small ?? 8
                        colBackground: Appearance?.colors.colLayer2 ?? "#2B2930"
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "restart_alt"; iconSize: 18 }
                            StyledText { text: "Reload Shell"; font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13 }
                        }
                        onClicked: {
                            Quickshell.execDetached(["qs", "-c", "ano", "ipc", "call", "shell", "reload"])
                        }
                    }
                }
            }

            // Separator
            Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                color: Appearance?.colors.colOutlineVariant ?? "#44444488"
                opacity: 0.3
            }

            // ─── Content area ─────────────────────────────────────────
            StyledFlickable {
                id: pageFlickable
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: pageLoader.implicitHeight + 40
                clip: true

                Connections {
                    target: pageLoader.item
                    ignoreUnknownSignals: true
                    function onPageRequested(index) { settingsRoot.currentPage = index }
                }
                Loader {
                    id: pageLoader
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }

                    sourceComponent: {
                        switch (SettingsRegistry.pages[settingsRoot.currentPage]?.name) {
                            case "General": return comp_general
                            case "Modules": return comp_modules
                            case "Bar": return comp_bar
                            case "Dock": return comp_dock
                            case "Sidebars": return comp_sidebars
                            case "AnoSpot": return comp_anospot
                            case "Appearance": return comp_appearance
                            case "Overview": return comp_overview
                            case "Services": return comp_services
                            case "Displays": return comp_displays
                            case "Keybinds": return comp_keybinds
                            case "Atelier": return comp_atelier
                            case "Actions": return comp_actions
                            case "Updates": return comp_updates
                            case "Home": return comp_about
                            case "Player": return comp_player
                            default: return comp_general
                        }
                    }
                }
            }
        }

        // ── Ctrl+K command palette ──────────────────────────────────
        SettingsCommandPalette {
            anchors.fill: parent
            currentPage: settingsRoot.currentPage
            pageCount: settingsRoot.pages.length
            flickable: pageFlickable
            activePageItem: pageLoader.item
            focusReturn: keyHandler
            onPageRequested: idx => settingsRoot.currentPage = idx
        }
    }

    Component { id: comp_general; GeneralConfig {} }
    Component { id: comp_modules; ModulesConfig {} }
    Component { id: comp_bar; BarConfig {} }
    Component { id: comp_dock; DockConfig {} }
    Component { id: comp_sidebars; SidebarsConfig {} }
    Component { id: comp_anospot; AnoSpotConfig {} }
    Component { id: comp_appearance; AppearanceConfig {} }
    Component { id: comp_overview; OverviewConfig {} }
    Component { id: comp_services; ServicesConfig {} }
    Component { id: comp_displays; DisplaysPage {} }
    Component { id: comp_keybinds; KeybindsPage {} }
    Component { id: comp_atelier; AtelierPage {} }
    Component { id: comp_actions; ActionsPage {} }
    Component { id: comp_about; AboutPage {} }
    Component { id: comp_updates; UpdatesPage {} }
    Component { id: comp_player; PlayerPage {} }
}

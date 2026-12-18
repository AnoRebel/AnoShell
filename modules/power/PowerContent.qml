import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Battery and power (charge, time left, power profile, the session menu):
 * shared by the standalone panel (powerPanel IPC, the bar's battery click)
 * and the pill's grow-into ("power"). It never runs a power action itself:
 * the session button opens the session menu.
 */
ColumnLayout {
    id: root
    // Its host (the standalone panel, or the pill) closes on this.
    signal closeRequested()
    spacing: 12

    readonly property real _secs: Battery.isCharging ? Battery.timeToFull : Battery.timeToEmpty
    readonly property string timeLeft: _secs > 0
        ? (_secs >= 3600 ? `${Math.floor(_secs / 3600)} h ${Math.round(_secs % 3600 / 60)} min` : `${Math.round(_secs / 60)} min`)
        : ""

    RowLayout {
        Layout.fillWidth: true; spacing: 14
        CircularProgress {
            implicitSize: 56; lineWidth: 4
            value: Battery.percentage
            colPrimary: Battery.isLow && !Battery.isCharging ? Appearance.m3colors.m3error
                : Battery.isCharging ? Appearance.colors.colSuccess : Appearance.colors.colPrimary
        }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 2
            StyledText {
                text: Battery.available ? `${Math.round(Battery.percentage * 100)}%` : "No battery"
                font.pixelSize: Appearance.font.pixelSize.hugeass; font.weight: Font.Bold
                font.family: Appearance.font.family.numbers
            }
            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: !Battery.available ? "On mains power"
                    : Battery.isCharging ? (root.timeLeft ? `Charging · full in ${root.timeLeft}` : "Charging")
                    : Battery.isPluggedIn ? "Plugged in"
                    : (root.timeLeft ? `On battery · ${root.timeLeft} left` : "On battery")
                font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.6
            }
        }
    }

    // Power profile (power-profiles-daemon); nothing to switch without it.
    ColumnLayout {
        Layout.fillWidth: true; spacing: 6
        visible: PowerProfilePersistence.available
        StyledText { text: "Power profile"; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.6 }
        RowLayout {
            Layout.fillWidth: true; spacing: 4
            Repeater {
                model: PowerProfiles.hasPerformanceProfile
                    ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
                    : [PowerProfile.PowerSaver, PowerProfile.Balanced]
                RippleButton {
                    required property int modelData
                    readonly property string label: modelData === PowerProfile.PowerSaver ? "Saver"
                        : modelData === PowerProfile.Balanced ? "Balanced" : "Performance"
                    readonly property string symbol: modelData === PowerProfile.PowerSaver ? "battery_saver"
                        : modelData === PowerProfile.Balanced ? "balance" : "rocket_launch"
                    Layout.fillWidth: true
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    toggled: PowerProfiles.profile === modelData
                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                    contentItem: RowLayout {
                        spacing: 4
                        Item { Layout.fillWidth: true }
                        MaterialSymbol { text: symbol; iconSize: 16 }
                        StyledText { text: label; font.pixelSize: Appearance.font.pixelSize.smaller }
                        Item { Layout.fillWidth: true }
                    }
                    onClicked: PowerProfiles.profile = modelData
                }
            }
        }
    }

    // The session menu (lock, log out, sleep, restart, shut down): opened, never run from here.
    RippleButton {
        Layout.fillWidth: true
        implicitHeight: 38
        buttonRadius: Appearance.rounding.small
        colBackground: Appearance.colors.colLayer2
        contentItem: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            MaterialSymbol { text: "power_settings_new"; iconSize: 18 }
            StyledText { text: "Session…"; font.pixelSize: Appearance.font.pixelSize.small }
            Item { Layout.fillWidth: true }
        }
        onClicked: { root.closeRequested(); GlobalStates.sessionOpen = true }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.lock.dh
import qs.services
import "../../powermenus/hud"

// Ported from dhrruvsharma's quickshell config (modules/desktopwidgets/HudClock.qml), GPL-3.0.
// HUD clock face: stage time in a chamfered panel, with a day-progress meter
// of one segment per hour.
// AnoShell: the theme's clock file (theme.json clock); the accent is the theme's toned one;
// Orbitron and JetBrains Mono are the shell's copies (the Pause Menu lock screen's, the lock fonts).
Item {
    id: root

    property date now: new Date()
    readonly property color accent: DesktopThemes.accent
    readonly property int hour: now.getHours()

    readonly property FontLoader _orbitron: FontLoader { source: "../../lockscreens/arcade/fonts/Orbitron.ttf" }
    readonly property JetBrainsMono _jetbrains: JetBrainsMono {}
    readonly property string display: LockTheme.font("Orbitron", Appearance.font.family.title, root._orbitron)
    readonly property string mono: LockTheme.font("JetBrains Mono", Appearance.font.family.monospace, root._jetbrains.regular)
    readonly property color ink: Appearance.m3colors.m3onSurface

    implicitWidth: 330
    implicitHeight: col.implicitHeight + 32

    HudFrame {
        cut: 14
        // The theme's fill (dressing fillAlpha, as its pieces) or his .62.
        fill: LockTheme.alpha(Appearance.m3colors.m3background, (DesktopThemes.dressing?.fillAlpha ?? -1) >= 0 ? DesktopThemes.dressing.fillAlpha : 0.62)
        stroke: LockTheme.alpha(root.accent, 0.35)
        tickColor: root.accent
    }

    Column {
        id: col
        x: 22
        y: 16
        spacing: 6

        Text {
            text: "STAGE TIME"
            font.family: root.mono
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 4
            color: root.accent
        }

        Row {
            spacing: 10

            // As he wrote it: "hh:mm" and "AP" formatted apart, so a 24-hour time with its AM/PM
            // ("14:10 PM", as in his screenshot). Deliberate, not a bug.
            Text {
                id: hm
                text: Qt.formatDateTime(root.now, "hh:mm")
                font.family: root.display
                font.pixelSize: 58
                font.weight: Font.Bold
                color: root.ink
            }

            Text {
                anchors.baseline: hm.baseline
                text: Qt.formatDateTime(root.now, "AP")
                font.family: root.display
                font.pixelSize: 18
                font.weight: Font.Bold
                color: root.accent
            }
        }

        Text {
            text: Qt.formatDateTime(root.now, "ddd · d MMM").toUpperCase() + "  ·  DAY " + Clocks.dayOfYear(root.now)
            font.family: root.mono
            font.pixelSize: 12
            font.letterSpacing: 2
            color: LockTheme.alpha(root.ink, 0.72)
        }

        Row {
            spacing: 3

            Repeater {
                model: 24

                Rectangle {
                    required property int index
                    width: 9.5
                    height: 5
                    color: index < root.hour ? root.accent
                        : index === root.hour ? LockTheme.alpha(root.accent, 0.5)
                        : LockTheme.alpha(root.ink, 0.15)
                }
            }
        }
    }
}

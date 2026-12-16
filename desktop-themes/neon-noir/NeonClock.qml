pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.lock.dh
import qs.services
import "../../lockscreens/cyberpunk"

// Ported from dhrruvsharma's quickshell config (modules/desktopwidgets/NeonClock.qml), GPL-3.0.
// Neon Noir clock face: the time as a neon sign slipping out of register
// (a ghost in each neon either side of a glowing core), the weekday in kanji
// and the date, and which shift the city is on. As he planned it, the sign
// glitches once as it lights and once on each new minute (under half a
// second), then holds still: nothing animates between minutes.
// AnoShell: the theme's clock file (theme.json clock); the neons are the theme's toned
// accents; his KogniGear (FontStruct, non-commercial licence: not bundled) when installed, else Orbitron (the Pause
// Menu lock screen's copy); Fragile Bombers and the kana's Noto Sans JP are the Black ICE lock screen's copies.
Item {
    id: root

    property date now: new Date()
    readonly property color accent: DesktopThemes.accent
    readonly property color accent2: DesktopThemes.accent2

    readonly property FontLoader _orbitron: FontLoader { source: "../../lockscreens/arcade/fonts/Orbitron.ttf" }
    readonly property string display: LockTheme.font("KogniGear", LockTheme.font("Orbitron", Appearance.font.family.title, root._orbitron))
    readonly property string ui: Neon.ui
    // The face's numbers font (ThemeClockFace.drawn: rig tests).
    readonly property string mono: root.display

    // The glitch: the ghosts tear further out of register and the core
    // flickers for a few frames, then everything settles back to 0.
    property real jolt: 0
    readonly property string minute: Qt.formatDateTime(root.now, "hh:mm")
    onMinuteChanged: glitch.restart()
    Component.onCompleted: glitch.restart()
    SequentialAnimation {
        id: glitch
        PropertyAction { target: root; property: "jolt"; value: 1 }
        PauseAnimation { duration: AnimationConfig.scaledDuration(60) }
        PropertyAction { target: root; property: "jolt"; value: -0.7 }
        PauseAnimation { duration: AnimationConfig.scaledDuration(50) }
        PropertyAction { target: root; property: "jolt"; value: 0 }
        PauseAnimation { duration: AnimationConfig.scaledDuration(90) }
        PropertyAction { target: root; property: "jolt"; value: 0.5 }
        PauseAnimation { duration: AnimationConfig.scaledDuration(40) }
        PropertyAction { target: root; property: "jolt"; value: -0.3 }
        PauseAnimation { duration: AnimationConfig.scaledDuration(60) }
        PropertyAction { target: root; property: "jolt"; value: 0 }
    }

    implicitWidth: col.implicitWidth
    implicitHeight: col.implicitHeight

    Column {
        id: col
        spacing: 8

        Item {
            width: digits.implicitWidth + ap.implicitWidth + 24
            height: digits.implicitHeight

            // His NeonText: a pale core glowing in the first neon, a ghost in each neon either
            // side, slipping out of register (`split` 4 px); the glow is a Tube.
            Item {
                id: digits
                readonly property real split: 4
                implicitWidth: core.implicitWidth
                implicitHeight: core.implicitHeight
                width: implicitWidth
                height: implicitHeight

                Text {
                    x: -digits.split - root.jolt * 16
                    y: digits.split * 0.5 + root.jolt * 3
                    text: core.text
                    font: core.font
                    color: Neon.alpha(root.accent2, 0.75)
                }

                Text {
                    x: digits.split + root.jolt * 11
                    y: -digits.split * 0.3 - root.jolt * 2
                    text: core.text
                    font: core.font
                    color: Neon.alpha(root.accent, 0.45)
                }

                Tube {
                    x: -pad
                    y: -pad
                    width: core.implicitWidth + 2 * pad
                    height: core.implicitHeight + 2 * pad
                    glow: root.accent
                    opacity: root.jolt === 0 ? 1 : 0.55 + 0.3 * Math.abs(root.jolt)

                    Text {
                        id: core
                        text: Qt.formatDateTime(root.now, "hh:mm")
                        font.family: root.display
                        font.pixelSize: 104
                        color: Qt.lighter(root.accent, 1.4)
                    }
                }
            }

            // As he wrote it: "hh:mm" and "AP" formatted apart, so a 24-hour time with its AM/PM.
            Text {
                id: ap
                anchors.left: digits.right
                anchors.leftMargin: 14
                anchors.bottom: digits.bottom
                anchors.bottomMargin: digits.height * 0.18
                text: Qt.formatDateTime(root.now, "AP")
                font.family: root.ui
                font.pixelSize: 30
                font.letterSpacing: 2
                color: root.accent2
            }
        }

        Row {
            spacing: 14

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Neon.weekdays[root.now.getDay()]
                font.family: Neon.kana
                font.weight: Font.Bold
                font.pixelSize: 22
                color: root.accent2
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDateTime(root.now, "ddd d MMM yyyy").toUpperCase()
                font.family: root.ui
                font.pixelSize: 24
                font.letterSpacing: 2
                color: Neon.ink
            }
        }

        Row {
            spacing: 10

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 3
                color: root.accent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Neon.shift(root.now) + "  //  WK " + Clocks.isoWeek(root.now) + "  ·  DAY " + Clocks.dayOfYear(root.now)
                font.family: root.ui
                font.pixelSize: 17
                font.letterSpacing: 3
                color: Neon.alpha(Neon.ink, 0.72)
            }
        }
    }
}

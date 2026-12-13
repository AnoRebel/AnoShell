// Ported from dhrruvsharma's dotfiles (GPL-3.0), quickshell/modules/desktopwidgets/TerminalClock.qml;
// Colors, LockTheme and Clocks are this folder's stand-ins.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io

// Mainframe clock face: a shell session printing the time, in phosphor.
Item {
    id: root

    property date now: new Date()
    // His Iosevka Nerd Font when installed, else the terminal lock screen's Iosevka.
    readonly property FontLoader _iosevka: FontLoader { source: "../../lockscreens/terminal/fonts/Iosevka-Regular.ttf" }
    readonly property string mono: LockTheme.mono === "Iosevka Nerd Font" || root._iosevka.status !== FontLoader.Ready ? LockTheme.mono : root._iosevka.name
    readonly property color accent: Colors.primary
    readonly property string host: hostFile.text().trim() || "mainframe"
    readonly property string prompt: (Quickshell.env("USER") || "user") + "@" + host + ":~$"

    function report() { return { prompt: root.prompt } } // rig tests

    implicitWidth: col.implicitWidth
    implicitHeight: col.implicitHeight

    FileView {
        id: hostFile
        path: "/etc/hostname"
        printErrors: false
    }

    Column {
        id: col
        spacing: 4

        component PromptLine: Row {
            id: line
            property string command
            spacing: 8

            Text {
                text: root.prompt
                font.family: root.mono
                font.pixelSize: 16
                font.weight: Font.Bold
                color: root.accent
            }

            Text {
                text: line.command
                font.family: root.mono
                font.pixelSize: 16
                color: LockTheme.alpha(Colors.on_surface, 0.8)
            }
        }

        PromptLine {
            command: LockTheme.twelve ? "date +\"%I:%M %p\"" : "date +\"%H:%M\""
        }

        Row {
            spacing: 14
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: root.accent
                shadowOpacity: 0.6
                shadowBlur: 0.7
                blurMax: 24
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
            }

            Text {
                id: hm
                text: LockTheme.hm(root.now)
                font.family: root.mono
                font.pixelSize: 104
                font.weight: Font.Bold
                color: root.accent
            }

            Text {
                anchors.baseline: hm.baseline
                text: LockTheme.ap(root.now)
                font.family: root.mono
                font.pixelSize: 30
                font.weight: Font.Bold
                color: root.accent
            }
        }

        Text {
            text: Qt.formatDateTime(root.now, "ddd yyyy-MM-dd").toLowerCase() + "  ·  week " + Clocks.isoWeek(root.now) + "  ·  day " + Clocks.dayOfYear(root.now)
            font.family: root.mono
            font.pixelSize: 16
            color: LockTheme.alpha(Colors.on_surface, 0.72)
        }

        Item {
            width: 1
            height: 8
        }

        Row {
            spacing: 8

            PromptLine {
                command: ""
            }

            // Static block cursor: a blinking one would redraw forever.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 18
                color: root.accent
            }
        }
    }
}

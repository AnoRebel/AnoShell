pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.lock.dh
import qs.modules.common.widgets.spectrum
import qs.services as S

// Ported from dhrruvsharma's quickshell config (modules/lock/themes/arcade/LockMedia.qml), GPL-3.0.
// "BGM" panel: what's playing, with previous / play-pause / next and a small
// visualizer: his cava shader (from zesis-shell) is AnoShell's LinearSpectrum here,
// over its SpectrumService (cava, run only while this asks for it). Hidden when
// no MPRIS player is around.
HudPanel {
    id: media

    property real sc: 1
    readonly property bool playing: Media.isPlaying

    visible: Media.activePlayer !== null
    implicitWidth: 400 * sc
    implicitHeight: 104 * sc
    cut: 12 * sc

    // cava runs only while a visualizer asks for it: this one, while a track plays.
    readonly property bool _spectrum: media.visible && media.playing
    readonly property string _sid: "lockMedia:" + Math.random().toString(36).slice(2)
    on_SpectrumChanged: _spectrum ? S.SpectrumService.registerComponent(_sid) : S.SpectrumService.unregisterComponent(_sid)
    Component.onCompleted: if (_spectrum) S.SpectrumService.registerComponent(_sid)
    Component.onDestruction: S.SpectrumService.unregisterComponent(_sid)

    component Control: Glyph {
        id: control

        property bool available: true
        signal activated

        font.pixelSize: 22 * media.sc
        filled: true
        opacity: available ? 1 : 0.35
        color: area.containsMouse && available ? LockTheme.accent : LockTheme.ink
        scale: area.pressed ? 0.85 : 1

        MouseArea {
            id: area
            anchors.fill: parent
            anchors.margins: -6 * media.sc
            hoverEnabled: true
            enabled: control.available
            cursorShape: Qt.PointingHandCursor
            onClicked: control.activated()
        }
    }

    Item {
        id: art
        x: 14 * media.sc
        anchors.verticalCenter: parent.verticalCenter
        width: 76 * media.sc
        height: width

        Rectangle {
            anchors.fill: parent
            color: LockTheme.panelHi
        }

        Glyph {
            anchors.centerIn: parent
            visible: cover.status !== Image.Ready
            text: "music_note"
            filled: true
            font.pixelSize: 34 * media.sc
            color: LockTheme.inkDim
        }

        Image {
            id: cover
            anchors.fill: parent
            source: Media.artUrl
            sourceSize: Qt.size(width * 2, height * 2)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: status === Image.Ready
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: LockTheme.line
        }
    }

    Column {
        anchors.left: art.right
        anchors.leftMargin: 14 * media.sc
        anchors.right: parent.right
        anchors.rightMargin: 16 * media.sc
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3 * media.sc

        Text {
            text: media.playing ? "NOW PLAYING" : "PAUSED"
            font.family: Hud.mono
            font.pixelSize: 10 * media.sc
            font.weight: Font.Bold
            font.letterSpacing: 3 * media.sc
            color: LockTheme.accent
        }

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: Media.title || "Unknown track"
            font.family: Hud.mono
            font.pixelSize: 14 * media.sc
            font.weight: Font.Bold
            color: LockTheme.ink
        }

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: Media.artist
            visible: text.length > 0
            font.family: Hud.mono
            font.pixelSize: 12 * media.sc
            color: LockTheme.inkDim
        }

        Item {
            width: parent.width
            height: 26 * media.sc

            Row {
                id: controls
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10 * media.sc

                Control {
                    text: "skip_previous"
                    available: Media.activePlayer?.canGoPrevious ?? false
                    onActivated: Media.previous()
                }

                Control {
                    text: media.playing ? "pause" : "play_arrow"
                    available: Media.activePlayer?.canTogglePlaying ?? false
                    onActivated: Media.playPause()
                }

                Control {
                    text: "skip_next"
                    available: Media.activePlayer?.canGoNext ?? false
                    onActivated: Media.next()
                }
            }

            LinearSpectrum {
                anchors.left: controls.right
                anchors.leftMargin: 14 * media.sc
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 20 * media.sc
                visible: media.playing
                fillColor: LockTheme.accent
                cornerRadius: 1
            }
        }
    }
}

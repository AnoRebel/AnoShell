import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Services.Mpris
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.spectrum
import qs.services

/**
 * The media centre, shared by the standalone panel (Super+O) and the pill's grow-into:
 * what's playing (art, position, transport, volume) beside three tabs: Lyrics, Players and
 * Sound (output, each app's volume, effects). Narrow hosts get them stacked.
 * Space plays or pauses, Left/Right change song, Shift+Left/Right seek 10 s, 1-3 pick a tab.
 */
GridLayout {
    id: root
    // The media panel keeps this alive while hidden: hosts say when it shows.
    property bool showing: true
    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property bool wide: width >= 600
    // "" until a tab is picked: lyrics when they're on and something plays, else the sound.
    property string pickedTab: ""
    readonly property string tab: pickedTab || ((Config.options?.lyrics?.enable ?? false) && root.player ? "lyrics" : MprisController.players.length > 1 ? "players" : "sound")

    columns: wide ? 2 : 1
    columnSpacing: 24
    rowSpacing: 16

    // MprisPlayer.position doesn't tick by itself.
    Timer {
        interval: 500; repeat: true; triggeredOnStart: true
        running: root.showing && MprisController.isPlaying
        onTriggered: root.player?.positionChanged()
    }

    // Shortcuts, not Keys: they work whichever control was clicked last.
    function seekBy(seconds) { if (root.player?.canSeek) root.player.seek(seconds) }
    Shortcut { enabled: root.showing; sequence: "Space"; autoRepeat: false; onActivated: MprisController.togglePlaying() }
    Shortcut { enabled: root.showing; sequence: "Right"; autoRepeat: false; onActivated: MprisController.next() }
    Shortcut { enabled: root.showing; sequence: "Left"; autoRepeat: false; onActivated: MprisController.previous() }
    Shortcut { enabled: root.showing; sequence: "Shift+Right"; onActivated: root.seekBy(10) }
    Shortcut { enabled: root.showing; sequence: "Shift+Left"; onActivated: root.seekBy(-10) }
    Shortcut { enabled: root.showing; sequence: "1"; onActivated: root.pickedTab = "lyrics" }
    Shortcut { enabled: root.showing; sequence: "2"; onActivated: root.pickedTab = "players" }
    Shortcut { enabled: root.showing; sequence: "3"; onActivated: root.pickedTab = "sound" }

    // ── What's playing ──
    ColumnLayout {
        Layout.fillWidth: true
        Layout.preferredWidth: root.wide ? 300 : -1
        Layout.maximumWidth: root.wide ? 300 : -1
        Layout.alignment: Qt.AlignTop
        spacing: 10

        // Album art: a record, spinning while it plays
        Rectangle {
            id: disc
            readonly property bool hasArt: albumArt.status === Image.Ready
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: 176; implicitHeight: 176; radius: 88
            color: Appearance.colors.colLayer2
            border.width: 3
            border.color: root.player ? Appearance.colors.colPrimary : Appearance.colors.colLayer1Hover

            Image {
                id: albumArt
                anchors { fill: parent; margins: 8 }
                source: MprisController.activeTrack?.artUrl ?? ""
                sourceSize { width: 320; height: 320 }
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: disc.hasArt
                RotationAnimator {
                    // An animator has no `parent`; target the art by id.
                    target: albumArt; from: 0; to: 360; duration: AnimationConfig.scaledDuration(12000)
                    running: disc.hasArt && MprisController.isPlaying && root.showing && AnimationConfig.continuous && (root.QsWindow.window?.visible ?? false)
                    loops: Animation.Infinite
                }
                layer.enabled: true
                layer.effect: OpacityMask { maskSource: Rectangle { width: albumArt.width; height: albumArt.height; radius: width / 2 } }
            }
            Rectangle {
                visible: disc.hasArt
                anchors.centerIn: parent
                width: 16; height: 16; radius: 8
                color: Appearance.m3colors.m3background
            }
            MaterialSymbol {
                visible: !disc.hasArt
                anchors.centerIn: parent
                text: root.player ? "music_note" : "music_off"
                iconSize: 56
                color: Appearance.colors.colSubtext
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: MprisController.activeTrack?.title ?? "Nothing playing"
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.larger
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: !root.player ? "Play something in any app and it shows here"
                    : [MprisController.activeTrack?.artist, MprisController.activeTrack?.album].filter(t => t).join(" · ")
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
                wrapMode: root.player ? Text.NoWrap : Text.Wrap
            }
        }

        // Audio spectrum: keeps its place, so the card doesn't jump when the sound stops
        Item {
            visible: !!root.player
            Layout.fillWidth: true
            implicitHeight: 28
            Loader {
                anchors.fill: parent
                active: !SpectrumService.isIdle
                sourceComponent: MirroredSpectrum {
                    fillColor: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.5)
                    cornerRadius: 3
                }
            }
        }

        // Position: drag, click or scroll to seek
        ColumnLayout {
            readonly property real length: root.player?.lengthSupported ? root.player.length : 0
            id: seek
            visible: length > 0 && (root.player?.positionSupported ?? false)
            Layout.fillWidth: true
            spacing: 0
            StyledSlider {
                id: seekBar
                Layout.fillWidth: true
                configuration: StyledSlider.Configuration.XS
                handleHeight: 22
                enabled: root.player?.canSeek ?? false
                stopIndicatorValues: []
                to: Math.max(1, seek.length)
                stepSize: 0
                tooltipContent: StringUtils.formatDuration(value)
                function apply() { if (root.player?.canSeek) root.player.position = value }
                onPressedChanged: if (!pressed) apply()
                onMoved: if (!pressed) apply() // the wheel
                Binding { target: seekBar; property: "value"; when: !seekBar.pressed; value: Math.min(root.player?.position ?? 0, seekBar.to); restoreMode: Binding.RestoreNone }
            }
            RowLayout {
                Layout.fillWidth: true
                StyledText { text: StringUtils.formatDuration(seekBar.value); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                Item { Layout.fillWidth: true }
                StyledText { text: StringUtils.formatDuration(seek.length); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
            }
        }

        // Transport
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 14
            opacity: root.player ? 1 : 0.4

            ToolbarButton {
                iconName: "shuffle"; iconSize: 20
                toolTipText: MprisController.hasShuffle ? "Shuffle: on" : "Shuffle: off"
                visible: MprisController.shuffleSupported
                opacity: MprisController.hasShuffle ? 1 : 0.4
                onClicked: MprisController.setShuffle(!MprisController.hasShuffle)
            }
            ToolbarButton { iconName: "skip_previous"; iconSize: 26; onClicked: MprisController.previous(); enabled: MprisController.canGoPrevious }
            RippleButton {
                implicitWidth: 52; implicitHeight: 52
                buttonRadius: 26
                enabled: MprisController.canTogglePlaying
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: MprisController.togglePlaying()
                contentItem: MaterialSymbol {
                    text: MprisController.isPlaying ? "pause" : "play_arrow"
                    iconSize: 30; fill: 1
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    color: Appearance.m3colors.m3onPrimary
                }
            }
            ToolbarButton { iconName: "skip_next"; iconSize: 26; onClicked: MprisController.next(); enabled: MprisController.canGoNext }
            ToolbarButton {
                iconName: MprisController.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"; iconSize: 20
                toolTipText: MprisController.loopState === MprisLoopState.Track ? "Repeat: this song" : MprisController.loopState === MprisLoopState.Playlist ? "Repeat: all" : "Repeat: off"
                visible: MprisController.loopSupported
                opacity: MprisController.loopState !== MprisLoopState.None ? 1 : 0.4
                onClicked: MprisController.setLoopState((MprisController.loopState + 1) % 3)
            }
        }

        MediaVolumeRow { Layout.fillWidth: true; node: Audio.sink; name: MprisController.phonePlayers.length > 0 ? "This computer" : "" }
        Repeater {
            model: MprisController.phonePlayers
            MediaVolumeRow {
                required property MprisPlayer modelData
                Layout.fillWidth: true
                player: modelData
                name: modelData.identity || "Phone"
            }
        }
    }

    // ── Lyrics, players, sound ──
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.alignment: Qt.AlignTop
        spacing: 8

        RowLayout {
            spacing: 4
            Repeater {
                model: [{ id: "lyrics", icon: "lyrics", name: "Lyrics" },
                    { id: "players", icon: "queue_music", name: MprisController.players.length > 1 ? `Players (${MprisController.players.length})` : "Players" },
                    { id: "sound", icon: "tune", name: "Sound" }]
                GroupButton {
                    required property var modelData
                    iconName: modelData.icon
                    label: modelData.name
                    toggled: root.tab === modelData.id
                    onClicked: root.pickedTab = modelData.id
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: root.wide
            Layout.preferredHeight: root.wide ? 380 : 300
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            Loader {
                anchors { fill: parent; margins: 10 }
                active: root.showing
                sourceComponent: root.tab === "lyrics" ? lyricsTab : root.tab === "players" ? playersTab : soundTab
            }
        }
        Component { id: lyricsTab; MediaLyrics { } }
        Component { id: playersTab; MediaPlayers { } }
        Component { id: soundTab; MediaSound { } }
    }
}

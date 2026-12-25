import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** Every app that's playing or paused: a click picks the one the panel controls. */
Item {
    id: root

    EmptyState {
        anchors.centerIn: parent
        width: Math.min(parent.width, 280)
        visible: MprisController.players.length === 0
        icon: "queue_music"
        title: "No players"
        hint: "Music and video apps, and browser tabs, show here while they play"
    }

    StyledFlickable {
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: song.visible ? song.top : parent.bottom; bottomMargin: song.visible ? 6 : 0 }
        contentHeight: col.implicitHeight
        clip: true
        ColumnLayout {
            id: col
            width: parent.width
            spacing: 4
            Repeater {
                model: MprisController.players
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property bool active: MprisController.activePlayer === card.modelData
                    Layout.fillWidth: true
                    implicitHeight: 58
                    radius: Appearance.rounding.small
                    color: card.active ? Appearance.colors.colSecondaryContainer : pick.containsMouse ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer2

                    MouseArea {
                        id: pick
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MprisController.trackedPlayer = card.modelData
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                        spacing: 10
                        Item {
                            implicitWidth: 42; implicitHeight: 42
                            Rectangle { anchors.fill: parent; radius: Appearance.rounding.small; color: Appearance.colors.colLayer1 }
                            MaterialSymbol { anchors.centerIn: parent; text: "music_note"; iconSize: 20; color: Appearance.colors.colSubtext }
                            StyledImage {
                                anchors.fill: parent
                                source: card.modelData.trackArtUrl ?? ""
                                sourceSize { width: 84; height: 84 }
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                Layout.fillWidth: true
                                text: card.modelData.trackTitle || "Unknown title"
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.weight: card.active ? Font.Bold : Font.Normal
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: [card.modelData.identity || "Player", card.modelData.trackArtist].filter(t => t).join(" · ")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                        }
                        ToolbarButton {
                            visible: card.modelData.canTogglePlaying
                            iconName: card.modelData.isPlaying ? "pause" : "play_arrow"; iconFill: 1; iconSize: 22
                            onClicked: card.modelData.togglePlaying()
                        }
                        ToolbarButton {
                            visible: card.modelData.canGoNext
                            iconName: "skip_next"; iconSize: 22
                            onClicked: card.modelData.next()
                        }
                        ToolbarButton {
                            visible: card.modelData.canRaise
                            iconName: "open_in_new"; iconSize: 18
                            toolTipText: "Show the app"
                            onClicked: card.modelData.raise()
                        }
                    }
                }
            }
        }
    }

    // What's this song? (musicRecognition.enable: songrec)
    RippleButton {
        id: song
        visible: MusicRecognition.enabled
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
        implicitHeight: 32
        enabled: !MusicRecognition.listening
        buttonText: MusicRecognition.listening ? `Listening for ${MusicRecognition.seconds} s…` : "What's this song?"
        onClicked: MusicRecognition.recognize()
    }
}

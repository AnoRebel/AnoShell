import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.sidebarRight
import qs.services

// Ported from dhrruvsharma's MusicWidget (https://github.com/dhrruvsharma, GPL-3.0).


// Bundled piece: the sidebar's media card (MprisController), filling the cell.
// With a desktop theme's widget dressing (modules/pieces/PieceHost) it is the theme's own
// player instead: art in its shape, a meter in its style, its wording and type (his
// MusicWidget). Without, exactly the card it always was.
Item {
    id: root
    property var ctx
    property var dressing: null

    Loader {
        anchors.fill: parent
        active: !root.dressing
        sourceComponent: CompactMediaPlayer { color: "transparent" }
    }
    Loader {
        anchors.fill: parent
        active: !!root.dressing
        sourceComponent: Item {
            id: themed
            readonly property var d: root.dressing
            readonly property var player: MprisController.activePlayer
            readonly property bool has: themed.player !== null
            readonly property real length: themed.player?.lengthSupported ? themed.player.length : 0
            // Printer's ink on a clipping (dressing.ink), else the card's.
            readonly property color ink: themed.d?.ink ?? Appearance.colors.colOnLayer1
            function _a(c: color, a: real): color { return Qt.rgba(c.r, c.g, c.b, a) }
            function time(s: real): string { s = Math.max(0, Math.floor(s || 0)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

            // The player's position isn't pushed: ask once a second while it plays and the desktop is seen.
            property real position: 0
            Timer {
                running: themed.has && MprisController.isPlaying && (root.ctx?.live ?? false)
                repeat: true; triggeredOnStart: true; interval: 1000
                onTriggered: { themed.player.positionChanged(); themed.position = themed.player.position }
            }
            Connections { target: themed.player; function onTrackChanged() { themed.position = 0 } }

            RowLayout {
                anchors.fill: parent
                spacing: 16
                DressedArt {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: Math.min(76, themed.height)
                    Layout.preferredHeight: Layout.preferredWidth
                    visible: themed.width > 220
                    kind: themed.d.art || "square"
                    source: themed.has ? (MprisController.activeTrack?.artUrl ?? "") : ""
                    accent: themed.d.accent; accent2: themed.d.accent2
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 5
                    Text {
                        Layout.fillWidth: true
                        text: themed.has ? (MprisController.activeTrack?.title ?? "") : (themed.d.labels.musicIdle ?? "Nothing playing")
                        elide: Text.ElideRight
                        font.family: themed.d.font; font.pixelSize: 15; font.weight: Font.DemiBold
                        color: themed.ink
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: themed.has
                        text: MprisController.activeTrack?.artist ?? ""
                        elide: Text.ElideRight
                        font.family: themed.d.font; font.pixelSize: 12
                        color: themed._a(themed.ink, 0.7)
                    }
                    DressedBar {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        visible: themed.d.bar !== ""
                        kind: themed.d.bar
                        value: themed.length > 0 ? themed.position / themed.length : 0
                        opacity: themed.has ? 1 : 0.4
                        accent: themed.d.accent; accent2: themed.d.accent2; ink: themed.ink; mono: themed.d.mono
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: themed.has ? `${themed.time(themed.position)} / ${themed.time(themed.length)}` : "--:--"
                            font.family: themed.d.mono; font.pixelSize: 11
                            color: themed._a(themed.ink, 0.6)
                        }
                        Item { Layout.fillWidth: true }
                        Repeater {
                            model: [
                                { icon: "skip_previous", word: "prev", can: MprisController.canGoPrevious, act: () => MprisController.previous() },
                                { main: true, icon: MprisController.isPlaying ? "pause" : "play_arrow", word: MprisController.isPlaying ? "pause" : "play", can: MprisController.canTogglePlaying, act: () => MprisController.togglePlaying() },
                                { icon: "skip_next", word: "next", can: MprisController.canGoNext, act: () => MprisController.next() }
                            ]
                            MouseArea {
                                id: btn
                                required property var modelData
                                implicitWidth: themed.d.frame === "console" ? label.implicitWidth + 4 : btn.modelData.main ? 34 : 28
                                implicitHeight: 28
                                enabled: btn.modelData.can
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: btn.modelData.act()
                                Rectangle {
                                    anchors.fill: parent
                                    visible: !!btn.modelData.main && themed.d.frame !== "console"
                                    color: themed._a(themed.d.accent, btn.containsMouse ? 0.35 : 0.2)
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: themed.d.frame !== "console"
                                    text: btn.modelData.icon; iconSize: 20; fill: 1
                                    color: btn.containsMouse ? themed.d.accent : themed._a(themed.ink, 0.75)
                                }
                                Text {
                                    id: label
                                    anchors.centerIn: parent
                                    visible: themed.d.frame === "console"
                                    text: `[${btn.modelData.word}]`
                                    font.family: themed.d.mono; font.pixelSize: 13
                                    color: btn.containsMouse ? themed.ink : themed.d.accent
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

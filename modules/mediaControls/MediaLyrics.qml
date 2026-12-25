import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** The song's synced lyrics: the current line stays in the middle, a click on a line seeks to it. */
Item {
    id: root
    readonly property bool on: Config.options?.lyrics?.enable ?? false
    ServiceLease { service: LyricsService; name: "mediaControls"; active: root.on }

    EmptyState {
        anchors.centerIn: parent
        width: Math.min(parent.width, 280)
        visible: !root.on || !LyricsService.player || LyricsService.model.count === 0
        icon: "lyrics"
        title: !root.on ? "Lyrics are off"
            : !LyricsService.player ? "Nothing playing"
            : LyricsService.pending ? "Looking for lyrics…" : "No lyrics found for this song"
        hint: !root.on ? "Turned on, each song's title and artist are looked up on LRCLIB and NetEase"
            : LyricsService.player && !LyricsService.pending ? "Your own .lrc files go in " + (Config.options?.lyrics?.dir ?? "") : ""
        actionText: !root.on ? "Turn on lyrics" : LyricsService.player && !LyricsService.pending ? "Look again" : ""
        onAction: if (!root.on) Config.setNestedValue("lyrics.enable", true); else LyricsService.loadLyrics(true)
    }

    ListView {
        id: list
        anchors.fill: parent
        visible: root.on && count > 0 && !!LyricsService.player
        clip: true
        model: LyricsService.model
        currentIndex: LyricsService.currentIndex
        // Follows the song; a scroll by hand holds it for a few seconds.
        highlightRangeMode: hold.running || moving ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: height / 2 - 24
        preferredHighlightEnd: height / 2 + 24
        highlightMoveDuration: AnimationConfig.scaledDuration(350)
        onMovementEnded: hold.restart()
        Timer { id: hold; interval: 4000; onTriggered: list.positionViewAtIndex(Math.max(0, list.currentIndex), ListView.Center) }
        ScrollEdgeFade { target: list }
        delegate: Item {
            id: line
            required property int index
            required property string lyricLine
            required property real time
            readonly property bool current: line.index === LyricsService.currentIndex
            width: ListView.view.width
            implicitHeight: words.implicitHeight + 10
            StyledText {
                id: words
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 6 }
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: line.lyricLine || "♪"
                textFormat: Text.PlainText
                font.weight: line.current ? Font.Bold : Font.Normal
                color: line.current ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                opacity: line.current ? 1 : lineMouse.containsMouse ? 0.9 : 0.5
                Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(150) } }
            }
            MouseArea {
                id: lineMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: LyricsService.player?.canSeek ?? false
                cursorShape: Qt.PointingHandCursor
                onClicked: { hold.stop(); LyricsService.jumpTo(line.index, line.time) }
            }
        }
    }
}

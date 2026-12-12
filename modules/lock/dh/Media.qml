pragma Singleton
import QtQuick
import Quickshell
import qs.services as S

// For the lock themes ported from dhrruvsharma's quickshell config (GPL-3.0): his
// Services.Media's fields over AnoShell's MprisController.
Singleton {
    readonly property var activePlayer: S.MprisController.activePlayer ?? null
    readonly property bool isPlaying: !!S.MprisController.isPlaying
    readonly property string title: activePlayer?.trackTitle || ""
    readonly property string artist: activePlayer?.trackArtist || ""
    readonly property string artUrl: activePlayer?.trackArtUrl || ""
    function playPause() { S.MprisController.togglePlaying() }
    function previous() { S.MprisController.previous() }
    function next() { S.MprisController.next() }
}

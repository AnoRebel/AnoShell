import QtQuick

// Keeps a window that shows window/screen captures alive a second after it closes, so its captures
// are dropped first and the window goes after. Destroying a window that still holds capture textures
// crashes Arch's quickshell 0.3.2 (built for Qt 6.12.0) on Qt 6.12.1.
// Use: the window (or its loader) exists while `alive`; its captures only while `want`; its contents
// are drawn while `drawn`: a few frames past `want`, so the window renders once without the captures
// (hidden at the same moment, their scene nodes stayed until the window was destroyed, and crashed).
Timer {
    id: root
    property bool want: false
    readonly property bool alive: want || running
    readonly property bool drawn: want || _drawTail.running
    interval: 1000
    onWantChanged: if (want) { stop(); _drawTail.stop() } else { restart(); _drawTail.restart() }
    property Timer _drawTail: Timer { interval: 120 }
}

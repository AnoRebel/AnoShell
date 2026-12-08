import QtQuick
import qs.services

/**
 * Keeps something built while it is `wanted` and for `grace` ms after, so a
 * quick reopen is instant, then lets it go (warm → false) to free its memory.
 * Lets go at once while the system is low on memory (MemoryPressure.low).
 * Driven imperatively: a binding on wanted || timer.running can flip false for
 * a moment on close and rebuild the whole thing.
 *
 *   WarmKeeper { id: keeper; wanted: GlobalStates.controlPanelOpen }
 *   LazyLoader { active: keeper.warm; … }
 */
QtObject {
    id: root
    property bool wanted: false
    property int grace: 90000
    property bool warm: false

    onWantedChanged: {
        if (wanted) { _timer.stop(); warm = true }
        else if (MemoryPressure.low) warm = false
        else _timer.restart()
    }
    Component.onCompleted: warm = wanted

    readonly property Timer _timer: Timer {
        interval: root.grace
        onTriggered: if (!root.wanted) { root.warm = false; Qt.callLater(gc) }
    }
    readonly property Connections _pressure: Connections {
        target: MemoryPressure
        function onLowChanged() { if (MemoryPressure.low && !root.wanted) root.warm = false }
    }
}

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * System memory pressure, from /proc/meminfo every 30 s: `low` when
 * MemAvailable drops below max(768 MB, 10 % of RAM). Panels kept warm after
 * closing (WarmKeeper) let go at once then. Idea from inir's
 * MemoryPressureService (GPL-3.0): the shell's own size was a poor signal
 * (always over any fixed budget); the system's free memory is the one that matters.
 */
Singleton {
    id: root
    property real availableMB: -1
    property real totalMB: -1
    readonly property bool low: availableMB >= 0 && availableMB < Math.max(768, totalMB * 0.1)

    FileView {
        id: meminfo
        path: "/proc/meminfo"
        onLoaded: {
            const t = meminfo.text()
            const kb = k => { const m = t.match(new RegExp("^" + k + ":\\s+(\\d+)", "m")); return m ? Number(m[1]) / 1024 : -1 }
            root.totalMB = kb("MemTotal")
            root.availableMB = kb("MemAvailable")
        }
    }
    Timer {
        interval: 30000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: meminfo.reload()
    }
}

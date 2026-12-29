pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "nightLight.js" as Schedule

/**
 * Night light: warms the display through hyprsunset on Hyprland (which takes
 * wlsunset's gamma tables without showing them) and wlsunset on any other
 * compositor with wlr-gamma-control (niri, sway).
 *
 *   nightLight.enable    the quick toggle: warm now, at nightTemp, whatever
 *                        the schedule says.
 *   nightLight.schedule  runs on its own while set:
 *                        "sun"   warm from sunset to sunrise where you are
 *                                (services/Location; waits until it's known)
 *                        "times" warm from `start` to `end` (HH:mm), fading
 *                                over `fade` minutes
 *                        "off"   only the toggle
 *
 * wlsunset is restarted when its arguments change; hyprsunset keeps running and
 * is told the temperature, worked out here (nightLight.js). There's no
 * cross-compositor way to read the gamma back, so `active` is process state.
 */
Singleton {
    id: root

    readonly property var opts: Config.options?.nightLight
    readonly property bool enabled: opts?.enable ?? false
    readonly property string schedule: opts?.schedule ?? "off"
    readonly property int dayTemp: opts?.dayTemp ?? 6500
    readonly property int nightTemp: opts?.nightTemp ?? 4000
    // From Settings → Services → Location (services/Location.qml).
    readonly property real latitude: Location.latitude
    readonly property real longitude: Location.longitude
    readonly property string start: opts?.start ?? "20:00"
    readonly property string end: opts?.end ?? "07:00"
    readonly property int fade: opts?.fade ?? 30
    readonly property real gamma: opts?.gamma ?? 1.0
    readonly property var outputs: Array.from(opts?.outputs ?? [])

    readonly property bool scheduled: root.schedule === "sun" || root.schedule === "times"
    readonly property bool active: proc.running || sunset.running
    // hyprsunset or wlsunset: known once `probe` has looked ("" until then).
    property string tool: CompositorService.isHyprland ? "" : "wlsunset"
    readonly property bool perMonitor: root.tool !== "hyprsunset" // hyprsunset warms every monitor
    // For tooltips: "20:00–07:00" or "sunset–sunrise".
    readonly property string scheduleText: root.schedule === "times" ? `${root.start}–${root.end}`
        : root.schedule === "sun" ? "sunset–sunrise" : ""

    function toggle(): void {
        Config.setNestedValue("nightLight.enable", !root.enabled)
    }

    // One choice of the switch and the schedule: "on" | "sun" | "times" | "off".
    readonly property string mode: root.enabled ? "on" : root.scheduled ? root.schedule : "off"
    function setMode(mode: string): void {
        if (mode !== "on") Config.setNestedValue("nightLight.schedule", mode)
        Config.setNestedValue("nightLight.enable", mode === "on")
    }
    function shifted(time: string, by: int): string { return Schedule.shift(root.validTime(time) ? time : "00:00", by) }

    // HH:mm, 00:00–23:59
    function validTime(t: string): bool {
        return /^([01]\d|2[0-3]):[0-5]\d$/.test(t)
    }

    // Options every mode shares: gamma, and the monitors (-o each; none = all).
    readonly property var common: {
        const a = ["-g", String(root.gamma)]
        for (const o of root.outputs) a.push("-o", o)
        return a
    }
    readonly property var args: {
        const mode = root.modeArgs
        return mode.length ? ["setpriv", "--pdeathsig", "TERM", "--", "wlsunset"].concat(mode, root.common) : []
    }
    readonly property var modeArgs: {
        if (root.enabled) // held at nightTemp: day and night 1 K apart, so the time doesn't matter
            return ["-T", String(root.nightTemp + 1), "-t", String(root.nightTemp),
                    "-l", "0", "-L", "0"]
        if (root.schedule === "sun" && Location.valid)
            return ["-T", String(root.dayTemp), "-t", String(root.nightTemp),
                    "-l", String(root.latitude), "-L", String(root.longitude)]
        if (root.schedule === "times" && root.validTime(root.start) && root.validTime(root.end))
            return ["-T", String(root.dayTemp), "-t", String(root.nightTemp),
                    "-s", root.start, "-S", root.end, "-d", String(Math.max(0, root.fade) * 60)]
        return []
    }

    readonly property bool _wlsunsetRuns: Config.ready && root.tool === "wlsunset" && root.args.length > 0
    function _cycle(): void {
        if (!proc.running) return
        proc.running = false
        Qt.callLater(() => proc.running = Qt.binding(() => root._wlsunsetRuns))
    }

    // The compositor drops wlsunset's gamma control when outputs change (a
    // charger plugged in can re-probe the panel) and wlsunset carries on with
    // nothing to warm, so restart it then, and when it says so on stderr.
    property real _lastStderrRestart: 0
    Timer { id: restartTimer; interval: 1000; onTriggered: root._cycle() }
    Connections { target: Battery; function onIsPluggedInChanged() { restartTimer.restart() } }
    Connections { target: Quickshell; function onScreensChanged() { restartTimer.restart() } }

    Process {
        id: proc
        command: root.args
        running: root._wlsunsetRuns
        onCommandChanged: root._cycle()
        stderr: SplitParser {
            onRead: line => {
                // At most every 10 s: another tool holding the gamma would loop.
                if (!/gamma/i.test(line) || Date.now() - root._lastStderrRestart < 10000) return
                root._lastStderrRestart = Date.now()
                restartTimer.restart()
            }
        }
    }

    // ── Hyprland: hyprsunset ──
    Process {
        id: probe
        running: CompositorService.isHyprland
        command: ["sh", "-c", "command -v hyprsunset"]
        onExited: code => root.tool = code === 0 ? "hyprsunset" : "wlsunset"
    }

    property real _now: Date.now()
    Timer {
        interval: 20000; repeat: true
        running: root.tool === "hyprsunset" && root.modeArgs.length > 0
        triggeredOnStart: true
        onTriggered: { root._now = Date.now(); root._send() }
    }
    // The temperature to show now; 0 with nothing to show.
    readonly property int target: {
        if (root.modeArgs.length === 0) return 0
        if (root.enabled) return root.nightTemp
        const d = new Date(root._now)
        const warmth = root.schedule === "sun" ? Schedule.warmthBySun(root._now, root.latitude, root.longitude)
            : Schedule.warmthByTimes(d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60, Schedule.minutes(root.start), Schedule.minutes(root.end), Math.max(0, root.fade))
        return Schedule.mix(root.dayTemp, root.nightTemp, warmth)
    }
    readonly property bool _sunsetRuns: Config.ready && root.tool === "hyprsunset" && root.target > 0
    on_SunsetRunsChanged: {
        if (!root._sunsetRuns) { sunset.running = false; return }
        root._startSunset()
    }
    onTargetChanged: root._send()
    onGammaChanged: root._send()
    readonly property string _gammaPercent: String(Math.round(Math.max(0, Math.min(2, root.gamma)) * 100))

    function _startSunset(): void {
        if (sunset.running) return // still ending: onExited starts it again
        sunset.command = ["setpriv", "--pdeathsig", "TERM", "--", "hyprsunset", "--gamma_max", "200",
            "-t", String(root.target), "-g", root._gammaPercent]
        sunset.running = true
    }
    // At most one message every 60 ms while a slider moves; the last value always goes out.
    function _send(): void { if (sunset.running && root.target > 0 && !sendTimer.running) sendTimer.start() }
    Timer {
        id: sendTimer
        interval: 60
        onTriggered: {
            if (!sunset.running || root.target <= 0) return
            if (send.running) { sendTimer.restart(); return }
            send.exec(["sh", "-c", 'hyprctl hyprsunset temperature "$1"; hyprctl hyprsunset gamma "$2"', "sh", String(root.target), root._gammaPercent])
        }
    }
    Process { id: send }
    Timer { id: sunsetRetry; interval: 5000; onTriggered: if (root._sunsetRuns) root._startSunset() }
    Process {
        id: sunset
        // It ended while wanted: switched off and on again quickly, or another
        // hyprsunset holds the screen (that one is told the temperature then).
        onExited: code => {
            if (!root._sunsetRuns) return
            if (code === 0) root._startSunset()
            else sunsetRetry.restart()
        }
    }
}

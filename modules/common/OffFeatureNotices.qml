import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * OffFeatureNotices — keybinds for a feature that is switched off.
 *
 * An off feature isn't loaded, so its IPC target doesn't exist and its
 * keybind did nothing. While a feature is off, a stand-in target with the
 * same functions answers instead: a notification says it's off, with
 * "Turn on" (turns it on, then does what the keybind asked) and "Settings"
 * (opens Settings on its switch). When the feature is on, the stand-in is
 * disabled and the feature's own target answers.
 */
Scope {
    id: root

    // Turned on by "Turn on": which call to repeat once the feature has loaded.
    property var _replay: null

    function _module(id) { return PanelGate.module(id) }

    function notice(id, call) {
        if (notifier.running) return
        const m = root._module(id)
        if (!m) return
        const why = PanelGate.reason(id)
        root._pending = { id: id, call: call }
        notifier.command = why !== ""
            ? ["notify-send", "-a", "AnoShell", "-i", "dialog-information", "-A", "settings=Settings",
               `${m.name} is off`, `${m.name} isn't available: ${why}.`]
            : ["notify-send", "-a", "AnoShell", "-i", "dialog-information",
               "-A", "on=Turn on", "-A", "settings=Settings",
               `${m.name} is off`, `Turn it on here or in Settings.`]
        notifier.running = true
    }
    property var _pending: null

    function turnOn(id) {
        const m = root._module(id)
        if (m.key) Config.setNestedValue(m.key, true)
        const off = Config.options?.disabledPanels ?? []
        if (off.includes(id)) Config.setNestedValue("disabledPanels", off.filter(x => x !== id))
    }

    function openSettings(id) {
        const m = root._module(id)
        GlobalStates.settingsOpen = true
        GlobalStates.settingsReveal = m?.key ?? "disabledPanels"
    }

    Process {
        id: notifier
        stdout: StdioCollector {
            onStreamFinished: {
                const p = root._pending
                const choice = text.trim()
                if (!p) return
                if (choice === "on") { root.turnOn(p.id); root._replay = p.call; replayTimer.restart() }
                else if (choice === "settings") root.openSettings(p.id)
            }
        }
    }

    // The feature loads asynchronously after it's turned on; then repeat the keybind's call.
    Timer {
        id: replayTimer
        interval: 1500
        onTriggered: if (root._replay) { replayer.command = ["qs", "-c", "ano", "ipc", "call"].concat(root._replay); replayer.running = true; root._replay = null }
    }
    Process { id: replayer }

    // Stand-ins: the same target and functions as the feature's own handler.
    IpcHandler {
        target: "reader"
        enabled: !PanelGate.enabled("anoReader")
        function toggle(kind: string): void { root.notice("anoReader", ["reader", "open", kind]) }
        function open(kind: string): void { root.notice("anoReader", ["reader", "open", kind]) }
        function close(kind: string): void {}
        function minimize(kind: string): void {}
    }
    IpcHandler {
        target: "hud"
        enabled: !PanelGate.enabled("anoHUD")
        function toggle(): void { root.notice("anoHUD", ["hud", "toggle"]) }
    }
    IpcHandler {
        target: "dock"
        enabled: !PanelGate.enabled("anoDock")
        function toggle(): void { root.notice("anoDock", ["dock", "toggle"]) }
    }
    IpcHandler {
        target: "focusTime"
        enabled: !PanelGate.enabled("anoFocusTime")
        function toggle(): void { root.notice("anoFocusTime", ["focusTime", "toggle"]) }
    }
    IpcHandler {
        target: "displayManager"
        enabled: !PanelGate.enabled("anoDisplayManager")
        function toggle(): void { root.notice("anoDisplayManager", ["displayManager", "toggle"]) }
    }
}

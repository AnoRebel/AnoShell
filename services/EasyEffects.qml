pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import "root:services/easyEffects.js" as EasyEffectsLib

/**
 * EasyEffects through its own command line: global bypass (`-b`,
 * `--bypass-toggle`), output and input presets (`-p`, `-s`, `-l`), audio
 * sharing and microphone monitoring (`--audio-sharing`,
 * `--microphone-monitoring`), reset (`-r`) and opening its window.
 *
 * Read when the right sidebar or Settings opens it (audio.easyEffects.enable),
 * never polled. The CLI is only called while EasyEffects' server socket
 * exists, so the shell never starts EasyEffects (except "Open EasyEffects");
 * it never kills it or edits its files.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.audio?.easyEffects?.enable ?? false
    property bool available: false      // EasyEffects is running
    property bool bypassed: false
    property var presets: []            // output preset names
    property var inputPresets: []
    property string currentPreset: ""   // the last loaded output preset
    property string currentInputPreset: ""
    property var audioSharing: null     // true / false; null when this EasyEffects has no such option
    property var micMonitoring: null

    function refresh() { if (root.enabled && !reader.running) reader.running = true }
    function _act(args) {
        if (!root.available) return
        actor.exec(["easyeffects"].concat(args))
        confirm.restart()
    }
    function toggleBypass() { root.setBypass(!root.bypassed) }
    function setBypass(on) {
        root.bypassed = !!on      // shown at once; the read confirms
        root._act(["-b", on ? "1" : "2"])
    }
    function loadPreset(name) {
        if (!root.presets.includes(name)) return
        root.currentPreset = name
        root._act(["-l", name])
    }
    function loadInputPreset(name) {
        if (!root.inputPresets.includes(name)) return
        root.currentInputPreset = name
        root._act(["-l", name])
    }
    function setAudioSharing(on) {
        if (root.audioSharing === null) return
        root.audioSharing = !!on
        root._act(["--audio-sharing", on ? "1" : "2"])
    }
    function setMicMonitoring(on) {
        if (root.micMonitoring === null) return
        root.micMonitoring = !!on
        root._act(["--microphone-monitoring", on ? "1" : "2"])
    }
    // EasyEffects' own reset: every setting back to its defaults (Settings asks first).
    function reset() { root._act(["-r"]) }
    // Starts EasyEffects when it isn't running.
    function openWindow() { Quickshell.execDetached(["easyeffects"]); confirm.restart() }

    Process {
        id: reader
        // Fixed script: nothing from outside is spliced in.
        command: ["sh", "-c", "[ -S \"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/EasyEffectsServer\" ] || { echo off; exit 0; }; "
            + "for a in '-b 3' -p -s '--audio-sharing 3' '--microphone-monitoring 3'; do easyeffects $a 2>/dev/null; echo '---'; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const r = EasyEffectsLib.parse(this.text)
                root.available = r.available
                if (!r.available) return
                root.bypassed = r.bypassed
                root.presets = r.outputPresets
                root.inputPresets = r.inputPresets
                root.currentPreset = r.output
                root.currentInputPreset = r.input
                root.audioSharing = r.audioSharing
                root.micMonitoring = r.micMonitoring
            }
        }
    }
    Process { id: actor }
    // A start (Open EasyEffects) takes a moment before its socket is there.
    Timer { id: confirm; interval: 600; onTriggered: root.refresh() }

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() { if (GlobalStates.sidebarRightOpen) root.refresh() }
    }
    onEnabledChanged: refresh()

    IpcHandler {
        target: "easyEffects"
        function toggleBypass(): void { root.toggleBypass() }
        function loadPreset(name: string): void { root.loadPreset(name) }
        function refresh(): void { root.refresh() }
        function status(): string {
            return JSON.stringify({ enabled: root.enabled, running: root.available, bypassed: root.bypassed,
                preset: root.currentPreset, presets: root.presets.length, inputPreset: root.currentInputPreset,
                inputPresets: root.inputPresets.length, audioSharing: root.audioSharing, micMonitoring: root.micMonitoring })
        }
    }
}

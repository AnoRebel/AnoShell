pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire

/**
 * Audio service wrapping PipeWire default sink/source.
 * Provides volume control, mute toggles, device listing, and volume protection.
 */
Singleton {
    id: root

    // State
    property bool ready: Pipewire.defaultAudioSink?.ready ?? false
    property PwNode sink: Pipewire.defaultAudioSink
    property PwNode source: Pipewire.defaultAudioSource
    readonly property real hardMaxValue: 2.00
    property real value: sink?.audio.volume ?? 0

    // Device lists
    function correctType(node, isSink) {
        return (node.isSink === isSink) && node.audio
    }
    function appNodes(isSink) {
        return Pipewire.nodes.values.filter(node => root.correctType(node, isSink) && node.isStream)
    }
    function devices(isSink) {
        return Pipewire.nodes.values.filter(node => root.correctType(node, isSink) && !node.isStream)
    }
    readonly property list<var> outputAppNodes: root.appNodes(true)
    readonly property list<var> inputAppNodes: root.appNodes(false)
    readonly property list<var> outputDevices: root.devices(true)
    readonly property list<var> inputDevices: root.devices(false)

    // Friendly names. Null-guarded — nodes can transiently be null
    // during reconnection.
    function friendlyDeviceName(node) {
        if (!node) return "Unknown"
        return node.nickname || node.description || "Unknown"
    }
    function appNodeDisplayName(node) {
        if (!node) return ""
        return (node.properties && node.properties["application.name"]) || node.description || node.name || ""
    }

    // Signals
    signal sinkProtectionTriggered(string reason)

    // Controls
    function toggleMute() {
        if (sink) sink.audio.muted = !sink.audio.muted
    }

    function toggleMicMute() {
        if (source) source.audio.muted = !source.audio.muted
    }

    function incrementVolume() {
        if (!sink) return
        const step = value < 0.1 ? 0.01 : 0.02
        sink.audio.volume = Math.min(1, sink.audio.volume + step)
    }

    function decrementVolume() {
        if (!sink) return
        const step = value < 0.1 ? 0.01 : 0.02
        sink.audio.volume = Math.max(0, sink.audio.volume - step)
    }

    // Every slider and action that sets the output goes through here: a level the
    // user picks may jump as far as it likes (the protection below is for
    // jumps nobody asked for). The highest allowed level still holds.
    function setSinkVolume(v: real): void {
        if (!sink?.audio) return
        const level = Math.max(0, Math.min(1, v))
        volumeGuard.chosen = level
        chosenFades.restart()
        sink.audio.volume = level
    }
    // Long enough for a sound card to report the change back.
    Timer { id: chosenFades; interval: 1000; onTriggered: volumeGuard.chosen = 0 }

    // A level from a slider (the OSD's, the pill's level capsule): "volume"
    // unmutes and sets the output; "brightness" the focused screen's.
    function setLevel(kind, v) {
        if (kind === "volume" && sink?.audio) {
            if (sink.audio.muted) sink.audio.muted = false
            root.setSinkVolume(v)
        } else if (kind === "brightness") {
            Brightness.focusedMonitor()?.setBrightness(v)
        }
    }

    function setDefaultSink(node) {
        Pipewire.preferredDefaultAudioSink = node
    }

    function setDefaultSource(node) {
        Pipewire.preferredDefaultAudioSource = node
    }

    // Track objects
    PwObjectTracker {
        objects: [sink, source]
    }

    // Volume protection
    // A new default speaker (a monitor's HDMI audio coming or going) starts fresh: it
    // reports 0 until bound, and its real level then looked like a jump from the old
    // speaker's, which this "blocked" by setting the volume to 0.
    onSinkChanged: volumeGuard.lastReady = false
    Connections {
        id: volumeGuard
        target: sink?.audio ?? null
        property bool lastReady: false
        property real lastVolume: 0
        property real chosen: 0 // the level just picked by hand (setSinkVolume)
        function onVolumeChanged() {
            if (!Config.options.audio.protection.enable) return
            const newVolume = sink.audio.volume
            if (!sink.ready || isNaN(newVolume) || newVolume === undefined || newVolume === null) {
                lastReady = false
                lastVolume = 0
                return
            }
            if (!lastReady) {
                lastVolume = newVolume
                lastReady = true
                return
            }
            const maxAllowedIncrease = Config.options.audio.protection.maxAllowedIncrease / 100
            const maxAllowed = Config.options.audio.protection.maxAllowed / 100
            if (newVolume - lastVolume > maxAllowedIncrease && newVolume > volumeGuard.chosen + 0.01) {
                sink.audio.volume = lastVolume
                root.sinkProtectionTriggered("Sudden volume jump blocked")
            } else if (newVolume > maxAllowed || newVolume > root.hardMaxValue) {
                root.sinkProtectionTriggered("Exceeded max allowed volume")
                sink.audio.volume = Math.min(lastVolume, maxAllowed)
            }
            lastVolume = sink.audio.volume
        }
    }

    // A freedesktop sound-theme sound (sounds.theme), through Sounds (pw-play).
    function playSystemSound(soundName) { Sounds.named(soundName) }

    // IPC
    IpcHandler {
        target: "audio"
        function toggleMute(): void { root.toggleMute() }
        function toggleMicMute(): void { root.toggleMicMute() }
        function increment(): void { root.incrementVolume() }
        function decrement(): void { root.decrementVolume() }
    }

    GlobalShortcut {
        name: "volumeUp"
        description: "Increase volume"
        onPressed: root.incrementVolume()
    }
    GlobalShortcut {
        name: "volumeDown"
        description: "Decrease volume"
        onPressed: root.decrementVolume()
    }
    GlobalShortcut {
        name: "volumeMute"
        description: "Toggle mute"
        onPressed: root.toggleMute()
    }
}

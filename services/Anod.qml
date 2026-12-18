pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.modules.common

// Anod — the shell's client for the anod daemon ($XDG_RUNTIME_DIR/ano/anod.sock,
// NDJSON, see anod/internal/ipc). The shell never depends on it: without anod
// `available` is false and daemon features show as unavailable. There is no
// polling: the socket directory is watched (inotify) and a connect is tried
// at startup and whenever anod creates or removes its socket.
//
// It also reports shell-owned events (lock, theme mode, Wi-Fi, battery, …) to
// anod, which runs the user's hooks (`hooks.*` in config.json).
Singleton {
    id: root

    readonly property int apiVersion: 1
    readonly property string socketPath: `${Quickshell.env("XDG_RUNTIME_DIR")}/ano/anod.sock`
    property bool available: false
    property string version: ""
    property string error: ""     // last version/protocol problem ("" when fine)
    signal event(string name, var data)

    // call(method, params, cb(result, error), timeoutMs = 15000) — false when
    // anod is unavailable. A reply that doesn't come in time calls back with
    // { code: "timeout" } (a late reply is then dropped); 0 waits forever.
    function call(method, params, cb, timeoutMs) {
        if (!root.available) { if (cb) cb(null, { code: "unavailable", message: "anod is not running" }); return false }
        root._send(method, params, cb, timeoutMs ?? root._slowMethods[method] ?? 15000)
        return true
    }
    // anod's slow handlers (HandleSlow): image work, scans and archives.
    // Backups of a wallpaper folder can take minutes, so they wait for good.
    readonly property var _slowMethods: ({
        "backup.create": 0, "backup.restore": 0, "updates.apply": 0, "updates.check": 180000,
        "wallpaper.set": 120000, "wallpaper.colors": 120000, "wallpaper.focus": 120000,
        "theme.generate": 60000, "theme.save": 60000, "theme.apply": 120000,
        "palette.get": 120000, "palette.scan": 120000, "scan": 120000, "scanned": 120000, "theme.print": 60000,
        "reader.open": 60000, "cursor.themes": 60000, "keybinds.active": 30000,
        "atelier.refresh": 120000, "atelier.prepare": 180000, "atelier.commit": 60000, "atelier.riceApply": 180000, "atelier.riceUndo": 180000, "atelier.riceExport": 60000, "atelier.wallhaven": 30000, "atelier.wallhavenInstall": 150000
    })
    // Fire-and-forget shell event (dropped while anod is unavailable).
    function emit(name, data) { root.call("event.emit", { event: name, data: data ?? {} }) }

    // A package the Atelier installed (an <id>~<n> folder of pieces, plugins
    // or lockscreens) was compile-checked: anod drops the version it kept
    // since the update (confirm) or, when this one fails, brings that one
    // back (rollback) and the shell says so. A report about a folder that is
    // not the installed update is a no-op there. Reports made before anod
    // connects wait for it.
    property var _loadReports: []
    function reportLoad(type, id, dir, name, error) {
        if (!/~\d+$/.test(dir)) return
        if (!root.available) {
            root._loadReports = root._loadReports.filter(r => r.path !== dir).concat([{ type, id, path: dir, name, error }])
            return
        }
        if (!error) { root.call("atelier.confirm", { type, id, path: dir }); return }
        root.call("atelier.rollback", { type, id, path: dir }, r => {
            if (!r) return // nothing kept to go back to
            // Notification bodies may be read as markup: the error is escaped.
            const plain = s => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
            Quickshell.execDetached(["notify-send", "-a", "AnoShell", "-i", "history", "--",
                `${name || id}: back to version ${r.version || "before"}`,
                plain(`The update didn't load, so the previous version is back. ${String(error).slice(0, 300)}`)])
        })
    }

    property int _nextId: 0
    property var _pending: ({})
    property bool _versionBlocked: false
    property bool _versionNotified: false
    property int _retries: 0
    property bool _startedSent: false

    property var _deadlines: ({}) // id → ms since epoch
    function _send(method, params, cb, timeoutMs) {
        const id = ++root._nextId
        if (cb) root._pending[id] = cb
        if (cb && timeoutMs > 0) { root._deadlines[id] = Date.now() + timeoutMs; deadlineTimer.start() }
        sock.write(JSON.stringify({ v: root.apiVersion, id, method, params: params ?? {} }) + "\n")
        sock.flush()
    }

    function _onLine(line) {
        let msg
        try { msg = JSON.parse(line) } catch (e) { console.warn(`[anod] bad line: ${line}`); return }
        if (msg.event) { root.event(msg.event, msg.data ?? {}); return }
        const cb = root._pending[msg.id]
        delete root._pending[msg.id]
        delete root._deadlines[msg.id]
        if (cb) cb(msg.result ?? null, msg.error ?? null)
    }

    function _handshake() {
        // Subscribing doubles as the version check.
        root._send("subscribe", {}, (res, err) => {
            if (err?.code === "version_mismatch") {
                root._versionBlocked = true // until anod restarts (socket directory changes)
                root.error = err.message
                sock.connected = false
                if (!root._versionNotified) {
                    root._versionNotified = true
                    Quickshell.execDetached(["notify-send", "-a", "ano", "anod version mismatch", err.message])
                }
                return
            }
            if (err) { root.error = err.message; return }
            root.error = ""
            root.available = true
            const reports = root._loadReports
            root._loadReports = []
            for (const r of reports) root.reportLoad(r.type, r.id, r.path, r.name, r.error)
            root._send("version", {}, r => { root.version = r?.version ?? "" })
            if (!root._startedSent) { root._startedSent = true; root.emit("started", {}) }
        })
    }

    Timer {
        id: deadlineTimer
        interval: 1000
        repeat: true
        onTriggered: {
            const now = Date.now()
            let left = 0
            for (const id in root._deadlines) {
                if (root._deadlines[id] > now) { left++; continue }
                const cb = root._pending[id]
                delete root._pending[id]
                delete root._deadlines[id]
                if (cb) cb(null, { code: "timeout", message: "anod didn't answer in time" })
            }
            if (!left) stop()
        }
    }

    Socket {
        id: sock
        path: root.socketPath
        parser: SplitParser { onRead: line => root._onLine(line) }
        onConnectedChanged: {
            if (connected) { root._handshake(); return }
            root.available = false
            root.version = ""
            const pending = root._pending
            root._pending = {}
            root._deadlines = {}
            for (const id in pending) pending[id](null, { code: "unavailable", message: "anod disconnected" })
        }
    }
    // Connect attempts: a few quick tries (the socket file appears just before
    // anod listens), then wait for the next change in the socket directory.
    function _tryConnect(retries) {
        if (sock.connected || root._versionBlocked) return
        root._retries = retries
        sock.connected = true
        retryTimer.restart()
    }
    Timer {
        id: retryTimer
        interval: 600
        onTriggered: {
            if (sock.connected || root._versionBlocked || root._retries <= 0) return
            root._retries--
            sock.connected = true
            retryTimer.restart()
        }
    }
    // FolderListModel doesn't list sockets, but it reloads on every change in the
    // directory, which is exactly the "anod (re)started or stopped" signal.
    readonly property string _socketDir: root.socketPath.substring(0, root.socketPath.lastIndexOf("/"))
    FolderListModel {
        id: dirWatch
        showDirs: false
        nameFilters: ["anod.sock"]
        readonly property real createdAt: Date.now()
        // Loads during startup get single attempts (no retry burst).
        // Later loads mean the directory changed: anod (re)started or stopped.
        onStatusChanged: {
            if (status !== FolderListModel.Ready) return
            const startup = Date.now() - createdAt <= 2000
            if (!startup) root._versionBlocked = false // anod restarted, maybe upgraded: check again
            root._tryConnect(startup ? 0 : 3)
        }
    }
    // anod creates the same 0700 directory; making it here lets the watch start
    // before anod has ever run.
    Process {
        running: true
        command: ["mkdir", "-p", "-m", "700", root._socketDir]
        onExited: dirWatch.folder = "file://" + root._socketDir
    }

    IpcHandler {
        target: "anod"
        function status(): string {
            return JSON.stringify({ available: root.available, version: root.version, error: root.error, socket: root.socketPath })
        }
    }

    // ── Shell events → anod hooks ───────────────────────────────────────────
    // State-type events (Wi-Fi, Bluetooth, battery, …) only fire for real
    // changes: sources settle for a few seconds after startup (nmcli, BlueZ and
    // UPower fill in asynchronously), then the current values become the
    // baseline and an event fires only when a value differs from the last one.
    property bool _armed: false
    property var _last: ({})
    Timer {
        interval: 4000
        running: root.available && !root._armed
        onTriggered: {
            root._last = { themeMode: root._mode(), lock: GlobalStates.screenLocked, wifi: root._wifi(),
                bluetooth: root._bluetooth(), battery: root._batteryKey(), profile: root._profile() }
            root._armed = true
        }
    }
    function _report(key, value, event, data) {
        if (!root._armed || root._last[key] === value) return
        root._last[key] = value
        root.emit(event, data)
    }

    function _mode() { return Appearance.m3colors.darkmode ? "dark" : "light" }
    function _wifi() { return Network.wifiEnabled ? "on" : "off" }
    function _bluetooth() { return BluetoothStatus.enabled ? "on" : "off" }
    function _profile() {
        const p = PowerProfiles.profile
        return p === PowerProfile.PowerSaver ? "power-saver" : p === PowerProfile.Performance ? "performance" : "balanced"
    }

    Connections {
        target: Appearance.m3colors
        function onDarkmodeChanged() { root._report("themeMode", root._mode(), "theme_mode_changed", { themeMode: root._mode() }) }
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            const locked = GlobalStates.screenLocked
            root._report("lock", locked, locked ? "session_locked" : "session_unlocked", {})
        }
    }
    Connections {
        target: Network
        function onWifiEnabledChanged() { root._report("wifi", root._wifi(), "wifi_changed", { wifi: root._wifi() }) }
    }
    Connections {
        target: BluetoothStatus
        function onEnabledChanged() { root._report("bluetooth", root._bluetooth(), "bluetooth_changed", { bluetooth: root._bluetooth() }) }
    }
    Connections {
        target: PowerProfiles
        function onProfileChanged() { root._report("profile", root._profile(), "power_profile_changed", { powerProfile: root._profile() }) }
    }

    // Wallpaper changes are announced by anod itself (it applies them). One
    // it applied on its own (rotation) becomes the shell's current wallpaper.
    Connections {
        target: root
        function onEvent(name, data) {
            if (name !== "wallpaper_changed" || !data?.wallpaper) return
            if ((Config.options?.background?.wallpaperPath ?? "") !== data.wallpaper)
                Config.setNestedValue("background.wallpaperPath", data.wallpaper)
        }
    }

    // Battery: fires on charge-state changes and when crossing hooks.batteryThreshold.
    readonly property string batteryState: !Battery.available ? ""
        : Battery.chargeState === UPowerDeviceState.Charging ? "charging"
        : Battery.chargeState === UPowerDeviceState.FullyCharged ? "full"
        : Battery.chargeState === UPowerDeviceState.PendingCharge ? "plugged" // on AC, not charging
        : "discharging"
    readonly property bool batteryLow: Battery.available
        && Math.round(Battery.percentage * 100) <= (Config.options?.hooks?.batteryThreshold ?? 20)
    function _batteryKey() { return `${root.batteryState}/${root.batteryLow}` }
    function _emitBattery() {
        if (!Battery.available) return
        root._report("battery", root._batteryKey(), "battery_changed", { batteryPercent: Math.round(Battery.percentage * 100),
            batteryState: root.batteryState, batteryLow: root.batteryLow ? "true" : "false" })
    }
    onBatteryStateChanged: root._emitBattery()
    onBatteryLowChanged: root._emitBattery()
}

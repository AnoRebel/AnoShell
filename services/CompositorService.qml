pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import "compositor"

// CompositorService — the one compositor API the UI uses (see
// compositor/BackendContract.md). It picks a backend at startup
// (compositor.backend, else the session environment) and forwards to it.
// Hyprland/niri specifics live only in services/compositor/ and NiriService.
Singleton {
    id: root

    // Backend selection ─────────────────────────────────────────────────────
    readonly property string hyprlandSignature: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property string niriSocket: Quickshell.env("NIRI_SOCKET")
    // The other backends (BackendContract.md).
    readonly property string swaySocket: Quickshell.env("SWAYSOCK")
    readonly property string mangoSocket: Quickshell.env("MANGO_INSTANCE_SIGNATURE")
    readonly property string labwcPid: Quickshell.env("LABWC_PID")
    readonly property string umbrielSocket: Quickshell.env("UMBRIEL_SOCKET")

    property QtObject backend: null
    readonly property string backendName: backend?.name ?? "generic"
    readonly property bool experimental: backend?.experimental ?? true
    readonly property var supports: backend?.supports ?? ({})

    // Legacy flags (pre-contract consumers; prefer backendName/supports).
    readonly property bool isHyprland: backendName === "hyprland"
    readonly property bool isNiri: backendName === "niri"
    readonly property string compositor: backendName

    // State (forwarded) ─────────────────────────────────────────────────────
    readonly property int activeWorkspaceIndex: backend?.activeWorkspaceNumber ?? 0
    // The workspace focused before this one (Super+Backspace goes back to it).
    property var _prevWorkspace: null
    property var _curWorkspace: null
    onActiveWorkspaceIndexChanged: {
        const now = activeWorkspaceIndex > 0 ? { number: activeWorkspaceIndex, output: root.focusedMonitorName } : null
        if (!now) return
        if (_curWorkspace && (_curWorkspace.number !== now.number || _curWorkspace.output !== now.output)) _prevWorkspace = _curWorkspace
        _curWorkspace = now
    }
    function focusPreviousWorkspace() {
        const p = root._prevWorkspace
        return p ? root.focusWorkspace(p.number, p.output) : false
    }
    readonly property string activeWorkspaceName: backend?.activeWorkspaceName ?? ""
    readonly property string focusedMonitorName: backend?.focusedOutput ?? ""
    readonly property var workspaces: backend?.workspaces ?? []
    // Workspaces to show for one output: niri numbers them per output,
    // Hyprland globally (every output shows the same numbers).
    function workspacesFor(outputName) {
        return root.supports.perOutputWorkspaces ? root.workspaces.filter(w => w.output === outputName) : root.workspaces
    }
    // The workspace number visible on an output (falls back to the focused one).
    function activeWorkspaceOn(outputName) {
        const ws = root.workspacesFor(outputName).find(w => w.active && (!outputName || w.output === outputName))
        return ws?.number ?? root.activeWorkspaceIndex
    }
    readonly property string keyboardLayout: backend?.keyboardLayout ?? ""
    readonly property var keyboardLayouts: backend?.keyboardLayouts ?? []

    // Outputs currently showing a fullscreen window (bar/frame hide there).
    readonly property var fullscreenScreens: backend?.fullscreenOutputs ?? ({})
    readonly property int fullscreenRevision: backend?.revision ?? 0
    // Outputs whose wallpaper is hidden (a maximised or fullscreen window).
    readonly property var coveredScreens: backend?.coveredOutputs ?? ({})
    function isCovered(screenName) { void root.fullscreenRevision; return !!root.coveredScreens[screenName] }
    function hasFullscreenOnScreen(screenName): bool {
        return !!root.fullscreenScreens[screenName]
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Windows (leased: backends only track them while someone needs them)
    // ═══════════════════════════════════════════════════════════════════════
    // Each window: { key, id, title, appId, workspace, output, x, y, width,
    // height, focused, floating, fullscreen, toplevel } — toplevel is the
    // foreign-toplevel handle when matched (used for focus/close/screencopy).
    // Backends that can't name the toplevel themselves (sway, mango) get it
    // matched here from foreign-toplevel: same app id and title, else the only
    // unclaimed toplevel of that app. Without it the overview, Alt+Tab and
    // the dock's previews couldn't show, focus or capture those windows.
    readonly property var windows: {
        const ws = backend?.windows ?? []
        if (!ws.some(w => !w.toplevel)) return ws
        const tls = Array.from(ToplevelManager.toplevels?.values ?? [])
        const used = new Set(ws.filter(w => w.toplevel).map(w => w.toplevel))
        const take = t => { used.add(t); return t }
        const pass = ws.map(w => {
            if (w.toplevel) return w
            const t = tls.find(t => !used.has(t) && t.appId === w.appId && t.title === w.title)
            return t ? Object.assign({}, w, { toplevel: take(t) }) : w
        })
        return pass.map(w => {
            if (w.toplevel) return w
            const free = tls.filter(t => !used.has(t) && t.appId === w.appId)
            return free.length === 1 ? Object.assign({}, w, { toplevel: take(free[0]) }) : w
        })
    }
    // Counted per name: several instances (e.g. one per screen) may share a name.
    property var _windowLeases: ({})
    function _leaseTotal() { return Object.values(root._windowLeases).reduce((a, b) => a + b, 0) }
    function acquireWindows(name: string): void {
        root._windowLeases[name] = (root._windowLeases[name] ?? 0) + 1
        if (root.backend) root.backend.windowLeases = root._leaseTotal()
    }
    function releaseWindows(name: string): void {
        if (!root._windowLeases[name]) return
        if (--root._windowLeases[name] <= 0) delete root._windowLeases[name]
        if (root.backend) root.backend.windowLeases = root._leaseTotal()
    }
    // Windows on the workspace currently visible on an output.
    function windowsOnOutput(outputName) {
        const ws = root.activeWorkspaceOn(outputName)
        // workspace 0: the backend can't say (generic, labwc): keep it, by output where known.
        return root.windows.filter(w => (w.workspace === ws || w.workspace === 0)
            && (!root.supports.perOutputWorkspaces || !w.output || w.output === outputName))
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Backend selection
    // ═══════════════════════════════════════════════════════════════════════
    Component { id: hyprlandBackend; HyprlandBackend {} }
    Component { id: niriBackend; NiriBackend {} }
    Component { id: swayBackend; SwayBackend {} }
    Component { id: mangoBackend; MangoBackend {} }
    Component { id: labwcBackend; LabwcBackend {} }
    Component { id: umbrielBackend; UmbrielBackend {} }
    Component { id: genericBackend; GenericBackend {} }

    function _pickBackend(): string {
        const forced = (Config.options?.compositor?.backend ?? "auto").trim()
        if (forced && forced !== "auto") return forced
        const desktop = (Quickshell.env("XDG_CURRENT_DESKTOP") ?? "").toLowerCase().split(":")
        // Before Hyprland: umbriel nested in Hyprland passes its children
        // HYPRLAND_INSTANCE_SIGNATURE, but sets XDG_CURRENT_DESKTOP itself.
        if (root.umbrielSocket && desktop.includes("umbriel")) return "umbriel"
        if (root.hyprlandSignature) return "hyprland"
        if (root.niriSocket) return "niri"
        // The desktop name first: sway exports SWAYSOCK (and labwc LABWC_PID)
        // into the systemd/D-Bus activation environment, so either can be
        // inherited by a later session of another compositor.
        for (const d of ["sway", "mango", "labwc"]) if (desktop.includes(d)) return d
        if (root.umbrielSocket) return "umbriel"
        if (root.mangoSocket) return "mango"
        if (root.labwcPid) return "labwc"
        if (root.swaySocket) return "sway"
        return "generic"
    }

    // Re-pick once the user config is loaded (compositor.backend may force one).
    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready && root._pickBackend() !== root.backend?.name) root.detectCompositor()
        }
    }

    Component.onCompleted: detectCompositor()

    function detectCompositor() {
        const name = root._pickBackend()
        const comp = { "hyprland": hyprlandBackend, "niri": niriBackend, "sway": swayBackend,
            "mango": mangoBackend, "labwc": labwcBackend, "umbriel": umbrielBackend }[name] ?? genericBackend
        root.backend?.destroy()
        root.backend = comp.createObject(root, { windowLeases: root._leaseTotal() })
        if (!root.backend) {
            console.error(`CompositorService: failed to create the ${name} backend: ${comp.errorString()}`)
            return
        }
        console.info(`CompositorService: ${root.backend.name} backend${root.backend.experimental ? " (experimental)" : ""}`)
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Actions (forwarded; unsupported ones return false)
    // ═══════════════════════════════════════════════════════════════════════
    // outputName (optional): the output whose workspace number is meant — matters
    // where numbers are per output (niri); defaults to the focused output.
    function focusWorkspace(number, outputName) { return root.backend?.focusWorkspace(number, outputName) ?? false }
    function focusWorkspaceRelative(delta, outputName) {
        if (outputName && root.supports.perOutputWorkspaces) {
            const nums = root.workspacesFor(outputName).map(w => w.number).sort((a, b) => a - b)
            const i = nums.indexOf(root.activeWorkspaceOn(outputName))
            const target = nums[Math.max(0, Math.min(nums.length - 1, i + (delta < 0 ? -1 : 1)))]
            return target ? root.focusWorkspace(target, outputName) : false
        }
        return root.backend?.focusWorkspaceRelative(delta) ?? false
    }
    function exit() { return root.backend?.exit() ?? false }
    // Lock-key state where the compositor knows it (cb({ capsLock, numLock }));
    // false: ask the keyboard LEDs instead (LockKeys).
    function lockKeys(cb) { return root.backend?.lockKeys?.(cb) ?? false }
    function powerOffMonitors() { return root.backend?.powerOffMonitors() ?? false }
    function powerOnMonitors() { return root.backend?.powerOnMonitors() ?? false }
    // Runtime only: the outer gap (windows ↔ screen edge); connected mode sets 0.
    function setOuterGaps(px) { return root.backend?.setOuterGaps(px) ?? false }
    // Blur behind shell surfaces. Preferred: the surface sets
    //   BackgroundEffect.blurRegion: CompositorService.supports.blurProtocol ? Region { item: body; radius: r } : null
    // (ext-background-effect-v1: blur follows the drawn shape, no halo).
    // requestBlur() covers the rest: a no-op when the protocol is there (the
    // surface's region does it), otherwise the compositor's layer-rule fallback.
    function requestBlur(namespaceRegex, enabled, ignoreAlpha) {
        if (root.supports.blurProtocol) return true
        return root.backend?.setLayerBlur(namespaceRegex, enabled, ignoreAlpha) ?? false
    }
    // Layer-rule blur, for callers that specifically need the rule.
    function setLayerBlur(namespaceRegex, enabled, ignoreAlpha) { return root.backend?.setLayerBlur(namespaceRegex, enabled, ignoreAlpha) ?? false }
    readonly property var outputs: backend?.outputs ?? []
    function applyOutputs(configs) { return root.backend?.applyOutputs(configs) ?? false }
    function setScreenShader(path) { return root.backend?.setScreenShader(path) ?? false }
    function setCursorZoom(factor) { return root.backend?.setCursorZoom(factor) ?? false }
    function switchKeyboardLayout(delta) { return root.backend?.switchKeyboardLayout(delta) ?? false }
    // Space other clients reserve on an output's edges ([left, top, right,
    // bottom]), or null where the backend can't tell (all but Hyprland and sway).
    function reservedOf(outputName) { return root.backend && root.backend.reservedOf ? root.backend.reservedOf(outputName) : null }
    // The pointer in layout coordinates: cb({x, y} | null). False where the
    // backend can't tell (supports.cursorPos; cb is not called).
    function cursorPos(cb) { return root.backend && root.backend.cursorPos ? root.backend.cursorPos(cb) : false }
    // The focused window in layout coordinates: cb({x, y, width, height} | null).
    // False where the backend can't tell (cb is not called).
    function focusedWindowGeometry(cb) { return root.backend && root.backend.focusedWindowGeometry ? root.backend.focusedWindowGeometry(cb) : false }
    // A screen capture opened or closed (owner "monitor", "window", or a
    // region); Hyprland only.
    signal screencast(bool open, string owner, string name)
    // Infinite desktop (supports.infiniteDesktop; services/InfiniteDesktop.qml):
    // cb({ workspace, output, view, others, windows: [{ id, x, y, width, height,
    // floating, focused, appId }] } | null) for the focused output's workspace;
    // float at, place at and tile back, all in layout coordinates.
    function canvasState(cb) { return root.backend?.canvasState ? root.backend.canvasState(cb) : false }
    function floatWindows(rects) { return root.backend?.floatWindows ? root.backend.floatWindows(rects) : false }
    function placeWindows(list) { return root.backend?.placeWindows ? root.backend.placeWindows(list) : false }
    function tileWindows(ids) { return root.backend?.tileWindows ? root.backend.tileWindows(ids) : false }
    signal windowOpened(var id, string workspace)
    Connections {
        target: root.backend
        ignoreUnknownSignals: true
        function onScreencast(open, owner, name) { root.screencast(open, owner, name) }
        function onWindowOpened(id, workspace) { root.windowOpened(id, workspace) }
    }
    Timer { id: ipcLeaseTimer; interval: 10000; onTriggered: root.releaseWindows("ipc") }

    // Read-only snapshot for scripts, tests and `anos doctor`.
    IpcHandler {
        target: "compositor"
        function status(): string {
            return JSON.stringify({
                backend: root.backendName, experimental: root.experimental, supports: root.supports,
                focusedOutput: root.focusedMonitorName, activeWorkspace: root.activeWorkspaceIndex,
                workspaces: root.workspaces, fullscreen: Object.keys(root.fullscreenScreens),
                keyboardLayout: root.keyboardLayout
            })
        }
        // Window model snapshot. Takes a short "ipc" lease so the backend
        // starts tracking; call twice (first call primes it).
        function windows(): string {
            root.acquireWindows("ipc")
            ipcLeaseTimer.restart()
            return JSON.stringify(root.windows.map(w => ({ id: String(w.id), title: w.title.slice(0, 40), appId: w.appId,
                workspace: w.workspace, output: w.output, focused: w.focused, fullscreen: w.fullscreen,
                geometry: [w.x, w.y, w.width, w.height], toplevel: !!w.toplevel })))
        }
        // Actions through the same contract the UI uses (tests, the `anos` CLI).
        function focusWorkspace(number: int): bool { return root.backend?.focusWorkspace(number, root.focusedMonitorName) ?? false }
        function previousWorkspace(): bool { return root.focusPreviousWorkspace() }
        function focusWindow(id: string): bool {
            const w = root.windows.find(x => String(x.id) === id)
            return w ? root.focusWindow(w) : false
        }
    }

    // Accepts a Toplevel or a window from `windows`. The backend's own focus
    // comes first: Hyprland ignores foreign-toplevel activate unless
    // misc:focus_on_activate is set. The toplevel handle is the fallback.
    function focusWindow(win) {
        if (win?.id !== undefined && root.backend?.focusWindowById(win.id)) return true
        const tl = win?.toplevel ?? (win?.activate ? win : null)
        if (tl && root.backend?.focusToplevel?.(tl)) return true
        if (tl) { tl.activate(); return true }
        return false
    }
    // The backend's id first, as for focus: a toplevel matched by app and
    // title can be a twin of the window meant (two terminals titled "~").
    // A window to workspace `number` (on its own output), staying where you are.
    function moveWindowToWorkspace(win, number) {
        return win?.id !== undefined && (root.supports.moveToWorkspace ?? false) ? (root.backend?.moveWindowToWorkspaceById(win.id, number) ?? false) : false
    }
    function closeWindow(win) {
        if (win?.id !== undefined && root.backend?.closeWindowById(win.id)) return true
        const tl = win?.toplevel ?? (win?.close ? win : null)
        if (tl) { tl.close(); return true }
        return false
    }
}

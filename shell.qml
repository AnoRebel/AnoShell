//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QT_SCALE_FACTOR=1
//@ pragma Env QSG_RENDER_LOOP=basic

import "modules/common"
import "services"
// Loader-only modules (PanelGate sources) whose subfolders hold qs.* modules:
// Quickshell's scanner follows import lines only, so they are imported here.
import "modules/reader"
import "modules/search"
import "modules/onboarding"
import "modules/workspaceDisc"
import "modules/screenshot/editor"

import QtQuick
import Quickshell
import Quickshell.Io

// ═══════════════════════════════════════════════════════════════════════════
// Ano Shell — Entry Point
// 175 QML components. Compositor-agnostic: Hyprland + Niri.
//
// Modules and the panel families that host them are defined in
// modules/common/PanelGate.qml (Config.options.panelFamily picks the family).
// ═══════════════════════════════════════════════════════════════════════════
ShellRoot {
    id: root

    function _log(msg: string): void {
        if (Quickshell.env("QS_DEBUG") === "1") console.log("[Ano] " + msg);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Singleton Force-Init
    // ═══════════════════════════════════════════════════════════════════════
    Component.onCompleted: {
        root._builtGeometry = root._seenGeometry = root._geometryByScreen() // the scale watcher's baseline
        root._log(`Initializing Ano shell on ${CompositorService.compositor}`);
        root._log(`Shell root: ${Directories.shellRoot}`);
        // Touch autonomous singletons so they instantiate even when no UI
        // currently reads them. Each runs purely on side-effects:
        //   PowerProfilePersistence — restores profile on Config.ready
        //   AntiFlashbang           — IPC-controlled shader on Hyprland
        //   MinimizedWindows        — Niri minimize-emulation registry
        //   DefaultApps             — `apps` IPC target used by keybinds
        //   Anod                    — daemon socket + shell events for hooks
        void PowerProfilePersistence;
        void AntiFlashbang;
        void ScreenFilters; // re-applies a kept eye-care filter
        void MinimizedWindows;
        void DefaultApps;
        void Actions;     // `actions` IPC target (macros, the ring's key)
        void Anod;
        void AppColorScheme;
        void StaticThemeLoader; // singletons only exist once referenced; static/fixed themes need it
        void ScreenTime;  // counts focused time (screenTime.enable, focusTime.enable)
        void Screenshot;  // `screenshot` IPC target the Print keybinds call
        void PaletteThemes; // palette cursor/icon themes follow the wallpaper once chosen
        void LockKeys;    // lockKeys shortcut + IPC (the Caps/Num Lock binds call it)
        void Updates;     // updates IPC; checks only with updates.enable
        void EasyEffects; // easyEffects IPC; reads only with audio.easyEffects.enable
        void MusicRecognition; // musicRecognition IPC; records only when asked
        void KdeConnect;  // kdeConnect IPC and pairing prompts; runs only with kdeConnect.enable
        void Scratchpad;  // scratchpad IPC; reads its pins only with scratchpad.enable
        Sounds.greet();   // the login sound, once per session (sounds.login)
        void Chrono;      // clock IPC; alarms ring with the Clock panel closed
        void Undo;        // `undo last` IPC (removals push to it)
        void FocusMode;   // `focus toggle` IPC (bar away + Do Not Disturb)
        void DropTerminal; // `dropTerminal toggle` IPC (Super+Shift+T)
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Config Ready Hook
    // ═══════════════════════════════════════════════════════════════════════
    // Startup settle: give layout one beat after the config is ready (bars
    // measure their groups, the pill its content, the frame its reserves).
    Timer { id: settleTimer; interval: 800; onTriggered: GlobalStates.shellSettled = true }

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready) return;
            root._log("Config ready, initializing services");
            StaticThemeLoader.reapplyTheme(); // static/fixed theme, else Material You
            settleTimer.start();
            Wallpapers.load();
            TerminalLooks.load();
            InfiniteDesktop.load();
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Panel Families — see PanelGate.familyModules
    // ═══════════════════════════════════════════════════════════════════════
    property list<string> families: ["ano", "minimal", "hefty", "clean"]

    // Every shell module, each behind PanelGate.enabled(id). A family is just
    // the set of ids it hosts (PanelGate.familyModules), so a family switch
    // loads/unloads only the modules that differ.
    Instantiator {
        model: PanelGate.modules
        // component: Loader{source} (not LazyLoader.source) so a disabled
        // module's file is never even compiled.
        delegate: LazyLoader {
            required property var modelData
            active: PanelGate.enabled(modelData.id)
            component: Loader { source: Qt.resolvedUrl(modelData.source) }
        }
    }

    // A keybind for a feature that is off: a notice with "Turn on" instead of nothing.
    OffFeatureNotices {}

    // Hello and goodbye (greeter).
    ShellGreeter { id: greeter }

    // Family-switch transition. Hosted here, outside the families, so it
    // survives the very family swap it is animating (inside a family it was
    // destroyed mid-transition and the switch never finished).
    FamilyTransitionOverlay {
        onExitComplete: root.applyPendingFamily()
        onEnterComplete: root.finishFamilyTransition()
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Family Transition
    // ═══════════════════════════════════════════════════════════════════════
    property string _pendingFamily: ""
    property bool _transitionInProgress: false

    function cyclePanelFamily() {
        const currentFamily = Config.options?.panelFamily ?? "ano";
        const currentIndex = families.indexOf(currentFamily);
        const nextIndex = (currentIndex + 1) % families.length;
        const nextFamily = families[nextIndex];
        root.startFamilyTransition(nextFamily);
    }

    function setPanelFamily(family: string) {
        const currentFamily = Config.options?.panelFamily ?? "ano";
        if (families.includes(family) && family !== currentFamily) {
            root.startFamilyTransition(family);
        }
    }

    function startFamilyTransition(targetFamily: string) {
        if (_transitionInProgress) return;
        if (!(Config.options?.familyTransitionAnimation ?? true)) {
            // Instant switch — no animation
            root._applyFamily(targetFamily);
            return;
        }
        _transitionInProgress = true;
        _pendingFamily = targetFamily;
        GlobalStates.familyTransitionActive = true;
    }

    function applyPendingFamily() {
        if (_pendingFamily && families.includes(_pendingFamily)) {
            root._applyFamily(_pendingFamily);
        }
        _pendingFamily = "";
    }

    function _applyFamily(family: string) {
        // Family-specific behaviour (which modules exist, morphing panels) is
        // computed by PanelGate — nothing else is written to the user config.
        Config.setNestedValue("panelFamily", family);
        root._log(`Applied family: ${family}`);
    }

    function finishFamilyTransition() {
        _transitionInProgress = false;
        GlobalStates.familyTransitionActive = false;
    }

    // ═══════════════════════════════════════════════════════════════════════
    // IPC Handlers
    // ═══════════════════════════════════════════════════════════════════════
    IpcHandler {
        target: "panelFamily"
        function cycle(): void { root.cyclePanelFamily() }
        function set(family: string): void { root.setPanelFamily(family) }
    }

    // A screen whose scale or size changes under the running shell keeps its
    // surfaces at the old buffer scale (Qt/Quickshell on a live
    // fractional-scale change): the pill and dock draw small and off-centre
    // until a restart. So reload once the change settles. Screens coming or
    // going are left alone (every module follows Quickshell.screens).
    // A rotation (width and height swapped) doesn't reload: that took the
    // shell away for seconds and could crash it. But a window resized by the
    // turn can keep its old buffer (the pill's contents squashed mid-screen),
    // so the always-shown windows unmap at the first change and map again,
    // with new buffers, once the screen holds still.
    readonly property string _screenGeometry: Quickshell.screens.map(s => `${s.name}=${s.width}x${s.height}@${s.devicePixelRatio}`).sort().join(",")
    property var _seenGeometry: ({})  // name → "WxH@dpr", as of the last change
    property var _builtGeometry: ({}) // the same as the shell was loaded for
    function _geometryByScreen() {
        const out = {}
        for (const s of root._screenGeometry.split(",")) if (s) { const [n, g] = s.split("="); out[n] = g }
        return out
    }
    // "1200x1920@2" and "1920x1200@2" are the same screen turned.
    function _unturned(g) { const [size, dpr] = g.split("@"); return size.split("x").map(Number).sort((a, b) => b - a).join("x") + "@" + dpr }
    // When the last such reload ran, in a runtime file (a hard reload keeps no
    // QML state): a screen whose size keeps flipping reloads at most once
    // every 10 s.
    FileView {
        id: scaleReloadStamp
        path: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/anoshell-scale-reload`
        blockLoading: true
        printErrors: false
    }
    on_ScreenGeometryChanged: {
        const now = root._geometryByScreen(), built = {}
        const resized = Object.keys(now).some(n => root._seenGeometry[n] && root._seenGeometry[n] !== now[n])
        for (const n in now) built[n] = root._builtGeometry[n] ?? now[n] // new screens as they come, gone ones dropped
        root._builtGeometry = built
        root._seenGeometry = now
        if (!resized) return
        if (GlobalStates.shellSettled) { root._turning = true; GlobalStates.shellSettled = false }
        turnSettle.restart()
        // Width and height arrive one by one (a turn passes through a size of
        // its own), so whether to reload is decided when the timer fires.
        scaleReload.interval = 1200; scaleReload.restart()
    }
    property bool _turning: false // unmapped here (not still starting up)
    Timer {
        id: turnSettle
        interval: 400
        onTriggered: if (root._turning) { root._turning = false; GlobalStates.shellSettled = true }
    }
    Timer {
        id: scaleReload
        interval: 1200
        onTriggered: {
            const now = root._geometryByScreen()
            if (!Object.keys(now).some(n => root._builtGeometry[n] && root._unturned(root._builtGeometry[n]) !== root._unturned(now[n]))) return
            scaleReloadStamp.reload()
            const last = Number(scaleReloadStamp.text()) || 0
            // Too soon after the last one: later, not never (the screen would
            // stay at the wrong scale).
            if (Date.now() - last < 10000) { interval = 10000 - (Date.now() - last) + 200; restart(); return }
            scaleReloadStamp.setText(String(Date.now()))
            console.info("[Ano] a screen's scale or size changed: reloading")
            Quickshell.reload(true)
        }
    }

    IpcHandler {
        target: "shell"
        function reload(): void { Quickshell.reload(true) }
        function quit(): void { Quickshell.quit() }
        // `anos stop|restart` ("stop" or "restart"): the goodbye; how many ms it takes.
        function farewell(kind: string): int { return greeter.farewell(kind) }
        function settled(): bool { return GlobalStates.shellSettled }
    }

    // Launch standalone settings window
    IpcHandler {
        target: "settingsStandalone"
        function open(): void {
            Quickshell.execDetached(["/usr/bin/qs", "-n", "-p", Quickshell.shellPath("settings.qml")])
        }
    }
}

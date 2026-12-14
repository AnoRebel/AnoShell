pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * PowerMenus: power menu packages, bundled in the shell's powermenus/ and
 * yours in ~/.config/anoshell/powermenus/ (a folder with powermenu.json).
 * session.powerMenu picks one; "default" (or one that's missing or broken) is
 * the built-in ring (modules/session/SessionScreen.qml). A power menu only
 * draws: the shell runs the actions, its timers and its safety rules
 * (modules/session/PowerMenuContext.qml is what a package gets).
 */
Singleton {
    id: root

    readonly property PackageRegistry registry: PackageRegistry { kind: "powermenus"; manifest: "powermenu.json" }
    readonly property var list: root.registry.list
    // A desktop theme's pick wins over yours while its part is on (DesktopThemes).
    readonly property string selected: DesktopThemes.override("session.powerMenu") ?? Config.options?.session?.powerMenu ?? "default"
    // The package to load, or null for the built-in ring.
    readonly property var current: root.selected !== "default" && root.registry.usable(root.selected) ? root.registry.entries[root.selected] : null

    function select(id: string): void { Config.setNestedValue("session.powerMenu", id || "default") }

    // ── Ending the session, for every power button (the session menu, lock screens) ──
    // ANOSHELL_POWER_DRYRUN=1 (tests): callers log "[power] run <key>" and run nothing.
    readonly property bool dryRun: Quickshell.env("ANOSHELL_POWER_DRYRUN") === "1"
    // Tell anod first (its logout/reboot/shutdown hook: `event` is logging_out, rebooting or
    // shutting_down), giving the hook a 500 ms head start; immediate without anod.
    property var _pendingAction: null
    function endSession(event: string, action: var): void {
        if (!Anod.available) { action(); return }
        Anod.emit(event, {})
        root._pendingAction = action
        endSessionTimer.restart()
    }
    Timer {
        id: endSessionTimer
        interval: 500
        onTriggered: { const a = root._pendingAction; root._pendingAction = null; if (a) a() }
    }
}

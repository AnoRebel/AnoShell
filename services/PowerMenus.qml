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
    readonly property string selected: Config.options?.session?.powerMenu ?? "default"
    // The package to load, or null for the built-in ring.
    readonly property var current: root.selected !== "default" && root.registry.usable(root.selected) ? root.registry.entries[root.selected] : null

    function select(id: string): void { Config.setNestedValue("session.powerMenu", id || "default") }
}

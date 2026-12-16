import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.services
import qs.modules.bar
import "."
import "root:services/anoSpotLogic.js" as AnoSpotLogic
/**
 * BarManager — Creates and manages N bars per monitor.
 * Reads bar definitions from config.json "bars" array.
 * Each bar can be on any edge (top/bottom/left/right) and has its own module set.
 * Falls back to a single default bar if no "bars" array is configured.
 */
Scope {
    id: root

    // Default bar definition when no explicit bars are configured
    readonly property var defaultBars: [{
        "id": "main",
        "edge": "top",
        "modules": {
            "left": ["sidebarButton", "activeWindow"],
            "center": ["workspaces"],
            "right": ["clock", "battery", "network", "bluetooth", "tray", "sidebarButton"]
        },
        "autoHide": false,
        "showBackground": true
    }]

    // Keeps a retiring bar mapped while it slides out on a switch to pill style.
    property bool _handoff: false
    Connections {
        target: BarStyle
        function onPillBarChanged() { root._handoff = true; handoffTimer.restart() }
    }
    Timer { id: handoffTimer; interval: 700; onTriggered: root._handoff = false }

    readonly property var barDefinitions: Config.options?.bars ?? defaultBars

    // Per-screen bar instances.
    //
    // Variants (not Repeater) is required at every level here: Repeater only
    // instantiates delegates into a visual parent, but a Quickshell Scope is
    // non-visual, so a Repeater nested in one creates nothing. Variants is the
    // model→instance primitive for non-item objects and acts as a reload scope.
    Variants {
        id: screenVariants
        model: {
            const screens = Quickshell.screens
            const screenList = Config.options?.bar?.screenList ?? []
            if (!screenList || screenList.length === 0) return screens
            return screens.filter(screen => screenList.includes(screen.name))
        }

        delegate: Scope {
            id: screenScope
            required property var modelData

            // One BarWindow per bar definition on this screen.
            // Keyed by index: editing a bar's config (a new bars array) updates
            // that window in place instead of recreating it, so form and group
            // changes animate.
            readonly property var windows: barWindows.instances
            Variants {
                id: barWindows
                model: root.barDefinitions.map((_, i) => i)

                delegate: BarWindow {
                    required property int modelData
                    // Skip bars that use morphingPanel — those are rendered by TopLayerPanel.
                    readonly property bool _shouldShow: GlobalStates.barOpen
                        && GlobalStates.shellSettled
                        && !GlobalStates.screenLocked
                        && !(barConfig?.morphingPanel ?? false)

                    screen: screenScope.modelData
                    barConfig: root.barDefinitions[modelData] ?? null
                    barIndex: modelData
                    // Pill-bar style: the classic bar slides out (retired), then
                    // unmaps; switching back slides it in again.
                    retired: BarStyle.pillBar
                    visible: _shouldShow && (!BarStyle.pillBar || root._handoff)
                }
            }
        }
    }

    function _focusedBars() {
        const f = CompositorService.focusedMonitorName
        const all = [].concat(...screenVariants.instances.map(s => s.windows.filter(w => w.visible)))
        const here = all.filter(w => (w.screen?.name ?? "") === f)
        return here.length ? here : all
    }

    // IPC
    IpcHandler {
        target: "bar"
        function toggle(): void { GlobalStates.barOpen = !GlobalStates.barOpen }
        function close(): void { GlobalStates.barOpen = false }
        function open(): void { GlobalStates.barOpen = true }
        // Tests: every bar window's opacity and whether its input is off (the power-menu veil).
        function status(): string { return JSON.stringify([].concat(...screenVariants.instances.map(s => s.windows.map(w => w.veilStatus())))) }
        // Tests: each shown bar's groups, modules and in-place drag (window coordinates).
        function layout(): string { return JSON.stringify([].concat(...screenVariants.instances.map(s => s.windows.filter(w => w.visible).map(w => w.contentStatus())))) }
        // Edit mode on every bar (module width handles), and off.
        function edit(): void { for (const s of screenVariants.instances) for (const w of s.windows) w.setEditing(true) }
        function done(): void { for (const s of screenVariants.instances) for (const w of s.windows) w.setEditing(false) }
        // Auto-hide (EdgeAutoHide): each shown bar's state; the focused screen's
        // bars out for a moment; flip shown/tucked (back to automatic once that's
        // what they'd do anyway); a touch gesture ("tap", "in", "out") for tests.
        function autoHide(): string {
            return JSON.stringify([].concat(...screenVariants.instances.map(s => s.windows.filter(w => w.visible)
                .map(w => Object.assign({ screen: w.screen?.name ?? "", edge: w.edge, index: w.barIndex, zone: w.exclusiveZone,
                    hidden: w.effectiveHidden }, w.hide.status())))))
        }
        function reveal(): void { for (const w of root._focusedBars()) w.hide.flash() }
        function toggleHide(): void {
            const ws = root._focusedBars()
            if (!ws.length) return
            const next = AnoSpotLogic.toggleOverride(ws[0].hide.tucked, ws[0].hide.wantsHidden)
            for (const s of screenVariants.instances) for (const w of s.windows) w.hide.override = next
        }
        function touch(gesture: string): void { for (const w of root._focusedBars()) w.hide.touched(gesture) }
    }

    // GlobalShortcuts (Hyprland only)
    Loader {
        active: CompositorService.compositor === "hyprland"
        sourceComponent: Item {
            GlobalShortcut { name: "barToggle"; description: "Toggle bar"; onPressed: GlobalStates.barOpen = !GlobalStates.barOpen }
            GlobalShortcut { name: "barOpen"; description: "Open bar"; onPressed: GlobalStates.barOpen = true }
            GlobalShortcut { name: "barClose"; description: "Close bar"; onPressed: GlobalStates.barOpen = false }
        }
    }
}

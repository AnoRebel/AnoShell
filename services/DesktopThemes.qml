pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * DesktopThemes: desktop theme packages (docs/desktop-themes.md), bundled in
 * the shell's desktop-themes/ and yours in ~/.config/anoshell/desktop-themes/
 * (a folder with theme.json). desktopTheme.id picks one, "" none.
 *
 * A theme is a layer over your settings, never written into them: its
 * theme.json `overrides` (config key -> value, grouped by part) plus its
 * lock screen and power menu become a flat map that the places resolving
 * those values read first (override(key) ?? saved). Each part can be switched
 * off on its own (desktopTheme.parts.<part>). A theme whose theme.json is
 * invalid is logged and counts as no theme.
 */
Singleton {
    id: root

    readonly property PackageRegistry registry: PackageRegistry { kind: "desktop-themes"; manifest: "theme.json"; entryKey: "layer" }
    readonly property string packageDir: root.registry.entries[root.active]?.dir ?? ""

    readonly property string selected: Config.options?.desktopTheme?.id ?? ""
    readonly property var _entry: root.selected ? (root.registry.entries[root.selected] ?? null) : null
    // The theme's own checks on top of the registry's (the manifest's shape).
    readonly property var _errors: {
        if (!root._entry) return []
        const e = root._entry.errors.slice()
        const ov = root._entry.manifest.overrides
        if (ov !== undefined && (!ov || typeof ov !== "object" || Array.isArray(ov)))
            e.push("theme.json: overrides must be an object of parts")
        else for (const part in (ov ?? {}))
            if (!ov[part] || typeof ov[part] !== "object" || Array.isArray(ov[part]))
                e.push(`theme.json: overrides.${part} must be an object of settings`)
        return e
    }
    readonly property string active: root._entry && root._errors.length === 0 ? root.selected : ""
    readonly property var current: root.active ? root._entry.manifest : null
    on_ErrorsChanged: if (root._errors.length) console.warn(`[desktopTheme] ${root.selected}: ${root._errors.join("; ")}; no theme`)

    function partOn(part: string): bool {
        return root.active !== "" && (Config.options?.desktopTheme?.parts?.[part] ?? true)
    }

    // config key -> value, from the parts that are on.
    readonly property var overrides: {
        const out = {}
        if (!root.current) return out
        const ov = root.current.overrides ?? {}
        for (const part in ov) if (root.partOn(part)) Object.assign(out, ov[part])
        if (root.current.lockscreen && root.partOn("lock")) out["lock.screen"] = root.current.lockscreen
        if (root.current.powermenu && root.partOn("power")) out["session.powerMenu"] = root.current.powermenu
        return out
    }
    // undefined when the theme doesn't set `key`.
    function override(key: string): var { return root.overrides[key] }
    // The theme's name when it sets `key`, else "".
    function overriddenBy(key: string): string {
        return root.overrides[key] !== undefined ? (root.current?.name || root.active) : ""
    }

    IpcHandler {
        target: "desktopTheme"
        function set(id: string): void { Config.setNestedValue("desktopTheme.id", id) }
        function overriddenBy(key: string): string { return root.overriddenBy(key) }
        // What the shell resolves with the theme as it is (rig tests, anos).
        function status(): string {
            return JSON.stringify({
                selected: root.selected, active: root.active, errors: root._errors, overrides: root.overrides,
                windowRounding: Appearance.rounding.windowRounding, barFont: Appearance.font.forLevel("bar"),
                lockScreen: LockScreens.selected, powerMenu: PowerMenus.selected,
                radiusScale: Looks.current.shape?.radiusScale ?? 1
            })
        }
    }
}

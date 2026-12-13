pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Eye-care screen filters (backends with supports.screenShader, Hyprland
 * today): grayscale, sepia, high contrast, and protan/deutan/tritan colour
 * correction. One screen shader at a time, so it takes over from the
 * anti-flashbang shader and back. The choice is kept (screenFilter.mode) and
 * re-applied on start; the shader is cleared when the shell exits.
 *
 * A desktop theme's screen effect (theme.json `screenEffect`, its Effect part,
 * desktopTheme.screenEffect != off) takes the filter's place while it is on:
 * the theme's template with the theme's accents and strength filled in is
 * written to desktopThemeShader and applied; off again, your filter is back.
 *
 *   qs -c ano ipc call screenFilter set sepia   (none to clear)
 */
Singleton {
    id: root
    readonly property var modes: [
        { id: "none", label: "None", icon: "visibility" },
        { id: "grayscale", label: "Grayscale", icon: "filter_b_and_w" },
        { id: "sepia", label: "Sepia", icon: "photo_filter" },
        { id: "high-contrast", label: "High contrast", icon: "contrast" },
        { id: "protan", label: "Protan", icon: "palette" },
        { id: "deutan", label: "Deutan", icon: "palette" },
        { id: "tritan", label: "Tritan", icon: "palette" }
    ]
    readonly property bool supported: CompositorService.supports?.screenShader ?? false
    readonly property string mode: Config.options?.screenFilter?.mode ?? "none"
    property string _applied: ""
    // Last real filter, for the quick toggle.
    readonly property string lastMode: Config.options?.screenFilter?.last ?? "grayscale"

    function set(m) {
        if (!root.modes.some(x => x.id === m)) return
        if (m !== "none") Config.setNestedValue("screenFilter.last", m)
        Config.setNestedValue("screenFilter.mode", m)
    }
    function toggle() { root.set(root.mode === "none" ? root.lastMode : "none") }

    // ── Desktop theme screen effect ──
    readonly property var _effect: DesktopThemes.partOn("effect") ? (DesktopThemes.current?.screenEffect ?? null) : null
    readonly property string _level: Config.options?.desktopTheme?.screenEffect ?? "subtle"
    // The template is a file in the theme's own folder.
    readonly property string _template: {
        const t = root._effect?.template
        return typeof t === "string" && t !== "" && !t.includes("/") ? t : ""
    }
    readonly property bool themeEffectWanted: root._template !== "" && root._level !== "off"
    // Wanted but this compositor has no screen shader: nothing is applied.
    readonly property bool themeEffectUnavailable: root.themeEffectWanted && !root.supported
    readonly property bool themeEffectActive: root._applied === "theme"
    property string _tpl: ""
    FileView {
        id: tpl
        path: root.themeEffectWanted && root.supported ? `${DesktopThemes.packageDir}/${root._template}` : ""
        printErrors: false
        onPathChanged: root._tpl = ""
        onLoaded: root._tpl = tpl.text()
        onLoadFailed: if (tpl.path) console.warn(`[desktopTheme] ${DesktopThemes.active}: screen effect template ${root._template} can't be read; no screen effect`)
    }
    // The template with the theme's two accents (the toned palette) and the strength filled in.
    readonly property string _baked: {
        if (!root.themeEffectWanted || root._tpl === "") return ""
        const v = c => `${c.r.toFixed(4)}, ${c.g.toFixed(4)}, ${c.b.toFixed(4)}`
        const strong = root._level === "strong"
        return root._tpl
            .split("@ACCENT@").join(v(DesktopThemes.accent))
            .split("@ACCENT2@").join(v(DesktopThemes.accent2))
            .split("@STRENGTH@").join(strong ? "1.8" : "1.0")
            .split("@STRONG@").join(strong ? "1.0" : "0.0")
            .split("@SCANLINES@").join(strong ? "1.0" : "0.0")
    }
    // What is to be on screen: the theme's baked effect, else your filter.
    readonly property string _target: root.themeEffectWanted ? "theme:" + root._baked : "user:" + root.mode
    on_TargetChanged: _apply()

    // Written by a short-lived process (it makes the folder); the shader is
    // (re)applied once the file is there, so the compositor reloads it.
    Process {
        id: bake
        property bool again: false
        onExited: (code, status) => {
            if (bake.again) { bake.again = false; root._bake(); return }
            if (code !== 0) { console.warn(`[desktopTheme] screen effect: couldn't write ${Directories.desktopThemeShader}`); return }
            if (root._baked === "" || !root.supported) return
            if (CompositorService.setScreenShader(Directories.desktopThemeShader)) root._applied = "theme"
        }
    }
    function _bake() {
        if (bake.running) { bake.again = true; return }
        bake.exec({
            command: ["sh", "-c", 'mkdir -p -- "$(dirname -- "$FILE")" && printf "%s" "$TEXT" > "$FILE"'],
            environment: ({ FILE: Directories.desktopThemeShader, TEXT: root._baked })
        })
    }

    function _apply() {
        if (!root.supported || !Config.ready) return
        if (root.themeEffectWanted) {
            if (root._baked === "") return // template still loading: your filter stays until it is there
            if (AntiFlashbang.enabled) AntiFlashbang.enabled = false // one screen shader at a time
            root._bake()
            return
        }
        if (root.mode === "none") {
            if (root._applied !== "" && !AntiFlashbang.enabled) CompositorService.setScreenShader("")
            root._applied = ""
            return
        }
        if (AntiFlashbang.enabled) AntiFlashbang.enabled = false // one screen shader at a time
        if (CompositorService.setScreenShader(Quickshell.shellPath(`services/screenFilters/${root.mode}.glsl`)))
            root._applied = root.mode
    }
    Connections { target: Config; function onReadyChanged() { root._apply() } }
    Component.onCompleted: _apply()
    // Never leave a filter on the screen after the shell is gone: anod clears
    // it when the shell's connection closes; without anod, clear it here
    // (not with anod: on a hot reload this would run after the new instance set it).
    Component.onDestruction: if (root._applied !== "" && !Anod.available) CompositorService.setScreenShader("")

    IpcHandler {
        target: "screenFilter"
        function set(mode: string): void { root.set(mode) }
        function toggle(): void { root.toggle() }
        // What is applied (rig tests): the filter mode, whether the theme's effect is on or unavailable here.
        function status(): string {
            return JSON.stringify({ mode: root.mode, applied: root._applied, themeEffectWanted: root.themeEffectWanted,
                themeEffectActive: root.themeEffectActive, themeEffectUnavailable: root.themeEffectUnavailable })
        }
    }
}

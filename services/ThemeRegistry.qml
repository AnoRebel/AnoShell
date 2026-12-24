pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Discovers + indexes available static themes from
 *   1. Directories.userThemesPath (~/.config/anoshell/themes/*.json) — user overrides
 *   2. Directories.bundledThemesPath (assets/themes/*.json) — shipped
 *
 * Exposes `themes`, a list of:
 *     {
 *       name              filename without .json (= the value to write to
 *                         Config.options.appearance.theme.name)
 *       displayName       _meta.name from the JSON
 *       description       _meta.description
 *       darkmode          true/false from _meta.darkmode
 *       primary           hex string for the picker swatch
 *       surface           hex string for the picker swatch
 *       surfaceContainer  hex string for the picker swatch
 *       outline           hex string for the picker swatch
 *       source            "user" if loaded from userThemesPath, else "bundled"
 *     }
 *
 * Also exposes `themeContents`, a JS object mapping theme name → fully
 * parsed JSON, used by AppearanceConfig's hover-preview to feed
 * Appearance.previewTokens without re-reading the file.
 *
 * Refresh by calling refresh(); the registry also auto-refreshes on
 * Component.onCompleted.
 *
 * User themes take precedence on filename collision. All files are read in
 * one go, and the list changes once.
 */
Singleton {
    id: root

    property var themes: []
    readonly property int count: root.themes.length

    // name → parsed JSON. Used for hover-preview without disk re-reads.
    property var themeContents: ({})

    function refresh(): void {
        readProc.running = false
        readProc.running = true
    }

    Component.onCompleted: refresh()

    // Re-scan when the underlying paths change (rare — e.g. user edits config
    // to point at a different stashDir). Cheap, no harm.
    Connections {
        target: Directories
        function onUserThemesPathChanged() { root.refresh() }
        function onBundledThemesPathChanged() { root.refresh() }
    }

    Process {
        id: readProc
        // Each file as "\x1e<path>\n<contents>", the user's folder first.
        command: ["sh", "-c", 'for d in "$@"; do for f in "$d"/*.json; do [ -f "$f" ] && printf "\\036%s\\n" "$f" && cat "$f"; done; done; true',
            "sh", Directories.userThemesPath, Directories.bundledThemesPath]
        stdout: StdioCollector { onStreamFinished: root._load(this.text) }
    }

    function _load(text: string): void {
        const list = [], contents = {}
        for (const part of text.split("\x1e")) {
            const nl = part.indexOf("\n")
            if (nl < 0) continue
            const path = part.slice(0, nl), name = path.split("/").pop().slice(0, -5)
            if (contents[name]) continue // the user's own wins
            let json
            try { json = JSON.parse(part.slice(nl + 1)) } catch (e) { console.warn("[ThemeRegistry] failed to parse", path, ":", e); continue }
            const meta = json._meta || {}
            contents[name] = json
            list.push({
                name: name,
                displayName: meta.name || name,
                description: meta.description || "",
                darkmode: meta.darkmode !== false,
                primary: json.primary || "#888888",
                surface: json.surface || json.background || "#222222",
                surfaceContainer: json.surface_container_high || json.surface_container || json.surface || "#333333",
                outline: json.outline || json.outline_variant || "#444444",
                source: path.startsWith(Directories.userThemesPath + "/") ? "user" : "bundled"
            })
        }
        root.themeContents = contents
        root.themes = list
    }
}

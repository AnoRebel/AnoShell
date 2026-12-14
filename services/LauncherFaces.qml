pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * LauncherFaces: the wheel style's face packages, bundled in the shell's
 * launcher-faces/ and yours in ~/.config/anoshell/launcher-faces/ (a folder
 * with face.json and Face.qml). search.face picks one; "" is the built-in
 * plain face (modules/launcher/PlainFace.qml), as is a face that's missing or
 * doesn't compile (said once in the log). A face only draws: Face.qml's root
 * takes `required property var dial`, the wheel (LauncherWheel's face contract).
 *
 * The folders are read (and their faces compiled, to know which load) only once
 * something needs them: the wheel style chosen, or Settings or the Atelier
 * showing the faces (use()). Until then `selected` (config and the desktop
 * theme alone) is all there is, so a shell that never shows the wheel holds no face.
 */
Singleton {
    id: root

    // null until needed (above); kept from then on.
    property PackageRegistry registry: null
    property bool _used: false
    function use(): void { root._used = true }
    readonly property bool _needed: root._used || Config.options?.search?.style === "wheel"
    on_NeededChanged: if (root._needed && !root.registry) root.registry = registryComponent.createObject(root)
    Component.onCompleted: if (root._needed) root.registry = registryComponent.createObject(root)
    Component {
        id: registryComponent
        PackageRegistry { kind: "launcher-faces"; manifest: "face.json"; defaultEntry: "Face.qml" }
    }
    function usable(id: string): bool { return root.registry?.usable(id) ?? false }
    function errorsOf(id: string): var { return root.registry?.errorsOf(id) ?? [] }

    // "plain" is the built-in face's id: a package folder of that name is left out (said once).
    readonly property var list: (root.registry?.list ?? []).filter(e => e.id !== "plain")
    readonly property bool _plainFolder: !!root.registry?.entries["plain"]
    on_PlainFolderChanged: if (root._plainFolder) console.warn(`[launcher] ${root.registry.entries["plain"].dir}: "plain" is the built-in face's id; this folder is ignored`)
    // A desktop theme's pick wins over yours while its Launcher face part is on (DesktopThemes).
    readonly property string _picked: DesktopThemes.override("search.face") ?? Config.options?.search?.face ?? ""
    readonly property string selected: root._picked === "plain" ? "" : root._picked
    // The package to load, or null for the plain face.
    readonly property var current: root.selected !== "" && root.usable(root.selected) ? root.registry.entries[root.selected] : null

    function select(id: string): void { Config.setNestedValue("search.face", id === "plain" ? "" : id) }

    // Why the selected face isn't used ("" when it is, or while it's still being read).
    // ponytail: fixed grace period for the folders' first listing, as DesktopThemes; a "scanned" signal if it misfires.
    property bool _scanned: false
    Timer { interval: 3000; running: root.registry !== null; onTriggered: root._scanned = true }
    readonly property string problem: {
        const id = root.selected
        if (id === "" || !root.registry || root.registry.usable(id)) return ""
        const e = root.registry.entries[id]
        if (!e) return root._scanned ? "no launcher-faces package of that id" : ""
        // Still compiling: no verdict yet.
        if (e.errors.length === 0 && root.registry.qmlErrors[e.url] === undefined) return ""
        return root.registry.errorsOf(id).join("; ")
    }
    onProblemChanged: if (root.problem) console.warn(`[launcher] face "${root.selected}": ${root.problem}; the plain face is used`)

    // A face that compiled but failed to load in the wheel (url -> true): plain from then on
    // for that version, said once.
    property var failed: ({})
    function fail(url: string, id: string): void {
        if (root.failed[url]) return
        root.failed = Object.assign({ [url]: true }, root.failed)
        console.warn(`[launcher] face "${id}" didn't load; the plain face is used`)
    }
}

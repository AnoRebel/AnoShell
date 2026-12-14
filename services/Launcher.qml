pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.search
import "../modules/launcher/rank.js" as Rank

/**
 * Launcher: the app launcher's core, shared by its styles (list, wheel,
 * trie, catalogue). It owns the query, the ranked apps and home list, the
 * provider and plugin results grouped by kind (Providers.groups), launching,
 * and the style setting. Views render it and hold no search logic.
 *
 *   query / settledQuery  what's typed; settledQuery follows 150 ms later
 *                         (views search with it; settle() catches up at once)
 *   apps                  ranked for settledQuery (modules/launcher/rank.js),
 *                         or the home list (recents, most-used, A–Z) when empty
 *   liveApps              the same for query, on every key (the list style)
 *   groups                { id, label, icon, prefix, keyword, results, trailing }
 *                         (keyword: a plugin's manifest keyword typed first, or "")
 *
 * IPC `launcher`: style <id>, status (JSON), and for tests query <text>,
 * launch <app id>.
 */
Singleton {
    id: root

    readonly property var styles: ["list", "wheel", "trie", "catalogue"]
    readonly property string style: root.styles.includes(Config.options?.search?.style) ? Config.options.search.style : "list"
    // The desktop theme's choice wins (part "launcher"), then yours.
    readonly property string face: LauncherFaces.selected
    readonly property var branchStyles: ["organic", "circuit", "chart", "constellation"]
    // "auto": the desktop theme's (theme.json launcher.branchStyle, also with its part off), else organic.
    readonly property string branchStyle: {
        const b = DesktopThemes.override("search.branchStyle") ?? Config.options?.search?.branchStyle ?? "auto"
        if (root.branchStyles.includes(b)) return b
        const t = DesktopThemes.current?.launcher?.branchStyle
        return root.branchStyles.includes(t) ? t : "organic"
    }

    property string query: ""
    property string settledQuery: ""
    onQueryChanged: settleTimer.restart()
    Timer { id: settleTimer; interval: 150; onTriggered: root.settledQuery = root.query }
    function settle(): void { settleTimer.stop(); root.settledQuery = root.query }

    readonly property var allApps: DesktopEntries.applications.values
    readonly property var counts: Config.options?.search?.launchCounts ?? ({})
    // The home list is kept while closed, rebuilt only once DesktopEntries /
    // recents / counts settle, so opening doesn't build its rows in the first frame.
    property var home: []
    Timer {
        id: homeDebounce
        interval: 300
        onTriggered: root.home = Rank.homeList(root.allApps, Config.options?.search?.recentApps ?? [], root.counts, 50)
    }
    onAllAppsChanged: homeDebounce.restart()
    onCountsChanged: homeDebounce.restart()
    Connections { target: Config.options?.search ?? null; ignoreUnknownSignals: true; function onRecentAppsChanged() { homeDebounce.restart() } }
    Component.onCompleted: homeDebounce.restart()

    // The apps for a query: the home list when it's empty, else ranked (rank.js).
    function rank(q: string): var {
        return q.length === 0
            ? root.home.filter(a => !!a && !!a.id) // an entry gone before the rebuild
            : Rank.matchApps(root.allApps, q, root.counts, 30)
    }
    readonly property var apps: root.rank(root.settledQuery)
    // Ranked on every key, for the list (as cheap as it always was there).
    readonly property var liveApps: root.rank(root.query)

    readonly property Providers providers: Providers { query: root.query }
    readonly property var groups: root.providers.groups

    function launch(app): void {
        // Recents and counts only for an app that started.
        if (app && DefaultApps.launchEntry(app)) {
            const recents = [...(Config.options?.search?.recentApps ?? [])]
            const idx = recents.indexOf(app.id)
            if (idx >= 0) recents.splice(idx, 1)
            recents.unshift(app.id)
            Config.setNestedValue("search.recentApps", recents.slice(0, 10))
            Config.setNestedValue("search.launchCounts", Rank.bumpCount(root.counts, app.id))
        }
        GlobalStates.searchOpen = false
    }
    // A provider or plugin result; false when it asked to stay open (a guarded action).
    function run(result): bool {
        if (!result || result.run() === false) return false
        GlobalStates.searchOpen = false
        return true
    }
    // The desktop entry's own actions ("New private window", …); `icon` is a theme icon name or "".
    function appActions(app): var {
        return Array.from(app?.actions ?? []).map(a => ({
            name: a.name, icon: a.icon ?? "",
            run: () => { DefaultApps.launch(Array.from(a.command), app.workingDirectory, app.id); GlobalStates.searchOpen = false }
        }))
    }

    function setStyle(id: string): bool {
        if (!root.styles.includes(id)) return false
        Config.setNestedValue("search.style", id)
        return true
    }
    function cycleStyle(): void { root.setStyle(root.styles[(root.styles.indexOf(root.style) + 1) % root.styles.length]) }

    IpcHandler {
        target: "launcher"
        function style(id: string): string { return root.setStyle(id) ? "ok" : `error: no style "${id}" (${root.styles.join(", ")})` }
        function status(): string {
            return JSON.stringify({
                open: GlobalStates.searchOpen, style: root.style, face: root.face, branchStyle: root.branchStyle,
                query: root.query, apps: root.apps.length, groups: root.groups.length,
                groupList: root.groups.map(g => ({ id: g.id, prefix: g.prefix, keyword: g.keyword, results: g.results.length, trailing: g.trailing }))
            })
        }
        // For tests: type a query (settled at once), launch an app by id.
        function query(text: string): void { root.query = text; root.settle() }
        function launch(id: string): string {
            const app = root.allApps.find(a => a.id === id)
            if (!app) return `error: no app "${id}"`
            root.launch(app)
            return "ok"
        }
    }
}

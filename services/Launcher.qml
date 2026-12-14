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
    // The theme's (its Launcher face part on) or yours; "auto" or anything unknown is organic.
    readonly property string branchStyle: {
        const b = DesktopThemes.override("search.branchStyle") ?? Config.options?.search?.branchStyle ?? "auto"
        return root.branchStyles.includes(b) ? b : "organic"
    }

    property string query: ""
    property string settledQuery: ""
    onQueryChanged: settleTimer.restart()
    Timer { id: settleTimer; interval: 150; onTriggered: root.settledQuery = root.query }
    function settle(): void { settleTimer.stop(); root.settledQuery = root.query }

    // The apps (rank.js appRecords: plain records, one per id), replaced only when
    // one of them changed. Quickshell rescans the app folders whenever a file is made
    // or removed in them or any folder above them, and re-creates every entry seen in
    // two data dirs each time; holding its objects, the home list was rebuilt and an
    // open view redrawn on every rescan, with nothing changed.
    property var allApps: []
    property string _appsKey: ""
    function syncApps(): void {
        const apps = Rank.appRecords(DesktopEntries.applications.values)
        const key = JSON.stringify(apps)
        if (key === root._appsKey) return
        root._appsKey = key
        root.allApps = apps
    }
    // One look per rescan: it removes and adds entries one at a time, and a look costs a
    // record and a JSON string per app. applicationsChanged follows every scan, also one that
    // updated entries in place (an edited Exec= or Icon=) without changing `values`.
    Timer { id: appsSync; interval: 50; onTriggered: root.syncApps() }
    Connections { target: DesktopEntries.applications; function onValuesChanged() { appsSync.restart() } }
    Connections { target: DesktopEntries; function onApplicationsChanged() { appsSync.restart() } }
    readonly property var counts: Config.options?.search?.launchCounts ?? ({})
    // The home list is kept while closed, rebuilt only once DesktopEntries /
    // recents / counts settle, so opening doesn't build its rows in the first frame.
    property var home: []
    Timer {
        id: homeDebounce
        interval: 300
        onTriggered: { root.home = Rank.homeList(root.allApps, Config.options?.search?.recentApps ?? [], root.counts, 50); root.homeBuilds++ }
    }
    // How often the home list was built (launcher status; the rig checks it stays put while nothing changed).
    property int homeBuilds: 0
    onAllAppsChanged: homeDebounce.restart()
    onCountsChanged: homeDebounce.restart()
    Connections { target: Config.options?.search ?? null; ignoreUnknownSignals: true; function onRecentAppsChanged() { homeDebounce.restart() } }
    Component.onCompleted: { root.syncApps(); homeDebounce.restart() }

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
    // How many of an app's actions the wheel, trie and catalogue show beside it (Tab picks
    // one); the right-click menu (AppActionsMenu) lists them all.
    readonly property int viewActions: 3
    // The desktop entry's own actions ("New private window", …); `icon` is a theme icon name or "".
    function appActions(app): var {
        return Array.from(app?.actions ?? []).map(a => ({
            name: a.name, icon: a.icon ?? "",
            // In the terminal too when the app asks for one (Terminal=true), as launchEntry does for the app.
            run: () => { DefaultApps.launchEntry({ id: app.id, command: a.command, workingDirectory: app.workingDirectory, runInTerminal: app.runInTerminal }); GlobalStates.searchOpen = false }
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
                query: root.query, apps: root.apps.length, homeBuilds: root.homeBuilds, groups: root.groups.length,
                groupList: root.groups.map(g => ({ id: g.id, prefix: g.prefix, keyword: g.keyword, results: g.results.length, trailing: g.trailing }))
            })
        }
        // For tests: type a query (settled at once), launch an app by id.
        function query(text: string): void { root.query = text; root.settle() }
        // For tests: the app's record as the launcher holds it (JSON), or "".
        function app(id: string): string { const a = root.allApps.find(x => x.id === id); return a ? JSON.stringify(a) : "" }
        function launch(id: string): string {
            const app = root.allApps.find(a => a.id === id)
            if (!app) return `error: no app "${id}"`
            root.launch(app)
            return "ok"
        }
    }
}

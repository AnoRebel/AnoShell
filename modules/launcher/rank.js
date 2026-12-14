.pragma library

// The launcher's app ranking (services/Launcher.qml), shared by every style.
// The matching is the list launcher's (modules/search/Search.qml) as it was,
// plus launch counts (search.launchCounts: app id -> launches) so most-used
// apps rise. Checked by scripts/dev/test-launcher-rank.js.

function _count(counts, id) { return (counts && counts[id]) || 0 }

// DesktopEntries' entries as plain records, with what the launcher's styles read
// and launch with. Plain data, so the list can be compared with the last one:
// Quickshell rescans the app folders often and destroys and re-creates an entry
// it finds in two data dirs each time, so its objects can't be held across one.
// One record per id is only a guard (Quickshell 0.3.2 never lists an id twice;
// the first seen would win, as in XDG_DATA_DIRS order).
function appRecords(entries) {
    const seen = new Set(), out = []
    for (const e of Array.from(entries ?? [])) {
        if (!e || !e.id || seen.has(e.id)) continue
        seen.add(e.id)
        out.push({
            id: e.id, name: e.name, genericName: e.genericName, comment: e.comment, icon: e.icon,
            execString: e.execString, command: Array.from(e.command ?? []), workingDirectory: e.workingDirectory,
            runInTerminal: !!e.runInTerminal, categories: Array.from(e.categories ?? []), keywords: Array.from(e.keywords ?? []),
            actions: Array.from(e.actions ?? []).map(a => ({ name: a.name, icon: a.icon, command: Array.from(a.command ?? []) }))
        })
    }
    return out
}

// Apps whose name, comment, command or id contains the query: name-prefix
// matches first, then the most launched, then A–Z.
function matchApps(apps, query, counts, limit) {
    const q = query.toLowerCase()
    return apps.filter(app => {
        if (!app) return false
        const name = (app.name ?? "").toLowerCase()
        const desc = (app.comment ?? "").toLowerCase()
        const exec = (app.execString ?? "").toLowerCase()
        const id = (app.id ?? "").toLowerCase()
        return name.includes(q) || desc.includes(q) || exec.includes(q) || id.includes(q)
    }).sort((a, b) => {
        // Exact prefix match first
        const aName = (a.name ?? "").toLowerCase()
        const bName = (b.name ?? "").toLowerCase()
        const aStarts = aName.startsWith(q) ? 0 : 1
        const bStarts = bName.startsWith(q) ? 0 : 1
        if (aStarts !== bStarts) return aStarts - bStarts
        const used = _count(counts, b.id) - _count(counts, a.id)
        if (used !== 0) return used
        return aName.localeCompare(bName)
    }).slice(0, limit)
}

// The list before anything is typed: recent apps (newest first), then the
// most launched, then the rest A–Z. Ids no longer installed are skipped, and
// an id listed twice shows once.
function homeList(apps, recentIds, counts, limit) {
    const recent = recentIds ? [...new Set(Array.from(recentIds))] : []
    const live = apps.filter(a => !!a && !!a.id)
    const recents = recent.map(id => live.find(a => a.id === id)).filter(a => !!a)
    const rest = live.filter(a => !recent.includes(a.id))
    const used = rest.filter(a => _count(counts, a.id) > 0)
        .sort((a, b) => _count(counts, b.id) - _count(counts, a.id) || (a.name ?? "").localeCompare(b.name ?? ""))
    const others = rest.filter(a => _count(counts, a.id) === 0).sort((a, b) => (a.name ?? "").localeCompare(b.name ?? ""))
    return [...recents, ...used, ...others].slice(0, limit)
}

// A copy of `counts` with one more launch of `id`.
function bumpCount(counts, id) {
    const out = Object.assign({}, counts ?? {})
    out[id] = (out[id] || 0) + 1
    return out
}

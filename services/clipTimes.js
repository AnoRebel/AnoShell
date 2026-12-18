.pragma library

// When clipboard entries were copied (services/Cliphist.qml keeps them in
// $XDG_STATE_HOME/anoshell/clipboard-times.json as id → epoch ms; 0 = from
// before the times were kept, counted as "Older"). Pure functions; checked by
// scripts/dev/test-clip-times.js.

// Stamp ids seen for the first time with `now` (with 0 when `seed`: the file
// is new, so those were copied at some unknown time before), and drop ids no
// longer listed. Returns { times, changed }.
function stamp(times, ids, now, seed) {
    const out = {}
    let changed = false
    for (const id of ids) {
        if (!id) continue
        if (Object.prototype.hasOwnProperty.call(times, id)) out[id] = times[id]
        else { out[id] = seed ? 0 : now; changed = true }
    }
    if (!changed) for (const id in times) if (!Object.prototype.hasOwnProperty.call(out, id)) { changed = true; break }
    return { times: out, changed: changed }
}

const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
function _two(n) { return n < 10 ? "0" + n : "" + n }
function _startOfDay(ms) { const d = new Date(ms); d.setHours(0, 0, 0, 0); return d.getTime() }
// Calendar days between the two (0 = same day), by local midnights (DST-safe).
function daysAgo(ms, now) {
    const a = new Date(_startOfDay(ms)), b = new Date(_startOfDay(now))
    return Math.round((Date.UTC(b.getFullYear(), b.getMonth(), b.getDate()) - Date.UTC(a.getFullYear(), a.getMonth(), a.getDate())) / 86400000)
}

// "Just now", "2 min ago" under an hour; "14:02" today; "Mon 14:02" within
// the week; "12 Dec" older ("12 Dec 2025" another year). "" for no time.
function label(ms, now) {
    if (!ms) return ""
    const diff = now - ms
    if (diff >= 0 && diff < 60000) return "Just now"
    if (diff >= 0 && diff < 3600000) return Math.floor(diff / 60000) + " min ago"
    const d = new Date(ms), hm = _two(d.getHours()) + ":" + _two(d.getMinutes())
    const days = daysAgo(ms, now)
    if (days === 0) return hm
    if (days > 0 && days < 7) return DAYS[d.getDay()] + " " + hm
    const dm = d.getDate() + " " + MONTHS[d.getMonth()]
    return d.getFullYear() === new Date(now).getFullYear() ? dm : dm + " " + d.getFullYear()
}

// The manager's filter chips. "week" is the last 7 days, today included;
// "older" is everything before that and entries with no time.
const FILTERS = [
    { key: "all", label: "All" },
    { key: "today", label: "Today" },
    { key: "yesterday", label: "Yesterday" },
    { key: "week", label: "This week" },
    { key: "older", label: "Older" },
]
function matches(ms, filter, now) {
    if (!filter || filter === "all") return true
    if (!ms) return filter === "older"
    const days = daysAgo(ms, now)
    if (filter === "today") return days <= 0
    if (filter === "yesterday") return days === 1
    if (filter === "week") return days < 7
    if (filter === "older") return days >= 7
    return true
}

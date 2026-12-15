.pragma library
// Sidebar panel model: pure functions over { left, right, shelf, known }, each side
// { tabs: [{ name, icon, panels: [ids] }], active }. Every mutation takes a model and
// returns a new tidied one (or null when refused); nothing writes config.
// Modelled on dhrruvsharma's EdgeLine tabs (GPL-3.0, https://github.com/dhrruvsharma),
// reimplemented for two sides, a shelf, and no per-tab cap.

var PANEL_IDS = ["ai", "notifications", "media", "translator", "systemButtons", "quickSliders",
    "quickToggles", "networkDetail", "calendar", "systemInfo", "screenTime", "pomodoro", "todo", "notepad"]
var SIDES = ["left", "right"]
var DEFAULT_RIGHT = ["systemButtons", "quickSliders", "quickToggles", "networkDetail", "media",
    "notifications", "calendar", "systemInfo"]
var FEATURE_PANELS = ["screenTime", "pomodoro", "todo", "notepad"]
var NAMES = { ai: "AI", notifications: "Notifications", media: "Media", translator: "Translator",
    systemButtons: "System buttons", quickSliders: "Sliders", quickToggles: "Toggles", networkDetail: "Network",
    calendar: "Calendar", systemInfo: "System info", screenTime: "Screen time", pomodoro: "Pomodoro", todo: "To-do", notepad: "Notepad" }
var ICONS = { ai: "smart_toy", notifications: "notifications", media: "music_note", translator: "translate",
    systemButtons: "power_settings_new", quickSliders: "tune", quickToggles: "toggle_on", networkDetail: "network_check",
    calendar: "calendar_month", systemInfo: "monitor_heart", screenTime: "hourglass_top", pomodoro: "timer", todo: "checklist", notepad: "edit_note" }

// Config lists read back from QML can be array-like, not arrays.
function list(v) {
    if (Array.isArray(v)) return v
    if (v && typeof v === "object" && typeof v.length === "number") return Array.prototype.slice.call(v)
    return []
}
function tabName(t, ps) { return String(t && t.name !== undefined ? t.name : "").trim().slice(0, 24) || NAMES[ps[0]] }
function emptyModel() { return { left: { tabs: [], active: 0 }, right: { tabs: [], active: 0 }, shelf: [], known: [] } }
// False for a config that has never been migrated: no `known` ids and no tabs either (a model
// someone wrote by hand with tabs counts as migrated).
function isMigrated(model) {
    if (!model) return false
    if (list(model.known).length > 0) return true
    return ["left", "right"].some(function (s) { return model[s] && list(model[s].tabs).length > 0 })
}

// Each panel once, known ids only, no empty tabs, new ids on the shelf, active in range.
function tidy(model, allIds) {
    var ids = allIds || PANEL_IDS, seen = {}, out = emptyModel(), m = model || {}
    // A migrated model (known non-empty) never silently places an id it hasn't seen: it goes to the shelf.
    var known = list(m.known)
    SIDES.forEach(function (s) {
        var side = m[s] || {}
        list(side.tabs).forEach(function (t) {
            if (!t) return
            var ps = list(t.panels).filter(function (p) {
                if (ids.indexOf(p) < 0 || seen[p] || (known.length && known.indexOf(p) < 0)) return false
                return (seen[p] = true)
            })
            if (!ps.length) return
            out[s].tabs.push({ name: tabName(t, ps), icon: String(t.icon || "") || ICONS[ps[0]] || "widgets", panels: ps })
        })
        var a = Math.floor(Number(side.active))
        out[s].active = Math.max(0, Math.min(out[s].tabs.length - 1, isNaN(a) ? 0 : a))
    })
    list(m.shelf).forEach(function (p) { if (ids.indexOf(p) >= 0 && !seen[p]) { seen[p] = true; out.shelf.push(p) } })
    // Anything left (removed with its tab, or new since `known`) sits on the shelf.
    ids.forEach(function (p) { if (!seen[p]) { seen[p] = true; out.shelf.push(p) } })
    out.known = ids.slice()
    return out
}

function _copy(model) { return JSON.parse(JSON.stringify(model)) }
// Takes the panel out of wherever it is (tabs or shelf); empty tabs are dropped.
function _detach(m, id) {
    SIDES.forEach(function (s) {
        m[s].tabs.forEach(function (t) { var i = t.panels.indexOf(id); if (i >= 0) t.panels.splice(i, 1) })
        m[s].tabs = m[s].tabs.filter(function (t) { return t.panels.length > 0 })
    })
    m.shelf = m.shelf.filter(function (p) { return p !== id })
}
function _ok(m, id, side) { return m && PANEL_IDS.indexOf(id) >= 0 && SIDES.indexOf(side) >= 0 }
function _clamp(n, lo, hi) { return Math.max(lo, Math.min(hi, n)) }

// Puts a panel into tab `tab` of `side` at `at` (end if omitted). Null if that tab doesn't exist.
function movePanel(model, id, side, tab, at) {
    if (!_ok(model, id, side)) return null
    var m = _copy(tidy(model)), target = m[side].tabs[tab]
    if (!target) return null
    var cur = target.panels.indexOf(id)
    if (cur >= 0 && at !== undefined && at > cur) at--
    _detach(m, id)
    // (the target tab may have been the panel's only home and vanished)
    if (m[side].tabs.indexOf(target) < 0) m[side].tabs.splice(_clamp(tab, 0, m[side].tabs.length), 0, target)
    var n = target.panels.length
    target.panels.splice(at === undefined || at < 0 ? n : _clamp(at, 0, n), 0, id)
    m[side].active = m[side].tabs.indexOf(target)
    return tidy(m)
}

// A tab of its own for a panel, at `at` among the side's tabs (end if omitted).
function newTab(model, id, side, at) {
    if (!_ok(model, id, side)) return null
    var m = _copy(tidy(model))
    _detach(m, id)
    var tabs = m[side].tabs, i = at === undefined || at < 0 ? tabs.length : _clamp(at, 0, tabs.length)
    tabs.splice(i, 0, { name: NAMES[id], icon: ICONS[id], panels: [id] })
    m[side].active = i
    return tidy(m)
}

// Sends a panel to the shelf.
function leaveOut(model, id) {
    if (!model || PANEL_IDS.indexOf(id) < 0) return null
    var m = _copy(tidy(model))
    _detach(m, id)
    m.shelf.push(id)
    return tidy(m)
}

function removeTab(model, side, i) {
    if (!model || SIDES.indexOf(side) < 0) return null
    var m = _copy(tidy(model)), t = m[side].tabs[i]
    if (!t) return null
    m[side].tabs.splice(i, 1)
    m.shelf = m.shelf.concat(t.panels) // tidy would shelve them anyway; this keeps their order
    return tidy(m)
}

function moveTab(model, side, i, j) {
    if (!model || SIDES.indexOf(side) < 0) return null
    var m = _copy(tidy(model)), tabs = m[side].tabs
    if (!tabs[i] || !tabs[j] || i === j) return null
    tabs.splice(j, 0, tabs.splice(i, 1)[0])
    m[side].active = j
    return tidy(m)
}

function renameTab(model, side, i, name) {
    if (!model || SIDES.indexOf(side) < 0) return null
    var m = _copy(tidy(model)), t = m[side].tabs[i]
    if (!t) return null
    t.name = tabName({ name: name }, t.panels)
    return tidy(m)
}

function setTabIcon(model, side, i, icon) {
    if (!model || SIDES.indexOf(side) < 0) return null
    var m = _copy(tidy(model)), t = m[side].tabs[i]
    if (!t) return null
    t.icon = String(icon || "") || ICONS[t.panels[0]]
    return tidy(m)
}

// An existing user's sidebars -> a model. `enabledWidgets` is sidebar.right.enabledWidgets
// (undefined = the defaults); `features` is { screenTime, pomodoro, todo, notepad } booleans.
// Listed widgets in order become the right tab, the four feature panels follow (hidden by their own
// switch until the feature is on, so turning one on later shows it); other unlisted ones go to the
// shelf, except notifications/media, which move to left tabs when the user had them off on the right.
function migrate(enabledWidgets, features) {
    var f = features || {}, given = list(enabledWidgets)
    var listed = enabledWidgets === undefined || enabledWidgets === null ? DEFAULT_RIGHT : given
    var right = [], seen = {}
    listed.concat(FEATURE_PANELS).forEach(function (p) {
        if (PANEL_IDS.indexOf(p) < 0 || p === "ai" || p === "translator" || seen[p]) return
        seen[p] = true; right.push(p)
    })
    var m = emptyModel()
    m.left.tabs = [{ name: "AI", icon: ICONS.ai, panels: ["ai"] }, { name: "Translator", icon: ICONS.translator, panels: ["translator"] }]
    ;["notifications", "media"].forEach(function (p) {
        if (!seen[p]) m.left.tabs.push({ name: NAMES[p], icon: ICONS[p], panels: [p] })
    })
    if (right.length) m.right.tabs = [{ name: "Controls", icon: "tune", panels: right }]
    return tidy(m)
}

// A stored size outside its limits is clamped; limits: { id: { min, max } }. Non-numbers dropped,
// ids without limits kept.
function clampSizes(sizes, limits) {
    var out = {}, s = sizes || {}, l = limits || {}
    Object.keys(s).forEach(function (id) {
        var v = Number(s[id])
        if (!isFinite(v)) return
        var lim = l[id]
        out[id] = lim ? _clamp(v, lim.min, lim.max) : v
    })
    return out
}

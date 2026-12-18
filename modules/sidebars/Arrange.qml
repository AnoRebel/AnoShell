pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.modules.common
import "../common/panelModel.js" as PM
import "PanelRegistry.js" as Reg

/**
 * The sidebars' panel layout and its edit mode: the model (sidebar.panels, migrated once from
 * sidebar.right.enabledWidgets), sizes and widths, and the drag of a panel between tabs,
 * sidebars and the shelf. Every drop or menu action is one config write.
 * Drag/drop mechanics modelled on dhrruvsharma's EdgeLine ArrangeLayer and EdgeTabEditor
 * (GPL-3.0, https://github.com/dhrruvsharma), reimplemented for AnoShell's two sidebars.
 */
Singleton {
    id: root

    readonly property var _stored: Config.options?.sidebar?.panels
    readonly property bool migrated: PM.isMigrated(_stored)
    // Before the one-time migration has been written, show what it will write.
    readonly property var model: migrated ? PM.tidy(_stored) : PM.migrate(Config.options?.sidebar?.right?.enabledWidgets, _features())
    function _features() {
        const o = Config.options ?? {}
        return { screenTime: o.screenTime?.enable ?? false, pomodoro: o.pomodoro?.enable ?? false, todo: o.todo?.enable ?? false, notepad: o.notepad?.enable ?? false }
    }
    function _migrate() {
        if (!Config.ready || PM.isMigrated(Config.options?.sidebar?.panels)) return
        const m = PM.migrate(Config.options?.sidebar?.right?.enabledWidgets, _features())
        Config.setNestedValue("sidebar.panels", m)
        console.log("[sidebar] panels: built once from sidebar.right.enabledWidgets: left "
            + JSON.stringify(m.left.tabs.map(t => t.panels)) + ", right " + JSON.stringify(m.right.tabs.map(t => t.panels))
            + ", shelf " + JSON.stringify(m.shelf))
    }
    Component.onCompleted: _migrate()
    Connections { target: Config; function onReadyChanged() { root._migrate() } }

    // Turning a feature on in Settings brings its panel out of the shelf (a layout migrated by an
    // earlier build shelved the ones that were off): to the end of the controls sidebar's active tab.
    // Once on, the panel is the user's to shelve. One write.
    readonly property bool _scrOn: Config.options?.screenTime?.enable ?? false
    readonly property bool _pomOn: Config.options?.pomodoro?.enable ?? false
    readonly property bool _todoOn: Config.options?.todo?.enable ?? false
    readonly property bool _noteOn: Config.options?.notepad?.enable ?? false
    on_ScrOnChanged: _featureOn("screenTime", _scrOn)
    on_PomOnChanged: _featureOn("pomodoro", _pomOn)
    on_TodoOnChanged: _featureOn("todo", _todoOn)
    on_NoteOnChanged: _featureOn("notepad", _noteOn)
    function _featureOn(id, on) {
        if (!on || !Config.ready || !migrated || whereIs(id).side !== "shelf") return
        const r = root.model.right
        const m = r.tabs.length ? PM.movePanel(root.model, id, "right", Math.min(r.active, r.tabs.length - 1)) : PM.newTab(root.model, id, "right")
        if (m) { commit(m, "feature on: " + id) }
    }

    // Panel heights ({id: px}) within the registry's limits; `live` holds one being dragged.
    readonly property var sizes: PM.clampSizes(Config.options?.sidebar?.panelSizes, Reg.limits())
    property var liveSize: ({})   // { id: px } while a bottom handle is held
    function sizeOf(id) { return root.liveSize[id] ?? root.sizes[id] ?? -1 }
    function setSize(id, px) {
        const lim = Reg.limits()[id]
        if (!lim) return
        const s = Object.assign({}, Config.options?.sidebar?.panelSizes ?? {})
        s[id] = Math.round(Math.max(lim.min, Math.min(lim.max, px)))
        root.liveSize = ({})
        Config.setNestedValue("sidebar.panelSizes", s)
    }
    function resetSize(id) {
        const s = Object.assign({}, Config.options?.sidebar?.panelSizes ?? {})
        if (!(id in s)) return
        delete s[id]
        Config.setNestedValue("sidebar.panelSizes", s)
    }

    // Sidebar widths (320-640); `liveWidth` holds one being dragged.
    property var liveWidth: ({})
    // Both open on opposite edges, the two sidebars share the screen: each gets at most half of it
    // (while shown only; a lone sidebar keeps its saved width). ponytail: the narrowest screen, not
    // the one they're on; per-screen if sidebars ever open on different screens at once.
    readonly property real maxWidth: {
        const l = Config.options?.sidebar?.leftSide === "right" ? "right" : "left"
        const r = Config.options?.sidebar?.rightSide === "left" ? "left" : "right"
        if (l === r || !GlobalStates.sidebarLeftOpen || !GlobalStates.sidebarRightOpen) return 640
        let w = Infinity
        for (const s of Quickshell.screens) w = Math.min(w, s.width)
        return isFinite(w) ? Math.floor(w / 2) - 16 : 640
    }
    function clampWidth(px) { return Math.min(Reg.clampWidth(px), Math.max(320, root.maxWidth)) }
    function widthOf(side) {
        return clampWidth(root.liveWidth[side] ?? (side === "left" ? Config.options?.sidebar?.leftWidth : Config.options?.sidebar?.rightWidth))
    }
    function setWidth(side, px) {
        root.liveWidth = ({})
        Config.setNestedValue(side === "left" ? "sidebar.leftWidth" : "sidebar.rightWidth", Math.round(clampWidth(px)))
    }

    // One write per change; refused or unchanged models write nothing.
    function commit(m, why) {
        if (!m || JSON.stringify(m) === JSON.stringify(root.model)) return false
        // Written after the current event: the item that asked (a grip, ✕) may be destroyed by it.
        Qt.callLater(() => {
            Config.setNestedValue("sidebar.panels", m)
            console.log("[sidebar] panels saved (" + why + ")")
        })
        return true
    }
    function other(side) { return side === "left" ? "right" : "left" }
    // Actions (also the panel menus and Settings' list editor).
    function toTab(id, side, tab, at) { return commit(PM.movePanel(root.model, id, side, tab, at), "move " + id) }
    function toNewTab(id, side) { return commit(PM.newTab(root.model, id, side), "new tab " + id) }
    function toShelf(id) { return commit(PM.leaveOut(root.model, id), "shelf " + id) }
    function toSide(id, side) {
        const s = root.model[side]
        return s.tabs.length ? toTab(id, side, s.active) : toNewTab(id, side)
    }
    function renameTab(side, i, name) { return commit(PM.renameTab(root.model, side, i, name), "rename tab") }
    function setTabIcon(side, i, icon) { return commit(PM.setTabIcon(root.model, side, i, icon), "tab icon") }
    function removeTab(side, i) { return commit(PM.removeTab(root.model, side, i), "remove tab") }
    function moveTab(side, i, j) { return commit(PM.moveTab(root.model, side, i, j), "move tab") }
    // Switching tabs is a view change, saved so the sidebar reopens on it (not a layout change).
    function setActive(side, i) {
        if (root.model[side].active === i || !root.model[side].tabs[i]) return
        const m = JSON.parse(JSON.stringify(root.model)); m[side].active = i
        // A view change, not an edit: no undo entry (Ctrl+Z in Settings mustn't undo a tab switch).
        Qt.callLater(() => { const r = Config.recordUndo; Config.recordUndo = false; Config.setNestedValue("sidebar.panels", m); Config.recordUndo = r })
    }
    // Where a panel is: { side, tab } or { side: "shelf" }.
    function whereIs(id) {
        for (const s of ["left", "right"])
            for (let t = 0; t < root.model[s].tabs.length; t++)
                if (root.model[s].tabs[t].panels.indexOf(id) >= 0) return { side: s, tab: t }
        return { side: "shelf", tab: -1 }
    }

    // Opens the sidebar holding a panel, on that panel's tab. False if it's on the shelf.
    function showPanel(id) {
        const w = whereIs(id)
        if (w.side === "shelf") return false
        setActive(w.side, w.tab)
        if (w.side === "left") GlobalStates.sidebarLeftOpen = true
        else GlobalStates.sidebarRightOpen = true
        return true
    }

    // ── Edit mode ──
    property bool editing: false
    // Bar popouts close when arranging starts and when a drag starts: a drop never lands under one
    // (they open on hover, which the drag's pointer grab keeps from the bar).
    onEditingChanged: { if (editing) GlobalStates.dismissPopouts(); else cancel(); console.log("[sidebar] arrange " + (editing ? "on" : "off")) }
    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() { root._closed() }
        function onSidebarRightOpenChanged() { root._closed() }
    }
    function _closed() {
        // A sidebar closing mid-drag drops nothing; both closed ends edit mode.
        if (root.dragId && !(root.dragFrom === "left" ? GlobalStates.sidebarLeftOpen : root.dragFrom === "right" ? GlobalStates.sidebarRightOpen : true)) cancel()
        if (!GlobalStates.sidebarLeftOpen && !GlobalStates.sidebarRightOpen) root.editing = false
    }

    // ── The drag ── (points in screen coordinates: window point + the window's origin)
    property string dragId: ""
    property string dragFrom: ""        // the sidebar it started in ("left"/"right")
    property string dragScreen: ""
    property real px: 0
    property real py: 0
    property var target: null           // what a release here would do, or null
    // Hosts by "side:screen"; each answers targetAt(x, y) in its own screen coordinates.
    property var hosts: ({})
    function register(host, on) {
        const h = Object.assign({}, root.hosts), k = host.side + ":" + host.screenName
        if (on) h[k] = host
        else if (h[k] === host) delete h[k]
        root.hosts = h
    }
    function begin(id, from, screen, x, y) {
        GlobalStates.dismissPopouts()
        root.dragId = id; root.dragFrom = from; root.dragScreen = screen
        move(x, y)
    }
    function move(x, y) {
        root.px = x; root.py = y
        root.target = root.dragId ? _hit(x, y) : null
    }
    function _hit(x, y) {
        for (const k in root.hosts) {
            const h = root.hosts[k]
            if (h.screenName !== root.dragScreen || !h.shown) continue
            const t = h.targetAt(x, y)
            if (t) return t
        }
        return null
    }
    function drop() {
        // Hit-tested again at the release: the target sidebar may have closed since the last move.
        const id = root.dragId, t = id ? _hit(root.px, root.py) : null
        cancel()
        if (!id || !t) { console.log("[sidebar] drop: nowhere, nothing moved"); return false }
        switch (t.kind) {
        case "slot": return toTab(id, t.side, t.tab, t.at)
        case "tab": return toTab(id, t.side, t.tab)
        case "newTab": return toNewTab(id, t.side)
        case "shelf": return toShelf(id)
        }
        return false
    }
    function cancel() { root.dragId = ""; root.dragFrom = ""; root.target = null }

    // Load serials: each loaded panel takes one, so a test can tell a re-created panel.
    property int _serial: 0
    function nextSerial() { return ++root._serial }
}

import QtQuick
import qs
import qs.modules.common
import "BarEdit.js" as BarEdit

/**
 * In-place drag on a bar (BarContent): a module into another group at a caret, a module into a
 * gap between groups (a new group there), or a whole group (pressed between its modules) to
 * another place. The group's DragHandler starts it after 8 px, so a plain click still reaches the
 * module. The drop is hit-tested again at the release: off the bar, or with a popout open, it
 * writes nothing. One write per drop.
 * Modelled on dhrruvsharma's TopBar drag (dragCapture, ghost, dropKind merge/spawn, island drag;
 * GPL-3.0, https://github.com/dhrruvsharma), reimplemented for AnoShell's bar groups.
 */
Item {
    id: drag
    required property Item bar      // the BarContent
    anchors.fill: parent
    z: 1000

    property string moduleId: ""    // the module dragged ("" while a whole group is)
    property string groupId: ""     // its group, or the group dragged
    readonly property bool active: groupId !== ""
    property real px: 0             // the pointer, in the bar's coordinates
    property real py: 0
    // What a release here would do: { kind: "merge", gid, before, caret } | { kind: "gap", zone,
    // before, caret } | null (nothing).
    property var target: null
    property var grab: null         // the ghost's picture (ItemGrabResult)
    property real gw: 0
    property real gh: 0
    // Bar popouts stay shut while a drag runs (GlobalStates.barDragging, BarModulePopout); any
    // other popout that opens during it and is still open at the release cancels the drop.
    // (Ones dismissed as it began may still be closing: they don't count.)
    property bool _popOpened: false
    property int _pops: 0
    Connections {
        target: GlobalStates
        enabled: drag.active
        function onPopoutWindowsChanged() {
            if (GlobalStates.popoutWindows.length > drag._pops) drag._popOpened = true
            drag._pops = GlobalStates.popoutWindows.length
        }
    }

    function begin(gid, mid, item, p) {
        if (drag.active) return
        drag._pops = GlobalStates.popoutWindows.length; drag._popOpened = false
        GlobalStates.barDragging = true
        GlobalStates.dismissPopouts()
        drag.groupId = gid; drag.moduleId = mid
        drag.gw = item.width; drag.gh = item.height; drag.grab = null
        item.grabToImage(r => { if (drag.active) drag.grab = r })
        move(p)
    }
    function move(p) {
        drag.px = p.x; drag.py = p.y
        drag.target = drag.active ? resolve(p.x, p.y) : null
    }
    function end() {
        if (!drag.active) return
        const t = resolve(drag.px, drag.py), m = drag.moduleId, g = drag.groupId, popped = drag._popOpened
        cancel()
        if (!t) { console.log("[bar] drop: off the bar, nothing moved"); return }
        if (popped && GlobalStates.popoutWindows.length > 0) { console.log("[bar] drop: a popout is open, nothing moved"); return }
        bar.applyDrop(m, g, t)
    }
    function cancel() {
        if (drag.active) GlobalStates.barDragging = false
        drag.groupId = ""; drag.moduleId = ""; drag.target = null; drag.grab = null; drag._popOpened = false
    }

    // The shown groups, in on-screen order: [{ gid, zone, from, to, item }] along the bar.
    function _rects() {
        const out = []
        for (const g of bar.groupItems()) {
            if (!g.visible || g.hiddenCenter || g.len <= 0) continue
            const from = bar.isVertical ? g.y : g.x
            out.push({ gid: g.gid, zone: g.zone, from: from, to: from + g.len, item: g })
        }
        return out.sort((a, b) => a.from - b.from)
    }
    function resolve(x, y) {
        const at = bar.isVertical ? y : x, across = bar.isVertical ? x : y
        if (across < 0 || across > bar.thickness || at < 0 || at > bar.along) return null
        let rects = drag._rects()
        const src = rects.find(r => r.gid === drag.groupId)
        // A module alone in its group moves like the group.
        const whole = !drag.moduleId || (src && src.item.mods.length === 1)
        if (whole) rects = rects.filter(r => r.gid !== drag.groupId)
        if (drag.moduleId) {
            const over = rects.find(r => at >= r.from && at <= r.to)
            if (over) return _merge(over, at)
        }
        const s = BarEdit.gapSlot(rects.map(r => ({ gid: r.gid, zone: r.zone, from: r.from, to: r.to })), at, bar.along)
        return { kind: "gap", zone: s.zone, before: s.before, caret: at }
    }
    // Into a group at the caret: `before` indexes its list without the dragged module.
    function _merge(r, at) {
        const g = r.item
        const list = g.mods.filter(m => !(g.gid === drag.groupId && m === drag.moduleId))
        let next = null
        for (const m of g.moduleItems()) {
            if (g.gid === drag.groupId && m.modelData === drag.moduleId) continue
            const o = m.mapToItem(bar, 0, 0)
            if (at < (bar.isVertical ? o.y + m.height / 2 : o.x + m.width / 2)) { next = { id: m.modelData, from: bar.isVertical ? o.y : o.x }; break }
        }
        // End groups run from the bar's edge inwards (their list reads right to left).
        const before = g.zone === "end" ? (next ? list.indexOf(next.id) + 1 : 0) : (next ? list.indexOf(next.id) : list.length)
        return { kind: "merge", gid: g.gid, before: before, caret: next ? next.from - 2 : r.to + 2 }
    }

    // ── The ghost and the caret ──
    readonly property real _ga: bar.isVertical ? py : px
    Rectangle {
        // Behind the picture until it is ready (and ringed in the accent all along).
        visible: drag.active
        x: bar.isVertical ? (bar.thickness - width) / 2 : drag.px - width / 2
        y: bar.isVertical ? drag.py - height / 2 : (bar.thickness - height) / 2
        width: drag.gw; height: drag.gh
        radius: Math.min(width, height) / 2
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: Appearance.colors.colPrimary
        opacity: 0.92
        Image {
            anchors.fill: parent
            source: drag.grab ? drag.grab.url : ""
            visible: status === Image.Ready
        }
    }
    Rectangle {
        // The caret: where a module goes in a group; a wider mark at a gap (a new group there).
        visible: drag.active && drag.target !== null
        readonly property bool gap: drag.target?.kind === "gap"
        readonly property real len: gap ? 6 : 3
        x: bar.isVertical ? bar.thickness * 0.15 : (drag.target?.caret ?? 0) - len / 2
        y: bar.isVertical ? (drag.target?.caret ?? 0) - len / 2 : bar.thickness * 0.15
        width: bar.isVertical ? bar.thickness * 0.7 : len
        height: bar.isVertical ? len : bar.thickness * 0.7
        radius: len / 2
        color: Appearance.colors.colPrimary
    }
}

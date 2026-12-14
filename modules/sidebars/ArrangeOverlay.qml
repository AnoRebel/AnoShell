import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import "PanelRegistry.js" as Reg
import "../common/panelModel.js" as PM

/**
 * Edit-mode furniture over a PanelHost: the shelf drawer (hidden panels; drag one out, or click
 * it to add it to this sidebar), the menus (a panel's "Move to…", a new tab, a tab's icon) and
 * the width handle on the sidebar's inner edge (320-640 px, live while dragging).
 * Shelf modelled on dhrruvsharma's ShelfFigure (GPL-3.0, https://github.com/dhrruvsharma).
 */
Item {
    id: overlay
    required property var ph
    readonly property bool editing: Arrange.editing
    readonly property alias shelf: shelfBox
    readonly property alias widthHandle: widthArea

    // ── Menus ──
    property var menuItems: []      // [{ label, icon, run: () => … }]
    property bool menuOpen: false
    onEditingChanged: menuOpen = false
    function _show(items, anchorItem) {
        menuItems = items
        const p = anchorItem.mapToItem(overlay, 0, anchorItem.height)
        menu.x = Math.max(8, Math.min(overlay.width - menu.width - 8, p.x + anchorItem.width - menu.width))
        menu.y = Math.min(p.y + 4, overlay.height - menu.implicitHeight - 8)
        menuOpen = true
    }
    function openMenu(pid, anchorItem) {
        const side = ph.side, m = Arrange.model, items = []
        m[side].tabs.forEach((t, i) => {
            if (t.panels.indexOf(pid) < 0) items.push({ label: "Move to " + t.name, icon: t.icon, run: () => Arrange.toTab(pid, side, i) })
        })
        items.push({ label: "In a new tab", icon: "add", run: () => Arrange.toNewTab(pid, side) })
        items.push({ label: "Move to the other sidebar", icon: "swap_horiz", run: () => Arrange.toSide(pid, Arrange.other(side)) })
        items.push({ label: "To the shelf", icon: "inventory_2", run: () => Arrange.toShelf(pid) })
        if (Arrange.sizes[pid] !== undefined) items.push({ label: "Natural height", icon: "height", run: () => Arrange.resetSize(pid) })
        _show(items, anchorItem)
    }
    function openNewTabMenu(anchorItem) {
        const items = Arrange.model.shelf.map(id => ({ label: Reg.title(id), icon: PM.ICONS[id], run: () => Arrange.toNewTab(id, ph.side) }))
        if (!items.length) items.push({ label: "The shelf is empty: drag a panel here", icon: "info", run: () => {} })
        _show(items, anchorItem)
    }
    function openIconMenu(anchorItem) {
        const i = ph.active
        _show(["tune", "smart_toy", "notifications", "music_note", "translate", "calendar_month", "monitor_heart", "checklist", "timer", "star", "widgets"]
            .map(ic => ({ label: ic.replace(/_/g, " "), icon: ic, run: () => Arrange.setTabIcon(ph.side, i, ic) })), anchorItem)
    }
    function menuDump() {
        if (!menuOpen) return null
        const out = []
        for (let i = 0; i < menuRep.count; i++) out.push({ label: menuItems[i].label, rect: ph._r(menuRep.itemAt(i)) })
        return out
    }
    function chipRects() {
        const out = {}
        for (let i = 0; i < chipRep.count; i++) { const c = chipRep.itemAt(i); if (c) out[c.modelData] = ph._r(c) }
        return out
    }

    // Click outside the menu closes it.
    MouseArea { anchors.fill: parent; visible: overlay.menuOpen; onClicked: overlay.menuOpen = false }
    Rectangle {
        id: menu
        visible: overlay.menuOpen
        z: 10
        width: 240
        implicitHeight: menuCol.implicitHeight + 8
        height: implicitHeight
        radius: Appearance?.rounding.normal ?? 12
        color: Appearance?.colors.colLayer2 ?? "#2B2930"
        border.width: 1
        border.color: Appearance?.colors.colOutlineVariant ?? "#49454F"
        Column {
            id: menuCol
            anchors { fill: parent; margins: 4 }
            Repeater {
                id: menuRep
                model: overlay.menuItems
                RippleButton {
                    required property var modelData
                    width: menuCol.width
                    implicitHeight: 34
                    buttonRadius: Appearance?.rounding.small ?? 6
                    onClicked: { overlay.menuOpen = false; const run = modelData.run; Qt.callLater(run) }
                    contentItem: RowLayout {
                        spacing: 8
                        MaterialSymbol { text: modelData.icon; iconSize: 18; Layout.leftMargin: 6 }
                        StyledText { text: modelData.label; Layout.fillWidth: true; elide: Text.ElideRight }
                    }
                }
            }
        }
    }

    // ── Shelf drawer ──
    Rectangle {
        id: shelfBox
        visible: overlay.editing
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
        height: Math.max(64, shelfFlow.implicitHeight + 34)
        radius: Appearance?.rounding.normal ?? 12
        readonly property bool isTarget: Arrange.target?.kind === "shelf"
        color: isTarget ? (Appearance?.colors.colSecondaryContainer ?? "#4A4458") : (Appearance?.colors.colLayer1 ?? "#2B2930")
        border.width: 1
        border.color: Appearance?.colors.colOutlineVariant ?? "#49454F"
        StyledText {
            anchors { left: parent.left; top: parent.top; margins: 8 }
            text: Arrange.model.shelf.length ? "Shelf: drag a panel out, or click it to add it here" : "Shelf: drop a panel here to hide it"
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            opacity: 0.6
        }
        Flow {
            id: shelfFlow
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8; topMargin: 26 }
            spacing: 6
            Repeater {
                id: chipRep
                model: Arrange.model.shelf
                Rectangle {
                    id: chip
                    required property string modelData
                    implicitWidth: chipRow.implicitWidth + 16
                    implicitHeight: 28
                    radius: 14
                    opacity: Arrange.dragId === modelData ? 0.4 : 1
                    color: Appearance?.colors.colLayer2 ?? "#2B2930"
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol { text: PM.ICONS[chip.modelData] ?? "widgets"; iconSize: 16; anchors.verticalCenter: parent.verticalCenter }
                        StyledText { text: Reg.title(chip.modelData); anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        anchors.fill: parent
                        preventStealing: true
                        cursorShape: Qt.OpenHandCursor
                        property point p0
                        property bool going: false
                        function sp(m) { const g = mapToItem(null, m.x, m.y); return Qt.point(g.x + overlay.ph.originX, g.y + overlay.ph.originY) }
                        onPressed: m => { p0 = Qt.point(m.x, m.y); going = false }
                        onPositionChanged: m => {
                            const s = sp(m)
                            if (!going && Math.hypot(m.x - p0.x, m.y - p0.y) > 6) { going = true; Arrange.begin(chip.modelData, overlay.ph.side, overlay.ph.screenName, s.x, s.y) }
                            else if (going) Arrange.move(s.x, s.y)
                        }
                        onReleased: { if (going) { going = false; Arrange.drop() } else { const id = chip.modelData, side = overlay.ph.side; Qt.callLater(() => Arrange.toSide(id, side)) } }
                        onCanceled: if (going) { going = false; Arrange.cancel() }
                        Component.onDestruction: if (going) Arrange.cancel()
                    }
                }
            }
        }
    }

    // ── Width handle on the inner edge ──
    MouseArea {
        id: widthArea
        visible: overlay.editing
        width: 10
        anchors { top: parent.top; bottom: parent.bottom; topMargin: 60; bottomMargin: 60 }
        x: overlay.ph.edge === "left" ? parent.width - width : 0
        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        property real x0: 0
        property real w0: 0
        function _w(m) {
            const dx = mapToItem(null, m.x, m.y).x - x0
            return Arrange.clampWidth(w0 + (overlay.ph.edge === "left" ? dx : -dx))
        }
        onPressed: m => { x0 = mapToItem(null, m.x, m.y).x; w0 = Arrange.widthOf(overlay.ph.side) }
        onPositionChanged: m => { if (pressed) { const l = {}; l[overlay.ph.side] = _w(m); Arrange.liveWidth = l } }
        onReleased: m => Arrange.setWidth(overlay.ph.side, _w(m))
        onCanceled: Arrange.liveWidth = ({})
        Rectangle {
            anchors.centerIn: parent
            width: 4; height: 48; radius: 2
            color: Appearance?.colors.colPrimary ?? "#65558F"
            opacity: widthArea.containsMouse || widthArea.pressed ? 1 : 0.5
        }
    }
}

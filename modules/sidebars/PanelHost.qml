import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "PanelRegistry.js" as Reg
import "../common/panelModel.js" as PM

/**
 * A sidebar's panels (sidebar.panels[side]): a tab strip (hidden with one tab, outside edit
 * mode) and the active tab's panels in a scrolling column. Only the active tab's panels are
 * loaded. In edit mode (the pencil, or `qs ipc call sidebarLeft|sidebarRight arrange`): each
 * panel gets a grip, a menu and ✕; the strip gets "+ New tab" and the active tab's name, icon
 * and order; the shelf drawer lists hidden panels; the inner edge resizes the sidebar.
 * Tab strip editing modelled on dhrruvsharma's EdgeTabEditor (GPL-3.0, https://github.com/dhrruvsharma).
 */
Item {
    id: host
    required property string side          // "left" (AI & notifications) or "right" (controls)
    property string edge: side              // the screen edge it opens from
    property string screenName: ""
    property var brightnessMonitor: null
    property bool shown: false
    // This window's top-left on the screen, to give drags screen coordinates. Both sidebars'
    // windows cover the screen the same way, so a point means the same in either.
    property real originX: 0
    property real originY: 0

    readonly property string widthClass: Reg.widthClass(host.width)
    readonly property var sideModel: Arrange.model[side]
    readonly property var tabs: sideModel.tabs
    readonly property int active: sideModel.active
    readonly property bool editing: Arrange.editing
    // Kept as the same array while the ids don't change, so the column isn't rebuilt.
    property var panels: []
    readonly property var _panelsNow: tabs[active]?.panels ?? []
    on_PanelsNowChanged: if (JSON.stringify(_panelsNow) !== JSON.stringify(panels)) panels = _panelsNow
    Component.onCompleted: { panels = _panelsNow; Arrange.register(host, true) }
    Component.onDestruction: Arrange.register(host, false)
    onScreenNameChanged: Arrange.register(host, true)

    function close() { if (side === "left") GlobalStates.sidebarLeftOpen = false; else GlobalStates.sidebarRightOpen = false }
    function openMenu(pid, anchorItem) { overlay.openMenu(pid, anchorItem) }

    // ── Hit testing (screen coordinates) for the drag ──
    function _local(item, sx, sy) { return item.mapFromItem(null, sx - originX, sy - originY) }
    function _in(item, sx, sy) {
        if (!item || !item.visible) return false
        const p = _local(item, sx, sy)
        return p.x >= 0 && p.y >= 0 && p.x <= item.width && p.y <= item.height
    }
    function targetAt(sx, sy) {
        if (!_in(host, sx, sy)) return null
        if (_in(overlay.shelf, sx, sy)) return { kind: "shelf" }
        if (_in(newTabBtn, sx, sy)) return { kind: "newTab", side: side }
        for (let i = 0; i < tabRep.count; i++)
            if (_in(tabRep.itemAt(i), sx, sy)) return { kind: "tab", side: side, tab: i }
        if (_in(flick, sx, sy)) {
            if (!tabs.length) return { kind: "newTab", side: side }
            const y = _local(column, sx, sy).y
            let at = 0
            for (let j = 0; j < slotRep.count; j++) {
                const s = slotRep.itemAt(j)
                if (s && s.visible && s.y + s.height / 2 < y) at = j + 1
            }
            return { kind: "slot", side: side, tab: active, at: at }
        }
        return null
    }

    // ── For the rig test (`sidebarLeft layout`): rects are [x, y, w, h] on the screen ──
    function _r(it) {
        if (!it || !it.visible) return null
        const p = it.mapToItem(null, 0, 0)
        return [Math.round(p.x + originX), Math.round(p.y + originY), Math.round(it.width), Math.round(it.height)]
    }
    function dump() {
        const loaded = []
        for (let j = 0; j < slotRep.count; j++) {
            const s = slotRep.itemAt(j)
            if (s) loaded.push({ id: s.pid, serial: s.serial, rect: _r(s), content: _r(s.contentItem), barBottom: s.barBottom, inset: s.inset, grip: _r(s.grip), size: _r(s.sizeGrip), menu: _r(s.menuButton) })
        }
        const tabRects = []
        for (let i = 0; i < tabRep.count; i++) tabRects.push(_r(tabRep.itemAt(i)))
        const hp = hover.point.position, hw = host.mapToItem(null, hp.x, hp.y)
        return {
            side: side, editing: editing, width: Math.round(host.width), widthClass: widthClass,
            tabs: tabs.map(t => t.panels), names: tabs.map(t => t.name), icons: tabs.map(t => t.icon), active: active,
            shelf: Arrange.model.shelf, loaded: loaded, tabRects: tabRects, newTab: _r(newTabBtn), pencil: _r(pencilBtn),
            shelfRect: _r(overlay.shelf), shelfChips: overlay.chipRects(), widthHandle: _r(overlay.widthHandle),
            menu: overlay.menuDump(), hover: hover.hovered ? [Math.round(hw.x + originX), Math.round(hw.y + originY)] : null,
            dragging: Arrange.dragId, target: Arrange.target, popouts: GlobalStates.popoutWindows.length
        }
    }
    HoverHandler { id: hover }

    // Panels fade in top to bottom as the sidebar opens (one shared clock; opacity only, so
    // nothing re-lays out or renders offscreen).
    property real _enter: 1
    NumberAnimation { id: enterAnim; target: host; property: "_enter"; from: 0; to: 1; duration: AnimationConfig.scaledDuration(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
    onShownChanged: if (shown && AnimationConfig.transitions) Qt.callLater(host._staggerIn)
    function _staggerIn() {
        const cards = []
        for (let j = 0; j < slotRep.count; j++) { const s = slotRep.itemAt(j); if (s && s.visible) cards.push(s) }
        const step = 0.5 / Math.max(1, cards.length)
        cards.forEach((c, i) => { c.opacity = Qt.binding(() => Math.max(0, Math.min(1, (host._enter - i * step) / 0.5))) })
        enterAnim.restart()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        anchors.bottomMargin: 10 + (host.editing ? overlay.shelf.height + 8 : 0)
        spacing: 10

        // Header: tabs (hidden with one tab outside edit mode), + New tab, arrange, close.
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                id: tabRep
                model: host.tabs.length > 1 || host.editing ? host.tabs : []
                GroupButton {
                    id: tabBtn
                    required property var modelData
                    required property int index
                    readonly property bool isTarget: Arrange.target?.kind === "tab" && Arrange.target.side === host.side && Arrange.target.tab === index
                    label: host.tabs.length > 3 && host.width < 420 && index !== host.active ? "" : modelData.name
                    iconName: modelData.icon
                    toggled: index === host.active || isTarget
                    onClicked: Arrange.setActive(host.side, index)
                    Layout.fillWidth: true
                    Rectangle {
                        visible: tabBtn.modelData.panels.indexOf("notifications") >= 0 && Notifications.unread > 0
                        anchors { top: parent.top; right: parent.right; margins: -2 }
                        width: 16; height: 16; radius: 8
                        color: Appearance?.colors.colPrimary ?? "#65558F"
                        StyledText {
                            anchors.centerIn: parent
                            text: Notifications.unread > 9 ? "9+" : `${Notifications.unread}`
                            font.pixelSize: Appearance.font.pixelSize.smallest; color: Appearance?.m3colors.m3onPrimary ?? "white"
                        }
                    }
                }
            }
            GroupButton {
                id: newTabBtn
                visible: host.editing
                label: "New tab"
                iconName: "add"
                toggled: Arrange.target?.kind === "newTab" && Arrange.target.side === host.side
                onClicked: overlay.openNewTabMenu(newTabBtn)
            }
            Item { Layout.fillWidth: !tabRep.count; visible: !tabRep.count }
            ToolbarButton {
                id: pencilBtn
                iconName: host.editing ? "check" : "edit"
                iconSize: 18
                toolTipText: host.editing ? "Done" : "Arrange panels"
                onClicked: {
                    if (host.editing) { Arrange.editing = false; return }
                    Arrange.editing = true
                    // The other sidebar opens too, unless it shares this one's edge.
                    const otherSide = edgeOf(host.side === "left" ? "right" : "left")
                    if (otherSide !== host.edge) {
                        if (host.side === "left") GlobalStates.sidebarRightOpen = true; else GlobalStates.sidebarLeftOpen = true
                    }
                }
                function edgeOf(s) {
                    return s === "left" ? (Config.options?.sidebar?.leftSide === "right" ? "right" : "left")
                                        : (Config.options?.sidebar?.rightSide === "left" ? "left" : "right")
                }
            }
            ToolbarButton { iconName: "close"; iconSize: 18; toolTipText: "Close"; onClicked: host.close() }
        }

        // The active tab, in edit mode: name, icon, order, remove.
        RowLayout {
            Layout.fillWidth: true
            visible: host.editing && host.tabs.length > 0
            spacing: 4
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                radius: Appearance?.rounding.small ?? 6
                color: Appearance?.colors.colLayer2 ?? "#2B2930"
                TextInput {
                    id: nameInput
                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Appearance?.colors.colOnLayer2 ?? "#E6E1E5"
                    font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                    maximumLength: 24
                    selectByMouse: true
                    // Re-bound after an edit: typing breaks the binding, and another tab must show its own name.
                    function rebind() { text = Qt.binding(() => host.tabs[host.active]?.name ?? "") }
                    Component.onCompleted: rebind()
                    onEditingFinished: { Arrange.renameTab(host.side, host.active, text); rebind() }
                }
            }
            ToolbarButton {
                id: iconBtn
                iconName: host.tabs[host.active]?.icon ?? "widgets"; iconSize: 18; toolTipText: "Tab icon"
                onClicked: overlay.openIconMenu(iconBtn)
            }
            ToolbarButton { iconName: "chevron_left"; iconSize: 18; toolTipText: "Move tab left"; enabled: host.active > 0; onClicked: Arrange.moveTab(host.side, host.active, host.active - 1) }
            ToolbarButton { iconName: "chevron_right"; iconSize: 18; toolTipText: "Move tab right"; enabled: host.active < host.tabs.length - 1; onClicked: Arrange.moveTab(host.side, host.active, host.active + 1) }
            ToolbarButton { iconName: "delete"; iconSize: 18; toolTipText: "Remove tab (its panels go to the shelf)"; onClicked: Arrange.removeTab(host.side, host.active) }
        }

        StyledFlickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: column.height
            clip: true
            interactive: !Arrange.dragId

            ColumnLayout {
                id: column
                width: flick.width
                height: Math.max(flick.height, implicitHeight)
                spacing: 10

                Repeater {
                    id: slotRep
                    model: host.panels
                    PanelSlot { ph: host }
                }
                StyledText {
                    visible: !host.tabs.length
                    Layout.fillWidth: true
                    Layout.topMargin: 40
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    opacity: 0.6
                    text: host.editing ? "Drop a panel here, or pick one from the shelf" : "No panels here. Press the pencil to add some"
                }
                Item { Layout.fillHeight: true; visible: host.tabs.length > 0 }
            }

            // Where a dragged panel would go.
            Rectangle {
                readonly property var t: Arrange.target
                visible: !!t && t.kind === "slot" && t.side === host.side
                x: 0; width: column.width; height: 3; radius: 1.5
                color: Appearance?.colors.colPrimary ?? "#65558F"
                y: {
                    if (!visible) return 0
                    const s = slotRep.itemAt(Math.min(t.at, slotRep.count - 1))
                    if (!s) return 0
                    return (t.at >= slotRep.count ? s.y + s.height + 4 : s.y - 6)
                }
            }
        }
    }

    ArrangeOverlay {
        id: overlay
        anchors.fill: parent
        ph: host
    }
}

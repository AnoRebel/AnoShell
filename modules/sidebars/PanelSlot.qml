import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "PanelRegistry.js" as Reg
import "../common/panelModel.js" as PM

/**
 * One panel in a sidebar's column: its content (loaded by id from the registry) and, in edit
 * mode, its chrome: a grip to drag it, a menu, ✕ (to the shelf) and a bottom handle for its
 * height within the registry's limits. Resizing never re-creates the content.
 * Edit chrome modelled on dhrruvsharma's EdgePanelChip (GPL-3.0, https://github.com/dhrruvsharma).
 */
Item {
    id: slot
    required property string modelData
    required property int index
    required property var ph
    readonly property string pid: modelData
    readonly property var def: Reg.def(pid) ?? ({ url: "", minH: 40, maxH: 400 })
    readonly property bool editing: Arrange.editing
    readonly property bool gateOn: {
        const g = def.gate
        if (!g) return true
        if (g === "player") return MprisController.activePlayer != null
        const k = g.split(".")
        return Config.options?.[k[0]]?.[k[1]] ?? false
    }
    readonly property real size: Reg.resizable(pid) ? Arrange.sizeOf(pid) : -1
    readonly property bool sized: size >= 0
    readonly property bool fills: !!def.fill && !sized
    readonly property real natural: loader.item ? loader.implicitHeight : 0
    readonly property alias serial: loader.serial
    readonly property alias grip: gripArea
    readonly property alias sizeGrip: sizeArea
    readonly property alias menuButton: menuBtn
    readonly property alias contentItem: loader
    // Arranging, the content sits below the grip bar (4 + 30 + 4 px) instead of under it.
    property real inset: editing ? 38 : 0
    Behavior on inset { animation: Appearance.animation.elementMove.numberAnimation.createObject(this) }
    readonly property real barBottom: 38

    visible: gateOn || editing
    Layout.fillWidth: true
    Layout.fillHeight: visible && fills
    // Arranging, every panel is at least tall enough for its grip bar.
    readonly property real _least: editing ? 40 : 0
    Layout.minimumHeight: !visible ? 0 : !gateOn ? 44 + inset : fills ? def.minH : _least
    Layout.preferredHeight: !visible ? 0 : !gateOn ? 44 + inset : Math.max(_least, (sized ? size : fills ? def.minH : natural) + (fills ? 0 : inset))

    Flickable {
        id: fl
        anchors { fill: parent; topMargin: slot.inset }
        clip: slot.sized || slot.fills
        interactive: slot.sized && !slot.editing && contentHeight > height + 1
        contentHeight: slot.def.fill ? height : slot.natural
        boundsBehavior: Flickable.StopAtBounds

        Loader {
            id: loader
            property int serial: 0
            width: fl.width
            height: slot.def.fill ? fl.height : implicitHeight
            active: slot.gateOn && slot.def.url !== ""
            source: slot.def.url ? Qt.resolvedUrl(slot.def.url) : ""
            onLoaded: {
                serial = Arrange.nextSerial()
                if ("brightnessMonitor" in item) item.brightnessMonitor = Qt.binding(() => slot.ph.brightnessMonitor)
                if ("widthClass" in item) item.widthClass = Qt.binding(() => slot.ph.widthClass)
                // Live data only while the sidebar holding it is shown (either sidebar may).
                if ("sidebarShown" in item) item.sidebarShown = Qt.binding(() => slot.ph.shown)
                if (slot.pid === "screenTime") item.live = Qt.binding(() => slot.ph.shown)
            }
        }
    }

    // Placeholder for a panel that has nothing to show (no player, feature off): edit mode only.
    StyledText {
        visible: !slot.gateOn
        anchors { left: parent.left; leftMargin: 40; verticalCenter: parent.verticalCenter; verticalCenterOffset: slot.inset / 2 }
        text: Reg.title(slot.pid) + (slot.def.gate === "player" ? " (nothing playing)" : " (off: turn it on in Settings)")
        opacity: 0.6
    }

    // ── Edit chrome ──
    Rectangle {
        id: chrome
        anchors.fill: parent
        visible: slot.editing
        radius: Appearance?.rounding.normal ?? 12
        color: Qt.rgba(0, 0, 0, Arrange.dragId === slot.pid ? 0.45 : 0.18)
        border.width: 1
        border.color: Appearance?.colors.colPrimary ?? "#65558F"
        // The panel underneath doesn't take clicks while arranging.
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = false }

        Rectangle {
            id: bar
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 4 }
            height: 30
            radius: Appearance?.rounding.small ?? 6
            color: Appearance?.colors.colLayer2 ?? "#2B2930"

            MouseArea {
                id: gripArea
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: menuBtn.left }
                preventStealing: true
                cursorShape: going ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point p0
                property bool going: false
                function screenPoint(m) { const g = gripArea.mapToItem(null, m.x, m.y); return Qt.point(g.x + slot.ph.originX, g.y + slot.ph.originY) }
                onPressed: m => { p0 = Qt.point(m.x, m.y); going = false }
                onPositionChanged: m => {
                    const s = screenPoint(m)
                    if (!going && Math.hypot(m.x - p0.x, m.y - p0.y) > 6) { going = true; Arrange.begin(slot.pid, slot.ph.side, slot.ph.screenName, s.x, s.y) }
                    else if (going) Arrange.move(s.x, s.y)
                }
                onReleased: if (going) { going = false; Arrange.drop() }
                onCanceled: if (going) { going = false; Arrange.cancel() }
                // Destroyed mid-drag (its tab switched, the sidebar released): no drag left behind.
                Component.onDestruction: if (going) Arrange.cancel()

                Row {
                    anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    MaterialSymbol { text: "drag_indicator"; iconSize: 18; color: Appearance?.colors.colOnLayer2 ?? "#E6E1E5"; anchors.verticalCenter: parent.verticalCenter }
                    MaterialSymbol { text: PM.ICONS[slot.pid] ?? "widgets"; iconSize: 16; color: Appearance?.colors.colOnLayer2 ?? "#E6E1E5"; anchors.verticalCenter: parent.verticalCenter }
                    StyledText { text: Reg.title(slot.pid); anchors.verticalCenter: parent.verticalCenter; font.weight: Font.DemiBold }
                }
            }
            ToolbarButton {
                id: menuBtn
                anchors { right: closeBtn.left; verticalCenter: parent.verticalCenter }
                iconName: "more_vert"; iconSize: 18; toolTipText: "Move to…"
                onClicked: slot.ph.openMenu(slot.pid, menuBtn)
            }
            ToolbarButton {
                id: closeBtn
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                iconName: "close"; iconSize: 18; toolTipText: "To the shelf"
                onClicked: Arrange.toShelf(slot.pid)
            }
        }

        // Bottom handle: the panel's height, live while dragging, written on release.
        MouseArea {
            id: sizeArea
            visible: Reg.resizable(slot.pid) && slot.gateOn
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 10
            preventStealing: true
            cursorShape: Qt.SizeVerCursor
            property real y0: 0
            property real h0: 0
            function _h(m) { return Math.max(slot.def.minH, Math.min(slot.def.maxH, h0 + sizeArea.mapToItem(null, m.x, m.y).y - y0)) }
            property bool moved: false
            onPressed: m => { y0 = sizeArea.mapToItem(null, m.x, m.y).y; h0 = slot.height - slot.inset; moved = false }
            onPositionChanged: m => {
                if (!pressed) return
                if (Math.abs(sizeArea.mapToItem(null, m.x, m.y).y - y0) > 2) moved = true
                if (moved) { const l = {}; l[slot.pid] = _h(m); Arrange.liveSize = l }
            }
            // A click without a drag sets nothing (it would pin the height, and end a fill).
            onReleased: m => { if (moved) Arrange.setSize(slot.pid, _h(m)); else Arrange.liveSize = ({}) }
            onCanceled: Arrange.liveSize = ({})
            Rectangle {
                anchors.centerIn: parent
                width: 36; height: 4; radius: 2
                color: Appearance?.colors.colPrimary ?? "#65558F"
            }
        }
    }
}

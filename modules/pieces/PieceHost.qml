import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "../../lockscreens/newspaper"

// Ported from dhrruvsharma's WidgetFrame (https://github.com/dhrruvsharma, GPL-3.0).


/**
 * One placed piece: its card (unless the manifest says frame: false) and
 * its QML, loaded from the registry. A piece that's missing, broken or
 * fails to load shows why in its place; the others are unaffected.
 *
 * The piece's root item gets `ctx` (live, screenName, cell) and `settings`
 * (the placed piece's settings over the manifest's defaults).
 *
 * In edit mode the card can be dragged (it lands on the free spot nearest
 * where it's let go), resized from its corner (pushing its neighbours aside;
 * it stops at the last size that fits), removed, or have its settings
 * opened. While it moves, a shape shows where it will land and the
 * neighbours it would push move there. Right-click enters edit mode.
 *
 * A piece whose manifest has `dressing` (clock, media, system, lyrics; `frame: false` in it keeps
 * the card as the Look has it, for the clock and lyrics, which his themes set bare) is handed
 * the active desktop theme's widget dressing (services/DesktopThemes.qml
 * `dressing`: frame, bar, art, fonts, label style and wording) as its
 * `dressing` property, null while no theme or its Dressing part is on, and then
 * looks exactly as it always did. The host draws the frame (chamfer, console
 * or neon) in the card's place, with the piece's title in it.
 */
Item {
    id: host
    property var placed // { uid, id, x, y, w, h, settings }
    property var ctx
    // { originX, originY, step, gap, cols, rows, screenName } from the layer
    property var grid
    property bool editing: false
    property bool selected: false   // the one the arrow keys move (edit mode)
    signal openSettings(var host)
    signal picked()
    // Where it takes input (the layer's mask collects these).
    readonly property Region region: Region { item: host }

    readonly property var entry: Pieces.entries[host.placed?.id ?? ""] ?? null
    readonly property var problems: Pieces.errorsOf(host.placed?.id ?? "")
    readonly property var settings: {
        const s = {}
        for (const d of host.entry?.settings ?? []) if (d.key) s[d.key] = d.default
        return Object.assign(s, host.placed?.settings ?? {})
    }

    // The theme's widget dressing, for the pieces that take it (null: none, the piece as always).
    readonly property var dressing: host.entry?.dressing ? DesktopThemes.dressing : null
    // The frame it puts the card in (only for a piece that has a card, and takes it: dressing.frame isn't false).
    readonly property string dressFrame: host.dressing && host.entry.frame && host.entry.dressing.frame !== false ? host.dressing.frame : ""
    readonly property string dressTitle: {
        const t = host.entry?.dressing?.title
        return host.dressFrame && t ? (host.dressing.labels[t] ?? host.entry.dressing.fallback ?? "") : ""
    }
    // Room the frame takes above the piece: the console's tab straddles its top edge, the title sits in the others.
    readonly property real dressTop: host.dressFrame === "console" ? 10 : host.dressFrame && host.dressTitle ? titleText.implicitHeight + 8 + host.ruleRoom : 0
    // A clipping's heavy rule over its kicker (Broadsheet).
    readonly property real ruleRoom: host.dressFrame === "clipping" ? 8 : 0
    // A clipping's own cut, curl, age and tape, the same each session (his WidgetFrame paperDraw, seeded by the piece's uid).
    readonly property real paperSeed: {
        const t = String(host.placed?.uid ?? "")
        let h = 17
        for (let i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) % 7919
        return h / 79.19
    }
    function paperDraw(k: int): real { const x = Math.sin(host.paperSeed * 12.9898 + k * 78.233) * 43758.5453; return x - Math.floor(x) }

    Component.onCompleted: Pieces.hosts[host.placed.uid] = host
    Component.onDestruction: if (Pieces.hosts[host.placed.uid] === host) delete Pieces.hosts[host.placed.uid]
    // Rig tests (pieces dressed): the dressing as the host and its piece have it.
    function report(): var {
        const d = loader.item?.dressing
        return { id: host.placed.id, frame: host.dressFrame, title: host.dressTitle, dressing: host.dressing ? { bar: host.dressing.bar, art: host.dressing.art, font: host.dressing.font, labelCase: host.dressing.labelCase } : null,
                 piece: d === undefined ? "none" : d ? d.font : null,
                 rows: typeof loader.item?.rows === "function" ? loader.item.rows() : null }
    }

    // While dragging or resizing: the offset from the placed cell geometry.
    property real dx: 0
    property real dy: 0
    property real dw: 0
    property real dh: 0
    // Where it sits: placed, or where another piece's drag would push it.
    readonly property var cell: {
        const p = Pieces.preview
        if (host.editing && p && p.screen === host.grid.screenName && p.uid !== host.placed.uid)
            return p.page.find(o => o.uid === host.placed.uid) ?? host.placed
        return host.placed
    }
    x: host.grid.originX + host.cell.x * host.grid.step + host.dx
    y: host.grid.originY + host.cell.y * host.grid.step + host.dy
    width: Math.max(host.grid.step - host.grid.gap, host.cell.w * host.grid.step - host.grid.gap + host.dw)
    height: Math.max(host.grid.step - host.grid.gap, host.cell.h * host.grid.step - host.grid.gap + host.dh)
    z: host.dragging ? 10 : 0
    readonly property bool dragging: moveArea.pressed || resizeArea.pressed
    // Pushed aside, snapping in, a key move: animated (not under the pointer).
    Behavior on x { enabled: host.editing && !host.dragging; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on y { enabled: host.editing && !host.dragging; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on width { enabled: host.editing && !host.dragging; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on height { enabled: host.editing && !host.dragging; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }

    // The cell geometry the current drag/resize would land on.
    readonly property var target: ({
        x: Math.round((host.x - host.grid.originX) / host.grid.step),
        y: Math.round((host.y - host.grid.originY) / host.grid.step),
        w: Math.max(1, Math.round((host.width + host.grid.gap) / host.grid.step)),
        h: Math.max(1, Math.round((host.height + host.grid.gap) / host.grid.step))
    })
    readonly property string mode: moveArea.pressed ? "drop" : resizeArea.pressed ? "resize" : ""
    // The page as the drag would leave it (null: nowhere fits) and this piece's spot in it.
    readonly property var plan: !host.editing || !host.mode ? null
        : Pieces.plan(host.grid.screenName, host.placed.uid, host.mode,
                      host.mode === "drop" ? host.target.x : host.target.w,
                      host.mode === "drop" ? host.target.y : host.target.h, host.grid.cols, host.grid.rows)
    readonly property var landing: host.plan?.find(o => o.uid === host.placed.uid) ?? null
    onPlanChanged: {
        if (host.plan) Pieces.preview = { screen: host.grid.screenName, uid: host.placed.uid, page: host.plan }
        else if (Pieces.preview?.uid === host.placed.uid) Pieces.preview = null
    }
    function commit(mode) {
        const t = host.target
        Pieces.preview = null
        Pieces.place(host.grid.screenName, host.placed.uid, mode, mode === "drop" ? t.x : t.w, mode === "drop" ? t.y : t.h, host.grid.cols, host.grid.rows)
        host.dx = 0; host.dy = 0; host.dw = 0; host.dh = 0
    }

    // Where it will land, under the card being dragged.
    Rectangle {
        z: -1
        visible: !!host.landing
        x: host.grid.originX + (host.landing?.x ?? 0) * host.grid.step - host.x
        y: host.grid.originY + (host.landing?.y ?? 0) * host.grid.step - host.y
        width: (host.landing?.w ?? 1) * host.grid.step - host.grid.gap
        height: (host.landing?.h ?? 1) * host.grid.step - host.grid.gap
        radius: Appearance.rounding.large
        color: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.22)
        border.width: 2
        border.color: Appearance.colors.colPrimary
    }

    // The card, in the active look's material (fill or glass, stroke, texture).
    SurfaceMaterial {
        anchors.fill: parent
        visible: (!host.entry || host.entry.frame || loader.status !== Loader.Ready) && !host.dressFrame
        surface: "piece"
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer1
        textColor: Appearance.colors.colOnLayer1
    }

    // The theme's frame (HUD chamfer, Terminal console, Neon Noir neon), his WidgetFrame.
    DressedTag {
        anchors.fill: parent
        anchors.topMargin: host.dressFrame === "console" ? 10 : 0
        visible: host.dressFrame === "chamfer" || host.dressFrame === "neon"
        kind: host.dressFrame === "chamfer" || host.dressFrame === "neon" ? host.dressFrame : ""
        cut: host.dressFrame === "neon" ? 18 : 14
        // The theme's fillAlpha (dressing) or his: HUD .68, Neon Noir .8.
        readonly property real fillAlpha: (host.dressing?.fillAlpha ?? -1) >= 0 ? host.dressing.fillAlpha : host.dressFrame === "neon" ? 0.8 : 0.68
        fill: host.dressFrame === "neon" ? Qt.rgba(Appearance.m3colors.m3background.r * 0.65, Appearance.m3colors.m3background.g * 0.65, Appearance.m3colors.m3background.b * 0.65, fillAlpha)
            : Qt.rgba(Appearance.m3colors.m3background.r, Appearance.m3colors.m3background.g, Appearance.m3colors.m3background.b, fillAlpha)
        line: host.dressFrame === "neon" ? (host.dressing?.accent ?? "transparent") : Qt.rgba(host.dressing?.accent.r ?? 0, host.dressing?.accent.g ?? 0, host.dressing?.accent.b ?? 0, 0.35)
        mark: (host.dressFrame === "neon" ? host.dressing?.accent2 : host.dressing?.accent) ?? "transparent"
        glow: host.dressing?.accent ?? "transparent"
    }
    Rectangle {
        // Neon Noir's tab on the frame's left edge.
        visible: host.dressFrame === "neon"
        x: 1; y: (host.dressing?.pad ?? 0) - 2; width: 3; height: 24
        color: host.dressing?.accent ?? "transparent"
    }
    Rectangle {
        // Terminal's console box, its title on a tab over the top edge.
        visible: host.dressFrame === "console"
        anchors.fill: parent
        anchors.topMargin: 10
        color: Qt.rgba(Appearance.m3colors.m3background.r, Appearance.m3colors.m3background.g, Appearance.m3colors.m3background.b, (host.dressing?.fillAlpha ?? -1) >= 0 ? host.dressing.fillAlpha : 0.8)
        border.width: 1
        border.color: Qt.rgba(host.dressing?.accent.r ?? 0, host.dressing?.accent.g ?? 0, host.dressing?.accent.b ?? 0, 0.45)
        Rectangle {
            x: 16; y: -10
            visible: host.dressTitle.length > 0
            width: tabText.implicitWidth + 18; height: 20
            color: Appearance.m3colors.m3background
            border.width: 1
            border.color: parent.border.color
            Text {
                id: tabText
                anchors.centerIn: parent
                text: host.dressTitle
                font.family: host.dressing?.mono ?? ""
                font.pixelSize: 12
                font.weight: Font.Medium
                color: host.dressing?.accent ?? "transparent"
            }
        }
    }
    // Broadsheet's clipping: a sheet of newsprint (the Extra! Extra! lock screen's Newsprint, his
    // WidgetFrame clipping), taped up, its title a kicker under a heavy rule. Only built for it.
    Loader {
        id: clipping
        anchors.fill: parent
        active: host.dressFrame === "clipping"
        sourceComponent: Newsprint {
            seed: host.paperSeed
            age: 0.25 + 0.4 * host.paperDraw(6)
            tape: 1 + Math.floor(host.paperDraw(1) * 3.999)
            lift: 0.45 + 0.5 * host.paperDraw(2)
            liftCorner: tape === 3 ? (host.paperDraw(3) < 0.5 ? 1 : 2) : tape === 4 ? (host.paperDraw(3) < 0.5 ? 0 : 3) : (host.paperDraw(3) < 0.5 ? 2 : 3)
            Rectangle {
                visible: host.dressTitle.length > 0
                x: host.dressing?.pad ?? 0
                y: host.dressing?.pad ?? 0
                width: parent.width - 2 * x
                height: 3
                color: host.dressing?.ink ?? "transparent"
            }
        }
    }
    Text {
        id: titleText
        x: (host.dressing?.pad ?? 0) + (host.dressFrame === "neon" ? 4 : 0)
        y: (host.dressing?.pad ?? 0) + host.ruleRoom
        visible: host.dressTitle.length > 0 && host.dressFrame !== "console"
        text: (host.dressFrame === "chamfer" ? "▸ " : "") + (host.dressing?.labelCase === "upper" ? host.dressTitle.toUpperCase() : host.dressing?.labelCase === "lower" ? host.dressTitle.toLowerCase() : host.dressTitle)
        font.family: host.dressing?.ui ?? ""
        font.pixelSize: host.dressFrame === "neon" ? 15 : 11
        font.weight: host.dressFrame === "chamfer" ? Font.Bold : host.dressFrame === "neon" ? Font.Normal : Font.Medium
        font.letterSpacing: host.dressing?.labelSpacing ?? 0
        font.capitalization: host.dressing?.labelCase === "small" ? Font.SmallCaps : Font.MixedCase
        color: host.dressing?.labelColor ?? "transparent"
    }

    Loader {
        id: loader
        anchors.fill: parent
        anchors.margins: host.dressFrame ? host.dressing.pad : host.entry?.frame === false ? 0 : 12
        anchors.topMargin: host.dressFrame ? host.dressing.pad + host.dressTop : (host.entry?.frame === false ? 0 : 12)
        asynchronous: true
        active: host.problems.length === 0
        source: host.problems.length === 0 ? host.entry.url : ""
        onLoaded: {
            if (item.hasOwnProperty("ctx")) item.ctx = Qt.binding(() => host.ctx)
            if (item.hasOwnProperty("settings")) item.settings = Qt.binding(() => host.settings)
            if (item.hasOwnProperty("dressing")) item.dressing = Qt.binding(() => host.dressing)
        }
    }
    // The clipping's ink, light, creases and tape, over its print.
    Loader {
        anchors.fill: parent
        active: clipping.active && clipping.item !== null
        sourceComponent: NewsprintInk { sheet: clipping.item }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        visible: host.problems.length > 0 || loader.status === Loader.Error
        spacing: 4
        MaterialSymbol { text: "broken_image"; iconSize: 22; color: Appearance.colors.colError }
        StyledText {
            Layout.fillWidth: true; Layout.fillHeight: true
            wrapMode: Text.Wrap; elide: Text.ElideRight
            text: !host.entry ? `"${host.placed?.id}" isn't installed`
                : host.problems.length ? `${host.entry.name}: ${host.problems.join("; ")}`
                : `${host.entry.name} didn't load`
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
    }

    // Right-click: edit the pieces.
    TapHandler {
        enabled: !host.editing
        acceptedButtons: Qt.RightButton
        onTapped: Pieces.editing = true
    }

    // ── Edit mode ───────────────────────────────────────────────────────
    Item {
        id: editLayer
        anchors.fill: parent
        visible: host.editing
        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.large
            color: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.12)
            border.width: host.selected ? 4 : 2
            border.color: Appearance.colors.colPrimary
        }
        // Drag anywhere on the card to move it.
        MouseArea {
            id: moveArea
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property point start
            onPressed: mouse => { start = mapToItem(null, mouse.x, mouse.y); host.picked() }
            onPositionChanged: mouse => {
                const p = mapToItem(null, mouse.x, mouse.y)
                host.dx += p.x - start.x; host.dy += p.y - start.y
                start = p
            }
            onReleased: host.commit("drop")
        }
        Row {
            anchors { top: parent.top; right: parent.right; margins: 6 }
            spacing: 4
            EditButton { glyph: "tune"; tip: "Settings"; visible: (host.entry?.settings ?? []).length > 0; onClicked: host.openSettings(host) }
            EditButton { glyph: "close"; tip: "Remove"; onClicked: Pieces.remove(host.grid.screenName, host.placed.uid) }
        }
        // Resize from the corner.
        Rectangle {
            anchors { right: parent.right; bottom: parent.bottom; margins: 4 }
            width: 22; height: 22; radius: 6
            color: Appearance.colors.colPrimary
            MaterialSymbol { anchors.centerIn: parent; text: "open_in_full"; iconSize: 14; rotation: 90; color: Appearance.colors.colOnPrimary }
            MouseArea {
                id: resizeArea
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.SizeFDiagCursor
                property point start
                onPressed: mouse => { start = mapToItem(null, mouse.x, mouse.y); host.picked() }
                onPositionChanged: mouse => {
                    const p = mapToItem(null, mouse.x, mouse.y)
                    host.dw += p.x - start.x; host.dh += p.y - start.y
                    start = p
                }
                onReleased: host.commit("resize")
            }
        }
        // Where it will land.
        StyledText {
            anchors { left: parent.left; bottom: parent.bottom; margins: 8 }
            visible: host.dragging
            text: host.landing ? `${host.landing.w}×${host.landing.h} at ${host.landing.x + 1},${host.landing.y + 1}` : "No room"
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colPrimary
        }
    }
    component EditButton: RippleButton {
        property string glyph
        property string tip
        implicitWidth: 28; implicitHeight: 28; buttonRadius: 14
        colBackground: Appearance.colors.colLayer2
        contentItem: MaterialSymbol { text: parent.glyph; iconSize: 16; horizontalAlignment: Text.AlignHCenter; color: Appearance.colors.colOnLayer2 }
        StyledToolTip { text: parent.tip }
    }
}

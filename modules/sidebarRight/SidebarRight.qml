import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.sidebarRight
import qs.modules.sidebars
import "."
import "../common/SidebarEdge.js" as SidebarEdge
/**
 * Right sidebar — slides in from the right edge.
 * Contains quick toggles, sliders, notifications, calendar, system info.
 */
Scope {
    id: root
    // sidebar.rightWidth (320-640), live while its edge is dragged in edit mode.
    readonly property int sidebarWidth: Arrange.widthOf("right")
    readonly property bool instantOpen: Config.options?.sidebar?.instantOpen ?? false
    readonly property real globalMargin: Config.options?.appearance?.bezel ?? 0

    // The edge this sidebar opens from (sidebar.rightSide). The edge only changes while every
    // copy is parked (closed and retracted into the old edge), and the body snaps to the
    // new edge's rest, so it always enters from its own edge. A change while open closes
    // it and reopens it on the new edge; any open or close of yours meanwhile cancels that.
    readonly property string wantSide: SidebarEdge.norm(Config.options?.sidebar?.rightSide, "right")
    property string side: wantSide
    property bool snapping: false   // while the edge flips: the slide jumps, it doesn't travel
    property bool _reopen: false
    property bool _ours: false      // an open/close we are making ourselves
    function _setOpen(v) { _ours = true; GlobalStates.sidebarRightOpen = v; _ours = false }
    function _allParked() {
        for (const w of perScreen.instances) if (!w.parked) return false
        return true
    }
    onWantSideChanged: {
        if (GlobalStates.sidebarRightOpen) { _reopen = true; _setOpen(false) }
    }
    Timer {
        // Runs while the edge differs from the setting (or a reopen waits): flips once parked.
        interval: 40; repeat: true
        running: root.side !== root.wantSide || root._reopen
        onTriggered: {
            if (!root._allParked()) return
            if (root.side !== root.wantSide) { root.snapping = true; root.side = root.wantSide; root.snapping = false }
            if (root._reopen) { root._reopen = false; root._setOpen(true) }
        }
    }
    // Two sidebars on one edge would overlap: the one opening closes the other.
    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!root._ours) root._reopen = false   // you opened or closed it: no reopen against that
            if (GlobalStates.sidebarRightOpen && root.wantSide === SidebarEdge.norm(Config.options?.sidebar?.leftSide, "left"))
                GlobalStates.sidebarLeftOpen = false
        }
    }

    Variants {
        id: perScreen
        model: Quickshell.screens

        PanelWindow {
            id: sidebarRoot
            required property var modelData
            screen: modelData

            // Whether THIS per-screen instance should show: the sidebar is open
            // AND (all-monitors mode, or this is the focused monitor).
            readonly property bool onFocusedOnly: Config.options?.sidebar?.onlyOnFocusedMonitor ?? true
            readonly property bool isFocusedScreen: !onFocusedOnly
                || (modelData?.name && modelData.name === GlobalStates.focusedScreenName)
            readonly property bool shouldShow: GlobalStates.sidebarRightOpen && isFocusedScreen

            // The window stays mapped; closed, it is "parked": no input, no
            // focus, the content slid out of view. Mapping it on every open
            // cost a ~75 ms first frame, so the slide started with a jump.
            property bool parked: !shouldShow
            // Mapped on the first open (after the connected frame exists) and kept;
            // re-mapped if the frame window was re-created since, to stay above it
            // (Top-layer surfaces stack in map order).
            property bool _mapped: false
            property int _mappedGen: -1
            visible: _mapped
            function _ensureMapped() {
                if (_remap.running) return
                if (!_mapped) { _mapped = true; _mappedGen = GlobalStates.frameGeneration }
                else if (_mappedGen !== GlobalStates.frameGeneration && parked) { _mapped = false; _remap.restart() }
            }
            // Unmapped for a moment (a real unmap, not a same-turn flip), then mapped above the frame.
            Timer { id: _remap; interval: 30; onTriggered: { sidebarRoot._mapped = true; sidebarRoot._mappedGen = GlobalStates.frameGeneration } }
            Component.onCompleted: if (shouldShow) _ensureMapped()
            // Arranging, only the body takes input, so both sidebars can be used at once.
            // Closing (or arranging), only the body takes input: a retract that never
            // settles must not leave a full-screen window swallowing clicks and hover.
            mask: parked ? noInput : (Arrange.editing || !shouldShow ? bodyOnly : null)
            Region { id: noInput; item: null } // an empty input region: clicks pass through
            Region { id: bodyOnly; item: contentLoader }
            // This window's top-left on the screen, for drags between the two sidebars. Both
            // windows cover the screen alike unless one ignores the zones (beside the pill).
            // ponytail: zones only known in connected mode; floating, both windows share an origin, so 0 is consistent.
            readonly property real originX: _besidePill || !PanelRegistry.enabled ? 0 : PanelRegistry.inset(_scr, "left")
            readonly property real originY: _besidePill || !PanelRegistry.enabled ? 0 : PanelRegistry.inset(_scr, "top")
            function layout() { return contentLoader.item ? contentLoader.item.host.dump() : {} }

            Connections {
                target: GlobalStates
                function onSidebarRightOpenChanged() {
                    if (sidebarRoot.shouldShow) { _closeTimer.stop(); sidebarRoot._ensureMapped(); sidebarRoot.parked = false }
                    else if (root.instantOpen) { _closeTimer.stop(); sidebarRoot.parked = true }
                    else _closeTimer.restart()
                }
            }
            // If focus moves between monitors while open, follow it.
            onShouldShowChanged: {
                if (shouldShow) { _closeTimer.stop(); _ensureMapped(); parked = false }
                else if (root.instantOpen) { _closeTimer.stop(); parked = true }
                else _closeTimer.restart()
            }
            // Hide once the spring has retracted the body into its edge (a fixed
            // delay cut the retract short).
            Timer {
                id: _closeTimer; interval: 100
                property int _tries: 0
                onRunningChanged: if (!running && sidebarRoot.shouldShow) _tries = 0
                onTriggered: {
                    if (sidebarRoot.shouldShow) return
                    // Open on another monitor: nothing retracts here, hide now.
                    // ponytail: hard cap of 15 tries (1.5 s) in case the spring never reports settling.
                    if (GlobalStates.sidebarRightOpen || ++_tries >= 15
                        || Math.abs(Math.abs(slide.x) - sidebarRoot._slideAway) < 1) { _tries = 0; sidebarRoot.parked = true }
                    else restart()
                }
            }
            // The body's place on screen, for the rig test (`sidebarRight status`).
            function status() {
                const p = contentLoader.mapToItem(null, 0, 0)
                return { "open": GlobalStates.sidebarRightOpen, "shown": shouldShow, "parked": parked, "side": root.side,
                         "x": Math.round(p.x), "w": Math.round(contentLoader.width), "ww": Math.round(width) }
            }
            function hide() { root._reopen = false; GlobalStates.sidebarRightOpen = false }

            // Fuse into the connected frame, following the slide.
            ConnectedSurfaceLease {
                key: "sidebarRight:" + (sidebarRoot.modelData?.name ?? "")
                kind: "sidebar"; edge: root.side; priority: 5
                // Full height between the bar and the bottom band: both ends are
                // flush, so they fillet into them instead of rounding on their own.
                omitStartConnector: true; omitEndConnector: true
                screenName: sidebarRoot.modelData?.name ?? ""
                active: !sidebarRoot.parked && progress > 0
                x: SidebarEdge.leftX(root.side, sidebarRoot.screen?.width ?? 0, PanelRegistry.inset(_scr, root.side), root.globalMargin, w, slide.x)
                readonly property string _scr: sidebarRoot.modelData?.name ?? ""
                y: sidebarRoot._insetTop + root.globalMargin
                w: root.sidebarWidth - root.globalMargin * 2
                h: (sidebarRoot.screen?.height ?? 0) - sidebarRoot._insetTop - sidebarRoot._insetBottom - root.globalMargin * 2
                progress: SidebarEdge.progress(slide.x, sidebarRoot._slideAway)
            }

            // Where the content starts and ends: past the bar's zone, but not
            // the pill's when the pill at its widest stays clear of the sidebar
            // (it then reaches the edge). Ignoring zones means placing past the
            // others by hand, which only the connected frame's registry knows.
            readonly property string _scr: sidebarRoot.modelData?.name ?? ""
            readonly property var _span: SidebarEdge.range(root.side, sidebarRoot.screen?.width ?? 0, root.sidebarWidth)
            readonly property real _from: _span.from
            readonly property real _to: _span.to
            readonly property real _insetTop: PanelRegistry.insetBeside(_scr, "top", _from, _to)
            readonly property real _insetBottom: PanelRegistry.insetBeside(_scr, "bottom", _from, _to)
            readonly property bool _besidePill: PanelRegistry.enabled
                && (_insetTop < PanelRegistry.inset(_scr, "top") || _insetBottom < PanelRegistry.inset(_scr, "bottom"))
            exclusionMode: _besidePill ? ExclusionMode.Ignore : ExclusionMode.Normal
            // Fully past the screen edge (and the frame band there, when the window covers it).
            readonly property real _slideAway: root.sidebarWidth + root.globalMargin + (_besidePill ? PanelRegistry.inset(_scr, root.side) : 0)
            exclusiveZone: 0
            implicitWidth: screen?.width ?? 1920
            WlrLayershell.namespace: "quickshell:sidebarRight"
            // Per screen: a parked copy on another monitor must not take the keyboard.
            WlrLayershell.keyboardFocus: sidebarRoot.shouldShow ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"
            anchors { top: true; right: true; bottom: true; left: true }

            MouseArea {
                anchors.fill: parent
                onClicked: mouse => {
                    const lp = mapToItem(contentLoader, mouse.x, mouse.y)
                    if (lp.x < 0 || lp.x > contentLoader.width || lp.y < 0 || lp.y > contentLoader.height) sidebarRoot.hide()
                }
            }

            Loader {
                id: contentLoader
                // Parked (closed, slid away): not drawn at all, so nothing in it renders.
                visible: !sidebarRoot.parked
                // Kept built while open and a while after (WarmKeeper), or always with
                // sidebar.keepRightSidebarLoaded.
                active: contentKeeper.warm || (Config?.options?.sidebar?.keepRightSidebarLoaded ?? false)
                WarmKeeper { id: contentKeeper; wanted: GlobalStates.sidebarRightOpen }
                anchors {
                    top: parent.top; bottom: parent.bottom
                    // Ignoring zones, the window covers the screen: add the insets.
                    topMargin: root.globalMargin + (sidebarRoot._besidePill ? sidebarRoot._insetTop : 0)
                    bottomMargin: root.globalMargin + (sidebarRoot._besidePill ? sidebarRoot._insetBottom : 0)
                }
                width: root.sidebarWidth - root.globalMargin * 2
                // Placed by x, not left/right anchors: swapping anchors in place leaves both set for a
                // moment, and the item is then stretched across the screen for good.
                readonly property real _edgeGap: root.globalMargin + (sidebarRoot._besidePill ? PanelRegistry.inset(sidebarRoot._scr, root.side) : 0)
                x: root.side === "left" ? _edgeGap : parent.width - width - _edgeGap

                transform: Translate {
                    id: slide
                    x: sidebarRoot.shouldShow ? 0 : SidebarEdge.dir(root.side) * sidebarRoot._slideAway // per screen (see keyboardFocus)
                    Behavior on x {
                        id: slideMotion
                        enabled: !root.instantOpen && !root.snapping
                        MotionSpring { token: Math.abs(slideMotion.targetValue) < 0.5 ? "liquid" : "settle" }
                    }
                }

                focus: sidebarRoot.shouldShow
                Keys.onPressed: event => { if (event.key === Qt.Key_Escape) { if (Arrange.editing) Arrange.editing = false; else sidebarRoot.hide() } }

                sourceComponent: SidebarRightContent {
                    panelScreen: sidebarRoot.screen ?? null
                    edge: root.side
                    screenName: sidebarRoot._scr
                    shown: sidebarRoot.shouldShow
                    originX: sidebarRoot.originX
                    originY: sidebarRoot.originY
                }
            }

            ArrangeGhost {
                originX: sidebarRoot.originX; originY: sidebarRoot.originY
                mine: Arrange.dragScreen === sidebarRoot._scr && (Arrange.dragFrom === "right"
                    || (sidebarRoot.shouldShow && contentLoader.item?.host.targetAt(Arrange.px, Arrange.py) !== null))
            }
        }
    }

    IpcHandler {
        target: "sidebarRight"
        function status(): string {
            let w = null
            for (const i of perScreen.instances) if (!w || i.shouldShow) w = i
            return JSON.stringify(w ? w.status() : {})
        }
        function toggle(): void { GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen }
        function close(): void { root._reopen = false; GlobalStates.sidebarRightOpen = false }
        function open(): void { GlobalStates.sidebarRightOpen = true }
        // Edit mode: this sidebar opens, and the other too unless it shares this one's edge.
        function arrange(): void {
            Arrange.editing = true
            GlobalStates.sidebarRightOpen = true
            if (SidebarEdge.norm(Config.options?.sidebar?.leftSide, "left") !== root.wantSide) GlobalStates.sidebarLeftOpen = true
        }
        // The shown copy's panels, as JSON (rig tests): tabs, loaded panels with load serials, rects.
        function layout(): string {
            let w = null
            for (const i of perScreen.instances) if (!w || i.shouldShow) w = i
            return JSON.stringify(w ? w.layout() : {})
        }
    }
}

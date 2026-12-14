import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.sidebarLeft
import "."
import "../common/SidebarEdge.js" as SidebarEdge
/**
 * Left sidebar — slides in from the left edge.
 * Contains notifications center and media player.
 */
Scope {
    id: root
    property int sidebarWidth: Appearance?.sizes.sidebarWidth ?? 420
    readonly property bool instantOpen: Config.options?.sidebar?.instantOpen ?? false
    readonly property real globalMargin: Config.options?.appearance?.bezel ?? 0

    // The edge this sidebar opens from (sidebar.leftSide). A change while open closes it,
    // then reopens it once it has retracted into the old edge, on the new one.
    readonly property string wantSide: SidebarEdge.norm(Config.options?.sidebar?.leftSide, "left")
    property string side: wantSide
    onWantSideChanged: {
        if (!GlobalStates.sidebarLeftOpen) { side = wantSide; return }
        GlobalStates.sidebarLeftOpen = false
        _reopen.restart()
    }
    Timer {
        id: _reopen; interval: 450
        onTriggered: { root.side = root.wantSide; GlobalStates.sidebarLeftOpen = true }
    }
    // Two sidebars on one edge would overlap: the one opening closes the other.
    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() {
            if (GlobalStates.sidebarLeftOpen && SidebarEdge.clash(root.wantSide, SidebarEdge.norm(Config.options?.sidebar?.rightSide, "right")))
                GlobalStates.sidebarRightOpen = false
        }
    }

    Variants {
        id: perScreen
        model: Quickshell.screens

        PanelWindow {
            id: sidebarRoot
            required property var modelData
            screen: modelData

            // Show only on the focused monitor unless all-monitors mode is on.
            readonly property bool onFocusedOnly: Config.options?.sidebar?.onlyOnFocusedMonitor ?? true
            readonly property bool isFocusedScreen: !onFocusedOnly
                || (modelData?.name && modelData.name === GlobalStates.focusedScreenName)
            readonly property bool shouldShow: GlobalStates.sidebarLeftOpen && isFocusedScreen

            // Mapped always; closed it is "parked" (no input, no focus, content
            // slid away): mapping on every open cost a slow first frame.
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
            mask: parked ? noInput : null
            Region { id: noInput; item: null } // an empty input region: clicks pass through

            Connections {
                target: GlobalStates
                function onSidebarLeftOpenChanged() {
                    if (sidebarRoot.shouldShow) { _closeTimer.stop(); sidebarRoot._ensureMapped(); sidebarRoot.parked = false }
                    else if (root.instantOpen) { _closeTimer.stop(); sidebarRoot.parked = true }
                    else _closeTimer.restart()
                }
            }
            onShouldShowChanged: {
                if (shouldShow) { _closeTimer.stop(); _ensureMapped(); parked = false }
                else if (root.instantOpen) { _closeTimer.stop(); parked = true }
                else _closeTimer.restart()
            }
            // Hide once the spring has retracted the body into its edge (a fixed
            // delay cut the retract short).
            Timer {
                id: _closeTimer; interval: 100
                onTriggered: {
                    if (sidebarRoot.shouldShow) return
                    // Open on another monitor: nothing retracts here, hide now.
                    if (GlobalStates.sidebarLeftOpen
                        || Math.abs(Math.abs(slide.x) - sidebarRoot._slideAway) < 1) sidebarRoot.parked = true
                    else restart()
                }
            }
            // The body's place on screen, for the rig test (`sidebarLeft status`).
            function status() {
                const p = contentLoader.mapToItem(null, 0, 0)
                return { "open": GlobalStates.sidebarLeftOpen, "shown": shouldShow, "parked": parked, "side": root.side,
                         "x": Math.round(p.x), "w": Math.round(contentLoader.width), "ww": Math.round(width) }
            }
            function hide() { GlobalStates.sidebarLeftOpen = false }

            // Fuse into the connected frame, following the slide: the body's
            // outer edge is the content's translated right edge.
            ConnectedSurfaceLease {
                key: "sidebarLeft:" + (sidebarRoot.modelData?.name ?? "")
                kind: "sidebar"; edge: root.side; priority: 5
                // Full height between the bar and the bottom band: both ends are
                // flush, so they fillet into them instead of rounding on their own.
                omitStartConnector: true; omitEndConnector: true
                screenName: sidebarRoot.modelData?.name ?? ""
                active: !sidebarRoot.parked && progress > 0
                x: SidebarEdge.leftX(root.side, sidebarRoot.screen?.width ?? 0, PanelRegistry.inset(_scr, root.side), root.globalMargin, w, slide.x)
                readonly property string _scr: sidebarRoot.modelData?.name ?? ""
                y: sidebarRoot._insetTop + root.globalMargin
                w: contentLoader.width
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
            WlrLayershell.namespace: "quickshell:sidebarLeft"
            // Per screen: a parked copy on another monitor must not take the keyboard.
            WlrLayershell.keyboardFocus: sidebarRoot.shouldShow ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"
            anchors { top: true; left: true; bottom: true; right: true }

            // Backdrop click to dismiss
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
                // sidebar.keepLeftSidebarLoaded.
                active: contentKeeper.warm || (Config?.options?.sidebar?.keepLeftSidebarLoaded ?? false)
                WarmKeeper { id: contentKeeper; wanted: GlobalStates.sidebarLeftOpen }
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
                        enabled: !root.instantOpen
                        MotionSpring { token: Math.abs(slideMotion.targetValue) < 0.5 ? "liquid" : "settle" }
                    }
                }

                focus: sidebarRoot.shouldShow
                Keys.onPressed: event => { if (event.key === Qt.Key_Escape) sidebarRoot.hide() }

                sourceComponent: SidebarLeftContent {}
            }
        }
    }

    IpcHandler {
        target: "sidebarLeft"
        function status(): string {
            const w = perScreen.instances.find(i => i.shouldShow) ?? perScreen.instances[0]
            return JSON.stringify(w ? w.status() : {})
        }
        function toggle(): void { GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen }
        function close(): void { GlobalStates.sidebarLeftOpen = false }
        function open(): void { GlobalStates.sidebarLeftOpen = true }
    }
}

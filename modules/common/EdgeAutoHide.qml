import QtQuick
import Quickshell
import qs
import qs.services
import "root:services/anoSpotLogic.js" as AnoSpotLogic

/**
 * EdgeAutoHide — when an edge surface (the pill, a bar) tucks into its edge,
 * shared by both. One per surface per screen; each decides on its own.
 *
 * Modes (setting: "off" / "always" / "smart", or the old switch's true):
 *   always  tucked;  smart  tucked only while a window on the screen's
 *   workspace overlaps `restRect` (without window geometry from the
 *   compositor, as always). `fullscreen` tucks it in every mode.
 * A tucked surface comes out while the pointer rests on its edge strip
 * (`edgeHovered`, for revealDelay; a pass over it doesn't count) or is on
 * the surface (`hovered`), for `grace` ms after either, on a touch (tap or
 * swipe in: touched()), and for 2.5 s on events (revealOn: notification,
 * track, workspace, volume, brightness; not over a focused fullscreen
 * window, unless a critical notification). `inUse` keeps it out.
 *
 *   EdgeAutoHide { id: hide; setting: …; screenName: …; edge: …; restRect: …
 *                  hovered: hover.hovered; edgeHovered: strip.containsMouse }
 *   tucked: hide.tucked     strip shown: hide.hiding
 */
Scope {
    id: root

    property var setting: "off"
    property string screenName: ""
    property string edge: "top"
    // The surface's resting box in layout px ({ x, y, w, h }), for smart.
    property var restRect: null
    property bool active: true          // the surface is shown at all
    property bool fullscreen: false     // hide over a fullscreen window (its own switch)
    property bool inUse: false
    property bool hovered: false
    property bool edgeHovered: false
    property int revealDelay: 150
    property int grace: 1000
    property var revealOn: ({})
    // toggleHide: "" (automatic), "shown" or "hidden".
    property string override: ""
    // Published to GlobalStates.forcedHidden under this key while "hidden".
    property string overrideKey: ""
    onOverrideChanged: if (overrideKey) GlobalStates.setForcedHidden(overrideKey, override === "hidden")

    readonly property bool geometryKnown: CompositorService.supports.windowGeometry ?? false
    readonly property string mode: AnoSpotLogic.hideMode(setting, geometryKnown)
    onModeChanged: override = ""

    // A fullscreen window has the focus on this screen: events don't bring it out.
    readonly property bool fullscreenFocused: {
        void CompositorService.fullscreenRevision
        return CompositorService.hasFullscreenOnScreen(screenName)
            && (CompositorService.focusedMonitorName === "" || CompositorService.focusedMonitorName === screenName)
    }

    // Smart: the windows on this screen's workspace, leased only meanwhile.
    readonly property bool _wantWindows: active && mode === "smart"
    property bool _leased: false
    function _lease() {
        if (_wantWindows === _leased) return
        _leased = _wantWindows
        if (_leased) CompositorService.acquireWindows("edgeAutoHide"); else CompositorService.releaseWindows("edgeAutoHide")
    }
    on_WantWindowsChanged: _lease()
    Component.onCompleted: _lease()
    Component.onDestruction: {
        if (_leased) CompositorService.releaseWindows("edgeAutoHide")
        if (overrideKey) GlobalStates.setForcedHidden(overrideKey, false)
    }
    // ponytail: refreshed on the compositor's window events; Hyprland and sway
    // send none while a floating window is dragged, so that counts on the next
    // one (focus, open, close, a layout change).
    readonly property bool covered: _leased && !!restRect && AnoSpotLogic.covered(CompositorService.windowsOnOutput(screenName), restRect)

    readonly property bool wantsHidden: fullscreen || mode === "always" || (mode === "smart" && covered)
    readonly property bool hiding: override === "hidden" || (override !== "shown" && wantsHidden)

    // Pointer: resting on the edge strip, then a grace period after it leaves
    // the strip or the surface.
    property bool rested: false
    onEdgeHoveredChanged: {
        if (edgeHovered) { if (tucked) restTimer.restart(); else rested = true }
        else { restTimer.stop(); if (rested) graceTimer.restart(); rested = false }
    }
    onHoveredChanged: if (!hovered) graceTimer.restart()
    Timer { id: restTimer; interval: root.revealDelay; onTriggered: root.rested = root.edgeHovered }
    Timer { id: graceTimer; interval: root.grace }
    readonly property bool graceHeld: graceTimer.running

    // Events and reveal(): out for 2.5 s.
    Timer { id: eventTimer; interval: 2500 }
    readonly property bool eventHeld: eventTimer.running
    function flash() { eventTimer.restart() }
    // Touch: a tap or a swipe in brings it out (4 s, restarted by touches on
    // the surface: touching()); a swipe toward the edge lets it go after the grace.
    // ponytail: a tap elsewhere lands on another surface and can't be seen
    // here, so the hold simply runs out.
    Timer { id: touchTimer; interval: 4000 }
    readonly property bool touchHeld: touchTimer.running
    function touched(gesture) {
        if (gesture === "tap" || gesture === "in") touchTimer.restart()
        else if (gesture === "out") { touchTimer.stop(); eventTimer.stop(); graceTimer.restart() }
    }
    function touching() { if (touchTimer.running) touchTimer.restart() }
    // toggleHide: flips what is shown now; back to automatic once that's
    // what it would do by itself.
    function toggle() { override = AnoSpotLogic.toggleOverride(tucked, wantsHidden) }

    readonly property bool tucked: hiding && !inUse && !hovered && !rested
        && !graceTimer.running && !eventTimer.running && !touchTimer.running

    // ── Events ──
    property bool _armed: false   // startup reports are state, not news
    Timer { running: true; interval: 2000; onTriggered: root._armed = true }
    function _event(kind, critical) {
        if (!root._armed) return
        const f = CompositorService.focusedMonitorName
        if (f && f !== root.screenName) return
        if (AnoSpotLogic.eventReveals(kind, { mode: root.mode, on: root.revealOn?.[kind] ?? true,
                fullscreen: root.fullscreenFocused, critical: critical })) eventTimer.restart()
    }
    Connections {
        target: Notifications
        // Not while Do not disturb or GameMode holds popups back (a critical one still shows).
        function onNotify(n) {
            const critical = Notifications.isCritical(n)
            if (critical || (!Notifications.dnd && !GameMode.holdPopups)) root._event("notification", critical)
        }
    }
    Connections {
        target: MprisController
        function onActiveTrackChanged() { root._event("track", false) }
    }
    Connections {
        target: CompositorService
        function onActiveWorkspaceIndexChanged() { root._event("workspace", false) }
    }
    // Volume and brightness changes, as the OSD reports them.
    Connections {
        target: PillTransient
        function onOffered(kind) { if (kind === "volume" || kind === "brightness") root._event(kind, false) }
    }

    // State for tests (anospot / bar status).
    function status() {
        return { mode: root.mode, override: root.override, hiding: root.hiding, tucked: root.tucked, covered: root.covered,
            rested: root.rested, event: root.eventHeld, touch: root.touchHeld, rect: root.restRect }
    }
}

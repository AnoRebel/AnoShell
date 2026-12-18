import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Standalone battery and power panel (PowerContent): the bar's battery click,
 * a pill battery click when the pill doesn't grow into it, or IPC powerPanel.
 */
Scope {
    id: root

    IpcHandler {
        target: "powerPanel"
        function toggle(): void { GlobalStates.powerPanelOpen = !GlobalStates.powerPanelOpen }
        function open(): void { GlobalStates.powerPanelOpen = true }
        function close(): void { GlobalStates.powerPanelOpen = false }
        function status(): string { return JSON.stringify({ open: GlobalStates.powerPanelOpen }) }
    }

    PanelWindow {
        id: powerWindow
        // Mapped until the card's exit animation ends.
        visible: GlobalStates.powerPanelOpen || powerCard.opacity > 0.01
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:power"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: GlobalStates.powerPanelOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        // Non-modal: input only on the card.
        mask: Region { x: powerCard.x; y: powerCard.y; width: powerCard.width; height: powerCard.height }
        anchors { top: true; bottom: true; left: true; right: true }
        Shortcut { sequence: "Escape"; autoRepeat: false; onActivated: GlobalStates.powerPanelOpen = false }

        PanelDragHandle { panelCard: powerCard; key: "power" }

        SurfaceMaterial {
            id: powerCard
            surface: "power"
            anchors.centerIn: parent
            width: Math.min(380, parent.width * 0.5)
            height: powerContent.implicitHeight + 48
            radius: Appearance.rounding.windowRounding
            color: Appearance.m3colors.m3background
            clip: true

            opacity: GlobalStates.powerPanelOpen ? 1 : 0
            scale: GlobalStates.powerPanelOpen ? 1 : 0.9
            Behavior on opacity { id: opacityMotion; NumberAnimation { duration: AnimationConfig.scaledDuration(250); easing.type: Easing.BezierSpline; easing.bezierCurve: (opacityMotion.targetValue > 0.5 ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.emphasizedAccel) } }
            Behavior on scale { id: scaleMotion; NumberAnimation { duration: AnimationConfig.scaledDuration(250); easing.type: Easing.BezierSpline; easing.bezierCurve: (scaleMotion.targetValue > 0.96 ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.emphasizedAccel) } }

            PowerContent {
                id: powerContent
                anchors { fill: parent; margins: 24 }
                onCloseRequested: GlobalStates.powerPanelOpen = false
            }
        }
    }
}

import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.sidebars

/**
 * Controls sidebar content: its panels (sidebar.panels.right), by default the controls column
 * as it always was. See modules/sidebars/PanelHost.qml.
 */
SurfaceMaterial {
    id: root
    surface: "sidebar"
    property var panelScreen: null

    // In connected mode the AnoScreen frame shader ALREADY paints this sidebar's
    // fused surface (it's registered with PanelRegistry, so the shader fills its
    // whole body with the frame colour + draws the concave join). Painting our own
    // colLayer0 on top produces a second, slightly-inset background — the "double
    // background". Go transparent and let the frame show through, and drop the
    // border/rounding (the frame is the surface). Floating mode keeps the full
    // translucent card (compositor-blurred). Same rule as BarWindow / StyledPopup.
    readonly property bool connectedMode: PanelRegistry.enabled
    color: connectedMode ? "transparent" : (Appearance?.colors.colLayer0 ?? "#1C1B1F")
    radius: connectedMode ? 0 : (Appearance?.rounding.normal ?? 12)
    clip: true

    property alias host: panelHost
    property alias edge: panelHost.edge
    property alias screenName: panelHost.screenName
    property alias shown: panelHost.shown
    property alias originX: panelHost.originX
    property alias originY: panelHost.originY

    PanelHost {
        id: panelHost
        anchors.fill: parent
        side: "right"
        brightnessMonitor: root.panelScreen ? Brightness.getMonitorForScreen(root.panelScreen) : null
    }
}

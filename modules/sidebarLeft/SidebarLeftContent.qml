import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.sidebars

/**
 * AI & notifications sidebar content: its panels (sidebar.panels.left), by default the AI and
 * Translator tabs. See modules/sidebars/PanelHost.qml.
 */
SurfaceMaterial {
    id: root
    surface: "sidebar"
    // In connected mode the frame shader paints this sidebar's fused surface, so
    // going transparent lets it show through instead of stacking a second inset
    // background (the "double background"). Drop border/rounding too. Floating
    // keeps colLayer0's translucent fill. See SidebarRightContent / StyledPopup.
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

    PanelHost { id: panelHost; anchors.fill: parent; side: "left" }
}

// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/DiscWindowsPopup.qml and the
// thumbnail popup in WorkspaceDisc.qml). Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services

// What's on a workspace, beside its chamber: live thumbnails where the compositor can capture
// single windows (Hyprland: the shared WindowStrip), otherwise a list of titles with app icons.
// Made by a Loader only while an occupied chamber is hovered; holds a window lease meanwhile.
PopupWindow {
    id: popup

    property int workspace: 1
    property string output: ""
    property string corner: "bottomRight"
    // False while the loader lets it linger after the hover ends: the previews are dropped and the
    // popup stays mapped but empty, so its window is only destroyed once no live capture is left
    // (destroying a window that holds capture textures crashes Arch's quickshell 0.3.2 on Qt 6.12.1).
    property bool shown: true
    property bool drawn: true // a few frames past shown (CaptureLinger.drawn)

    readonly property bool capture: CompositorService.supports.windowCapture ?? false
    readonly property var windows: CompositorService.windows.filter(w => w.workspace === popup.workspace
        && (!CompositorService.supports.perOutputWorkspaces || !w.output || w.output === popup.output))
    readonly property var titles: popup.windows.map(w => w.title || w.appId || "(window)")

    // The window list needs a lease (the backend tracks windows only while someone asks).
    Component.onCompleted: CompositorService.acquireWindows("workspaceDisc")
    Component.onDestruction: CompositorService.releaseWindows("workspaceDisc")

    // Anchored to the disc's box: above it in a bottom corner (below in a top one), flush with
    // its screen-edge side, so it covers neither the disc nor the corner.
    readonly property int _v: popup.corner.startsWith("top") ? Edges.Bottom : Edges.Top
    readonly property bool _left: popup.corner.endsWith("Left")
    anchor.edges: popup._v | (popup._left ? Edges.Left : Edges.Right)
    anchor.gravity: popup._v | (popup._left ? Edges.Right : Edges.Left)
    anchor.adjustment: PopupAdjustment.All
    anchor.margins.top: 6
    anchor.margins.bottom: 6
    visible: true
    color: "transparent"
    mask: Region { item: body.visible ? body : null }
    implicitWidth: Math.max(1, body.implicitWidth)
    implicitHeight: Math.max(1, body.implicitHeight)

    Rectangle {
        id: body
        anchors.fill: parent
        visible: popup.drawn && popup.windows.length > 0
        implicitWidth: (popup.capture ? strip.implicitWidth : list.implicitWidth) + 20
        implicitHeight: (popup.capture ? strip.implicitHeight : list.implicitHeight) + 20
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant

        WindowStrip {
            id: strip
            visible: popup.capture
            active: popup.capture && popup.shown && body.visible
            x: 10; y: 10
            thumbW: 200; thumbH: 120
            maxWidth: 640
            windows: popup.capture ? popup.windows : []
        }

        ColumnLayout {
            id: list
            visible: !popup.capture
            x: 10; y: 10
            spacing: 6
            StyledText {
                text: `Workspace ${popup.workspace}`
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
            Repeater {
                model: popup.capture ? [] : popup.windows
                RowLayout {
                    id: row
                    required property var modelData
                    spacing: 8
                    Image {
                        Layout.preferredWidth: 20; Layout.preferredHeight: 20
                        source: FileUtils.appIcon(row.modelData.appId)
                        sourceSize: Qt.size(40, 40)
                        asynchronous: true
                    }
                    StyledText {
                        Layout.maximumWidth: 320
                        elide: Text.ElideRight
                        text: row.modelData.title || row.modelData.appId || "(window)"
                        font.weight: row.modelData.focused ? Font.DemiBold : Font.Normal
                    }
                }
            }
        }
    }
}

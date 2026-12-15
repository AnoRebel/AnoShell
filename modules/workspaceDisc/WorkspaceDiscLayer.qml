// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/), itself derived from zesis-shell's
// widgets/workspaceindicator/disc/. Copyright (C) 2026 Squirrel Modeller (zesis-shell),
// https://github.com/zesis-shell/zesis; Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The workspace disc (workspaceDisc.*): a revolver cylinder of workspaces peeking from a screen
 * corner, one per screen. Hover opens it, the ring turns so the active workspace faces the corner, a
 * click on a chamber goes there, an occupied chamber shows its windows, a drag moves it to another
 * free corner, and in arrange mode (right-click, Settings or IPC) its rim resizes it. Loaded by
 * PanelGate only while workspaceDisc.enable is on; a corner the revolver or a hot corner holds is
 * refused (services/WorkspaceDisc.qml) and the disc stays away until it is free.
 */
Scope {
    id: root

    Component.onDestruction: WorkspaceDisc.arranging = false

    Variants {
        id: discs
        model: WorkspaceDisc.blocked ? [] : Quickshell.screens

        Scope {
            id: perScreen
            required property var modelData
            readonly property alias disc: discWin

            WorkspaceDiscWindow {
                id: discWin
                modelData: perScreen.modelData
            }

            // While it is dragged: the corners it can go to (the nearest lit, a taken one crossed
            // out) and a ghost under the pointer. No input: the press stays with the disc.
            LazyLoader {
                active: discWin.dragging
                PanelWindow {
                    id: ghostWin
                    screen: perScreen.modelData
                    color: "transparent"
                    exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.namespace: "quickshell:workspaceDiscDrag"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    anchors { top: true; bottom: true; left: true; right: true }
                    mask: Region {}

                    Repeater {
                        model: WorkspaceDisc.corners
                        Rectangle {
                            id: spot
                            required property string modelData
                            readonly property bool lit: spot.modelData === discWin.target
                            readonly property bool taken: WorkspaceDisc.takenBy(spot.modelData) !== ""
                            readonly property real rr: discWin.r + 8
                            // Where it would sit open in that corner.
                            readonly property real at: discWin.r + discWin.pad
                            x: (spot.modelData.endsWith("Left") ? at : ghostWin.width - at) - rr
                            y: (spot.modelData.startsWith("top") ? at : ghostWin.height - at) - rr
                            width: 2 * rr; height: 2 * rr; radius: rr
                            color: Qt.alpha(spot.taken ? Appearance.colors.colError : Appearance.colors.colPrimary, spot.lit ? 0.22 : 0.06)
                            border.width: 2
                            border.color: Qt.alpha(spot.taken ? Appearance.colors.colError : Appearance.colors.colPrimary, spot.lit ? 0.9 : 0.3)
                            MaterialSymbol {
                                visible: spot.taken
                                x: (spot.modelData.endsWith("Left") ? spot.rr + 14 : spot.rr - 14) - width / 2
                                y: (spot.modelData.startsWith("top") ? spot.rr + 14 : spot.rr - 14) - height / 2
                                text: "block"; iconSize: 20
                                color: Appearance.colors.colError
                            }
                        }
                    }
                    Rectangle {
                        x: discWin.dragPos.x - width / 2
                        y: discWin.dragPos.y - height / 2
                        width: 2 * discWin.r; height: width; radius: width / 2
                        color: Qt.alpha(Appearance.colors.colLayer1, 0.6)
                        border.width: 2
                        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.7)
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "workspaceDisc"
        // Where everything is, in screen coordinates (tests, the docs rig).
        function layout(): string {
            return JSON.stringify({ blocked: WorkspaceDisc.blocked, arranging: WorkspaceDisc.arranging, screens: discs.instances.map(s => s.disc.snapshot()) })
        }
        // Arrange mode on/off: the disc stays open and its rim resizes it.
        function arrange(): void { if (!WorkspaceDisc.blocked) WorkspaceDisc.arranging = !WorkspaceDisc.arranging }
    }
}

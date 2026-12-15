// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/screenshot/ToolButton.qml).
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell: AnoShell's
// colours, MaterialSymbol and StyledToolTip.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// A button on the editor's bars: an icon in a well, in the accent when it's
// the one in hand (`active`), and on hover what it is and its key.
MouseArea {
    id: button

    property string glyph
    property string tip
    property string key
    property bool active: false

    width: 36
    height: 36
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    opacity: enabled ? 1 : 0.35

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.small
        color: button.active ? Qt.alpha(Appearance.colors.colPrimary, 0.2) : button.containsMouse ? Appearance.colors.colLayer2Hover : "transparent"
        border.width: button.active ? 1 : 0
        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.6)
    }

    MaterialSymbol {
        anchors.centerIn: parent
        text: button.glyph
        fill: button.active ? 1 : 0
        iconSize: 20
        color: button.active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
    }

    StyledToolTip {
        text: button.tip + (button.key ? "  ·  " + button.key : "")
    }
}

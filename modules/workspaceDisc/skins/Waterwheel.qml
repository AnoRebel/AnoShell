// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/skins/WorkspaceDiscSkinWaterwheel.qml),
// itself derived from zesis-shell's widgets/workspaceindicator/disc/skins/WorkspaceDiscSkinWaterwheel.qml.
// Copyright (C) 2026 Squirrel Modeller (zesis-shell), https://github.com/zesis-shell/zesis
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
import QtQuick
import qs.modules.common

// Waterwheel: a spoked hub with outward-facing bucket chambers.
Item {
    id: root

    property int discRadius: 0
    property int effectiveN: 1

    readonly property bool counterRotateChambers: false
    readonly property real orbitRadius: root.discRadius * 0.62
    readonly property color activeNumberColor: Appearance.colors.colPrimary

    Canvas {
        anchors.fill: parent
        readonly property color _text: Appearance.colors.colOnLayer1
        readonly property color _accent: Appearance.colors.colPrimary
        readonly property int _n: root.effectiveN
        readonly property int _r: root.discRadius
        on_TextChanged: requestPaint()
        on_AccentChanged: requestPaint()
        on_NChanged: requestPaint()
        on_RChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const cx = width / 2, cy = height / 2, N = _n, orbit = root.orbitRadius, hubR = 8
            // Outer rim
            ctx.beginPath()
            ctx.arc(cx, cy, _r - 2, 0, 2 * Math.PI)
            ctx.fillStyle = Qt.alpha(Appearance.colors.colLayer1, 0.85)
            ctx.fill()
            ctx.strokeStyle = Qt.alpha(_text, 0.22)
            ctx.lineWidth = 1.5
            ctx.stroke()
            // Spokes, hub edge -> orbit
            ctx.strokeStyle = Qt.alpha(_text, 0.36)
            ctx.lineCap = "round"
            for (let i = 0; i < N; i++) {
                const a = i * 2 * Math.PI / N
                ctx.beginPath()
                ctx.moveTo(cx + hubR * Math.cos(a), cy - hubR * Math.sin(a))
                ctx.lineTo(cx + orbit * Math.cos(a), cy - orbit * Math.sin(a))
                ctx.stroke()
            }
            // Hub ring and axle pin
            ctx.beginPath()
            ctx.arc(cx, cy, hubR, 0, 2 * Math.PI)
            ctx.fillStyle = Qt.alpha(_text, 0.14)
            ctx.fill()
            ctx.strokeStyle = Qt.alpha(_text, 0.28)
            ctx.lineWidth = 1
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(cx, cy, 3.5, 0, 2 * Math.PI)
            ctx.fillStyle = Qt.alpha(_accent, 0.95)
            ctx.fill()
        }
    }

    property Component chamberDelegate: Component {
        Item {
            id: bucket
            property bool isActive: false
            property bool hasWindows: false
            property real chamberAngle: 0

            Canvas {
                anchors.fill: parent
                // Faces outward in the disc's frame, so the wheel turns as one piece.
                rotation: 90 - bucket.chamberAngle
                readonly property bool _isActive: bucket.isActive
                readonly property bool _hasWindows: bucket.hasWindows
                readonly property color _accent: Appearance.colors.colPrimary
                readonly property color _text: Appearance.colors.colOnLayer1
                on_IsActiveChanged: requestPaint()
                on_HasWindowsChanged: requestPaint()
                on_AccentChanged: requestPaint()
                on_TextChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    const cx = width / 2, cy = height / 2, H = height
                    const rOut = H * 0.46, rIn = H * 0.25, spread = 0.50
                    ctx.beginPath()
                    ctx.arc(cx, cy, rOut, -Math.PI / 2 - spread, -Math.PI / 2 + spread, false)
                    ctx.arc(cx, cy, rIn, -Math.PI / 2 + spread, -Math.PI / 2 - spread, true)
                    ctx.closePath()
                    const c = (_isActive || _hasWindows) ? _accent : _text
                    ctx.fillStyle = Qt.alpha(c, _isActive ? 0.90 : _hasWindows ? 0.40 : 0.16)
                    ctx.strokeStyle = Qt.alpha(c, _isActive ? 0.85 : _hasWindows ? 0.55 : 0.32)
                    ctx.lineWidth = 1.5
                    ctx.lineJoin = "round"
                    ctx.fill()
                    ctx.stroke()
                }
            }
        }
    }
}

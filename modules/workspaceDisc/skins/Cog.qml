// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/skins/WorkspaceDiscSkinDefault.qml),
// itself derived from zesis-shell's widgets/workspaceindicator/disc/skins/WorkspaceDiscSkinDefault.qml.
// Copyright (C) 2026 Squirrel Modeller (zesis-shell), https://github.com/zesis-shell/zesis
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
import QtQuick
import qs.modules.common

// Cog: a smooth-toothed gear body with round orbiting chambers. Paints only when its inputs change.
Item {
    id: root

    property int discRadius: 0
    property int effectiveN: 1

    readonly property real orbitRadius: Math.round(root.discRadius * 30 / 55)
    readonly property bool counterRotateChambers: true
    readonly property color activeNumberColor: Appearance.colors.colOnPrimary
    readonly property real toothWidth: 0.40
    readonly property real valleyDepth: 0.28

    property Component chamberDelegate: Component {
        Rectangle {
            property bool isActive: false
            property bool hasWindows: false
            radius: width / 2
            color: isActive ? Appearance.colors.colPrimary : (hasWindows ? Qt.alpha(Appearance.colors.colPrimary, 0.4) : Appearance.colors.colLayer2)
            border.color: isActive ? Qt.alpha(Appearance.colors.colOnPrimary, 0.6) : Qt.alpha(Appearance.colors.colPrimary, 0.2)
            border.width: 1
            Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(150) } }
        }
    }

    Canvas {
        anchors.fill: parent
        rotation: (root.toothWidth / 2) * (360 / root.effectiveN)

        readonly property color _surface: Appearance.colors.colLayer1
        readonly property color _accent: Appearance.colors.colPrimary
        readonly property int _n: root.effectiveN
        readonly property int _r: root.discRadius
        on_SurfaceChanged: requestPaint()
        on_AccentChanged: requestPaint()
        on_NChanged: requestPaint()
        on_RChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const W = root.toothWidth, D = root.valleyDepth, N = _n
            const rOut = _r - 1, rIn = rOut * (1 - D), cx = width / 2, cy = height / 2
            const steps = N * 64
            ctx.beginPath()
            for (let i = 0; i <= steps; i++) {
                const angle = -(i / steps) * 2 * Math.PI
                const t = ((-angle * N) / (2 * Math.PI) % 1 + 1) % 1
                const blend = t < W ? 1.0 : Math.pow(Math.cos(Math.PI * (t - W) / (1 - W)), 4)
                const r = rIn + (rOut - rIn) * blend
                const x = cx + r * Math.cos(angle), y = cy + r * Math.sin(angle)
                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
            }
            ctx.closePath()
            ctx.fillStyle = _surface
            ctx.fill()
            ctx.strokeStyle = Qt.alpha(_accent, 0.4)
            ctx.lineWidth = 1.5
            ctx.lineJoin = "round"
            ctx.stroke()
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: 10; height: 10; radius: 5
        color: Appearance.colors.colPrimary
        opacity: 0.85
    }
}

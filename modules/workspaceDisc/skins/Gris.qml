// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/workspacedisc/skins/WorkspaceDiscSkinGris.qml),
// itself derived from zesis-shell's widgets/workspaceindicator/disc/skins/WorkspaceDiscSkinGris.qml.
// Copyright (C) 2026 Squirrel Modeller (zesis-shell), https://github.com/zesis-shell/zesis
// Copyright (C) 2026 dhrruvsharma. Modifications for AnoShell.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
import QtQuick
import qs.modules.common

// Gris: an angular, faceted gear with square chambers and a target hub.
Item {
    id: root

    property int discRadius: 0
    property int effectiveN: 1

    readonly property real gearScale: 0.84
    readonly property real orbitRadius: root.discRadius * root.gearScale
    readonly property bool counterRotateChambers: false
    readonly property color activeNumberColor: Appearance.colors.colOnPrimary
    readonly property real toothWidth: 0.40
    readonly property real valleyDepth: 0.28

    property Component chamberDelegate: Component {
        Item {
            id: chamber
            property bool isActive: false
            property bool hasWindows: false
            property real chamberAngle: 0
            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.78
                height: parent.height * 0.78
                rotation: -chamber.chamberAngle
                radius: 2
                color: chamber.isActive ? Appearance.colors.colPrimary
                    : chamber.hasWindows ? Qt.alpha(Appearance.colors.colPrimary, 0.35) : Qt.alpha(Appearance.colors.colLayer1, 0.75)
                border.color: chamber.isActive ? Qt.alpha(Appearance.colors.colOnPrimary, 0.6) : Qt.alpha(Appearance.colors.colOnLayer1, 0.28)
                border.width: 1.5
                Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(150) } }
            }
        }
    }

    Canvas {
        anchors.fill: parent
        rotation: (root.toothWidth / 2) * (360 / root.effectiveN)

        readonly property color _text: Appearance.colors.colOnLayer1
        readonly property int _n: root.effectiveN
        readonly property int _r: root.discRadius
        on_TextChanged: requestPaint()
        on_NChanged: requestPaint()
        on_RChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const W = root.toothWidth, D = root.valleyDepth, N = _n
            const rOut = _r * root.gearScale, rIn = rOut * (1 - D), cx = width / 2, cy = height / 2
            const per = 2 * Math.PI / N, wA = W * per, vA = (W + 1) / 2 * per
            ctx.beginPath()
            for (let tooth = 0; tooth < N; tooth++) {
                const base = -tooth * per
                const p = [[rOut, base], [rOut, base - wA], [rIn, base - vA]]
                p.forEach(([r, a], k) => {
                    const x = cx + r * Math.cos(a), y = cy + r * Math.sin(a)
                    if (tooth === 0 && k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                })
            }
            ctx.closePath()
            ctx.strokeStyle = Qt.alpha(_text, 0.52)
            ctx.lineWidth = 1.5
            ctx.lineJoin = "miter"
            ctx.stroke()
            // Orbit ring outside the gear body
            ctx.lineWidth = 1
            ctx.strokeStyle = Qt.alpha(_text, 0.18)
            ctx.beginPath()
            ctx.arc(cx, cy, _r - 3, 0, 2 * Math.PI)
            ctx.stroke()
        }
    }

    Canvas {
        width: 32; height: 32
        anchors.centerIn: parent
        readonly property color _ink: Appearance.colors.colOnLayer1
        readonly property color _acc: Appearance.colors.colPrimary
        on_InkChanged: requestPaint()
        on_AccChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const cx = width / 2, cy = height / 2
            ctx.strokeStyle = Qt.alpha(_ink, 0.40)
            ctx.lineWidth = 1
            for (const f of [0.88, 0.55]) { ctx.beginPath(); ctx.arc(cx, cy, cx * f, 0, 2 * Math.PI); ctx.stroke() }
            ctx.fillStyle = Qt.alpha(_acc, 0.9)
            ctx.beginPath()
            ctx.arc(cx, cy, cx * 0.22, 0, 2 * Math.PI)
            ctx.fill()
        }
    }
}

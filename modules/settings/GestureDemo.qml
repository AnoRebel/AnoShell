import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A gesture acted out: fingers on a touchpad, and what happens on a small
 * screen. Plays only while visible; with continuous animation off it shows the
 * movement half done, still.
 */
Row {
    id: root

    property int fingers: 3
    property string direction: "left"
    property string action: ""
    property var args: []

    readonly property var legs: ({ horizontal: ["left", "right"], vertical: ["up", "down"], any: ["left", "up", "right", "down"] })[root.direction] ?? [root.direction]
    property int leg: 0
    readonly property string way: root.legs[root.leg % root.legs.length]
    readonly property real dx: ({ left: -1, right: 1 })[root.way] ?? 0
    readonly property real dy: ({ up: -1, down: 1 })[root.way] ?? 0
    readonly property real pinch: ({ in: 1, out: -1 })[root.way] ?? 0
    readonly property bool plays: root.visible && AnimationConfig.continuous

    property real p: 0.5     // how far the movement is
    property real shown: 1   // fades out between two rounds
    spacing: 14

    // A different gesture or action starts over.
    readonly property string subject: `${root.fingers} ${root.direction} ${root.action} ${root.args.join(" ")}`
    onSubjectChanged: { root.leg = 0; if (root.plays) loop.restart() }
    SequentialAnimation {
        id: loop
        running: root.plays
        loops: Animation.Infinite
        onRunningChanged: if (!running) { root.p = 0.5; root.shown = 1 }
        PropertyAction { target: root; property: "p"; value: 0 }
        NumberAnimation { target: root; property: "shown"; from: 0; to: 1; duration: AnimationConfig.scaledDuration(200); easing.type: Easing.Linear }
        PauseAnimation { duration: AnimationConfig.scaledDuration(250) }
        NumberAnimation { target: root; property: "p"; from: 0; to: 1; duration: AnimationConfig.scaledDuration(800); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasized }
        PauseAnimation { duration: AnimationConfig.scaledDuration(700) }
        NumberAnimation { target: root; property: "shown"; to: 0; duration: AnimationConfig.scaledDuration(200); easing.type: Easing.Linear }
        ScriptAction { script: root.leg++ }
    }

    // ── The touchpad ──────────────────────────────────────────────
    Rectangle {
        id: pad
        width: 168; height: 112
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer3
        border { width: 1; color: Appearance.colors.colOutlineVariant }

        Repeater {
            model: root.fingers
            delegate: Item {
                id: finger
                required property int index
                // Resting like a hand: a gentle arc. For a pinch, spread on a circle.
                readonly property real k: index - (root.fingers - 1) / 2
                readonly property real angle: 2 * Math.PI * index / root.fingers - Math.PI / 2
                readonly property real spread: root.pinch > 0 ? 40 - 26 * root.p : 14 + 26 * root.p
                readonly property real cx: root.pinch !== 0 ? Math.cos(angle) * spread : k * 22 + root.dx * (root.p - 0.5) * 60
                readonly property real cy: root.pinch !== 0 ? Math.sin(angle) * spread * 0.85 : k * k * 3 - 5 + root.dy * (root.p - 0.5) * 46
                x: pad.width / 2 + cx
                y: pad.height / 2 + cy
                opacity: root.shown

                // The trail behind it.
                Rectangle {
                    visible: root.pinch === 0
                    readonly property real len: root.p * (root.dx !== 0 ? 60 : 46)
                    width: root.dx !== 0 ? len : 6
                    height: root.dy !== 0 ? len : 6
                    x: root.dx > 0 ? -len : root.dx < 0 ? 0 : -3
                    y: root.dy > 0 ? -len : root.dy < 0 ? 0 : -3
                    radius: 3
                    color: Appearance.colors.colPrimary
                    opacity: 0.22
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 16; height: 16; radius: 8
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        text: "arrow_forward"
        iconSize: 20
        color: Appearance.colors.colSubtext
        opacity: 0.4 + 0.6 * root.p
    }

    // ── What it does ──────────────────────────────────────────────
    // Two windows, a second workspace and a panel, each from one box to another
    // ([x, y, width, height, opacity], in parts of the screen).
    readonly property var scene: {
        const L = [0.05, 0.1, 0.43, 0.8, 1], R = [0.52, 0.1, 0.43, 0.8, 1], T = [0.05, 0.08, 0.9, 0.4, 1], B = [0.05, 0.52, 0.9, 0.4, 1]
        const gone = b => [b[0], b[1], b[2], b[3], 0]
        const s = { a: L, a1: L, b: R, b1: R, slide: "", panel: null, panel1: null, focus: 0, focus1: 0, icon: "" }
        const end = root.action.split(".").pop()
        switch (root.action) {
        case "": return s
        case "none": s.icon = "block"; return s
        case "exec": s.icon = "terminal"; return s
        case "gesture.workspaces": s.slide = root.way; return s
        case "workspace.relative": s.slide = (root.args[0] ?? "").includes("-") ? "right" : "left"; return s
        case "gesture.overview": s.a1 = [0.1, 0.28, 0.24, 0.44, 1]; s.b1 = [0.38, 0.28, 0.24, 0.44, 1]; s.panel = [1, 0.28, 0.24, 0.44, 0]; s.panel1 = [0.66, 0.28, 0.24, 0.44, 1]; return s
        case "gesture.windows": s.a1 = [0.14, 0.25, 0.33, 0.5, 1]; s.b1 = [0.53, 0.25, 0.33, 0.5, 1]; return s
        case "gesture.move": s.b = gone(R); s.b1 = gone(R); s.a = [0.3, 0.3, 0.4, 0.4, 1]; s.a1 = [0.3 + root.dx * 0.25, 0.3 + root.dy * 0.25, 0.4, 0.4, 1]; return s
        case "gesture.resize": s.b = gone(R); s.b1 = gone(R); s.a = [0.2, 0.2, 0.4, 0.4, 1]; s.a1 = [0.2, 0.2, 0.4 + root.dx * 0.22, 0.4 + root.dy * 0.22, 1]; return s
        case "window.close": s.a1 = [0.16, 0.3, 0.21, 0.4, 0]; s.b1 = [0.05, 0.1, 0.9, 0.8, 1]; s.focus1 = 1; return s
        case "window.fullscreen": s.a1 = [0, 0, 1, 1, 1]; s.b1 = gone(R); return s
        case "window.maximize": s.a1 = [0.05, 0.1, 0.9, 0.8, 1]; s.b1 = gone(R); return s
        case "window.float": s.a1 = [0.28, 0.25, 0.44, 0.5, 1]; s.b1 = [0.05, 0.1, 0.9, 0.8, 1]; return s
        }
        if (root.action.startsWith("focus.") || root.action.startsWith("window.move.")) {
            const upDown = end === "up" || end === "down", back = end === "left" || end === "up"
            s.a = upDown ? T : L; s.b = upDown ? B : R
            if (root.action.startsWith("focus.")) { s.a1 = s.a; s.b1 = s.b; s.focus = back ? 1 : 0; s.focus1 = 1 - s.focus }
            else { if (back) { const t = s.a; s.a = s.b; s.b = t } s.a1 = s.b; s.b1 = s.a }
            return s
        }
        // AnoShell's panels, from where they come.
        const target = root.args[0] ?? ""
        if (target === "compositor") { s.slide = "right"; return s }
        const from = ({ sidebarLeft: [[-0.36, 0, 0.36, 1, 1], [0, 0, 0.36, 1, 1]], sidebarRight: [[1, 0, 0.36, 1, 1], [0.64, 0, 0.36, 1, 1]],
            mediaControls: [[0.3, -0.42, 0.4, 0.42, 1], [0.3, 0, 0.4, 0.42, 1]], dropTerminal: [[0.1, -0.6, 0.8, 0.6, 1], [0.1, 0, 0.8, 0.6, 1]] })[target]
            ?? [[0.32, 0.32, 0.36, 0.36, 0], [0.25, 0.2, 0.5, 0.6, 1]]
        s.panel = from[0]; s.panel1 = from[1]
        return s
    }

    component Box: Rectangle {
        property var from: [0, 0, 0, 0, 0]
        property var to: from
        function at(i) { return from[i] + (to[i] - from[i]) * root.p }
        x: at(0) * screen.width; y: at(1) * screen.height
        width: at(2) * screen.width; height: at(3) * screen.height
        opacity: at(4)
        radius: 5
    }
    component Win: Box {
        property real lit: 0 // has the focus
        color: Appearance.colors.colSecondaryContainer
        Rectangle { anchors.fill: parent; radius: parent.radius; color: Appearance.colors.colPrimary; opacity: parent.lit * 0.75 }
    }

    Rectangle {
        id: screen
        width: 192; height: 112
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer1
        border { width: 1; color: Appearance.colors.colOutlineVariant }
        clip: true

        Item {
            id: stage
            readonly property string s: root.scene.slide
            readonly property real sx: s === "left" ? -1 : s === "right" ? 1 : 0
            readonly property real sy: s === "up" ? -1 : s === "down" ? 1 : 0
            readonly property real toB: root.scene.focus + (root.scene.focus1 - root.scene.focus) * root.p
            width: parent.width; height: parent.height
            x: sx * root.p * width; y: sy * root.p * height
            opacity: root.shown

            Win { from: root.scene.b; to: root.scene.b1; lit: stage.toB }
            Win { from: root.scene.a; to: root.scene.a1; lit: 1 - stage.toB }
            // The workspace that slides in.
            Win {
                visible: stage.s !== ""
                from: [0.05 - stage.sx, 0.1 - stage.sy, 0.9, 0.8, 1]
                lit: 1
            }
            Box {
                visible: !!root.scene.panel
                from: root.scene.panel ?? [0, 0, 0, 0, 0]
                to: root.scene.panel1 ?? from
                color: root.action === "gesture.overview" ? Appearance.colors.colSecondaryContainer : Appearance.colors.colTertiaryContainer
                border { width: 1; color: Appearance.colors.colOutlineVariant }
            }
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: root.scene.icon !== ""
            text: root.scene.icon
            iconSize: 40
            color: Appearance.colors.colOnLayer1
            scale: 0.7 + 0.3 * root.p
            opacity: root.shown * root.p
        }
    }
}

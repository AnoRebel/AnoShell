pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common.widgets
import qs.services

/**
 * The shell's hello and goodbye (appearance: greeter). `anos start|restart` leave a
 * note in the runtime directory: a dot lands mid-screen, opens into a pill with a
 * greeting and flies to the edge the pill or bar lives on. `anos stop|restart` call
 * `shell farewell`: the pill comes back to the middle, says goodbye, folds to a dot and
 * is gone. A crash or a reload leaves no note, so neither plays. Takes no input, and
 * nothing of it stays loaded once it has played.
 */
Scope {
    id: root
    property string kind: "" // start | back | stop | restart ("" = nothing on screen)
    readonly property bool leaving: root.kind === "stop" || root.kind === "restart"
    readonly property bool enabled: (Config.options?.greeter ?? true) && AnimationConfig.continuous
    readonly property int leaveMs: AnimationConfig.scaledDuration(1500)

    readonly property string edge: (Config.options?.anoSpot?.enable || Config.options?.bar?.style === "pill")
        ? (Config.options?.anoSpot?.position ?? "top") : (Config.options?.bar?.position ?? "top")
    readonly property string name: {
        const n = Quickshell.env("USER") || ""
        return n === "" ? "" : ", " + n[0].toUpperCase() + n.slice(1)
    }
    function pick(list) { return list[Math.floor(Math.random() * list.length)] }
    property string icon: ""
    property string text: ""
    function _words(kind) {
        const h = new Date().getHours()
        if (kind === "stop") return ["waving_hand", root.pick(["See you soon", "Until next time", "Take care"]) + root.name]
        if (kind === "restart") return ["autorenew", root.pick(["Back in a blink", "One moment", "Don't go anywhere"])]
        if (kind === "back") return ["bolt", root.pick(["And we're back", "Good as new", "Miss me?"])]
        return h < 5 ? ["bedtime", "Up late" + root.name + "?"] : h < 12 ? ["wb_sunny", "Good morning" + root.name]
            : h < 18 ? ["partly_cloudy_day", "Good afternoon" + root.name] : ["nights_stay", "Good evening" + root.name]
    }
    function play(kind) {
        const [icon, text] = root._words(kind)
        root.icon = icon; root.text = text
        root.kind = kind
    }

    // Returns how long to wait before stopping the shell (0: nothing plays).
    function farewell(kind: string): int {
        if (!root.enabled || GlobalStates.screenLocked) return 0
        if (!root.leaving) root.play(kind === "restart" ? "restart" : "stop")
        stillHere.restart()
        return root.leaveMs + 80
    }
    // Nobody stopped the shell after all: carry on as before.
    Timer {
        id: stillHere
        interval: 12000
        onTriggered: { root.kind = ""; GlobalStates.shellSettled = true }
    }

    Process {
        running: true
        command: ["sh", "-c", 'm="${XDG_RUNTIME_DIR:-/tmp}/anoshell-greeting"; [ -n "$(find "$m" -mmin -2 2>/dev/null)" ] && cat "$m"; rm -f "$m"']
        stdout: StdioCollector { onStreamFinished: { root._note = text.trim(); root._greet() } }
    }
    property string _note: ""
    function _greet() {
        if (root._note === "" || !Config.ready) return
        const kind = root._note === "back" ? "back" : "start"
        root._note = ""
        if (root.enabled && !GlobalStates.screenLocked) root.play(kind)
    }
    Connections { target: Config; function onReadyChanged() { root._greet() } }

    Variants {
        model: root.kind === "" ? [] : Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell:greeter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}

            Item {
                id: stage
                anchors.fill: parent
                property real grow: 0    // the dot's size, 0–1
                property real open: 0    // dot → pill
                property real ink: 0     // icon and words
                property real away: root.leaving ? 1 : 0 // 0 = mid-screen, 1 = the bar's edge
                property real ring: 0
                readonly property bool sideways: root.edge === "left" || root.edge === "right"
                readonly property real far: (stage.sideways ? width : height) / 2 - 24
                readonly property real sign: root.edge === "top" || root.edge === "left" ? -1 : 1

                // The dot's splash as it lands.
                Rectangle {
                    anchors.centerIn: pill
                    width: 44 + stage.ring * 220; height: width; radius: width / 2
                    visible: stage.ring > 0 && stage.ring < 1
                    color: "transparent"
                    border.width: 2
                    border.color: Appearance.colors.colPrimary
                    opacity: (1 - stage.ring) * 0.6
                }
                Rectangle {
                    id: pill
                    readonly property real full: row.implicitWidth + 44
                    width: 44 + (full - 44) * stage.open
                    height: 44 + 8 * stage.open
                    radius: height / 2
                    x: (parent.width - width) / 2 + (stage.sideways ? stage.sign * stage.far * stage.away : 0)
                    y: (parent.height - height) / 2 + (stage.sideways ? 0 : stage.sign * stage.far * stage.away)
                    scale: stage.grow
                    // A dot is the accent colour; opening, it takes the panels' own.
                    color: Qt.tint(Appearance.colors.colPrimary, Qt.alpha(Appearance.m3colors.m3surfaceContainer, stage.open))
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                    clip: true
                    Row {
                        id: row
                        anchors.centerIn: parent
                        spacing: 12
                        opacity: stage.ink
                        MaterialSymbol {
                            id: glyph
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.icon; iconSize: 26; fill: 1
                            color: Appearance.colors.colPrimary
                            transformOrigin: root.kind === "stop" ? Item.Bottom : Item.Center
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.text
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onSurface
                        }
                    }
                }

                component Move: NumberAnimation {
                    property int ms: 300
                    target: stage
                    duration: AnimationConfig.scaledDuration(ms)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                }
                // The icon's own turn: a wave goodbye, a spin for a restart, a small tilt hello.
                SequentialAnimation {
                    id: wave
                    loops: root.kind === "stop" ? 2 : 1
                    NumberAnimation { target: glyph; property: "rotation"; to: root.kind === "restart" ? 360 : 18; duration: AnimationConfig.scaledDuration(root.kind === "restart" ? 700 : 130); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.standard }
                    NumberAnimation { target: glyph; property: "rotation"; to: root.kind === "restart" ? 360 : -14; duration: AnimationConfig.scaledDuration(170); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.standard }
                    NumberAnimation { target: glyph; property: "rotation"; to: root.kind === "restart" ? 360 : 0; duration: AnimationConfig.scaledDuration(130); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.standard }
                }
                SequentialAnimation {
                    running: !root.leaving
                    ParallelAnimation {
                        Move { property: "grow"; to: 1; ms: 320; easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial }
                        Move { property: "ring"; to: 1; ms: 620 }
                        SequentialAnimation {
                            PauseAnimation { duration: AnimationConfig.scaledDuration(200) }
                            ParallelAnimation {
                                Move { property: "open"; to: 1; ms: 420; easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial }
                                SequentialAnimation {
                                    PauseAnimation { duration: AnimationConfig.scaledDuration(120) }
                                    ScriptAction { script: wave.start() }
                                    Move { property: "ink"; to: 1; ms: 220 }
                                }
                            }
                        }
                    }
                    PauseAnimation { duration: AnimationConfig.scaledDuration(root.kind === "back" ? 500 : 900) }
                    ParallelAnimation {
                        Move { property: "ink"; to: 0; ms: 140 }
                        Move { property: "open"; to: 0.4; ms: 380 }
                        Move { property: "away"; to: 1; ms: 380; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
                    }
                    Move { property: "grow"; to: 0; ms: 120 }
                    ScriptAction { script: if (!root.leaving) root.kind = "" }
                }
                SequentialAnimation { // 1500 ms: leaveMs
                    running: root.leaving
                    ParallelAnimation {
                        Move { property: "grow"; to: 1; ms: 200 }
                        Move { property: "away"; to: 0; ms: 360 }
                        SequentialAnimation {
                            PauseAnimation { duration: AnimationConfig.scaledDuration(120) }
                            ScriptAction { script: { GlobalStates.shellSettled = false; wave.start() } }
                            ParallelAnimation {
                                Move { property: "open"; to: 1; ms: 340; easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial }
                                Move { property: "ink"; to: 1; ms: 240 }
                            }
                        }
                    }
                    PauseAnimation { duration: AnimationConfig.scaledDuration(560) }
                    ParallelAnimation {
                        Move { property: "ink"; to: 0; ms: 120 }
                        Move { property: "open"; to: 0; ms: 260; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
                    }
                    ParallelAnimation {
                        Move { property: "ring"; to: 1; ms: 220 }
                        Move { property: "grow"; to: 0; ms: 180; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
                    }
                }
            }
        }
    }
}

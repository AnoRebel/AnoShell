import QtQuick

// Ported from dhrruvsharma's quickshell config (modules/power/PowerGrade.qml), GPL-3.0.
// The grabbed desktop graded into a scene's setting (shaders/
// power_grade.frag): set what the scene wants and leave the rest. Without a
// grab it fades in as a plain wash over the live desktop instead.
// AnoShell: drawn into a layer and redrawn only when a setting changes (the
// intro, a ceremony), so without grain it's drawn once and then costs a
// texture copy per frame. With grain > 0 `time` follows menu.time, so it's
// redrawn every frame while the menu is ambient and awake (it stops with the
// rest after 25 s without input).
ShaderEffect {
    id: grade

    required property var menu

    property real amount: 1
    property real saturation: 1
    property real brightness: 1
    property real contrast: 1
    property real duo: 0
    property real tint: 0
    property real vignette: 0
    property real scan: 0
    property real scanPx: 3
    property real grain: 0
    property real time: grain > 0 ? menu.time : 0
    property color shadowColor: "black"
    property color lightColor: "white"
    property color tintColor: "black"

    readonly property variant source: menu.world
    readonly property real itemWidth: width
    readonly property real itemHeight: height

    anchors.fill: parent
    opacity: menu.hasWorld ? 1 : amount
    layer.enabled: true
    fragmentShader: Qt.resolvedUrl("shaders/power_grade.frag.qsb")
}

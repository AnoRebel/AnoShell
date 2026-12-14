pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions

// Ported from dhrruvsharma's quickshell config (modules/launcher/PlainFace.qml), GPL-3.0.
//
// The wheel's face with no face package: a tonal disc, minute marks round
// its edge and a dot for each hour, an inner plate; the pointer a pill of
// the accent on the rim, a soft halo round the item at it, and a rule on to
// its name. Reads the wheel through the face contract (`dial`).
Item {
    id: face

    required property var dial

    readonly property real r: dial.radius

    Item {
        id: disc
        x: face.dial.cx - face.r
        y: face.dial.cy - face.r
        width: face.r * 2
        height: width
        rotation: face.dial.turn

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainer, 0.97)
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.m3colors.m3outlineVariant, 0.8)
        }

        Rectangle {
            anchors.centerIn: parent
            width: (face.r - 46) * 2
            height: width
            radius: width / 2
            color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.9)
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.m3colors.m3outlineVariant, 0.45)
        }

        // Minute marks round the edge, longer every five.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: ColorUtils.transparentize(Appearance.m3colors.m3onSurfaceVariant, 0.45)
                strokeWidth: 1
                fillColor: "transparent"

                PathMultiline {
                    paths: {
                        const out = [];
                        for (let i = 0; i < 120; i++) {
                            const a = i * 3 * Math.PI / 180;
                            const l = i % 10 === 0 ? 16 : 7;
                            out.push([Qt.point(face.r + Math.cos(a) * (face.r - 8), face.r + Math.sin(a) * (face.r - 8)), Qt.point(face.r + Math.cos(a) * (face.r - 8 - l), face.r + Math.sin(a) * (face.r - 8 - l))]);
                        }
                        return out;
                    }
                }
            }
        }

        Repeater {
            model: 12

            Rectangle {
                required property int index
                readonly property real a: index * 30 * Math.PI / 180
                x: face.r + Math.cos(a) * (face.r - 64) - width / 2
                y: face.r + Math.sin(a) * (face.r - 64) - height / 2
                width: 7
                height: 7
                radius: 3.5
                color: ColorUtils.transparentize(face.dial.accent, 0.7)
            }
        }
    }

    // The pointer: a halo round the item at it, a pill on the rim.
    Rectangle {
        x: face.dial.cx + face.dial.track - width / 2
        y: face.dial.cy - height / 2
        width: 96
        height: 96
        radius: 48
        color: ColorUtils.transparentize(face.dial.accent, 0.14)
        border.width: 1
        border.color: ColorUtils.transparentize(face.dial.accent, 0.45)
    }

    Rectangle {
        x: face.dial.cx + face.r - width - 4
        y: face.dial.cy - height / 2
        width: 34
        height: 8
        radius: 4
        color: face.dial.accent
    }

    // On from the halo to the name.
    Rectangle {
        x: face.dial.cx + face.dial.track + 52
        y: face.dial.cy - height / 2
        width: Math.max(0, face.dial.nameX - 24 - x)
        height: 2
        radius: 1
        opacity: face.dial.nameShown
        color: ColorUtils.transparentize(face.dial.accent, 0.6)

        Rectangle {
            x: parent.width - width / 2
            y: parent.height / 2 - height / 2
            width: 8
            height: 8
            radius: 4
            color: face.dial.accent
        }
    }
}

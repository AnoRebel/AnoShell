pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// Ported from dhrruvsharma's quickshell config (modules/launcher/DialApp.qml), GPL-3.0.
//
// An item riding the wheel's rim (LauncherWheel): an app's icon, or a
// result drawn by its kind (a glyph for emoji/kaomoji/unicode, a slip for
// clipboard entries, files and windows, else its symbol on a disc), marked
// with its group's symbol. It swells as it nears the pointer; its name shows
// beside it once it's well off the pointer; while nothing is searched, the
// first letter of each run of app names sits on the band inside the rim.
Item {
    id: item

    required property var modelData
    required property int index
    required property var dial
    property bool hovered: false

    readonly property bool isApp: modelData.kind === "app"
    readonly property real angle: dial.angleOf(index)
    readonly property real away: Math.abs(angle)
    readonly property real rad: angle * Math.PI / 180
    // 1 at the pointer, 0 a couple of items off.
    readonly property real near: Math.max(0, 1 - away / (dial.step * 1.7))
    readonly property real size: 36 + 40 * near

    readonly property string initial: String(modelData.name[0] ?? "").toUpperCase()
    readonly property bool leads: isApp && dial.query.length === 0
        && (index === 0 || String(dial.results[index - 1].name[0] ?? "").toUpperCase() !== initial)

    visible: away < 96
    // For tests (`search pointOf`): where a right-click on this app lands.
    objectName: isApp ? "app:" + modelData.id : ""
    x: dial.cx + dial.track * Math.cos(rad) - size / 2
    y: dial.cy + dial.track * Math.sin(rad) - size / 2
    width: size
    height: size
    z: near
    // Fading out towards the ends of the arc.
    opacity: Math.max(0, Math.min(1, (94 - away) / 34)) * dial.settled

    Item {
        anchors.fill: parent
        scale: item.hovered && item.index !== item.dial.current ? 1.18 : 1
        Behavior on scale { MotionNumber { curve: "expressiveEffects"; baseDuration: 140 } }

        Image {
            id: icon
            anchors.fill: parent
            visible: item.isApp
            source: item.isApp ? FileUtils.themedIcon(item.modelData.icon || item.modelData.id) : ""
            sourceSize: Qt.size(128, 128)
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }

        // An app whose icon the theme lacks.
        MaterialSymbol {
            anchors.centerIn: parent
            visible: item.isApp && (icon.status === Image.Error || icon.status === Image.Null)
            text: "apps"
            iconSize: Math.round(item.size * 0.6)
            color: item.dial.light
        }

        // A glyph (emoji, kaomoji, a unicode character), drawn as itself.
        Text {
            anchors.centerIn: parent
            width: parent.width * 1.6
            visible: !item.isApp && item.modelData.glyph !== ""
            text: item.modelData.glyph ?? ""
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            font.pixelSize: Math.round(item.size * 0.72)
            color: item.dial.light
        }

        // A slip: clipboard entries, files and windows, read beside the pointer.
        Rectangle {
            anchors.centerIn: parent
            visible: !item.isApp && item.modelData.slip
            width: parent.width * 0.86
            height: parent.height * 1.06
            rotation: -6
            radius: 3
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: ColorUtils.transparentize(item.dial.accent, 0.6)

            Column {
                id: lines
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: parent.width * 0.16 }
                spacing: parent.height * 0.09
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: lines.width * (index === 3 ? 0.55 : 1)
                        height: Math.max(1, item.size * 0.04)
                        color: ColorUtils.transparentize(item.dial.light, 0.35)
                    }
                }
            }
        }

        // Any other result: its symbol on a disc.
        Rectangle {
            anchors.fill: parent
            visible: !item.isApp && item.modelData.glyph === "" && !item.modelData.slip
            radius: width / 2
            color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.92)
            border.width: 1
            border.color: ColorUtils.transparentize(item.dial.accent, 0.5)

            MaterialSymbol {
                anchors.centerIn: parent
                text: item.modelData.icon || "bolt"
                iconSize: Math.round(item.size * 0.5)
                color: item.dial.accent
            }
        }
    }

    // Its mark: the result's group, or a terminal for an app that runs in one.
    Rectangle {
        visible: item.isApp ? item.modelData.terminal : true
        x: item.width - width * 0.8
        y: item.height - height * 0.8
        width: Math.round(14 + 6 * item.near)
        height: width
        radius: width / 2
        color: Appearance.m3colors.m3surfaceContainerHighest
        border.width: 1
        border.color: item.dial.accent

        MaterialSymbol {
            anchors.centerIn: parent
            text: item.isApp ? "terminal" : (item.modelData.mark || "extension")
            iconSize: Math.round(parent.width * 0.68)
            color: item.dial.accent
        }
    }

    // Its name, beside it.
    Text {
        x: item.width + 12
        anchors.verticalCenter: parent.verticalCenter
        width: 220
        opacity: Math.max(0, Math.min(1, (item.away - 19) / 12)) * (item.hovered ? 1 : 0.72)
        visible: opacity > 0
        text: item.modelData.name
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: item.dial.bodyFont
        font.pixelSize: 14
        color: item.dial.light
    }

    // The letter a run of names starts with, on the band inside the rim.
    Text {
        readonly property real r: item.dial.radius + 22
        visible: item.leads
        x: item.dial.cx + r * Math.cos(item.rad) - item.x - width / 2
        y: item.dial.cy + r * Math.sin(item.rad) - item.y - height / 2
        text: item.initial
        font.family: item.dial.bodyFont
        font.pixelSize: 12
        font.weight: Font.DemiBold
        color: ColorUtils.transparentize(item.dial.accent, 0.9)
    }
}

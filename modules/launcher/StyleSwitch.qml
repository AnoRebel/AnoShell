pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

// Ported from dhrruvsharma's quickshell config (modules/launcher/LauncherStyleSwitch.qml), GPL-3.0.
//
// The launcher's styles by name, the current one underlined; a click picks
// one (as Ctrl+Tab steps to the next). The list and the stage put it at the
// top right.
Row {
    id: sw

    property string current: ""
    signal picked(string id)

    property color accent: Appearance.colors.colPrimary
    property color light: Appearance.colors.colOnLayer0

    spacing: 18

    Repeater {
        model: Launcher.styles

        StyledText {
            id: styleName
            required property string modelData
            readonly property bool on: sw.current === modelData
            text: modelData
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.capitalization: Font.Capitalize
            font.weight: on ? Font.DemiBold : Font.Normal
            color: on ? sw.accent : ColorUtils.transparentize(sw.light, styleMouse.containsMouse ? 0.85 : 0.5)

            Rectangle {
                anchors.top: parent.bottom
                anchors.topMargin: 3
                width: parent.width
                height: 2
                radius: 1
                color: sw.accent
                visible: styleName.on
            }

            MouseArea {
                id: styleMouse
                anchors.fill: parent
                anchors.margins: -6
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sw.picked(styleName.modelData)
            }
        }
    }

    StyledText {
        text: "ctrl ⇥"
        font.family: Appearance.font.family.monospace
        font.pixelSize: Appearance.font.pixelSize.smallest
        color: ColorUtils.transparentize(sw.light, 0.35)
    }
}

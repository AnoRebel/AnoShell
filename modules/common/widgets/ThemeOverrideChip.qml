import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * "Set by <theme>" next to a settings control whose value a desktop theme
 * sets while it's on (DesktopThemes.override). A change still saves, and
 * shows once the theme or that part of it is off. A click shows the
 * Desktop theme card (Settings, Appearance), where its parts switch off.
 */
Loader {
    id: root
    property string configKey: ""

    readonly property string theme: configKey.length > 0 ? DesktopThemes.overriddenBy(configKey) : ""
    // Built only when it shows: every settings row carries one.
    active: theme !== ""
    visible: active
    Layout.alignment: Qt.AlignVCenter

    sourceComponent: Rectangle {
        implicitWidth: chipRow.implicitWidth + 12
        implicitHeight: 20
        radius: height / 2
        color: Appearance?.colors.colSecondaryContainer ?? "#4A4458"

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            spacing: 3
            MaterialSymbol { text: "wallpaper"; iconSize: 12; opacity: 0.8 }
            StyledText {
                text: `Set by ${root.theme}`
                font.pixelSize: Appearance?.font.pixelSize.smallest ?? 10
                opacity: 0.8
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: GlobalStates.settingsReveal = "desktopTheme"
            StyledToolTip {
                text: `${root.theme} sets this while it's on. Your choice still saves and comes back when you turn the theme, or this part of it, off. Click for the theme's parts.`
            }
        }
    }
}

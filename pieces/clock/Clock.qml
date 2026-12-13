import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.background

// Bundled piece: the time and date. The host (modules/pieces) sets ctx
// (live, screenName) and settings; timers run only while ctx.live. While a
// desktop theme's Clock part is on it shows the theme's face.
Item {
    id: root
    property var ctx
    property var settings: ({})
    // The desktop theme's widget dressing (modules/pieces/PieceHost), null: none. Your face's type becomes the theme's.
    property var dressing: null
    readonly property bool seconds: !themed.shown && (root.settings?.seconds ?? false)

    property date now: new Date()
    Timer {
        // to the next second or minute boundary, then on it
        running: root.ctx?.live ?? false
        repeat: true
        triggeredOnStart: true
        interval: root.seconds ? 1000 - root.now.getMilliseconds() : 60000 - (root.now.getSeconds() * 1000 + root.now.getMilliseconds())
        onTriggered: root.now = new Date()
    }

    ThemeClockFace {
        id: themed
        anchors.fill: parent
        now: root.now
    }

    // Your face, unloaded while the theme's shows.
    Loader {
        anchors.fill: parent
        active: !themed.shown
        sourceComponent: Item {
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 0
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatTime(root.now, root.seconds ? "hh:mm:ss" : (Config.options?.time?.format ?? "hh:mm"))
                    font.pixelSize: Math.min(root.height * 0.5, root.width / (root.seconds ? 5.2 : 3.4))
                    font.weight: Font.Light
                    font.family: root.dressing?.display || defaultFont
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Qt.formatDate(root.now, "dddd d MMMM")
                    font.pixelSize: Math.max(10, Math.min(root.height * 0.12, root.width / 11))
                    font.family: root.dressing?.font || defaultFont
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}

import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The theme clock where the theme placed it (Pieces.autoClock): its face,
 * stepping on the minute while `live`, and "Keep this clock" on hover. Not
 * draggable. The pieces layer shows it while pieces are on, the background
 * windows while they're off.
 */
Item {
    id: root
    property string screenName
    property int cols: 1
    property int rows: 1
    property bool live: true

    property date now: new Date()
    Timer {
        running: root.live
        repeat: true
        triggeredOnStart: true
        interval: 60000 - (root.now.getSeconds() * 1000 + root.now.getMilliseconds())
        onTriggered: root.now = new Date()
    }
    ThemeClockFace { anchors.fill: parent; now: root.now }
    HoverHandler { id: hover }
    RippleButton {
        visible: hover.hovered
        anchors { right: parent.right; bottom: parent.bottom; margins: 4 }
        implicitHeight: 30
        implicitWidth: keepLabel.implicitWidth + 24
        buttonRadius: 15
        colBackground: Appearance.colors.colLayer2
        onClicked: Pieces.keepClock(root.screenName, root.cols, root.rows)
        contentItem: StyledText { id: keepLabel; text: "Keep this clock"; horizontalAlignment: Text.AlignHCenter; color: Appearance.colors.colOnLayer2 }
        // A theme's own face shows only while the theme is on; after it, a clock-faces face.
        StyledToolTip { text: DesktopThemes.clock?.face ? `Add it to your desktop pieces (it stays after ${DesktopThemes.current?.name ?? "the theme"})`
            : `Add a Clock faces piece here (it shows ${DesktopThemes.current?.name ?? "the theme"}'s clock while the theme is on)` }
    }
}

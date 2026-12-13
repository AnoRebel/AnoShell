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
    ThemeClockFace { id: face; anchors.fill: parent; now: root.now }
    // Registered while shown, so the rig can check the face fits (pieces autoClockDrawn).
    // The window's size at its first frame and now: a window resized after it mapped once kept
    // showing its first buffer stretched (PieceLayer), so the rig checks they match.
    property var _firstFrame: null
    Connections {
        target: root.Window.window
        function onFrameSwapped() { if (!root._firstFrame) root._firstFrame = { w: root.Window.window.width, h: root.Window.window.height } }
    }
    function drawn() {
        const f = face.drawn(), w = root.Window.window
        return f ? Object.assign({ cardW: root.width, cardH: root.height, winW: w?.width ?? 0, winH: w?.height ?? 0,
                                   firstW: root._firstFrame?.w ?? 0, firstH: root._firstFrame?.h ?? 0 }, f) : null
    }
    function _register() { Pieces.showAutoClock(root.screenName, root, root.visible && root.width > 0) }
    onVisibleChanged: root._register()
    onWidthChanged: root._register()
    onScreenNameChanged: root._register()
    Component.onCompleted: root._register()
    Component.onDestruction: Pieces.showAutoClock(root.screenName, root, false)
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

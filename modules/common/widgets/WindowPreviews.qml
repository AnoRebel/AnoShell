import QtQuick
import Quickshell
import qs.modules.common.widgets
import qs.services

/**
 * One popout of live window thumbnails for a row of buttons (the bar's
 * workspaces, the dock's icons): it moves to whichever button is hovered.
 * One for the row, not one per button: the buttons are rebuilt when a
 * workspace or an app comes or goes, and a popout destroyed with its button
 * while it showed captures crashed the shell (see StyledPopup).
 *
 *   WindowPreviews { id: previews; on: setting
 *       windowsFor: key => CompositorService.windows.filter(…) }
 *   // in each button: onContainsMouseChanged: previews.hover(this, key, containsMouse)
 */
Item {
    id: root

    property bool on: true
    property int dwell: 250
    property var windowsFor: key => []
    property int thumbW: 180
    property int thumbH: 110
    property real maxWidth: 800
    property bool closeOnMiddleClick: false
    readonly property bool open: loader.item?.effectiveShown ?? false

    property Item _target: null
    property var _nextKey: null
    property var _key: null
    property bool _want: false

    function hover(item, key, hovered) {
        if (hovered && root.on) {
            root._nextKey = key
            root._target = item
            if (root.open) root._take(); else dwellTimer.restart()
        } else if (root._target === item) root._leave()
    }
    function dismiss() { root._leave(); loader.item?.dismiss() }
    function _leave() { dwellTimer.stop(); root._target = null; root._want = false }
    function _take() {
        if (!root._target) return
        const p = root.parent.mapFromItem(root._target, 0, 0)
        root.x = p.x; root.y = p.y
        root.width = root._target.width; root.height = root._target.height
        root._key = root._nextKey
        root._used = true
        root._want = true
        loader.item?.remeasure()
    }
    on_TargetChanged: if (!_target) _leave() // its button was rebuilt
    onOnChanged: if (!on) dismiss()
    Timer { id: dwellTimer; interval: root.dwell; onTriggered: root._take() }

    // Made on the first hover and then kept.
    property bool _used: false
    Loader {
        id: loader
        anchors.fill: parent
        active: root._used
        sourceComponent: BarModulePopout {
            id: popout
            shown: root._want && loader.status === Loader.Ready
            popupWidth: strip.implicitWidth + 24
            popupHeight: strip.implicitHeight + 24
            WindowStrip {
                id: strip
                active: popout.effectiveShown
                thumbW: root.thumbW; thumbH: root.thumbH
                maxWidth: root.maxWidth
                closeOnMiddleClick: root.closeOnMiddleClick
                // Kept as-is while the popout retracts.
                Binding on windows {
                    when: strip.active
                    restoreMode: Binding.RestoreNone
                    value: root.windowsFor(root._key)
                }
                onActivated: root.dismiss()
            }
        }
    }
}

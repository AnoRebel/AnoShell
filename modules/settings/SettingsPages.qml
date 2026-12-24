import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import "."
import "book/chapters.js" as Chapters

/**
 * The page area of both Settings windows. A page is built when it's first
 * shown and kept until the window goes, so coming back to it is immediate.
 * Resting on a page's rail entry (warm) starts building it in the background;
 * showing it finishes what's left at once.
 */
Item {
    id: root
    property int currentPage: 0
    property bool active: true
    signal pageRequested(int index)

    property int _warm: -1
    function warm(index) { root._warm = index; if (index >= 0) dwell.restart(); else dwell.stop() }
    Timer { id: dwell; interval: 60; onTriggered: { const p = pages.itemAt(root._warm); if (p) p.visited = true } }

    readonly property Loader _current: pages.count > currentPage ? pages.itemAt(currentPage) : null
    // The shown page, null while it's being built.
    readonly property Item item: root._current?.status === Loader.Ready ? root._current.item : null
    implicitHeight: root.item ? root.item.implicitHeight : 200

    Repeater {
        id: pages
        model: SettingsRegistry.pages
        Loader {
            id: page
            required property var modelData
            required property int index
            readonly property bool current: root.currentPage === index
            property bool visited: false
            onCurrentChanged: if (current) visited = true
            Component.onCompleted: if (current) visited = true
            width: root.width
            asynchronous: !current
            active: root.active && visited
            visible: current && status === Loader.Ready
            source: Qt.resolvedUrl(Chapters.pageFiles[modelData.name])
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(120) } }
            Connections {
                target: page.item
                ignoreUnknownSignals: true
                function onPageRequested(index) { root.pageRequested(index) }
            }
        }
    }

    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 80
        visible: root._current?.status === Loader.Error
        text: "This page couldn't be loaded"
        opacity: 0.6
    }
}

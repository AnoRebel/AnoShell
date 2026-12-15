import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Bundled piece: the Quote widget from dhrruvsharma's dotfiles (GPL-3.0), a dad joke on the desktop. anod fetches it
// (quote.next: icanhazdadjoke.com, one fetch per 10 minutes at most, the last one kept for offline); a click asks for
// another, which anod grants after 30 seconds. Nothing runs when the piece isn't on a page that can be seen.
Item {
    id: root
    property var ctx
    property var settings: ({})

    property string text: ""
    property bool offline: false
    function fetch(force) {
        Anod.call("quote.next", { force }, (r, e) => {
            if (r?.text) { root.text = r.text; root.offline = r.offline === true }
            else if (root.text === "") root.offline = true
        })
    }
    Timer {
        running: (root.ctx?.live ?? false) && Anod.available
        repeat: true
        triggeredOnStart: true
        interval: 600000
        onTriggered: root.fetch(false)
    }

    StyledText {
        anchors { fill: parent; margins: 14; bottomMargin: 30 }
        text: root.text !== "" ? root.text : (root.offline || !Anod.available ? "No joke yet: anod isn't answering." : "…")
        textFormat: Text.PlainText // a fetched joke is never markup
        wrapMode: Text.WordWrap
        verticalAlignment: Text.AlignVCenter
        font.pixelSize: 22
        font.italic: root.text !== ""
        fontSizeMode: Text.Fit
        minimumPixelSize: 11
        lineHeight: 1.1
        elide: Text.ElideRight
        color: root.text !== "" ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
    }
    StyledText {
        anchors { left: parent.left; bottom: parent.bottom; margins: 12 }
        visible: root.offline && root.text !== ""
        text: "Offline: the last one"
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }
    MaterialSymbol {
        id: again
        anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
        text: "autorenew"
        iconSize: 18
        color: area.containsMouse ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.fetch(true)
    }
}

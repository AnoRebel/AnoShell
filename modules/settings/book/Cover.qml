import QtQuick
import Quickshell
import "chapters.js" as Chapters

// The Style Book's front cover: the binding's cloth, an inset double rule, the
// title and subtitle, and whose book it is. Seen as the book opens and closes.
// After dhrruvsharma's Cover.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Rectangle {
    id: cover
    color: BookStyle.cover
    radius: 4

    Rectangle {
        anchors.fill: parent
        anchors.margins: 26
        color: "transparent"
        radius: BookStyle.b.radius
        border.width: 1
        border.color: Qt.alpha(BookStyle.coverInk, 0.55)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 6
            color: "transparent"
            radius: BookStyle.b.radius
            border.width: 1
            border.color: Qt.alpha(BookStyle.coverInk, 0.3)
        }
    }

    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -40
        width: parent.width - 140
        spacing: 18

        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 120; height: 1; color: Qt.alpha(BookStyle.coverInk, 0.6) }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: BookStyle.b.title
            wrapMode: Text.WordWrap
            font.family: BookStyle.display
            font.pixelSize: BookStyle.b.title.length > 14 ? 40 : 52
            font.letterSpacing: 1
            color: BookStyle.coverInk
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: BookStyle.b.subtitle
            wrapMode: Text.WordWrap
            font.family: BookStyle.body
            font.pixelSize: 17
            font.italic: !BookStyle.b.caps
            color: Qt.alpha(BookStyle.coverInk, 0.8)
        }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 120; height: 1; color: Qt.alpha(BookStyle.coverInk, 0.6) }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 64
        text: (Quickshell.env("USER") || "") + "  ·  " + Chapters.roman(new Date().getFullYear()).toUpperCase()
        font.family: BookStyle.ui
        font.pixelSize: 13
        font.letterSpacing: 3
        font.capitalization: Font.AllUppercase
        color: Qt.alpha(BookStyle.coverInk, 0.7)
    }
}

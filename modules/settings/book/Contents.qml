pragma ComponentBehavior: Bound
import QtQuick
import "chapters.js" as Chapters

// The contents: the chapters with the pages they start on, over both pages;
// click one to turn to it.
// After dhrruvsharma's ContentsSpread.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Spread {
    id: contents

    readonly property int half: Math.ceil(Chapters.chapters.length / 2)

    leftContent: Column {
        width: contents.leftArea.width
        spacing: 14
        Text {
            text: BookStyle.b.caps ? "CONTENTS" : "Contents"
            font.family: BookStyle.display
            font.pixelSize: 40
            color: BookStyle.ink
        }
        Rule { width: parent.width }
        Item { width: 1; height: 8 }
        Repeater { model: Chapters.chapters.slice(0, contents.half); Entry {} }
    }

    Column {
        width: contents.rightArea.width
        spacing: 14
        Item { width: 1; height: 72 }
        Repeater { model: Chapters.chapters.slice(contents.half); Entry {} }
    }

    component Entry: Item {
        id: entry
        required property var modelData
        readonly property int start: Chapters.chapterStart(entry.modelData.n)
        width: parent.width
        height: 44

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14
            Text {
                width: 44
                text: BookStyle.numeral(entry.modelData.n)
                font.family: BookStyle.display
                font.pixelSize: 20
                color: BookStyle.accent
            }
            Text {
                text: entry.modelData.title
                font.family: BookStyle.body
                font.pixelSize: 20
                font.underline: area.containsMouse
                color: BookStyle.ink
            }
        }
        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: BookStyle.b.roman ? Chapters.roman(2 * entry.start + 2) : String(2 * entry.start + 2)
            font.family: BookStyle.body
            font.pixelSize: 16
            color: BookStyle.inkSoft
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.NoButton   // a tap, by touch or a click, is the TapHandler's
            TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen; onTapped: contents.book?.go(entry.start) }
        }
    }
}

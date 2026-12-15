import QtQuick

// Two facing pages of the Style Book: the plate on the left, the settings on
// the right. Each page has its stock, a running head and its folio, and a
// content area inside the margins (`leftContent`, `rightContent`).
// Counts itself in the book while it exists (the book keeps two at most).
// Ported from dhrruvsharma's Spread.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Item {
    id: spread

    property real pageW: 680
    property real pageH: 860
    // The left page's number (the right one's is one more).
    property int number: 2
    property string chapterTitle: ""
    property string sectionTitle: ""
    property var book: null

    readonly property real marginOuter: 52
    readonly property real marginInner: 44
    readonly property real marginTop: 66
    readonly property real marginFoot: 66

    property alias leftPage: leftPage
    property alias rightPage: rightPage
    property alias leftArea: leftArea
    property alias rightArea: rightArea
    default property alias rightContent: rightArea.data
    property alias leftContent: leftArea.data

    width: spread.pageW * 2
    height: spread.pageH

    onBookChanged: if (spread.book) spread.book.alive++
    Component.onDestruction: if (spread.book) spread.book.alive--

    Item {
        id: leftPage
        width: spread.pageW
        height: spread.pageH

        Paper { anchors.fill: parent; spineSide: 0 }
        Head { x: spread.marginOuter; width: parent.width - spread.marginOuter - spread.marginInner; text: spread.chapterTitle; alignRight: false }
        Item {
            id: leftArea
            x: spread.marginOuter
            y: spread.marginTop
            width: parent.width - spread.marginOuter - spread.marginInner
            height: parent.height - spread.marginTop - spread.marginFoot
        }
        Folio { anchors.horizontalCenter: leftArea.horizontalCenter; number: spread.number }
    }

    Item {
        id: rightPage
        x: spread.pageW
        width: spread.pageW
        height: spread.pageH

        Paper { anchors.fill: parent; spineSide: 1 }
        Head { x: spread.marginInner; width: parent.width - spread.marginOuter - spread.marginInner; text: spread.sectionTitle; alignRight: true }
        Item {
            id: rightArea
            x: spread.marginInner
            y: spread.marginTop
            width: parent.width - spread.marginOuter - spread.marginInner
            height: parent.height - spread.marginTop - spread.marginFoot
        }
        Folio { anchors.horizontalCenter: rightArea.horizontalCenter; number: spread.number + 1 }
    }

    // A running head: small spaced capitals on the outer side, over a rule.
    component Head: Item {
        id: head
        property string text: ""
        property bool alignRight: false
        y: 26
        height: 22
        visible: head.text !== ""
        Text {
            anchors.left: head.alignRight ? undefined : parent.left
            anchors.right: head.alignRight ? parent.right : undefined
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            text: head.text
            font.family: BookStyle.ui
            font.pixelSize: 11
            font.letterSpacing: 2.2
            font.capitalization: Font.AllUppercase
            color: BookStyle.inkSoft
        }
        Rule { anchors.bottom: parent.bottom; width: parent.width }
    }

    component Folio: Text {
        property int number: 1
        y: spread.pageH - 42
        text: BookStyle.folio(number)
        font.family: BookStyle.body
        font.pixelSize: 13
        font.letterSpacing: 1.6
        color: BookStyle.inkSoft
    }
}

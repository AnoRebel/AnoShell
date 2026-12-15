import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings
import "chapters.js" as Chapters

// A left-hand page: the chapter's number and title, a paragraph on the
// section, and its plate: a live Settings preview (the bar, a notice, the
// launcher, the screen) or a figure, captioned "Fig. n".
// After dhrruvsharma's Plate.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Item {
    id: plate

    property var spread: ({})
    property var chapter: null
    property int figure: 1
    // A bar group clicked on the bar plate (the right page finds it).
    signal groupClicked(string gid)

    Column {
        id: head
        width: parent.width
        spacing: 10

        Text {
            visible: !!plate.chapter && plate.chapter.n > 0
            text: (BookStyle.b.caps ? "CHAPTER " : "Chapter ") + BookStyle.numeral(plate.chapter?.n ?? 1)
            font.family: BookStyle.ui
            font.pixelSize: 12
            font.letterSpacing: 2
            font.capitalization: Font.AllUppercase
            color: BookStyle.accent
        }
        Text {
            width: parent.width
            text: plate.chapter?.title ?? ""
            wrapMode: Text.WordWrap
            font.family: BookStyle.display
            font.pixelSize: 32
            font.capitalization: BookStyle.b.caps ? Font.AllUppercase : Font.MixedCase
            color: BookStyle.ink
        }
        Text {
            width: parent.width
            visible: text !== ""
            text: plate.spread.intro ?? ""
            wrapMode: Text.WordWrap
            lineHeight: 1.2
            font.family: BookStyle.body
            font.pixelSize: 15
            color: BookStyle.inkSoft
        }
        Item { width: 1; height: 4 }
        Rule { width: parent.width }
    }

    // The plate itself, framed, with its caption under it.
    Column {
        anchors.top: head.bottom
        anchors.topMargin: 28
        width: parent.width
        spacing: 10

        Rectangle {
            width: parent.width
            height: Math.min(380, Math.max(180, figureLoader.implicitHeight + 24))
            radius: BookStyle.b.radius
            color: "transparent"
            border.width: 1
            border.color: BookStyle.line

            Loader {
                id: figureLoader
                anchors.centerIn: parent
                width: parent.width - 24
                sourceComponent: ({ bar: barC, notices: noticesC, launcher: launcherC, screen: screenC, palette: paletteC })[plate.spread.plate] ?? figureC
            }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Fig. " + plate.figure + ".  " + (plate.spread.section ?? "")
            font.family: BookStyle.body
            font.pixelSize: 13
            font.italic: !BookStyle.b.caps
            color: BookStyle.inkSoft
        }
    }

    Component { id: barC; BarPreview { onGroupClicked: gid => plate.groupClicked(gid) } }
    Component { id: noticesC; NotificationPreview {} }
    Component { id: screenC; PreviewScreen {} }
    Component {
        id: launcherC
        Item {
            implicitHeight: 82 * 2.2
            LauncherStylePreview {
                anchors.centerIn: parent
                kind: Config.options?.search?.style ?? "list"
                scale: 2.2
            }
        }
    }
    Component {
        id: paletteC
        Grid {
            columns: 4
            spacing: 10
            Repeater {
                model: [Appearance.m3colors.m3primary, Appearance.m3colors.m3secondary, Appearance.m3colors.m3tertiary, Appearance.m3colors.m3error,
                        Appearance.m3colors.m3primaryContainer, Appearance.m3colors.m3surfaceContainerLow, Appearance.m3colors.m3surface, Appearance.m3colors.m3onSurface]
                Rectangle {
                    required property var modelData
                    width: (figureLoader.width - 30) / 4
                    height: 64
                    radius: BookStyle.b.radius
                    color: modelData
                    border.width: 1
                    border.color: BookStyle.line
                }
            }
        }
    }
    Component {
        id: figureC
        Item {
            implicitHeight: 200
            MaterialSymbol {
                anchors.centerIn: parent
                text: plate.chapter?.icon ?? "menu_book"
                iconSize: 120
                color: BookStyle.accent
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.common.widgets
import "deck.js" as Deck

// One wallpaper as a whole picture in a thin frame with its name underneath:
// the card the fan's blades and the carousel's ring hold (DeckCard is the
// deck's paint chip). It wears the same colours as the deck's cards (the
// `dress` from deck.js) and the same marks: current, favourite, saved,
// download progress, and the live preview playing over the picture.
Item {
    id: card

    property var entry: null
    property string picture: ""
    property var dress: null
    property real u: 1
    property real front: 0                // 1 for the card in front
    property real dim: 0                  // shade further back (lifted on hover)
    property real pictureAspect: 16 / 10  // the screen's shape
    property bool current: false
    property bool favourite: false
    property bool saved: false
    property real download: -1
    property string title: ""
    property string meta: ""
    property var art: null                // the live preview's texture, over the picture
    property real artAspect: 16 / 10
    property real artOpacity: 1
    property real shine: -1               // a band of light across `art` (as on DeckCard)

    readonly property alias hovered: mouse.containsMouse
    signal clicked
    signal doubleClicked
    // Where the picture sits on the card (the chosen card grows it into the wallpaper).
    readonly property rect pictureRect: Qt.rect(thumbBase.x, thumbBase.y, thumbBase.width, thumbBase.height)
    function popTag() { pop.restart() }

    readonly property real pad: 7 * u
    readonly property real radius: (Appearance?.rounding.normal ?? 17) * u
    readonly property real thumbRadius: (Appearance?.rounding.small ?? 12) * 0.85 * u
    readonly property color colSurface: dress ? dress.surface : Appearance.colors.colSurfaceContainer
    readonly property color colRaised: dress ? dress.raised : Appearance.colors.colSurfaceContainerHigh
    readonly property color colInk: dress ? dress.ink : Appearance.colors.colOnSurface
    readonly property color colMuted: dress ? dress.muted : Appearance.colors.colOnSurfaceVariant
    readonly property color colLine: dress ? dress.line : Appearance.colors.colOutlineVariant
    readonly property color colAccent: dress ? dress.accent : Appearance.colors.colPrimary
    readonly property color colAccentInk: dress ? dress.accentInk : Appearance.colors.colOnPrimary

    // Its height follows its width (the picture keeps the screen's shape).
    implicitHeight: pad + Math.round((width - pad * 2) / pictureAspect) + 6 * u + titleText.height + metaText.height + pad

    RectangularShadow {
        anchors.fill: body
        offset.y: (8 + 8 * card.front) * card.u
        blur: (20 + 16 * card.front) * card.u
        radius: body.radius
        color: Qt.rgba(0, 0, 0, 0.4 + 0.18 * card.front)
    }

    Rectangle {
        id: body
        anchors.fill: parent
        radius: card.radius
        antialiasing: true
        color: card.colSurface
        border.width: Math.max(1, card.u * (1 + card.front))
        border.color: Qt.tint(Qt.rgba(card.colLine.r, card.colLine.g, card.colLine.b, 0.85),
            Qt.rgba(card.colAccent.r, card.colAccent.g, card.colAccent.b, card.front * 0.9))

        Rectangle {
            id: thumbBase
            x: card.pad; y: card.pad
            width: parent.width - card.pad * 2
            height: Math.round(width / card.pictureAspect)
            color: card.colRaised
            radius: card.thumbRadius
            MaterialSymbol {
                anchors.centerIn: parent
                visible: thumb.status !== Image.Ready
                text: thumb.status === Image.Error ? "broken_image" : Deck.kind(card.entry?.name ?? "") === "video" && !card.entry?.item ? "movie" : "image"
                iconSize: 24 * card.u
                color: card.colMuted
                opacity: 0.5
            }
        }
        Image {
            id: thumb
            anchors.fill: thumbBase
            source: card.picture
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.ceil(thumbBase.width * 1.3), Math.ceil(thumbBase.height * 1.3))
            asynchronous: true
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(220) } }
        }
        Loader {
            anchors.fill: thumbBase
            active: !!card.art
            visible: card.artOpacity > 0
            opacity: card.artOpacity
            sourceComponent: CardPicture { source: card.art; sourceAspect: card.artAspect; shine: card.shine }
        }
        // Rounds the picture's corners (as on DeckCard: cheaper than a mask).
        Rectangle {
            x: thumbBase.x - border.width; y: thumbBase.y - border.width
            width: thumbBase.width + border.width * 2
            height: thumbBase.height + border.width * 2
            radius: card.thumbRadius + border.width
            antialiasing: true
            color: "transparent"
            border.width: 5 * card.u
            border.color: card.colSurface
        }

        Rectangle {
            id: currentTag
            visible: card.current
            transformOrigin: Item.Left
            x: thumbBase.x + 7 * card.u
            y: thumbBase.y + thumbBase.height - height - 7 * card.u
            width: currentRow.implicitWidth + 12 * card.u
            height: 19 * card.u
            radius: height / 2
            color: card.colAccent
            Row {
                id: currentRow
                anchors.centerIn: parent
                spacing: 3 * card.u
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "check"; iconSize: 12 * card.u; color: card.colAccentInk }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "current"
                    font.pixelSize: (Appearance?.font.pixelSize.smallest ?? 10) * card.u
                    font.weight: Font.Bold
                    color: card.colAccentInk
                }
            }
            SequentialAnimation {
                id: pop
                NumberAnimation { target: currentTag; property: "scale"; from: 0.4; to: 1.12; duration: AnimationConfig.scaledDuration(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                NumberAnimation { target: currentTag; property: "scale"; to: 1; duration: AnimationConfig.scaledDuration(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.standard }
            }
        }
        Rectangle {
            visible: card.favourite
            x: thumbBase.x + thumbBase.width - width - 6 * card.u
            y: thumbBase.y + 6 * card.u
            width: 24 * card.u; height: width; radius: width / 2
            color: Qt.rgba(0, 0, 0, 0.42)
            MaterialSymbol { anchors.centerIn: parent; text: "favorite"; fill: 1; iconSize: 14 * card.u; color: Appearance.colors.colError }
        }
        Rectangle {
            visible: card.saved
            x: thumbBase.x + thumbBase.width - width - 6 * card.u
            y: thumbBase.y + thumbBase.height - height - 6 * card.u
            width: 24 * card.u; height: width; radius: width / 2
            color: Qt.rgba(0, 0, 0, 0.5)
            MaterialSymbol { anchors.centerIn: parent; text: "download_done"; iconSize: 14 * card.u; color: Qt.rgba(1, 1, 1, 1) }
        }
        Rectangle {
            visible: card.download >= 0
            x: thumbBase.x
            y: thumbBase.y + thumbBase.height - height
            width: thumbBase.width * Math.max(0.02, card.download)
            height: 3 * card.u
            color: card.colAccent
            Behavior on width { NumberAnimation { duration: AnimationConfig.scaledDuration(200) } }
        }

        StyledText {
            id: titleText
            x: card.pad + 3 * card.u
            y: thumbBase.y + thumbBase.height + 6 * card.u
            width: thumbBase.width - 6 * card.u
            text: card.title
            elide: Text.ElideRight
            font.pixelSize: (Appearance?.font.pixelSize.smallie ?? 13) * card.u
            font.weight: Font.DemiBold
            color: card.colInk
        }
        StyledText {
            id: metaText
            x: titleText.x
            y: titleText.y + titleText.height
            width: titleText.width
            text: card.meta
            elide: Text.ElideRight
            font.pixelSize: (Appearance?.font.pixelSize.smallest ?? 10) * card.u
            color: card.colMuted
        }

        Rectangle {
            anchors.fill: parent
            visible: opacity > 0
            opacity: card.hovered ? 0 : card.dim
            radius: parent.radius
            color: Qt.rgba(0, 0, 0, 1)
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.clicked()
        onDoubleClicked: card.doubleClicked()
    }
}

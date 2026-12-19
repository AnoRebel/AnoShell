pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.services

// The picker's "fan" view: every wallpaper a blade riveted to a hub in the
// left of the screen, low down, the fan opening towards the middle of the
// screen. The blade pointing at the middle is the one in front (larger);
// its neighbours spread either side and shrink away. Wheel, arrows or a
// drag across the blades turn the fan (WallpaperDeck). Dealing folds the
// blades into the front one; a peek swings the fan away into its corner.
Item {
    id: view
    required property Item deck
    readonly property real u: deck.u

    readonly property real hubX: 130 * u
    readonly property real hubY: height * 0.62
    // The way the fan faces (radians, screen coordinates: 0 right, down positive).
    readonly property real aim: Math.atan2(height / 2 - hubY, width / 2 - hubX)
    readonly property real stem: 220 * u        // hub to picture
    readonly property real bladeW: 340 * u      // the picture card's width (along the blade)
    readonly property real frontScale: 1.3
    readonly property real step1: 25 * Math.PI / 180
    readonly property real stepN: 12 * Math.PI / 180
    // Dragging this far across the blades turns the fan by one.
    readonly property real pitch: 110 * u
    readonly property point tangent: Qt.point(-Math.sin(aim), Math.cos(aim))

    // Where the chosen card leaves from: the front blade's picture, lying along it.
    function frontPlace() {
        const r = (stem + bladeW / 2) * frontScale
        return { x: hubX + r * Math.cos(aim) - deck.cardW / 2, y: hubY + r * Math.sin(aim) - deck.cardH / 2,
            rotation: aim * 180 / Math.PI, scale: 1 }
    }
    // What Enter does sits along the foot, clear of the blades.
    readonly property real actionsX: width * 0.6
    readonly property real actionsY: height - 76 * u + deck.peek * 40 * u

    opacity: 1 - deck.peek
    visible: deck.view === "fan" && opacity > 0.01
    transform: Translate { x: -view.deck.peek * 260 * view.u; y: view.deck.peek * 260 * view.u }

    Repeater {
        model: view.deck.view === "fan" ? view.deck.slots : 0

        DeckSlot {
            id: blade
            deck: view.deck
            // Folded into the front blade until it's dealt.
            readonly property real theta: (d < 0 ? -1 : 1) * (Math.min(ad, 1) * view.step1 + Math.max(0, ad - 1) * view.stepN) * dealt

            x: view.hubX
            y: view.hubY
            transformOrigin: Item.TopLeft // turns and grows round the hub
            rotation: (view.aim + theta) * 180 / Math.PI
            scale: (1 + (view.frontScale - 1) * near) * Math.pow(0.95, Math.max(0, ad - 1))
            z: 100 - ad
            opacity: Math.max(0, Math.min(1, view.deck.side + 1 - ad)) * Math.min(1, dealt * 2)
            visible: live && opacity > 0.01 && !lifted

            Rectangle { // the stem, from the rivet to the picture
                x: -10 * view.u
                y: -height / 2
                width: view.stem + 20 * view.u
                height: 14 * view.u
                radius: height / 2
                color: card.colSurface
                border.width: 1
                border.color: Qt.rgba(card.colLine.r, card.colLine.g, card.colLine.b, 0.8)
            }
            PictureCard {
                id: card
                x: view.stem
                y: -height / 2
                width: view.bladeW
                height: implicitHeight
                u: view.u
                entry: blade.entry
                picture: view.deck.pictureOf(blade.entry)
                pictureAspect: view.deck.width / Math.max(1, view.deck.height)
                front: blade.near
                dim: Math.min(0.45, Math.max(0, blade.ad - 0.5) * 0.09)
                dress: view.deck.dressOf(blade.entry)
                current: view.deck.isActive(blade.entry)
                favourite: view.deck.isFavourite(blade.entry)
                saved: !!blade.entry?.item && view.deck.isSaved(blade.entry)
                download: !!blade.entry?.item && Wallhaven.downloadingId === blade.entry.name ? Wallhaven.downloadProgress : -1
                title: view.deck.titleOf(blade.entry)
                meta: view.deck.metaOf(blade.entry)
                art: blade.playing && view.deck.previewItem.motionShown > 0 ? view.deck.liveArt : null
                artAspect: pictureAspect
                artOpacity: view.deck.previewItem.motionShown
                onClicked: blade.idx === view.deck.currentIndex ? view.deck.pickCurrent() : view.deck.go(blade.idx)
                onDoubleClicked: { view.deck.go(blade.idx); view.deck.pickCurrent() }
            }
        }
    }

    // The rivet.
    Rectangle {
        z: 200
        x: view.hubX - width / 2
        y: view.hubY - height / 2
        width: 46 * view.u
        height: width
        radius: width / 2
        color: view.deck.tint.accent
        opacity: Math.min(1, view.deck.deal * 2)
        border.width: 3 * view.u
        border.color: Qt.rgba(0, 0, 0, 0.35)
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.36
            height: width
            radius: width / 2
            color: view.deck.tint.accentInk
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.services

// The picker's "carousel" view: the wallpapers stand round a ring seen in
// perspective, the one in front flat and largest in the middle, the rest
// turning away and receding (and darkening) round either side. Wheel,
// arrows or a sideways drag turn the ring (WallpaperDeck). Cards rise from
// below as they're dealt; a peek lowers the ring out of the way.
Item {
    id: view
    required property Item deck
    readonly property real u: deck.u

    readonly property real cardW: 500 * u
    readonly property real ringR: 820 * u
    readonly property real focal: 2.4 * ringR
    readonly property real step: 26 * Math.PI / 180  // round the ring from one card to the next
    readonly property real centreX: width / 2
    readonly property real centreY: height * 0.56
    readonly property real pitch: ringR * step * 0.75
    readonly property point tangent: Qt.point(1, 0)
    // The front card's height (its picture keeps the screen's shape).
    readonly property real cardH: gauge.implicitHeight

    function frontPlace() {
        return { x: centreX - deck.cardW / 2, y: centreY - deck.cardH / 2, rotation: 0, scale: 1 }
    }
    readonly property real actionsX: width / 2
    readonly property real actionsY: centreY + cardH / 2 + 22 * u + (1 - deck.deal) * 60 * u + deck.peek * 40 * u

    opacity: 1 - deck.peek
    visible: deck.view === "carousel" && opacity > 0.01
    transform: Translate { y: view.deck.peek * view.height * 0.45 }

    PictureCard { id: gauge; visible: false; width: view.cardW; u: view.u; pictureAspect: view.deck.width / Math.max(1, view.deck.height); title: "Wallpaper"; meta: "JPG" }

    Repeater {
        model: view.deck.view === "carousel" ? view.deck.slots : 0

        DeckSlot {
            id: slot
            deck: view.deck
            readonly property real phi: d * view.step
            readonly property real depth: view.ringR * (1 - Math.cos(phi))
            readonly property real persp: view.focal / (view.focal + depth)

            width: view.cardW
            height: view.cardH
            x: view.centreX + view.ringR * Math.sin(phi) * persp - width / 2
            y: view.centreY - height / 2 + (1 - dealt) * (height + 160 * view.u)
            scale: persp
            z: 100 - ad
            // Gone before a card turns its back.
            opacity: Math.max(0, Math.min(1, (view.deck.side + 0.6 - ad) * 1.4))
            visible: live && opacity > 0.01 && !lifted
            transform: Rotation {
                origin.x: slot.width / 2
                origin.y: slot.height / 2
                axis { x: 0; y: 1; z: 0 }
                angle: -slot.phi * 180 / Math.PI
            }

            PictureCard {
                anchors.fill: parent
                u: view.u
                entry: slot.entry
                picture: view.deck.pictureOf(slot.entry)
                pictureAspect: view.deck.width / Math.max(1, view.deck.height)
                front: slot.near
                dim: Math.min(0.6, slot.depth / view.ringR * 0.75)
                dress: view.deck.dressOf(slot.entry)
                current: view.deck.isActive(slot.entry)
                favourite: view.deck.isFavourite(slot.entry)
                saved: !!slot.entry?.item && view.deck.isSaved(slot.entry)
                download: !!slot.entry?.item && Wallhaven.downloadingId === slot.entry.name ? Wallhaven.downloadProgress : -1
                title: view.deck.titleOf(slot.entry)
                meta: view.deck.metaOf(slot.entry)
                art: slot.playing && view.deck.previewItem.motionShown > 0 ? view.deck.liveArt : null
                artAspect: pictureAspect
                artOpacity: view.deck.previewItem.motionShown
                onClicked: slot.idx === view.deck.currentIndex ? view.deck.pickCurrent() : view.deck.go(slot.idx)
                onDoubleClicked: { view.deck.go(slot.idx); view.deck.pickCurrent() }
            }
        }
    }
}

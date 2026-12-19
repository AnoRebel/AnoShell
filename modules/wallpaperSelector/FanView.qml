pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// The picker's "fan" view: every wallpaper a blade riveted to a hub (left
// of the screen, low down, unless dragged elsewhere: background.picker.fanHubX/Y,
// a double-click puts it back), the fan opening towards the middle of the
// screen. The blade pointing at the middle is the one in front (larger);
// its neighbours spread either side and shrink away. Wheel, arrows or a
// drag across the blades turn the fan (WallpaperDeck). Dealing folds the
// blades into the front one; a peek swings the fan away into its corner.
Item {
    id: view
    required property Item deck
    readonly property real u: deck.u

    // The hub: where it was dragged to (fractions of the screen), kept on screen.
    readonly property real savedX: Config.options?.background?.picker?.fanHubX ?? -1
    readonly property real savedY: Config.options?.background?.picker?.fanHubY ?? -1
    readonly property real hubMargin: 40 * u
    property bool hubMoving: false
    property point hubDragged: Qt.point(0, 0)
    readonly property bool hubHeld: hubMoving || hubTap.pressed
    readonly property real hubX: Math.max(hubMargin, Math.min(width - hubMargin,
        hubMoving ? hubDragged.x : savedX >= 0 ? savedX * width : 130 * u))
    readonly property real hubY: Math.max(hubMargin, Math.min(height - hubMargin,
        hubMoving ? hubDragged.y : savedY >= 0 ? savedY * height : height * 0.62))
    // The way the fan faces (radians, screen coordinates: 0 right, down positive).
    readonly property real aim: Math.atan2(height / 2 - hubY, width / 2 - hubX)
    readonly property real stem: 220 * u        // hub to picture
    readonly property real bladeW: 340 * u      // the picture card's width (along the blade)
    readonly property real bladeH: gauge.implicitHeight
    readonly property real frontScale: 1.3
    readonly property real step1: 25 * Math.PI / 180
    readonly property real stepN: 12 * Math.PI / 180
    // Dragging this far across the blades turns the fan by one.
    readonly property real pitch: 110 * u
    readonly property point tangent: Qt.point(-Math.sin(aim), Math.cos(aim))

    // A blade's picture faces up whichever way the fan opens (degrees, added to the blade's).
    function flip(angle) { return Math.cos(angle) < 0 ? 180 : 0 }
    // The chosen card flies as the front blade's picture (bladeW × bladeH),
    // from where its blade is, or from the front blade's place.
    function frontPlace() {
        const r = (stem + bladeW / 2) * frontScale
        return { x: hubX + r * Math.cos(aim) - bladeW / 2, y: hubY + r * Math.sin(aim) - bladeH / 2,
            rotation: (aim * 180 / Math.PI + flip(aim) + 540) % 360 - 180, scale: frontScale }
    }
    function placeOf(e) {
        const k = deck.keyOf(e)
        for (let i = 0; i < blades.count; i++) {
            const b = blades.itemAt(i)
            if (b && b.live && deck.keyOf(b.entry) === k) return deck.placeOfCard(b.face)
        }
        return null
    }
    // What Enter does sits along the foot, clear of the blades.
    readonly property real actionsX: width * 0.6
    readonly property real actionsY: height - 76 * u + deck.peek * 40 * u

    opacity: 1 - deck.peek
    visible: deck.view === "fan" && opacity > 0.01
    // A peek swings it away behind its hub.
    transform: Translate { x: -Math.cos(view.aim) * view.deck.peek * 370 * view.u; y: -Math.sin(view.aim) * view.deck.peek * 370 * view.u }

    PictureCard { id: gauge; visible: false; width: view.bladeW; u: view.u; pictureAspect: view.deck.width / Math.max(1, view.deck.height); title: "Wallpaper"; meta: "JPG" }

    Repeater {
        id: blades
        model: view.deck.view === "fan" ? view.deck.slots : 0

        DeckSlot {
            id: blade
            deck: view.deck
            // Folded into the front blade until it's dealt.
            readonly property real theta: (d < 0 ? -1 : 1) * (Math.min(ad, 1) * view.step1 + Math.max(0, ad - 1) * view.stepN) * dealt
            readonly property Item face: card
            // Hovered, it slides out along itself and grows a little (as the deck's cards lift).
            property real hover: card.hovered && !AnimationConfig.reducedMotion ? 1 : 0
            Behavior on hover { MotionSpring { token: "snappy" } }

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
                width: card.x + 20 * view.u
                height: 14 * view.u
                radius: height / 2
                color: card.colSurface
                border.width: 1
                border.color: Qt.rgba(card.colLine.r, card.colLine.g, card.colLine.b, 0.8)
            }
            PictureCard {
                id: card
                x: view.stem + 24 * view.u * blade.hover
                y: -height / 2
                rotation: view.flip(view.aim) // the whole fan turns its pictures over together
                scale: 1 + 0.05 * blade.hover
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

    // The rivet: drag it to move the fan, double-click to put it back.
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

        HoverHandler { cursorShape: view.hubMoving ? Qt.ClosedHandCursor : Qt.OpenHandCursor; margin: 12 * view.u }
        TapHandler {
            id: hubTap
            margin: 12 * view.u
            gesturePolicy: TapHandler.ReleaseWithinBounds // a click here doesn't peek
            onDoubleTapped: {
                Config.setNestedValue("background.picker.fanHubX", -1)
                Config.setNestedValue("background.picker.fanHubY", -1)
            }
        }
        DragHandler {
            property point from: Qt.point(0, 0)
            target: null
            margin: 12 * view.u
            enabled: !view.deck.choosing
            onActiveChanged: {
                if (active) {
                    from = Qt.point(view.hubX, view.hubY)
                    view.hubDragged = from
                    view.hubMoving = true
                } else {
                    // Kept once let go (not every frame).
                    Config.setNestedValue("background.picker.fanHubX", view.hubX / Math.max(1, view.width))
                    Config.setNestedValue("background.picker.fanHubY", view.hubY / Math.max(1, view.height))
                    view.hubMoving = false
                }
            }
            onActiveTranslationChanged: if (active) view.hubDragged = Qt.point(from.x + activeTranslation.x, from.y + activeTranslation.y)
        }
    }
}

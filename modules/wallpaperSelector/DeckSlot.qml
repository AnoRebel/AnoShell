import QtQuick

// One of the `slots` items a picker view (the deck's hand, the fan, the
// carousel) shows its cards with, whatever the folder's size: it holds the
// card nearest the deck's position of those it can hold (every `slots`-th)
// and changes card only out of sight. The views place it from `d`.
Item {
    required property Item deck
    required property int index

    readonly property int idx: index + deck.slots * Math.round((deck.pos - index) / deck.slots)
    readonly property real d: idx - deck.pos          // places from the front, fractional while moving
    readonly property real ad: Math.abs(d)
    readonly property bool live: idx >= 0 && idx < deck.count && ad < deck.side + 1
    readonly property var entry: live ? deck.displayed[idx] : null
    readonly property bool lifted: deck.choosing && !!entry && deck.keyOf(entry) === deck.keyOf(deck.chosen)
    readonly property bool playing: !!entry && deck.previewItem.playing !== "" && deck.previewItem.playing === deck.motionOf(entry)
    readonly property real near: Math.max(0, 1 - ad)   // 1 in front
    // Dealt in, the middle first (0..1, eased).
    readonly property real dealt: {
        const t = Math.max(0, Math.min(1, deck.deal * (1 + 0.09 * deck.side) - 0.09 * ad))
        return 1 - Math.pow(1 - t, 3)
    }
}

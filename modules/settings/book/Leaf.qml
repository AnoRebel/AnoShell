import QtQuick
import qs.modules.common.widgets
import "chapters.js" as Chapters

// A right-hand page of settings: one of the Settings pages, as it is (its
// controls write Config as they do there), showing only the cards whose
// configKeys meet the spread's `keys` ("*": all of it). A page that runs long
// scrolls. `reveal(key)` opens and scrolls to the card holding a key, as the
// Ctrl+K palette does in the pages.
// After dhrruvsharma's Leaf.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Item {
    id: leaf

    property string page: ""
    property var keys: "*"
    readonly property Item pageItem: loader.item
    readonly property alias flick: flick

    clip: true
    onKeysChanged: leaf._trim()

    StyledFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: (loader.item?.implicitHeight ?? 0) + 24
        boundsBehavior: Flickable.StopAtBounds

        Loader {
            id: loader
            width: flick.width
            source: leaf.page ? Qt.resolvedUrl("../" + Chapters.pageFile(leaf.page)) : ""
            onLoaded: leaf._trim()
        }
    }

    // Only the spread's cards: a direct child of the page stays when it is (or
    // holds) a card meeting the keys; headers, previews and the rest go.
    function _trim() {
        if (leaf.keys === "*" || !loader.item) return;
        for (const c of loader.item.children) {
            if (!leaf._holdsCard(c, 3)) c.visible = false;
        }
    }
    function _holdsCard(item, depth) {
        if (!item) return false;
        if (Array.isArray(item.configKeys) && item.title !== undefined) return Chapters.cardMatches(item.configKeys, leaf.keys);
        if (depth <= 0) return false;
        for (const c of item.children) if (leaf._holdsCard(c, depth - 1)) return true;
        return false;
    }

    // The card holding a key (or titled "card:<title>"), as the palette finds it.
    function cardFor(key) {
        if (!loader.item) return null;
        const top = key.split(".")[0];
        const title = key.startsWith("card:") ? key.slice(5).split("#")[0] : null;
        const stack = [loader.item];
        while (stack.length) {
            const cur = stack.shift();
            if (!cur) continue;
            if (Array.isArray(cur.configKeys) && cur.visible) {
                if (title !== null && cur.title === title) return cur;
                for (const ck of cur.configKeys) if (ck === key || ck === top || key.startsWith(ck + ".")) return cur;
            }
            for (const c of cur.children) stack.push(c);
        }
        return null;
    }
    property Item shownCard: null
    function reveal(key) {
        const card = leaf.cardFor(key);
        if (!card) return;
        if (card.expanded === false) card.expanded = true;
        leaf.shownCard = card;
        // After the card has opened and the page laid out.
        Qt.callLater(() => {
            const y = card.mapToItem(flick.contentItem, 0, 0).y;
            flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, y - 12));
        });
    }
}

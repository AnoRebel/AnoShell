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
    // Only cards: the page's header, previews and notes go (a chapter's plate shows those).
    property bool bare: true
    readonly property Item pageItem: loader.item
    readonly property alias flick: flick

    clip: true
    signal swipeMoved(real dx)
    signal swipeEnded(real dx, real dy, real vx)
    signal pageRequested(int index)
    Connections {
        target: loader.item
        ignoreUnknownSignals: true
        function onPageRequested(index) { leaf.pageRequested(index) }
    }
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
        // In the Flickable, so it gets a vertical drag first; the book turns.
        Swipe {
            onMoved: dx => leaf.swipeMoved(dx)
            onEnded: (dx, dy, vx) => leaf.swipeEnded(dx, dy, vx)
        }
    }

    // Only the spread's cards: a direct child of the page stays when it is (or
    // holds) a card meeting the keys; headers, previews and the rest go. (A drag
    // ghost lives on the window, not among them.) Run as the page is built,
    // while the spread isn't shown yet, so `visible` is only ever set here.
    property var _hidden: []
    function _trim() {
        if (!loader.item || leaf.keys === "*" && !leaf.bare) return;
        const out = [];
        for (const c of loader.item.children) {
            if (!leaf._holdsCard(c, 3)) { c.visible = false; out.push(c); }
        }
        leaf._hidden = out;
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
            if (leaf._hidden.includes(cur)) continue;
            if (Array.isArray(cur.configKeys)) {
                if (title !== null && cur.title === title) return cur;
                for (const ck of cur.configKeys) if (ck === key || ck === top || key.startsWith(ck + ".")) return cur;
            }
            for (const c of cur.children) stack.push(c);
        }
        return null;
    }
    function _rowIn(card, key) {
        const stack = [...card.children];
        while (stack.length) {
            const c = stack.shift();
            if (c.configKey === key && c.visible) return c;
            for (const k of c.children) stack.push(k);
        }
        return null;
    }
    // A bar group clicked on the plate: lit and scrolled to, as the Bar page does.
    function showGroup(gid) {
        const page = loader.item;
        if (!page || page.highlightGroup === undefined) return;
        page.highlightGroup = gid;
        groupClear.restart();
        const stack = [page];
        while (stack.length) {
            const c = stack.shift();
            if (c.gid === gid && c.visible) {
                const y = c.mapToItem(flick.contentItem, 0, 0).y;
                flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, y - flick.height / 3));
                return;
            }
            for (const k of c.children) stack.push(k);
        }
    }
    Timer { id: groupClear; interval: 1600; onTriggered: if (loader.item) loader.item.highlightGroup = "" }
    property Item shownCard: null
    function reveal(key) {
        const card = leaf.cardFor(key);
        if (!card) return;
        if (card.expanded === false) card.expanded = true;
        leaf.shownCard = card;
        // The key's own row when the card has one, else the card's top; after
        // the card has opened and the page laid out.
        const row = leaf._rowIn(card, key);
        Qt.callLater(() => {
            const y = (row ?? card).mapToItem(flick.contentItem, 0, 0).y - (row ? flick.height / 3 : 0);
            flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, y - 12));
        });
    }
}

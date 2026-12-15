pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings
import "chapters.js" as Chapters
import "swipe.js" as Swipe

// The Style Book (settings.style = book): Settings as a book. Boards, a block
// of pages with the spread that's open on it, the leaf that turns when you go
// to another, thumb-index tabs for the chapters (those passed stand out of the
// left edge, those ahead out of the right), a ribbon back to the contents, and
// page corners that turn on a click. It opens on its cover as Settings opens and
// closes back onto it. Keys: ← → PgUp PgDn turn, Home the contents, 1–9 and 0
// a chapter (Esc closes Settings; the rest go on to Settings' own key handler).
//
// Spreads are built only while open or turning in, two at most. Turns animate
// only on input, at Appearance's speed; reduced motion turns at once.
// Ported from dhrruvsharma's Book.qml and Customizer.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Item {
    id: stage

    anchors.fill: parent
    focus: true

    // Where the Ctrl+K palette sits over the book (the size of the pages' card).
    readonly property alias paletteHost: paletteHost
    // Seen: open, or its cover still swinging shut.
    readonly property bool showing: !book.shut || coverAnim.running || coverOpen.running
    // The book with its boards and tabs, in the window (the window's input region).
    readonly property rect area: Qt.rect(book.x - (book.board + 44) * book.scale, book.y - book.board * book.scale,
        (book.width + 2 * (book.board + 44)) * book.scale, (book.height + 2 * book.board + 64) * book.scale)
    readonly property bool instant: AnimationConfig.reducedMotion || !AnimationConfig.enabled
    property int lastSpread: 0
    property alias alive: book.alive

    function open(where) {
        const i = Chapters.resolve(where);
        const at = i >= 0 ? i : stage.lastSpread;
        stage.forceActiveFocus();
        if (!book.shut && !coverAnim.closing) { book.go(at); return; }
        book.openAt(at);
    }
    function close() {
        stage.lastSpread = book._target >= 0 ? book._target : book.current;
        book.close();
    }
    // Ctrl+K picked a setting: turn to the spread holding it and show its card.
    function reveal(key, pageIndex) {
        const page = SettingsRegistry.pages[pageIndex]?.name ?? "";
        const i = Chapters.spreadForKey(key, page);
        if (i < 0) return;
        book._pendingKey = key;
        if (book.shut) book.openAt(i);
        else if (i === book.current && !book.turning) book._showPending();
        else book.go(i);
    }

    Connections {
        target: GlobalStates
        function onSettingsOpenChanged() {
            if (!GlobalStates.settingsOpen) stage.close();
            else if (GlobalStates.settingsBookAt) stage._openAt();
            else stage.open("");
        }
        function onSettingsBookAtChanged() { stage._openAt() }
    }
    function _openAt() {
        const at = GlobalStates.settingsBookAt;
        if (!at || !GlobalStates.settingsOpen) return;
        GlobalStates.settingsBookAt = "";
        stage.open(at);
    }
    Component.onCompleted: if (GlobalStates.settingsOpen) { if (GlobalStates.settingsBookAt) stage._openAt(); else stage.open("") }

    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
        if (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown) book.next();
        else if (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp) book.prev();
        else if (event.key === Qt.Key_Home) book.go(0);
        else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) book.go(Chapters.chapterStart(event.key - Qt.Key_0));
        else if (event.key === Qt.Key_0) book.go(Chapters.chapterStart(10));
        else return;
        event.accepted = true;
    }

    // For the rig test (`settings bookState`): where things are, in the window.
    function state() {
        const f = book.front.item;
        const rows = {};
        const page = f?.leaf?.pageItem;
        if (page && !book.turning) {
            const view = f.leaf.mapToItem(null, 0, 0, f.leaf.width, f.leaf.height);
            const stack = [page];
            while (stack.length) {
                const cur = stack.shift();
                if (!cur || !cur.visible) continue;
                if (typeof cur.configKey === "string" && cur.configKey && cur.checked !== undefined) {
                    const sw = stage._switchIn(cur);
                    if (sw) {
                        const p = sw.mapToItem(null, sw.width / 2, sw.height / 2);
                        if (p.y > view.y && p.y < view.y + view.height) rows[cur.configKey] = [p.x, p.y];
                    }
                }
                for (const c of cur.children) stack.push(c);
            }
        }
        // The cards the right page shows (not those it left out).
        const cards = page ? page.children.filter(c => Array.isArray(c.configKeys) && !f.leaf._hidden.includes(c)).map(c => c.title) : [];
        // A first card's heading (text, no control): somewhere a swipe on the right page starts.
        const c0 = page ? page.children.find(c => Array.isArray(c.configKeys) && c.visible && !f.leaf._hidden.includes(c)) : null;
        const cp = c0 ? c0.mapToItem(null, c0.width * 0.4, 18) : null;
        const s = Chapters.spreads[book.current];
        const fp = book.mapToItem(null, book.pageW * 0.5, 30);
        // On the contents: each entry's centre and the spread it starts.
        const entries = [];
        for (const st = s?.id === "contents" && f ? [f] : []; st.length;) {
            const c = st.pop();
            if (c.modelData?.n !== undefined && c.start !== undefined) { const r = c.mapToItem(null, c.width / 2, c.height / 2); entries.push([r.x, r.y, c.start]); }
            else for (const k of c.children) st.push(k);
        }
        const rp = ribbonArea.mapToItem(null, ribbonArea.width / 2, ribbonArea.height / 2);
        // A first card's body, below its header, where a press is paper (no control).
        let body = null;
        if (c0 && !book.turning) {
            const view = f.leaf.mapToItem(null, 0, 0, f.leaf.width, f.leaf.height);
            for (let y = 70; y < c0.height - 8 && !body; y += 6) {
                const q = c0.mapToItem(null, c0.width * 0.3, y);
                if (q.y > view.y + 8 && q.y < view.y + view.height - 8 && !paperSwipe.onControl(q)) body = [q.x, q.y];
            }
        }
        // The first slider and text field in view on the right page (handle / middle), for drags and typing.
        let slider = null, field = null;
        if (page && !book.turning) {
            const view = f.leaf.mapToItem(null, 0, 0, f.leaf.width, f.leaf.height);
            const inView = q => q.x > view.x + 8 && q.x < view.x + view.width - 8 && q.y > view.y + 8 && q.y < view.y + view.height - 8;
            for (const st = [page]; st.length && !(slider && field);) {
                const c = st.shift();
                if (!c || !c.visible || !c.enabled) continue;
                if (!slider && c.visualPosition !== undefined && c.from !== undefined && c.value !== undefined && c.availableWidth !== undefined) {
                    const q = c.mapToItem(null, c.leftPadding + c.visualPosition * c.availableWidth, c.height / 2);
                    if (inView(q)) slider = { at: [q.x, q.y], value: c.value };
                } else if (!field && c.cursorPosition !== undefined && !c.readOnly && c.width > 30) {
                    const q = c.mapToItem(null, c.width / 2, c.height / 2);
                    if (inView(q)) field = { at: [q.x, q.y], text: c.text, focused: c.activeFocus, focus: c.focus,
                        windowActive: stage.Window.active, focusItem: String(stage.Window.activeFocusItem) };
                }
                for (const k of c.children) st.push(k);
            }
        }
        return { shut: book.shut, turning: book.turning, current: book.current, spreadId: s?.id ?? "", chapter: s?.chapter ?? -1,
            pages: f ? [f.leftPage, f.rightPage].map(pg => { const r = pg.mapToItem(null, 0, 0, pg.width, pg.height); return [r.x, r.y, r.width, r.height]; }) : [],
            entries, ribbon: [rp.x, rp.y], slider, field, body,
            scrollY: f?.leaf?.flick.contentY ?? 0, heading: cp ? [cp.x, cp.y] : [],
            alive: book.alive, binding: BookStyle.binding, title: BookStyle.b.title, focus: [fp.x, fp.y], rows, cards,
            tabs: Array.from({ length: tabs.count }, (_, i) => { const t = tabs.itemAt(i); const r = t.mapToItem(null, 0, 0, t.width, t.height); return [r.x, r.y, r.width, r.height]; }),
            shownCard: f?.leaf?.shownCard?.title ?? "" };
    }
    function _switchIn(row) {
        const stack = [...row.children];
        while (stack.length) {
            const c = stack.shift();
            if (c.checked !== undefined && c.configKey === undefined) return c;
            for (const k of c.children) stack.push(k);
        }
        return null;
    }

    // Clicks on the book stay on it and give it the keys.
    MouseArea {
        x: stage.area.x; y: stage.area.y; width: stage.area.width; height: stage.area.height
        onPressed: mouse => { stage.forceActiveFocus(); mouse.accepted = false }
    }

    Item {
        id: book

        property real pageW: 680
        property real pageH: 860
        readonly property real board: 14
        readonly property int count: Chapters.spreads.length
        readonly property real fit: Math.min(1, (stage.width - 24) / (book.width + 2 * book.board + 88), (stage.height - 24) / (book.height + 2 * book.board + 64))

        // Spreads alive (Spread counts itself).
        property int alive: 0
        property int current: 0
        property bool shut: true
        property real openness: 0
        readonly property bool turning: turnAnim.running || settleAnim.running || coverAnim.running || book._target >= 0
        readonly property int turnDuration: AnimationConfig.scaledDuration(720)
        readonly property int coverDuration: AnimationConfig.scaledDuration(820)

        width: book.pageW * 2
        height: book.pageH
        scale: book.fit
        transformOrigin: Item.TopLeft
        x: (stage.width - book.width * book.fit) / 2
        y: (stage.height - book.height * book.fit) / 2 - 12 * book.fit

        transform: Translate { x: -book.pageW / 2 * (1 - book.openness) * book.fit }

        // ── Spreads ─────────────────────────────────────────────────────────
        Component { id: contentsC; Contents {} }
        Component {
            id: chapterC
            Spread {
                id: sp
                readonly property var data: Chapters.spreads[(sp.parent as Loader)?.index ?? 0] ?? ({})
                readonly property alias leaf: leafItem
                leftContent: Plate {
                    onGroupClicked: gid => leafItem.showGroup(gid)
                    width: sp.leftArea.width
                    height: sp.leftArea.height
                    spread: sp.data
                    chapter: Chapters.chapters.find(c => c.n === sp.data.chapter) ?? null
                    figure: (sp.parent as Loader)?.index ?? 0
                }
                Leaf {
                    id: leafItem
                    width: sp.rightArea.width
                    height: sp.rightArea.height
                    page: sp.data.page ?? ""
                    keys: sp.data.keys ?? "*"
                    bare: sp.data.chapter !== Chapters.chapters[Chapters.chapters.length - 1].n
                    // A page's link to another page (Home's Player card) turns to that page's spread.
                    onSwipeMoved: dx => book._swipeMove(dx)
                    onSwipeEnded: (dx, dy, vx) => book._swipeEnd(dx, dy, vx)
                    onPageRequested: idx => book.go(Chapters.spreadForKey("card:", SettingsRegistry.pages[idx]?.name ?? ""))
                }
            }
        }

        property Loader front: slotA
        readonly property Loader spare: book.front === slotA ? slotB : slotA
        property int _target: -1
        property int _queued: -1
        property real _dir: 1
        property string _pendingKey: ""

        function _fill(slot, i) {
            slot.sourceComponent = undefined;
            slot.index = i;
            slot.sourceComponent = i === 0 ? contentsC : chapterC;
        }
        function _setUp(slot) {
            const it = slot.item;
            const s = Chapters.spreads[slot.index];
            const ch = Chapters.chapters.find(c => c.n === s.chapter);
            it.pageW = book.pageW;
            it.pageH = book.pageH;
            it.number = 2 * slot.index + 2;
            it.book = book;
            it.chapterTitle = ch ? ch.title : "";
            it.sectionTitle = s.section;
            it.leftPage.visible = Qt.binding(() => !book.shut || leaf.active);
        }
        function _showPending() {
            if (!book._pendingKey) return;
            book.front.item?.leaf?.reveal(book._pendingKey);
            book._pendingKey = "";
        }

        function go(i) {
            if (i < 0 || i >= book.count || book.shut) return;
            if (book.turning) { book._queued = i; return; }
            if (i === book.current) { book._showPending(); return; }
            book._target = i;
            book._dir = i > book.current ? 1 : -1;
            book._fill(book.spare, i);
        }
        function next() { book.go(book.current + 1) }
        function prev() { book.go(book.current - 1) }

        function _turnIn() {
            if (book._target < 0 || book.shut || coverAnim.running || !book.spare.item || book.spare.index !== book._target) return;
            if (stage.instant) { book._turned(); return; }
            const dir = book._dir;
            leaf.dir = dir;
            leaf.frontItem = dir > 0 ? book.front.item.rightPage : book.front.item.leftPage;
            leaf.backItem = dir > 0 ? book.spare.item.leftPage : book.spare.item.rightPage;
            leaf.progress = 0;
            leaf.active = true;
            // Held by a swipe: the leaf follows the finger until it's let go.
            if (book._held) { leaf.progress = Swipe.progress(book._swipeDx, dir, book.pageW); return; }
            // A longer jump riffles past the pages between, a little quicker.
            const leaves = Math.abs(book._target - book.current);
            riffle.leaves = Math.min(3, leaves - 1);
            turnAnim.duration = leaves > 1 ? Math.round(book.turnDuration * 0.86) : book.turnDuration;
            turnAnim.restart();
        }
        function _turned() {
            const old = book.front;
            book.front = book.spare;
            book.current = book._target;
            old.sourceComponent = undefined;
            old.index = -1;
            leaf.active = false;
            leaf.frontItem = null;
            leaf.backItem = null;
            riffle.leaves = 0;
            book._target = -1;
            book._showPending();
            // The next turn a tick later, once the old spread is gone (never three alive).
            if (book._queued >= 0) { const q = book._queued; book._queued = -1; Qt.callLater(() => book.go(q)); }
        }

        function openAt(i) {
            coverAnim.stop();
            turnAnim.stop();
            settleAnim.stop();
            book._held = false;
            book._target = -1;
            book._queued = -1;
            book.spare.sourceComponent = undefined;
            book.shut = true;
            book.openness = 0;
            leaf.active = false;
            if (book.front.index !== i || !book.front.item) book._fill(book.front, i);
            book.current = i;
            coverOpen.start();
        }
        function close() {
            coverOpen.stop();
            if (book.shut || coverAnim.running && coverAnim.closing) return;
            turnAnim.stop();
            settleAnim.stop();
            book._held = false;
            book._target = -1;
            book._queued = -1;
            book.spare.sourceComponent = undefined;
            riffle.leaves = 0;
            if (stage.instant) { book._shut(); return; }
            leaf.active = false;
            leaf.dir = -1;
            leaf.frontItem = book.front.item ? book.front.item.leftPage : null;
            leaf.backItem = cover;
            leaf.progress = 0;
            leaf.active = true;
            coverAnim.closing = true;
            coverAnim.restart();
        }
        function _shut() {
            leaf.active = false;
            leaf.frontItem = null;
            leaf.backItem = null;
            book.shut = true;
            book.openness = 0;
            // Nothing kept while shut: the next open builds its spread afresh.
            book.front.sourceComponent = undefined;
            book.front.index = -1;
            GlobalStates.settingsBookOnce = false;
        }

        // Starts the cover once the spread under it is built.
        Timer {
            id: coverOpen
            interval: 16
            repeat: true
            onTriggered: {
                if (!book.front.item) return;
                stop();
                if (stage.instant) {
                    book.shut = false;
                    book.openness = 1;
                    book._showPending();
                    return;
                }
                leaf.dir = 1;
                leaf.frontItem = cover;
                leaf.backItem = book.front.item.leftPage;
                leaf.progress = 0;
                leaf.active = true;
                coverAnim.closing = false;
                coverAnim.restart();
            }
        }

        ParallelAnimation {
            id: coverAnim
            property bool closing: false
            NumberAnimation {
                target: leaf; property: "progress"; from: 0; to: 1
                duration: coverAnim.closing ? Math.round(book.coverDuration * 0.68) : book.coverDuration
                easing.type: Easing.Linear
            }
            NumberAnimation {
                target: book; property: "openness"; to: coverAnim.closing ? 0 : 1
                duration: coverAnim.closing ? Math.round(book.coverDuration * 0.68) : book.coverDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.standard
            }
            onStarted: if (!coverAnim.closing) book.shut = false
            onFinished: {
                if (coverAnim.closing) { book._shut(); return; }
                leaf.active = false;
                leaf.frontItem = null;
                leaf.backItem = null;
                book._showPending();
                // The next turn a tick later, once the old spread is gone (never three alive).
            if (book._queued >= 0) { const q = book._queued; book._queued = -1; Qt.callLater(() => book.go(q)); }
            }
        }

        // ── Swipes (touch, or a mouse dragging the paper) ───────────────────
        // A horizontal drag lifts the page it starts towards and the leaf follows;
        // let go past a third of the page or on a flick and it turns over, else it
        // springs back (swipe.js decides). A mostly vertical drag never gets here:
        // the handler watches x only and can't take a drag the right page's
        // Flickable (or a control) already has. Reduced motion: no following, the
        // turn happens on release.
        property bool _held: false
        property real _swipeDx: 0
        function _swipeMove(dx) {
            book._swipeDx = dx;
            if (stage.instant || book.shut || coverAnim.running) return;
            // Back past where it started: the other page lifts instead.
            if (book._held && (dx < 0 ? 1 : -1) !== book._dir && !settleAnim.running) {
                book._held = false;
                book._dropTurn();
            }
            if (!book._held) {
                const dir = dx < 0 ? 1 : -1;
                const t = book.current + dir;
                if (Math.abs(dx) < 6 || book.turning || t < 0 || t >= book.count) return;
                book._held = true;
                book._target = t;
                book._dir = dir;
                book._fill(book.spare, t);
            }
            if (leaf.active) leaf.progress = Swipe.progress(dx, book._dir, book.pageW);
        }
        function _swipeEnd(dx, dy, vx) {
            vx /= Math.max(0.1, book.fit);   // scene px/s to the page's
            const d = Swipe.decide(dx, dy, vx, book.pageW, stage.instant);
            if (!book._held) {
                if (stage.instant && d === "turn-next") book.next();
                else if (stage.instant && d === "turn-prev") book.prev();
                return;
            }
            book._held = false;
            const turn = d === (book._dir > 0 ? "turn-next" : "turn-prev");
            // Still being built: a turn runs from _turnIn as a key's would; a cancel drops it.
            if (!leaf.active) { if (!turn) book._dropTurn(); return; }
            settleAnim.to = turn ? 1 : 0;
            settleAnim.duration = Math.max(90, Math.round((turn ? book.turnDuration : AnimationConfig.scaledDuration(360))
                * (turn ? 1 - leaf.progress : leaf.progress)));
            settleAnim.restart();
        }
        function _dropTurn() {
            leaf.active = false;
            leaf.frontItem = null;
            leaf.backItem = null;
            book.spare.sourceComponent = undefined;
            book.spare.index = -1;
            book._target = -1;
            if (book._queued >= 0) { const q = book._queued; book._queued = -1; Qt.callLater(() => book.go(q)); }
        }
        NumberAnimation {
            id: settleAnim
            target: leaf; property: "progress"
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            onFinished: settleAnim.to === 1 ? book._turned() : book._dropTurn()
        }

        NumberAnimation {
            id: turnAnim
            target: leaf; property: "progress"; from: 0; to: 1
            duration: book.turnDuration
            easing.type: Easing.Linear
            onFinished: book._turned()
        }

        // ── The binding ─────────────────────────────────────────────────────
        readonly property bool leftShown: coverAnim.running ? (coverAnim.closing ? leaf.progress < 0.5 : leaf.progress > 0.5) : !book.shut

        Rectangle {
            x: book.pageW
            y: -book.board
            width: book.pageW + book.board
            height: book.pageH + 2 * book.board
            radius: 6
            color: BookStyle.cover
            border.width: 1
            border.color: Qt.darker(BookStyle.cover, 1.5)
        }
        Rectangle {
            x: -book.board
            y: -book.board
            width: book.pageW + book.board
            height: book.pageH + 2 * book.board
            radius: 6
            visible: book.leftShown
            color: BookStyle.cover
            border.width: 1
            border.color: Qt.darker(BookStyle.cover, 1.5)
        }
        // The page block's edges: pages read on the left, pages to come on the right.
        readonly property real readShare: book.count > 1 ? book.current / (book.count - 1) : 0
        Repeater {
            model: 2
            Rectangle {
                required property int index
                readonly property bool onLeft: index === 0
                readonly property real depth: 2 + 6 * (onLeft ? book.readShare : 1 - book.readShare)
                visible: onLeft ? book.leftShown : true
                x: onLeft ? -depth : book.pageW * 2
                y: 2
                width: depth
                height: book.pageH - 2
                color: Qt.darker(BookStyle.paper, BookStyle.lightPaper ? 1.12 : 0.8)
                border.width: 1
                border.color: Qt.alpha(BookStyle.ink, 0.12)
            }
        }

        // ── The pages ───────────────────────────────────────────────────────
        Loader {
            id: slotA
            property int index: -1
            width: book.pageW * 2
            height: book.pageH
            // The spread being turned to stays hidden until its leaf takes it up.
            visible: book.front === slotA || leaf.active
            enabled: !book.turning && book.front === slotA
            onLoaded: {
                book._setUp(slotA);
                if (book.front !== slotA && book._target === slotA.index) Qt.callLater(book._turnIn);
            }
        }
        Loader {
            id: slotB
            property int index: -1
            width: book.pageW * 2
            height: book.pageH
            visible: book.front === slotB || leaf.active
            enabled: !book.turning && book.front === slotB
            onLoaded: {
                book._setUp(slotB);
                if (book.front !== slotB && book._target === slotB.index) Qt.callLater(book._turnIn);
            }
        }

        // The fold where the pages meet.
        Rectangle {
            x: book.pageW - 26
            width: 52
            height: book.pageH
            visible: book.leftShown
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.alpha("#000000", BookStyle.lightPaper ? 0.2 : 0.38) }
                GradientStop { position: 1; color: "transparent" }
            }
        }

        // ── Ribbon: back to the contents ────────────────────────────────────
        Item {
            id: ribbon
            x: book.pageW + 26
            y: -book.board - 3
            width: 11
            height: book.pageH + book.board + 56
            visible: !book.shut
            opacity: book.openness
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: ribbonArea.containsMouse ? Qt.lighter(BookStyle.ribbon, 1.2) : Qt.darker(BookStyle.ribbon, 1.15)
                    strokeColor: Qt.darker(BookStyle.ribbon, 1.6)
                    strokeWidth: 0.6
                    PathPolyline {
                        path: [Qt.point(0, 0), Qt.point(ribbon.width, 0), Qt.point(ribbon.width, ribbon.height), Qt.point(ribbon.width / 2, ribbon.height - 8), Qt.point(0, ribbon.height), Qt.point(0, 0)]
                    }
                }
            }
            MouseArea {
                id: ribbonArea
                anchors.fill: parent
                anchors.topMargin: book.pageH * 0.75
                anchors.leftMargin: -15    // a 41 px wide target for a finger
                anchors.rightMargin: -15
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.NoButton   // a tap, by touch or a click, is the TapHandler's
                TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen; onTapped: book.go(0) }
            }
        }

        Cover {
            id: cover
            x: book.pageW
            width: book.pageW
            height: book.pageH
            visible: book.shut || leaf.active && (leaf.frontItem === cover || leaf.backItem === cover)
        }

        Riffle {
            id: riffle
            pageW: book.pageW
            pageH: book.pageH
            dir: leaf.dir
            progress: leaf.progress
        }

        PageTurn {
            id: leaf
            pageW: book.pageW
            pageH: book.pageH
        }

        // ── Thumb index ─────────────────────────────────────────────────────
        Repeater {
            id: tabs
            model: Chapters.chapters
            Item {
                id: tab
                required property var modelData
                required property int index
                readonly property int start: Chapters.chapterStart(tab.modelData.n)
                readonly property bool passed: tab.start <= book.current
                readonly property bool here: Chapters.spreads[book.current]?.chapter === tab.modelData.n
                readonly property real reach: tabArea.containsMouse ? 40 : tab.here ? 34 : 28

                visible: !book.shut
                opacity: book.openness
                y: 48 + tab.index * Math.min(80, (book.pageH - 48 - 76) / Math.max(1, Chapters.chapters.length - 1))
                // The hit area stays put (at its farthest reach); only the face
                // slides out on hover, so the pointer can't chase its own edge.
                x: tab.passed ? -book.board - 40 : book.pageW * 2 + book.board + 40 - width
                width: 70
                height: 68
                z: -1

                Item {
                    id: face
                    x: (tab.passed ? 1 : -1) * (40 - tab.reach)
                    width: tab.width
                    height: tab.height
                Rectangle {
                    anchors.fill: parent
                    radius: Math.min(8, BookStyle.b.radius + 2)
                    color: tab.here ? BookStyle.accent : Qt.tint(Qt.darker(BookStyle.paper, BookStyle.lightPaper ? 1.08 : 0.82), Qt.alpha(BookStyle.accent, 0.12 + 0.03 * (tab.index % 3)))
                    border.width: 1
                    border.color: Qt.alpha(BookStyle.ink, 0.18)
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    x: tab.passed ? 6 : parent.width - width - 6
                    width: 26
                    spacing: 2
                    MaterialSymbol {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tab.modelData.icon
                        iconSize: 18
                        color: tab.here ? BookStyle.onAccent : BookStyle.ink
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: BookStyle.numeral(tab.modelData.n)
                        font.family: BookStyle.body
                        font.pixelSize: 11
                        color: tab.here ? BookStyle.onAccent : BookStyle.inkSoft
                    }
                }
                }
                MouseArea {
                    id: tabArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.NoButton
                    TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen; onTapped: book.go(tab.start) }
                    StyledToolTip { text: tab.modelData.title }
                }
            }
        }

        // ── Page corners: click a lower corner to turn ──────────────────────
        Repeater {
            model: 2
            MouseArea {
                id: corner
                required property int index
                readonly property bool onRight: index === 1
                visible: !book.shut && (corner.onRight ? book.current < book.count - 1 : book.current > 0)
                x: corner.onRight ? book.pageW * 2 - width : 0
                y: book.pageH - height
                width: 56
                height: 56
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.NoButton
                TapHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen; onTapped: corner.onRight ? book.next() : book.prev() }
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: corner.containsMouse
                    text: corner.onRight ? "arrow_forward" : "arrow_back"
                    iconSize: 18
                    color: BookStyle.inkSoft
                }
            }
        }
        // Swipes on the paper no control took (a handler over the paper would
        // take every press from what lies under it); the Leaf has its own inside
        // the right page's Flickable.
        Swipe {
            id: paperSwipe
            enabled: !book.shut && !GlobalStates.settingsCommandPaletteOpen
            onMoved: dx => book._swipeMove(dx)
            onEnded: (dx, dy, vx) => book._swipeEnd(dx, dy, vx)
            // Its passive grab keeps the press from the click-catcher under the
            // book, so it gives the book the keys itself, on release (a focus
            // change mid-press loses a switch its click).
            onLetGo: pos => {
                // Not from a text field the press was on (it keeps the keys it just got).
                const a = stage.Window.activeFocusItem;
                if (a && a.cursorPosition !== undefined) {
                    const p = a.mapFromItem(null, pos.x, pos.y);
                    if (a.contains(p)) return;
                }
                stage.forceActiveFocus();
            }
        }
    }

    // The Ctrl+K palette's place over the book (it fills this, as it fills the pages' card).
    Item {
        id: paletteHost
        anchors.centerIn: parent
        width: Math.min(900, parent.width * 0.85)
        height: Math.min(700, parent.height * 0.85)
        z: 10
    }
}

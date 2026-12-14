pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// Ported from dhrruvsharma's quickshell config (modules/launcher/LauncherCatalogue.qml), GPL-3.0.
//
// The catalogue style: a library's card catalogue. A cabinet of small
// drawers slides in from the left edge: "Most used" (★, the most launched
// apps) when there are any, the launcher's result groups that have results
// (each marked with its symbol), one drawer to a letter that has apps, and
// "#" for the rest. The open drawer stands pulled out beside it, its index
// cards (CatalogueCard) on end, the front one read in full and the tops and
// tabs of the ones behind showing.
//
// Typing looks it up: a typed prefix or keyword opens that group's drawer,
// a sum the calculator's (one card with the working), otherwise the drawer
// of the first letter comes out holding what's found (Launcher.apps), best
// first; a group the query yields without a prefix gets its drawer too.
// ↑↓, PgUp/PgDn and the scroll wheel flip through the cards, ←→ and Tab go
// from drawer to drawer (the query stays), Shift+Tab picks a "see also"
// action, Enter opens the front card. Esc, Ctrl+Tab and the darkened
// desktop are the stage's (LauncherStage), which loads this for the style.
Item {
    id: root

    required property var launcher
    required property var stage

    anchors.fill: parent

    // ── The drawers ──────────────────────────────────────────────────────────

    function letterOf(s) {
        const c = String(s ?? "").trim().charAt(0).toUpperCase();
        return c >= "A" && c <= "Z" ? c : "#";
    }

    // The apps' drawers: { most: [...], letters: { A: [...], … } }. A binding, but
    // its inputs (the installed apps, launch counts) rarely change while it's open.
    readonly property var shelves: {
        const counts = launcher.counts;
        const apps = launcher.allApps.filter(a => !!a && !!a.id).sort((a, b) => (a.name ?? "").localeCompare(b.name ?? ""));
        const most = apps.filter(a => (counts[a.id] ?? 0) > 0).sort((a, b) => counts[b.id] - counts[a.id]).slice(0, 24);
        const letters = {};
        for (const a of apps) {
            const l = letterOf(a.name);
            (letters[l] = letters[l] ?? []).push(a);
        }
        return { most: most, letters: letters };
    }

    // The groups as they stood when the query settled, plus their late results for it.
    property var groups: []
    // [{ id, label, symbol, title, cards: [{ key, app | result, group }] }]
    property var drawers: []
    property string openId: ""
    // The drawer browsed with nothing typed; the opened one was moved to by hand.
    property string browseId: ""
    property bool moved: false

    readonly property string q: launcher.settledQuery.trim()
    readonly property bool searching: q.length > 0
    readonly property bool typing: launcher.query.trim().length > 0
    readonly property int openIndex: drawers.findIndex(d => d.id === openId)
    readonly property var openDrawer: openIndex >= 0 ? drawers[openIndex] : null

    Component.onCompleted: {
        groups = launcher.groups;
        rebuild();
        browseId = drawers.length > 0 ? drawers[0].id : "";
        openId = searching ? pick() : browseId;
        refreshCards();
    }
    Connections {
        target: root.launcher
        function onSettledQueryChanged() {
            root.groups = root.launcher.groups;
            root.rebuild();
            root.moved = false;
            root.openId = root.searching ? root.pick() : root.browseId;
            root.refreshCards();
        }
        function onGroupsChanged() {
            if (root.launcher.query !== root.launcher.settledQuery)
                return;
            root.groups = root.launcher.groups;
            root.rebuild();
            if (root.searching && !root.moved)
                root.openId = root.pick();
            root.refreshCards();
        }
    }

    function appCards(list) {
        return list.map(a => ({ key: "a:" + a.id, app: a }));
    }

    function rebuild() {
        const list = [];
        const found = searching ? launcher.apps : [];
        const foundIn = letterOf(q);
        const groupDrawer = g => ({
            id: g.id, label: "", symbol: g.icon || "extension", title: g.label, group: g,
            cards: g.results.map(r => ({ key: "r:" + g.id + ":" + r.title, result: r, group: g }))
        });
        if (shelves.most.length > 0)
            list.push({ id: "most", label: "★", symbol: "", title: "Most used", cards: appCards(shelves.most) });
        for (const g of groups.filter(g => !g.trailing))
            list.push(groupDrawer(g));
        const letters = Object.keys(shelves.letters);
        if (found.length > 0 && !letters.includes(foundIn))
            letters.push(foundIn);
        letters.sort((a, b) => a === "#" ? 1 : b === "#" ? -1 : a.localeCompare(b));
        for (const l of letters)
            list.push({
                id: l, label: l, symbol: "", title: l === "#" ? "Others" : l,
                // The search's letter holds what's found.
                cards: appCards(found.length > 0 && l === foundIn ? found : shelves.letters[l] ?? [])
            });
        for (const g of groups.filter(g => g.trailing))
            list.push(groupDrawer(g));
        drawers = list;
    }

    // The drawer a query opens: a group summoned by its prefix or keyword,
    // a sum, the letter's drawer with what's found, else the first group
    // with results (else the letter's, empty).
    function pick() {
        const lq = q.toLowerCase();
        const entered = groups.find(g => g.keyword !== "" || (g.prefix !== "" && (lq.startsWith(g.prefix.toLowerCase()) || lq === g.prefix.trim().toLowerCase())));
        if (entered)
            return entered.id;
        if (groups.some(g => g.id === "calculator"))
            return "calculator";
        if (launcher.apps.length > 0)
            return letterOf(q);
        return groups.length > 0 ? groups[0].id : letterOf(q);
    }

    function goDrawer(by) {
        if (drawers.length === 0)
            return;
        // From a drawer that isn't there (a query nothing answers): → the first, ← the last.
        const from = openIndex >= 0 ? openIndex : by > 0 ? -1 : drawers.length;
        const to = Math.max(0, Math.min(drawers.length - 1, from + by));
        openId = drawers[to].id;
        moved = true;
        if (!searching)
            browseId = openId;
        refreshCards();
    }

    function openAt(i) {
        openId = drawers[i].id;
        moved = true;
        if (!searching)
            browseId = openId;
        refreshCards();
    }

    // The cards in the open drawer: replaced only when they're different
    // cards, so a search that finds the same ones leaves them standing.
    property var cards: []
    readonly property int count: cards.length

    function refreshCards() {
        const next = openDrawer ? openDrawer.cards : [];
        if (next.length === cards.length && next.every((c, i) => c.key === cards[i].key))
            return;
        cards = next;
    }

    // A card the search found under another heading than its name: a "see" card.
    function isCross(c) {
        if (!searching || !c.app || openId !== letterOf(q))
            return false;
        const first = q.toLowerCase().split(/\s+/)[0];
        const name = (c.app.name ?? "").toLowerCase();
        return !name.startsWith(first) && !name.split(/[\s\-_.]+/).some(w => w.startsWith(first));
    }

    // ── Flipping ─────────────────────────────────────────────────────────────

    // Where the cards stand, in cards from the first: `position` as they
    // flip, `target` where they're going (whole when at rest).
    property real position: 0
    property real target: 0
    readonly property int current: count > 0 ? Math.max(0, Math.min(count - 1, Math.round(target))) : -1
    readonly property var front: current >= 0 ? cards[current] : null
    readonly property var frontApp: front?.app ?? null
    readonly property var actions: frontApp ? launcher.appActions(frontApp).slice(0, 3) : []
    property int actionIndex: -1
    onCurrentChanged: actionIndex = -1

    // New cards in the drawer settle in from the back (unless the same card
    // leads them: then they just come to it).
    property string _leadKey: ""
    onCardsChanged: {
        const lead = cards.length > 0 ? cards[0].key : "";
        flipping.stop();
        target = 0;
        if (lead !== _leadKey && !still)
            position = -1.2;
        _leadKey = lead;
        flipTo(0);
    }

    // (`cards` itself, not `count`: this runs in cards' change handler, where
    // a binding on it can lag.)
    function flipTo(i) {
        const n = cards.length;
        if (n === 0) {
            position = 0;
            return;
        }
        target = Math.max(0, Math.min(n - 1, i));
        flipping.from = position;
        flipping.to = target;
        flipping.restart();
    }

    function flipBy(n) {
        flipTo(Math.round(target) + n);
    }

    MotionNumber {
        id: flipping
        target: root
        property: "position"
        curve: "emphasizedDecel"
        baseDuration: 240
    }

    function cycleAction(by) {
        const n = actions.length;
        if (n > 0)
            actionIndex = (actionIndex + 1 + by + n + 1) % (n + 1) - 1;
    }

    // Opens the front card: the app (or its chosen action), or the result.
    function activate() {
        if (!front)
            return;
        if (front.app) {
            if (actionIndex >= 0)
                actions[actionIndex].run();
            else
                launcher.launch(front.app);
        } else {
            launcher.run(front.result);
        }
    }

    // For `search status`: the open drawer, the drawers, the front card's title.
    readonly property var catalogueInfo: ({
            open: openId,
            drawers: drawers.map(d => d.id),
            front: front ? (front.app ? front.app.name : front.result.title) : ""
        })

    // ── Keys (the stage keeps Esc and Ctrl+Tab; true when taken) ─────────────

    readonly property string hints: "↑ ↓  flip    ← → ⇥  drawers    ↵  open" + (actions.length > 0 ? "    ⇧⇥  see also" : "") + "    esc  clear, close"
    function key(event) {
        switch (event.key) {
        case Qt.Key_Down:
            flipBy(1);
            return true;
        case Qt.Key_Up:
            flipBy(-1);
            return true;
        case Qt.Key_PageDown:
            flipBy(5);
            return true;
        case Qt.Key_PageUp:
            flipBy(-5);
            return true;
        case Qt.Key_Right:
        case Qt.Key_Tab:
            goDrawer(1);
            return true;
        case Qt.Key_Left:
            goDrawer(-1);
            return true;
        case Qt.Key_Backtab:
            cycleAction(1);
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            activate();
            return true;
        }
        return false;
    }

    // ── Opening and closing (the stage calls these) ──────────────────────────

    property real shown: 0
    // Reduced motion: no sliding or settling in; only fades.
    readonly property bool still: AnimationConfig.reducedMotion
    function comeIn() { goOutAnim.stop(); comeInAnim.restart() }
    function goOut() { comeInAnim.stop(); goOutAnim.restart() }
    MotionNumber { id: comeInAnim; target: root; property: "shown"; to: 1; curve: "emphasizedDecel"; baseDuration: 420 }
    MotionNumber { id: goOutAnim; target: root; property: "shown"; to: 0; curve: "emphasizedAccel"; baseDuration: 220 }

    // ── Where things go ──────────────────────────────────────────────────────

    readonly property real cy: height / 2
    readonly property int cols: drawers.length > 24 ? 4 : 3
    readonly property int drawerRows: Math.max(1, Math.ceil(drawers.length / cols))
    readonly property real cabPad: 16
    readonly property real crownH: 58
    readonly property real gap: 8
    readonly property real cabW: Math.round(Math.min(480, Math.max(330, width * 0.25)))
    readonly property real drawerW: (cabW - 2 * cabPad - (cols - 1) * gap) / cols
    readonly property real drawerH: Math.round(Math.max(40, Math.min(76, (height - 220 - crownH - (drawerRows - 1) * gap) / drawerRows)))
    readonly property real cabH: crownH + 2 * cabPad + drawerRows * drawerH + (drawerRows - 1) * gap
    readonly property real cabX: 56
    readonly property real cabY: Math.round(cy - cabH / 2)

    readonly property int behind: 7
    readonly property real rise: 30
    readonly property real trayL: cabX + cabW + 100
    readonly property real trayW: Math.max(380, Math.min(800, width - trayL - 80))
    readonly property real cardW: Math.round(Math.min(trayW - 60, (height - 260 - behind * rise) / 0.6))
    readonly property real cardH: Math.round(cardW * 0.6)
    readonly property real stackH: cardH + behind * rise + 54
    readonly property real frontX: Math.round(trayL + (trayW - cardW) / 2)
    readonly property real frontY: Math.round(cy - stackH / 2 + behind * rise + 10)

    // ── The scene ────────────────────────────────────────────────────────────

    // A click on nothing closes; the scroll wheel flips, a card per notch
    // (120 units; a touchpad's small steps add up).
    MouseArea {
        anchors.fill: parent
        onClicked: root.stage.close()
        property real spun: 0
        onWheel: wheel => {
            spun -= wheel.angleDelta.y / 120;
            const whole = spun > 0 ? Math.floor(spun) : Math.ceil(spun);
            if (whole !== 0) {
                spun -= whole;
                root.flipBy(whole);
            }
        }
    }

    // The cabinet.
    Item {
        id: cabinet
        x: root.cabX
        y: root.cabY
        width: root.cabW
        height: root.cabH
        opacity: root.still ? root.shown : 1
        transform: Translate { x: root.still ? 0 : -(1 - root.shown) * (root.cabW + 140) }

        // Its shadow and carcass.
        Rectangle {
            x: 8
            y: 12
            width: parent.width
            height: parent.height
            radius: root.r + 2
            color: Qt.rgba(0, 0, 0, 0.35)
        }
        Rectangle {
            anchors.fill: parent
            radius: root.r + 2
            color: root.wood
            border.width: 1
            border.color: root.edge
            MouseArea { anchors.fill: parent } // not a click on nothing
        }

        // The crown, with the catalogue's name on a plate.
        Rectangle {
            x: (parent.width - width) / 2
            y: 14
            width: crownText.implicitWidth + 40
            height: 32
            radius: root.r
            color: ColorUtils.transparentize(root.accent, 0.16)
            border.width: 1
            border.color: ColorUtils.transparentize(root.accent, 0.55)
            StyledText {
                id: crownText
                anchors.centerIn: parent
                text: "Catalogue"
                font.pixelSize: 14
                font.letterSpacing: 2
                font.capitalization: Font.AllUppercase
                color: root.accent
            }
        }
        Rectangle {
            x: root.cabPad
            y: root.crownH - 4
            width: parent.width - 2 * root.cabPad
            height: 1
            color: root.edge
        }

        Repeater {
            model: root.drawers

            Item {
                id: drawer
                required property var modelData
                required property int index
                readonly property bool out: root.openIndex === index
                readonly property bool hovered: drawerMouse.containsMouse
                x: root.cabPad + (index % root.cols) * (root.drawerW + root.gap)
                y: root.crownH + root.cabPad + Math.floor(index / root.cols) * (root.drawerH + root.gap)
                width: root.drawerW
                height: root.drawerH

                // The hole it's pulled out of.
                Rectangle {
                    anchors.fill: parent
                    radius: root.r
                    color: Qt.rgba(0, 0, 0, 0.45)
                    visible: drawer.out
                }
                Rectangle {
                    width: parent.width
                    height: parent.height
                    x: drawer.out ? 10 : drawer.hovered ? 3 : 0
                    y: drawer.out ? -3 : 0
                    radius: root.r
                    color: drawer.out ? ColorUtils.mix(root.accent, root.face, 0.12) : root.face
                    border.width: 1
                    border.color: drawer.out ? root.accent : root.edge
                    Behavior on x { enabled: !root.still; MotionNumber { curve: "emphasizedDecel"; baseDuration: 180 } }

                    // The label holder: the letter, or the group's symbol.
                    Rectangle {
                        id: holder
                        x: (parent.width - width) / 2
                        y: Math.round(parent.height * 0.14)
                        width: Math.round(parent.width * 0.5)
                        height: Math.round(parent.height * 0.44)
                        radius: Math.min(2, root.r)
                        color: ColorUtils.transparentize(drawer.out ? root.accent : root.ink, drawer.out ? 0.3 : 0.06)
                        border.width: 1
                        border.color: ColorUtils.transparentize(root.accent, drawer.out ? 0.9 : 0.45)
                        StyledText {
                            anchors.centerIn: parent
                            visible: drawer.modelData.symbol === ""
                            text: drawer.modelData.label
                            font.family: root.nameFont
                            font.pixelSize: Math.round(holder.height * 0.72)
                            font.weight: Font.DemiBold
                            color: drawer.out ? root.ink : ColorUtils.transparentize(root.ink, 0.85)
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: drawer.modelData.symbol !== ""
                            text: drawer.modelData.symbol
                            iconSize: Math.round(holder.height * 0.75)
                            color: drawer.out ? root.ink : ColorUtils.transparentize(root.ink, 0.85)
                        }
                    }
                    // The pull.
                    Rectangle {
                        x: (parent.width - width) / 2
                        y: Math.round(parent.height * 0.7)
                        width: Math.round(parent.width * 0.3)
                        height: Math.max(4, Math.round(parent.height * 0.1))
                        radius: height / 2
                        color: ColorUtils.transparentize(root.accent, drawer.out ? 0.95 : 0.55)
                    }
                    StyledText {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 4
                        text: drawer.modelData.cards.length
                        font.family: root.monoFont
                        font.pixelSize: 9
                        color: ColorUtils.transparentize(root.ink, 0.45)
                    }
                }
                MouseArea {
                    id: drawerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openAt(drawer.index)
                }
            }
        }
    }

    // The drawer pulled out.
    Item {
        id: tray
        anchors.fill: parent
        opacity: root.shown
        transform: Translate { y: root.still ? 0 : (1 - root.shown) * 90 }

        // Inside the drawer: its floor and walls, going back.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLowest, 0.92)
                strokeColor: root.edge
                strokeWidth: 1
                joinStyle: ShapePath.RoundJoin
                startX: root.frontX - 26
                startY: root.frontY + root.cardH
                PathLine { x: root.frontX + 8; y: root.frontY - root.behind * root.rise - 18 }
                PathLine { x: root.frontX + root.cardW - 8; y: root.frontY - root.behind * root.rise - 18 }
                PathLine { x: root.frontX + root.cardW + 26; y: root.frontY + root.cardH }
            }
        }

        // The rod through the cards' holes.
        Rectangle {
            x: root.frontX + root.cardW / 2 - 3
            y: root.frontY - root.behind * root.rise + 40
            width: 6
            height: root.behind * root.rise + root.cardH - 40
            radius: 3
            color: ColorUtils.transparentize(root.accent, 0.35)
        }

        Repeater {
            model: root.cards
            CatalogueCard { scene: root }
        }

        // Nothing filed under it.
        StyledText {
            visible: root.count === 0
            x: root.frontX
            y: root.frontY + root.cardH / 2 - height / 2
            width: root.cardW
            horizontalAlignment: Text.AlignHCenter
            text: "Nothing filed here"
            font.pixelSize: 22
            color: ColorUtils.transparentize(root.light, 0.6)
        }

        // The drawer's front: what's in it (or what's typed), and where in it
        // the front card is.
        Rectangle {
            x: root.frontX - 30
            y: root.frontY + root.cardH - 14
            z: 400
            width: root.cardW + 60
            height: 72
            radius: root.r
            color: root.face
            border.width: 1
            border.color: root.edge
            MouseArea { anchors.fill: parent } // not a click on nothing

            Rectangle {
                id: plate
                x: (parent.width - width) / 2
                y: 9
                width: Math.max(170, Math.min(parent.width - 200, heading.implicitWidth + 40))
                height: 34
                radius: Math.min(2, root.r)
                color: ColorUtils.transparentize(root.accent, 0.2)
                border.width: 1
                border.color: ColorUtils.transparentize(root.accent, 0.8)
                StyledText {
                    id: heading
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 24)
                    text: root.typing ? "“" + root.launcher.query + "”" : root.openDrawer?.title ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideLeft
                    font.family: root.typing ? root.monoFont : root.nameFont
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    color: root.ink
                }
                // A still caret while typing: no blinking, so nothing renders while idle.
                Rectangle {
                    visible: root.typing
                    x: heading.x + heading.width + 3
                    y: 8
                    width: 2
                    height: 18
                    color: root.accent
                }
            }
            StyledText {
                visible: !root.typing
                anchors.left: plate.right
                anchors.leftMargin: 14
                anchors.verticalCenter: plate.verticalCenter
                text: "type to look it up …"
                font.pixelSize: 12
                color: ColorUtils.transparentize(root.ink, 0.4)
            }
            // The pull.
            Rectangle {
                x: (parent.width - width) / 2
                y: 52
                width: 80
                height: 8
                radius: 4
                color: ColorUtils.transparentize(root.accent, 0.8)
            }
            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: plate.verticalCenter
                text: root.count > 0 ? (root.current + 1) + " / " + root.count : "0"
                font.family: root.monoFont
                font.pixelSize: 13
                color: ColorUtils.transparentize(root.ink, 0.6)
            }
            StyledText {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: plate.verticalCenter
                text: root.searching && root.openId === root.letterOf(root.q) ? "found" : root.openDrawer?.group ? "results" : "drawer"
                font.pixelSize: 11
                font.letterSpacing: 2
                font.capitalization: Font.AllUppercase
                color: ColorUtils.transparentize(root.accent, 0.85)
            }
        }
    }

    // ── Look: the theme's surfaces and Appearance colours ────────────────────
    readonly property color accent: Appearance.colors.colPrimary
    readonly property color accent2: Appearance.m3colors.m3tertiary
    readonly property color wood: Appearance.m3colors.m3surfaceContainer
    readonly property color face: Appearance.m3colors.m3surfaceContainerHigh
    // Text over the darkened desktop: light whatever the scheme.
    readonly property color light: Appearance.m3colors.darkmode ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3inverseOnSurface
    // Text on the cabinet and the cards: the surface's own.
    readonly property color ink: Appearance.m3colors.m3onSurface
    readonly property color edge: ColorUtils.transparentize(ink, 0.14)
    readonly property real r: Math.min(6, Appearance.rounding.level("panels", 5))
    readonly property string monoFont: Appearance.font.family.monospace
    readonly property string bodyFont: Appearance.font.family.main
    readonly property string nameFont: Appearance.font.family.title
}

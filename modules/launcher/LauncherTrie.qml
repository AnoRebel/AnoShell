pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import "appTrie.js" as AppTrie

// Ported from dhrruvsharma's quickshell config (modules/launcher/LauncherTrie.qml), GPL-3.0.
//
// The trie style: the apps' names grow out of a seed at the left edge of
// the screen, a letter to a branch (appTrie.js). What's typed is the trunk,
// a knot for each letter; the tree fans out from its tip to the apps those
// letters can still lead to, the most used branches thickest. Each letter
// typed walks a step down, the branches it rules out wither, and what's
// left grows towards the middle; Backspace takes a letter back, ← climbs
// to the fork above. Every app is filed under several roots (its name, the
// words of it, its command, what it is, its keywords), so "code" finds
// Visual Studio Code and "browser" every browser.
//
// The launcher's other results (Launcher.groups): a typed prefix ("tr ",
// ":", "pkg ") grows that group's own branch with its results as leaves; a
// group the query already yields (the calculator, actions, a plugin with
// no prefix) is a bud on the trunk, and a sum is a single leaf with the
// answer. Typing off the app tree grafts on the launcher's ranked matches
// (Launcher.apps); when nothing at all answers, the letters past the tree
// are a dead, drooping twig.
//
// The stage (LauncherStage) owns the field, Esc, Ctrl+Tab and the darkened
// desktop, and loads this for the style. Branches are drawn in
// Launcher.branchStyle: organic, circuit, chart or constellation.
Item {
    id: root

    required property var launcher
    required property var stage

    anchors.fill: parent

    readonly property string branchStyle: launcher.branchStyle

    // ── The tree ─────────────────────────────────────────────────────────────

    // The apps' tree, built for each opening (the view is), so the weights are today's.
    readonly property var appTrie: AppTrie.build(launcher.allApps, [], a => 1 + (launcher.counts[a.id] ?? 0))
    // The groups as they stood when the query settled, plus their late results for it.
    property var groups: []
    Component.onCompleted: {
        groups = launcher.groups;
        rebuild();
    }
    Connections {
        target: root.launcher
        function onSettledQueryChanged() { root.groups = root.launcher.groups }
        function onGroupsChanged() { if (root.launcher.query === root.launcher.settledQuery) root.groups = root.launcher.groups }
    }
    readonly property var trie: Object.assign({}, appTrie, { groups: groups })
    readonly property var walked: AppTrie.walk(trie, launcher.settledQuery)
    readonly property string typed: walked.typed
    // The letters drawn alive: all of them when something answers a query off
    // the app tree (a sum, a plugin, the ranked search), else those on it.
    readonly property int matched: walked.offTree && !dead ? typed.length : walked.matched

    // What's below where the query stands (AppTrie.view).
    property var tree: null
    // Off the tree and nothing at all answers: the dead, drooping twig.
    property bool dead: false
    // The rows' keys, top to bottom, and the chosen one.
    property var rows: []
    property string selKey: ""
    // Each shown node by key (its result and group), and its parent's key.
    property var byKey: ({})
    property var parentOf: ({})
    // Group buds opened with Enter (whether they fit or not), for this query.
    property var opened: ({})
    property string _openedFor: ""

    readonly property var selApp: selKey.length > 1 && (selKey[0] === "L" || selKey[0] === "F") ? trie.byId[selKey.slice(1)] ?? null : null
    readonly property var selResult: selKey[0] === "R" ? byKey[selKey]?.result ?? null : null
    readonly property var actions: selApp ? launcher.appActions(selApp).slice(0, 4) : []
    property int actionIndex: -1
    onSelKeyChanged: actionIndex = -1

    // For `search status`: the path walked, the group branch it's in, the
    // kinds of branch shown ("app", else a group's id), how many apps the
    // query has ruled out, and the chosen row.
    readonly property var trieInfo: {
        const kinds = [];
        for (const d of (tree?.top ?? [])) {
            const k = d.group ? d.group.id : "app";
            if (!kinds.includes(k)) kinds.push(k);
        }
        const r = byKey[selKey];
        return {
            path: walked.path, group: walked.group?.id ?? "", branches: kinds, ruledOut: walked.ruledOut,
            selected: !r ? null : r.result ? { kind: r.group.id, title: r.result.title } : r.ids.length === 1 && r.kind === "leaf" ? { kind: "app", id: r.ids[0] } : { kind: "branch", key: selKey }
        };
    }

    // ── Where things go ──────────────────────────────────────────────────────

    readonly property real cy: height / 2
    readonly property real seedX: 72
    readonly property real colW: 140
    // Rows a fixed, roomy distance apart; more than fit scroll past the
    // trunk. Buds open while there are fewer rows than this.
    readonly property int budget: 40
    readonly property real rowH: 56
    readonly property real step: Math.min(30, width * 0.2 / Math.max(1, typed.length))

    function knotX(i) {
        return seedX + 40 + i * step;
    }
    // Letters past the tree's end droop, more each one.
    function knotY(i) {
        return i < matched ? cy : cy + Math.pow(i - matched + 1, 1.4) * 7;
    }
    readonly property real tipX: typed.length > 0 ? knotX(typed.length - 1) : seedX
    readonly property real tipY: typed.length > 0 ? knotY(typed.length - 1) : cy

    // ── Building and laying out ──────────────────────────────────────────────

    onWalkedChanged: rebuild()
    onHeightChanged: rebuild()

    function rebuild() {
        if (!appTrie || height <= 0)
            return;
        if (_openedFor !== walked.typed) {
            opened = {};
            _openedFor = walked.typed;
        }
        tree = AppTrie.view(trie, walked, budget, launcher.apps.slice(0, 12), opened);
        dead = walked.offTree && tree.top.length === 0;
        relayout(true);
    }

    // The row to choose when the query changes: the best if it's showing,
    // else the bud it's in, else the first row.
    function defaultSel(nodes) {
        const best = tree.best;
        if (nodes.some(n => n.key === best))
            return best;
        const id = best.slice(1);
        const bud = nodes.find(n => n.kind === "bud" && n.ids.includes(id));
        return bud ? bud.key : nodes.length > 0 ? nodes[0].key : "";
    }

    function relayout(fresh) {
        const top = tree.top;
        const ox = dead ? tipX : matched > 0 ? knotX(matched - 1) : seedX;
        const oy = dead ? tipY : cy;
        const p = { x: ox, y: oy, colW: colW, rowH: rowH, selH: rowH, room: height - 200, sel: "" };
        // A first pass to see what's on show, so the choice can be kept.
        const probe = AppTrie.place(top, p);
        let sel = selKey;
        if (fresh || !probe.rows.includes(sel))
            sel = defaultSel(probe.nodes.filter(n => n.kind !== "inner"));
        const keys = {};
        const parents = {};
        const index = (list, parent) => {
            for (const d of list) {
                keys[d.key] = d;
                parents[d.key] = parent;
                if (d.kind === "inner")
                    index(d.children, d.key);
            }
        };
        index(top, "");
        byKey = keys;
        parentOf = parents;
        const app = sel.length > 1 && (sel[0] === "L" || sel[0] === "F") ? trie.byId[sel.slice(1)] : null;
        const res = sel[0] === "R" ? keys[sel]?.result : null;
        p.selH = app ? 60 + ((app.comment || app.genericName) ? 24 : 0) + (launcher.appActions(app).length > 0 || app.runInTerminal ? 36 : 0) + 12
            : res ? 60 + (res.subtitle ? 24 : 0) + 12 : rowH;
        p.sel = sel;
        const placed = AppTrie.place(top, p);
        selKey = sel;
        rows = placed.rows;
        sync(placed.nodes);
    }

    function roles(n) {
        const d = byKey[n.key];
        const g = d?.group ?? null;
        return {
            nkey: n.key, kind: n.kind, path: n.path, label: n.label, depth: n.depth,
            nx: n.x, ny: n.y, px: n.px, py: n.py,
            wn: tree.grafted ? 0.3 : Math.min(1, n.w / Math.max(1, tree.total)),
            lit: n.lit, sel: n.sel,
            appId: n.kind === "leaf" && n.ids.length === 1 ? n.ids[0] : "",
            count: g && !d.result ? g.results.length : n.ids.length,
            icons: n.ids.slice(0, 3).join("\n"),
            symbol: g ? (d.result?.icon || g.icon || "extension") : "",
            graft: n.key[0] === "F",
            gone: false
        };
    }

    // Brings the model in line with `nodes`: what stays glides to its new
    // place, what's new grows, what's gone withers (and is dropped after).
    function sync(nodes) {
        const want = {};
        for (const n of nodes)
            want[n.key] = n;
        const kept = {};
        for (let i = 0; i < branches.count; i++) {
            const k = branches.get(i).nkey;
            const n = want[k];
            if (n && !kept[k]) {
                branches.set(i, roles(n));
                kept[k] = true;
            } else if (!branches.get(i).gone) {
                branches.setProperty(i, "gone", true);
            }
        }
        for (const n of nodes)
            if (!kept[n.key])
                branches.append(roles(n));
        reap.restart();
    }

    ListModel { id: branches }

    // Withered branches are dropped once they've faded.
    Timer {
        id: reap
        interval: AnimationConfig.scaledDuration(260) + 60
        onTriggered: {
            for (let i = branches.count - 1; i >= 0; i--)
                if (branches.get(i).gone)
                    branches.remove(i);
        }
    }

    // ── Keys ─────────────────────────────────────────────────────────────────

    function setQuery(q) {
        launcher.query = q;
        launcher.settle();
    }

    function moveSel(by) {
        if (rows.length === 0)
            return;
        const at = rows.indexOf(selKey);
        const to = Math.max(0, Math.min(rows.length - 1, (at < 0 ? 0 : at) + by));
        if (rows[to] !== selKey) {
            selKey = rows[to];
            relayout(false);
        }
    }

    function openBud(k) {
        const o = Object.assign({}, opened);
        o[k] = true;
        opened = o;
        rebuild();
        // Onto its first result.
        const first = Object.keys(parentOf).find(c => parentOf[c] === k);
        if (first) {
            selKey = first;
            relayout(false);
        }
    }

    // On along the chosen row to the next fork (or right to its app).
    function complete() {
        launcher.settle();
        if (selKey[0] === "B")
            return openBud(selKey);
        if (tree?.grafted) {
            if (selApp)
                setQuery(AppTrie.keyOf(selApp.name));
            return;
        }
        let k = selKey;
        while (parentOf[k])
            k = parentOf[k];
        const n = byKey[k];
        if (n && n.path.length > typed.length)
            setQuery(n.path);
    }

    // Back up to the fork above (or off the dead twig first; out of a group's branch).
    function climb() {
        launcher.settle();
        if (typed.length === 0)
            return;
        if (walked.group)
            setQuery("");
        else if (walked.offTree)
            setQuery(typed.slice(0, walked.matched));
        else
            setQuery(AppTrie.forkAbove(walked.node).path);
    }

    function cycleAction(by) {
        const n = actions.length;
        if (n > 0)
            actionIndex = (actionIndex + 1 + by + n + 1) % (n + 1) - 1;
    }

    function activate() {
        if (selApp) {
            if (actionIndex >= 0)
                actions[actionIndex].run();
            else
                launcher.launch(selApp);
        } else if (selResult) {
            launcher.run(selResult);
        } else if (selKey[0] === "B") {
            openBud(selKey);
        } else if (selKey[0] === "N") {
            setQuery(selKey.slice(1));
        }
    }

    // The stage hands on the keys it doesn't keep (Esc, Ctrl+Tab); true when
    // taken. Backspace is the field's: a letter back is a step up the tree.
    readonly property string hints: "⌫  a letter back    ←  back a fork    ⇥ →  on to the fork    ↑ ↓  choose    ↵  open" + (actions.length > 0 ? "    ⇧⇥  actions" : "") + "    esc  clear, close"
    function key(event) {
        switch (event.key) {
        case Qt.Key_Down:
            moveSel(1);
            return true;
        case Qt.Key_Up:
            moveSel(-1);
            return true;
        case Qt.Key_PageDown:
            moveSel(6);
            return true;
        case Qt.Key_PageUp:
            moveSel(-6);
            return true;
        case Qt.Key_Tab:
        case Qt.Key_Right:
            complete();
            return true;
        case Qt.Key_Backtab:
            cycleAction(1);
            return true;
        case Qt.Key_Left:
            climb();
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
    // Reduced motion: no sliding in, no growing or drooping; only fades.
    readonly property bool still: AnimationConfig.reducedMotion
    function comeIn() { goOutAnim.stop(); comeInAnim.restart() }
    function goOut() { comeInAnim.stop(); goOutAnim.restart() }
    MotionNumber { id: comeInAnim; target: root; property: "shown"; to: 1; curve: "emphasizedDecel"; baseDuration: 420 }
    MotionNumber { id: goOutAnim; target: root; property: "shown"; to: 0; curve: "emphasizedAccel"; baseDuration: 220 }

    // ── The scene ────────────────────────────────────────────────────────────

    // A click on nothing closes; the scroll wheel chooses.
    MouseArea {
        anchors.fill: parent
        onClicked: root.stage.close()
        // A row per notch (120 units); a touchpad's small steps add up.
        property real spun: 0
        onWheel: wheel => {
            spun -= wheel.angleDelta.y / 120;
            const whole = spun > 0 ? Math.floor(spun) : Math.ceil(spun);
            if (whole !== 0) {
                spun -= whole;
                root.moveSel(whole);
            }
        }
    }

    Item {
        id: grove
        anchors.fill: parent
        // In from the left edge.
        transform: Translate { x: root.still ? 0 : -(1 - root.shown) * 160 }
        opacity: root.shown

        // The trunk: the letters walked, then any past the tree's end, dead and drooping.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: root.accent
                strokeWidth: 4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M " + (root.seedX + 13) + " " + root.cy + " L " + (root.matched > 0 ? root.knotX(root.matched - 1) : root.seedX + 13) + " " + root.cy }
            }
        }
        Shape {
            anchors.fill: parent
            visible: root.matched < root.typed.length
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: ColorUtils.transparentize(root.danger, 0.75)
                strokeWidth: 2.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                strokeStyle: ShapePath.DashLine
                dashPattern: [2, 2.5]
                PathSvg {
                    path: {
                        let d = "M " + (root.matched > 0 ? root.knotX(root.matched - 1) : root.seedX + 13) + " " + root.cy;
                        for (let i = root.matched; i < root.typed.length; i++)
                            d += " L " + root.knotX(i) + " " + root.knotY(i);
                        return d;
                    }
                }
            }
        }

        // The seed.
        Rectangle {
            x: root.seedX - 13
            y: root.cy - 13
            width: 26
            height: 26
            radius: root.branchStyle === "organic" || root.branchStyle === "constellation" ? 13 : root.branchStyle === "circuit" ? 3 : 0
            rotation: root.branchStyle === "circuit" ? 45 : 0
            color: ColorUtils.transparentize(root.accent, 0.22)
            border.width: 2
            border.color: root.accent
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setQuery("")
            }
        }

        // What the tree holds below where the query stands, top left.
        StyledText {
            id: meta
            x: 40
            y: 28
            text: (root.walked.group ? root.walked.group.label : "Apps") + "   ·   " + root.leafCount
            textFormat: Text.PlainText
            font.pixelSize: 13
            font.letterSpacing: 2
            font.capitalization: Font.AllUppercase
            color: ColorUtils.transparentize(root.accent, 0.9)
        }
        // Before anything's typed, what to do.
        StyledText {
            x: meta.x
            y: meta.y + meta.height + 8
            visible: root.typed.length === 0
            text: "Type to walk the branches"
            font.pixelSize: 18
            color: ColorUtils.transparentize(root.light, 0.45)
        }

        // The letters typed, on their knots.
        Repeater {
            model: root.typed.split("")

            Item {
                id: knot
                required property string modelData
                required property int index
                readonly property bool alive: index < root.matched
                x: root.knotX(index)
                y: root.knotY(index)

                Rectangle {
                    x: -3.5
                    y: -3.5
                    width: 7
                    height: 7
                    radius: root.branchStyle === "organic" || root.branchStyle === "constellation" ? 3.5 : 0
                    color: knot.alive ? root.accent : root.danger
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: -height - 6
                    text: knot.modelData === " " ? "␣" : knot.modelData
                    textFormat: Text.PlainText
                    font.family: root.branchStyle === "circuit" ? root.monoFont : root.nameFont
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                    color: knot.alive ? root.light : ColorUtils.transparentize(root.danger, 0.85)
                    opacity: knot.modelData === " " ? 0.45 : 1
                }
                MouseArea {
                    x: -root.step / 2
                    y: -40
                    width: root.step
                    height: 48
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setQuery(root.typed.slice(0, knot.index + 1))
                }
            }
        }

        // A still caret after the last letter: no blinking, so nothing renders while idle.
        Rectangle {
            x: root.tipX + (root.typed.length > 0 ? 14 : 22)
            y: root.tipY - 34
            width: 2
            height: 26
            color: root.accent
        }

        // Off the tree with nothing near.
        StyledText {
            visible: root.tree !== null && root.tree.top.length === 0 && root.typed.length > 0
            x: root.tipX + 30
            y: root.tipY - height / 2
            text: "Nothing found"
            font.pixelSize: 18
            color: ColorUtils.transparentize(root.light, 0.55)
        }

        // The branches.
        Item {
            anchors.fill: parent
            Repeater {
                model: branches
                TrieNode { scene: root }
            }
        }
    }

    // How many apps and results there are below where the query stands.
    readonly property int leafCount: tree ? countLeaves(tree.top) : 0
    function countLeaves(list) {
        let n = 0;
        for (const d of list)
            n += d.result ? 1 : d.group ? d.group.results.length : d.ids.length;
        return n;
    }

    // ── Look ─────────────────────────────────────────────────────────────────
    readonly property color accent: Appearance.colors.colPrimary
    readonly property color danger: Appearance.m3colors.m3error
    // Text over the darkened desktop: light whatever the scheme.
    readonly property color light: Appearance.m3colors.darkmode ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3inverseOnSurface
    readonly property string monoFont: Appearance.font.family.monospace
    readonly property string bodyFont: Appearance.font.family.main
    readonly property string nameFont: Appearance.font.family.title
}

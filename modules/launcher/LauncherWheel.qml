pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

// Ported from dhrruvsharma's quickshell config (modules/launcher/LauncherDial.qml), GPL-3.0.
//
// The wheel style: a great wheel rolled out of the left edge of the screen,
// apps and results riding its rim (WheelItem). Turning it (↑↓, Page Up/Down,
// the scroll wheel, or dragging it round) brings an item to the pointer at
// three o'clock, where its name is set large beside it with what it is and,
// for an app, its actions (Tab steps through them). A sum's answer comes
// first, at the pointer; then the apps (Launcher.apps, ranked for the
// settled query); then each provider or plugin group's results, marked with
// the group's symbol. Clipboard entries, files and windows ride as slips and
// are read in a preview beside the pointer.
//
// Enter or a click on the item at the pointer opens it; a click on another
// turns the wheel to it; a right-click on an app opens its actions menu. The
// stage (LauncherStage) owns the field, Esc, Ctrl+Tab and the darkened desktop,
// and loads this for the style; the face is drawn by `faceSource` (a face
// package's Face.qml, reading this through the face contract) or PlainFace.
Item {
    id: root

    required property var launcher
    required property var stage

    anchors.fill: parent

    // The chosen face package's Face.qml ("" = the built-in plain face; LauncherFaces).
    property url faceSource: LauncherFaces.current?.url ?? ""
    // The face drawn: its id, or "plain" (search status).
    readonly property string faceShown: faceLoader.shown

    // ── What rides the rim ───────────────────────────────────────────────────

    readonly property string query: launcher.settledQuery
    readonly property var slipGroups: ["clipboard", "files", "windows"]
    // The groups as they stood when the query settled (and their late results for it, a
    // sum's answer, a plugin's), so the rim is rebuilt once per pause in typing, not per key.
    property var groups: []
    Component.onCompleted: groups = launcher.groups
    Connections {
        target: root.launcher
        function onSettledQueryChanged() { root.groups = root.launcher.groups }
        function onGroupsChanged() { if (root.launcher.query === root.launcher.settledQuery) root.groups = root.launcher.groups }
    }
    readonly property var results: {
        const res = (g, r) => ({
            kind: "result", key: g.id + "\u0000" + r.title, name: r.title, icon: r.icon ?? "", glyph: r.text ?? "",
            slip: root.slipGroups.includes(g.id), mark: g.icon, group: g, result: r
        });
        const groups = root.groups;
        const calc = groups.filter(g => g.id === "calculator");
        const rest = groups.filter(g => g.id !== "calculator");
        return [].concat(
            ...calc.map(g => g.results.map(r => res(g, r))),
            root.launcher.apps.map(a => ({ kind: "app", key: a.id, id: a.id, name: a.name ?? a.id, icon: a.icon ?? "", terminal: !!a.runInTerminal, app: a })),
            ...rest.map(g => g.results.map(r => res(g, r))));
    }
    readonly property int count: results.length
    // With more than the rim shows at once, it runs on past the last round to the first.
    readonly property bool wraps: count > 14
    // Where the wheel stands, in items from the first: `position` as it
    // turns, `target` where it's turning to (whole when it's at rest).
    property real position: 0
    property real target: 0
    readonly property int current: count > 0 ? wrap(Math.round(target)) : -1
    // The item at the pointer (the face contract's `app`).
    readonly property var app: current >= 0 ? results[current] : null
    readonly property var actions: app?.kind === "app" ? launcher.appActions(app.app).slice(0, 4) : []
    // The action Tab is on, -1 for the item itself.
    property int actionIndex: -1
    onCurrentChanged: actionIndex = -1

    function wrap(i) {
        return count > 0 ? ((i % count) + count) % count : 0;
    }

    // A new search starts the wheel at its best match; the items changing
    // under the same search keep it on its item, unless a sum's answer has
    // just come (its own process, after the apps): that goes to the pointer.
    property string _searched: ""
    property string _onKey: ""
    property string _answer: ""
    onAppChanged: if (app) _onKey = app.key
    onResultsChanged: {
        turning.stop();
        const answer = results[0]?.group?.id === "calculator" ? results[0].key : "";
        const kept = query === _searched && answer === _answer ? results.findIndex(a => a.key === _onKey) : -1;
        _searched = query;
        _answer = answer;
        position = Math.max(0, kept);
        target = position;
        if (kept < 0)
            settle.restart();
    }

    // For `search status`: the kinds on the rim in order (an app is "app", a
    // result its group's id), and the item at the pointer.
    readonly property var rimKinds: {
        const out = [];
        for (const r of results) {
            const k = r.kind === "app" ? "app" : r.group.id;
            if (!out.includes(k)) out.push(k);
        }
        return out;
    }
    readonly property var pointerInfo: !app ? null : app.kind === "app" ? { kind: "app", id: app.id } : { kind: app.group.id, title: app.name }

    // ── Its build ────────────────────────────────────────────────────────────

    // The face, and the ring the items ride on just outside it.
    readonly property real radius: Math.round(Math.max(260, Math.min(height * 0.44, 560)))
    readonly property real track: radius + 54
    // Degrees from one item to the next.
    readonly property real step: 11
    // The hub sits a little past the screen's edge, so the face shows as a
    // great D; it rolls in from further out.
    readonly property real cx: -radius * 0.24 - (1 - roll) * radius * 1.35
    readonly property real cy: height / 2
    // 0 → 1 as the wheel rolls out (and back as it goes).
    property real roll: 0
    // The turn of the face in degrees: with the items, plus the spin it rolls in with.
    readonly property real spin: (1 - roll) * -150
    readonly property real turn: -position * step + spin
    // A new search's items settle onto the rim (0 → 1).
    property real settled: 1
    // From the item at the pointer out to its name.
    readonly property real reach: 210

    // ── Face contract (also read by face packages) ───────────────────────────
    readonly property real nameX: info.x + name.x
    readonly property real nameY: info.y + name.y
    readonly property real nameWidth: Math.min(name.width, name.contentWidth)
    readonly property real nameHeight: name.height
    readonly property real nameShown: shown
    readonly property real infoX: info.x
    readonly property real infoY: info.y
    readonly property real infoWidth: info.width
    readonly property real infoHeight: extras.y + extras.height
    readonly property color accent: Appearance.colors.colPrimary
    readonly property color accent2: Appearance.colors.colTertiary
    // Text over the darkened desktop: light whatever the scheme.
    readonly property color light: Appearance.m3colors.darkmode ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3inverseOnSurface
    readonly property string monoFont: Appearance.font.family.monospace
    readonly property string bodyFont: Appearance.font.family.main
    readonly property string nameFont: Appearance.font.family.title
    readonly property string themeId: DesktopThemes.active

    // Where item `i` stands on the rim, in degrees clockwise from three o'clock.
    function angleOf(i) {
        let d = i - position;
        if (wraps) {
            d = ((d % count) + count) % count;
            if (d > count / 2)
                d -= count;
        }
        return d * step + spin + (1 - settled) * 9;
    }

    // The item whose place on the rim is nearest `angle` (degrees).
    function indexAt(angle) {
        if (count === 0)
            return -1;
        const i = Math.round(position + (angle - spin) / step);
        if (!wraps && (i < 0 || i >= count))
            return -1;
        return Math.abs(angleOf(wrap(i)) - angle) < step / 2 + 0.5 ? wrap(i) : -1;
    }

    // ── Turning ──────────────────────────────────────────────────────────────

    // Turns the wheel `steps` items on (back, when negative).
    function turnBy(steps) {
        if (count === 0)
            return;
        let to = Math.round(target) + steps;
        if (!wraps)
            to = Math.max(0, Math.min(count - 1, to));
        turnTo(to);
    }

    // Turns to item `i` by the shorter way round.
    function turnToIndex(i) {
        let d = i - wrap(Math.round(target));
        if (wraps && Math.abs(d) > count / 2)
            d -= Math.sign(d) * count;
        turnTo(Math.round(target) + d);
    }

    function turnTo(to) {
        target = to;
        turning.from = position;
        turning.to = to;
        turning.restart();
    }

    MotionNumber { id: turning; target: root; property: "position"; curve: "emphasizedDecel"; baseDuration: 300 }
    MotionNumber { id: settle; target: root; property: "settled"; from: 0; to: 1; curve: "emphasizedDecel"; baseDuration: 260 }

    // Opens the item at the pointer (or the action Tab is on).
    function activate() {
        const a = app;
        if (!a)
            return;
        if (a.kind === "result")
            launcher.run(a.result);
        else if (actionIndex >= 0)
            actions[actionIndex].run();
        else
            launcher.launch(a.app);
    }

    function cycleAction(by) {
        const n = actions.length;
        if (n > 0)
            actionIndex = (actionIndex + 1 + by + n + 1) % (n + 1) - 1;
    }

    // The stage's key hints start under what's beside the pointer, clear of the rim's labels
    // running down the screen's left edge.
    readonly property real hintsX: info.startX
    // The stage hands on the keys it doesn't keep (Esc, Ctrl+Tab); true when taken.
    readonly property string hints: "↑ ↓  turn    ↵  open" + (actions.length > 0 ? "    ⇥  actions" : "") + "    esc  close"
    function key(event) {
        switch (event.key) {
        case Qt.Key_Return:
        case Qt.Key_Enter:
            activate();
            return true;
        case Qt.Key_Up:
            turnBy(-1);
            return true;
        case Qt.Key_Down:
            turnBy(1);
            return true;
        case Qt.Key_PageUp:
            turnBy(-6);
            return true;
        case Qt.Key_PageDown:
            turnBy(6);
            return true;
        case Qt.Key_Tab:
            cycleAction(1);
            return true;
        case Qt.Key_Backtab:
            cycleAction(-1);
            return true;
        }
        return false;
    }

    // ── Opening and closing (the stage calls these) ──────────────────────────

    // The name and the rest beside the pointer come in after the wheel.
    property real shown: 0
    // Reduced motion: no roll or spin, only fades.
    readonly property bool still: AnimationConfig.reducedMotion

    function comeIn() {
        rollOut.stop();
        if (still)
            roll = 1;
        rollIn.restart();
    }
    function goOut() {
        rollIn.stop();
        rollOut.restart();
    }

    ParallelAnimation {
        id: rollIn
        MotionNumber { target: root; property: "roll"; to: 1; curve: "emphasizedDecel"; baseDuration: 620 }
        SequentialAnimation {
            PauseAnimation { duration: AnimationConfig.scaledDuration(220) }
            MotionNumber { target: root; property: "shown"; to: 1; curve: "emphasizedDecel"; baseDuration: 380 }
        }
    }

    ParallelAnimation {
        id: rollOut
        MotionNumber { target: root; property: "roll"; to: root.still ? 1 : 0; curve: "emphasizedAccel"; baseDuration: 300 }
        MotionNumber { target: root; property: "shown"; to: 0; curve: "emphasizedAccel"; baseDuration: 160 }
    }

    // ── The scene ────────────────────────────────────────────────────────────

    // Pointer on the scene: turning the wheel by dragging or scrolling it,
    // choosing or opening an item on its rim, closing on a click away.
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: hoverIndex >= 0 ? Qt.PointingHandCursor : dragging ? Qt.ClosedHandCursor : overWheel ? Qt.OpenHandCursor : Qt.ArrowCursor

        readonly property real dx: mouseX - root.cx
        readonly property real dy: mouseY - root.cy
        readonly property real reach: Math.sqrt(dx * dx + dy * dy)
        readonly property bool overWheel: reach < root.track + 48
        // The item under the pointer, if it's over one on the rim.
        readonly property int hoverIndex: containsMouse && Math.abs(reach - root.track) < 40 ? root.indexAt(Math.atan2(dy, dx) * 180 / Math.PI) : -1

        property bool dragging: false
        property real pressY: 0
        property real pressAt: 0
        property real lastY: 0
        property real lastT: 0
        property real speed: 0
        property real spun: 0

        onPressed: mouse => {
            dragging = false;
            pressY = mouse.y;
            lastY = mouse.y;
            lastT = Date.now();
            speed = 0;
            pressAt = root.position;
        }
        onPositionChanged: mouse => {
            if (!pressed || !overWheel && !dragging)
                return;
            if (!dragging && Math.abs(mouse.y - pressY) < 6)
                return;
            if (!dragging) {
                dragging = true;
                turning.stop();
            }
            // A pixel along the rim is this much of an item.
            const perPx = 180 / (Math.PI * root.track * root.step);
            root.position = pressAt - (mouse.y - pressY) * perPx;
            root.target = root.position;
            const now = Date.now();
            if (now > lastT)
                speed = 0.7 * speed + 0.3 * (-(mouse.y - lastY) * perPx / (now - lastT));
            lastY = mouse.y;
            lastT = now;
        }
        onReleased: mouse => {
            if (!dragging)
                return;
            dragging = false;
            // Let it run on a little with the flick, then rest on an item.
            let to = Math.round(root.position + speed * 160);
            if (!root.wraps)
                to = Math.max(0, Math.min(root.count - 1, to));
            root.turnTo(to);
        }
        onClicked: mouse => {
            if (dragging)
                return;
            const hit = hoverIndex >= 0 ? root.results[hoverIndex] : null;
            if (mouse.button === Qt.RightButton) {
                if (hit?.kind === "app")
                    root.stage.openActions(hit.app, mouse.x, mouse.y);
                return;
            }
            if (hit) {
                if (hoverIndex === root.current)
                    root.activate();
                else
                    root.turnToIndex(hoverIndex);
            } else if (!overWheel && !info.contains(mapToItem(info, mouse.x, mouse.y))) {
                root.stage.close();
            }
        }
        onWheel: wheel => {
            if (wheel.pixelDelta.y !== 0 && wheel.angleDelta.y % 120 !== 0) {
                // A touchpad: glide with the fingers, rest when they lift.
                spun -= wheel.pixelDelta.y / (Math.PI * root.track * root.step / 180);
            } else {
                spun -= wheel.angleDelta.y / 120;
            }
            const whole = spun > 0 ? Math.floor(spun) : Math.ceil(spun);
            if (whole !== 0) {
                spun -= whole;
                root.turnBy(whole);
            }
        }
    }

    // The face, and its pointer: a face package's, or the plain one, also
    // when the package fails to load here (said once in the log).
    Loader {
        id: faceLoader
        anchors.fill: parent
        property string shown: ""
        readonly property url want: root.faceSource
        onWantChanged: load()
        Component.onCompleted: load()
        function load() {
            if (want.toString() !== "" && !LauncherFaces.failed[want.toString()]) {
                shown = LauncherFaces.current?.id ?? "";
                setSource(want, { dial: root });
            } else {
                shown = "plain";
                source = "";
                sourceComponent = plainFace;
            }
        }
        onStatusChanged: {
            if (status !== Loader.Error || source.toString() === "")
                return;
            LauncherFaces.fail(source.toString(), shown);
            load();
        }
    }
    Component {
        id: plainFace
        PlainFace { dial: root }
    }

    // The items.
    Repeater {
        model: root.results

        WheelItem {
            dial: root
            hovered: pointer.hoverIndex === index
        }
    }

    // ── Beside the pointer ───────────────────────────────────────────────────

    Item {
        id: info

        // Far enough past the item at the pointer for the face's pointer to
        // reach across to the name, which sits on the pointer's line.
        readonly property real startX: -root.radius * 0.24 + root.track + root.reach
        readonly property var it: root.app
        readonly property bool isApp: it?.kind === "app"
        x: startX + (1 - root.shown) * 40
        y: Math.round(root.cy - name.y - name.height / 2)
        width: Math.min(820, root.width - startX - 60)
        height: extras.y + extras.height
        opacity: root.shown

        // What's typed (the stage's unseen field), as a prompt over the rest.
        Row {
            id: prompt
            height: 34
            spacing: 12

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "›"
                font.family: root.monoFont
                font.pixelSize: 24
                font.weight: Font.Bold
                color: root.accent
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, info.width - 60)
                text: root.launcher.query.length > 0 ? root.launcher.query : "Search apps…"
                textFormat: Text.PlainText
                elide: Text.ElideLeft
                font.family: root.bodyFont
                font.pixelSize: 22
                color: ColorUtils.transparentize(root.light, root.launcher.query.length > 0 ? 1 : 0.4)
            }
            // A still caret: no blinking, so nothing renders while idle.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: 24
                color: root.accent
            }
        }

        // What the item is, and where it stands on the wheel.
        StyledText {
            id: meta
            y: prompt.height + 26
            width: parent.width
            text: (info.isApp ? "Apps" : info.it ? info.it.group.label : "Apps") + "   ·   " + (root.count > 0 ? (root.current + 1) + " / " + root.count : "0")
            elide: Text.ElideRight
            font.pixelSize: 13
            font.letterSpacing: 2
            font.capitalization: Font.AllUppercase
            color: ColorUtils.transparentize(root.accent, 0.9)
        }

        Text {
            id: name
            y: meta.y + meta.height + 4
            width: parent.width
            height: 76
            verticalAlignment: Text.AlignVCenter
            text: info.it ? (info.it.glyph ? info.it.glyph + "  " + info.it.name : info.it.name) : root.launcher.query.length > 0 ? "Nothing found" : "No apps"
            textFormat: Text.PlainText
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 26
            font.family: root.nameFont
            font.pixelSize: info.it ? 64 : 40
            elide: Text.ElideRight
            maximumLineCount: 1
            color: info.it ? root.light : ColorUtils.transparentize(root.light, 0.6)

            MouseArea {
                anchors.fill: parent
                anchors.rightMargin: parent.width - parent.contentWidth
                enabled: info.it !== null
                cursorShape: Qt.PointingHandCursor
                onClicked: root.activate()
            }
        }

        StyledText {
            id: about
            y: name.y + name.height + 4
            width: parent.width
            visible: !info.it?.slip
            text: !info.it ? "" : info.isApp ? (info.it.app.comment || info.it.app.genericName || "") : (info.it.result.subtitle ?? "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: 17
            color: ColorUtils.transparentize(root.light, 0.7)
        }

        // A slip read in full: the clipboard entry, the file, the window.
        Rectangle {
            id: preview
            y: name.y + name.height + 8
            visible: !!info.it?.slip
            width: Math.min(parent.width, 520)
            height: visible ? previewText.y + previewText.height + 16 : 0
            radius: Appearance.rounding.small
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: ColorUtils.transparentize(root.accent, 0.5)

            StyledText {
                id: previewSub
                x: 16
                y: 12
                width: parent.width - 32
                text: info.it?.slip ? (info.it.result.subtitle ?? "") : ""
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.family: root.monoFont
                font.pixelSize: 12
                color: ColorUtils.transparentize(root.light, 0.6)
            }
            StyledText {
                id: previewText
                x: 16
                y: previewSub.y + previewSub.height + 8
                width: parent.width - 32
                text: info.it?.slip ? info.it.result.title : ""
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 8
                elide: Text.ElideRight
                font.pixelSize: 14
                color: root.light
            }
        }

        // Runs in a terminal; its actions (Tab steps through them).
        Flow {
            id: extras
            y: (preview.visible ? preview.y + preview.height : about.y + about.height) + 16
            width: parent.width
            spacing: 8

            Rectangle {
                visible: info.isApp && info.it.terminal
                width: termRow.implicitWidth + 18
                height: 28
                radius: 14
                color: ColorUtils.transparentize(root.accent, 0.16)
                border.width: 1
                border.color: ColorUtils.transparentize(root.accent, 0.5)

                Row {
                    id: termRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "terminal"
                        iconSize: 15
                        color: root.accent
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "in a terminal"
                        font.family: root.monoFont
                        font.pixelSize: 12
                        color: root.light
                    }
                }
            }

            Repeater {
                model: root.actions

                Rectangle {
                    id: chip
                    required property var modelData
                    required property int index
                    readonly property bool chosen: root.actionIndex === index
                    width: chipText.implicitWidth + 22
                    height: 28
                    radius: 14
                    color: chosen ? ColorUtils.transparentize(root.accent, 0.3) : ColorUtils.transparentize(root.light, chipMouse.containsMouse ? 0.14 : 0.07)
                    border.width: 1
                    border.color: chosen ? root.accent : ColorUtils.transparentize(root.light, 0.18)

                    StyledText {
                        id: chipText
                        anchors.centerIn: parent
                        text: chip.modelData.name
                        textFormat: Text.PlainText
                        font.pixelSize: 13
                        color: chip.chosen ? root.light : ColorUtils.transparentize(root.light, 0.8)
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: chip.modelData.run()
                    }
                }
            }
        }
    }
}

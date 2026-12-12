import QtQuick

// Ported from dhrruvsharma's quickshell config (modules/power/PowerScene.qml), GPL-3.0.
// What every power scene is built on. A scene draws the whole screen: the grabbed desktop
// (`menu.world`) turned into its setting by `menu.intro`, the actions (`menu.actions`, lit by
// `menu.current`), and the ceremony of `menu.chosen` as `menu.rite` runs. Actions take the
// pointer with a PowerHit. The intro runs backwards on the way out, also after a quick action
// (lock, sleep) has had its short beat.
//
// AnoShell: a package's main.qml passes its ctx in (`ctx: root.ctx`); `menu` is his menu's
// shape over it (DhMenu). The scene asks the shell for its ceremony length (riteMs, which the
// shell keeps within 1–2.5 s) and calls ctx.ready() once it's built. introMs, outroMs and
// quickMs are his and kept for reference: the shell times the intro, outro and beat.
Item {
    id: scene

    required property var ctx

    property int introMs: 650
    property int outroMs: 340
    property int riteMs: 1800
    property int quickMs: 240
    // Whether it needs `menu.time` ticking.
    property bool ambient: false

    readonly property alias menu: dhMenu
    readonly property real sc: Math.min(width / 1920, height / 1200)
    readonly property real intro: menu.intro
    readonly property real rite: menu.rite
    readonly property int current: menu.current
    readonly property int chosen: menu.chosen
    readonly property var actions: menu.actions

    anchors.fill: parent

    DhMenu {
        id: dhMenu
        ctx: scene.ctx
        ambient: scene.ambient
        screenWidth: scene.width
        screenHeight: scene.height
    }

    Component.onCompleted: {
        if (!scene.ctx)
            return;
        scene.ctx.riteMs = scene.riteMs;
        scene.ctx.ready();
    }

    // How far a part running from `a` to `b` of a 0..1 timeline `p` has
    // got, eased out (cubic) or straight.
    function seg(p, a, b) {
        const x = Math.max(0, Math.min(1, (p - a) / (b - a)));
        return 1 - Math.pow(1 - x, 3);
    }

    function lin(p, a, b) {
        return Math.max(0, Math.min(1, (p - a) / (b - a)));
    }

    // Eased in and out (smoothstep).
    function ease(p, a, b) {
        const x = lin(p, a, b);
        return x * x * (3 - 2 * x);
    }

    // The ceremony as seen by action `i`: 0 unless it is the chosen one.
    function riteOf(i) {
        return chosen === i ? rite : 0;
    }

    // His per-action staggers were timed for five (index 0..4): with six, step(i) squeezes them so
    // the last window still ends by 1.
    function step(i) {
        return i * 4 / Math.max(4, actions.length - 1);
    }

    // Open and nothing chosen: what a Behavior on a lit/unlit change should wait for. While the
    // intro or a ceremony drives a value every frame, a Behavior would restart on each change and
    // lag ~its duration behind, so those turn off (enabled: scene.settled).
    readonly property bool settled: intro >= 1 && chosen < 0

    // How much the others step back while one is chosen.
    readonly property real aside: chosen >= 0 ? rite : 0

    function idOf(i) {
        return i >= 0 && i < actions.length ? actions[i].id : "";
    }

    // The chosen action's id, while there is one.
    readonly property string chosenId: idOf(chosen)
    readonly property bool quickChosen: chosen >= 0 && actions[chosen].quick

    // "4 h 12 min", "2 d 5 h", "38 min".
    function uptimeText(s) {
        const m = Math.floor(s / 60);
        const h = Math.floor(m / 60);
        const d = Math.floor(h / 24);
        return d > 0 ? d + " d " + h % 24 + " h" : h > 0 ? h + " h " + m % 60 + " min" : m + " min";
    }

    function cap(s) {
        return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : s;
    }

    // `a` towards `b` by `t`.
    function mix(a, b, t) {
        return a + (b - a) * t;
    }

    // An action's value from a table keyed by his ids (lock sleep hibernate logout reboot
    // poweroff): his scenes kept per-slot arrays in his order, AnoShell's order differs and may
    // have a sixth.
    function by(table, i) {
        return table[idOf(i)];
    }
}

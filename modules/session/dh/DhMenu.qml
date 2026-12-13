import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.lock.dh

// Ported from dhrruvsharma's quickshell config (modules/power/PowerMenu.qml), GPL-3.0.
// His power scenes read a `menu` of his own (the actions, the intro and ceremony, the grabbed
// desktop, his timers and his systemctl calls). This is that menu's shape over AnoShell's ctx
// (modules/session/PowerMenuContext.qml), so his scenes run as power menu packages almost
// unchanged. It runs nothing itself: choose() goes to ctx.choose(), and the shell plays the
// ceremony, runs the action and owns the keys. PowerScene makes one of these as its `menu`.
//
// What differs from his:
//   actions   the shell's, in its order (lock, log out, sleep, [hibernate], reboot, shut down),
//             each { id, key, icon, label, quick }: id is his ("poweroff" for shut down), quick is
//             a lock or sleep (a short beat, no ceremony). Hibernate is there only when logind
//             can do it (ctx.actions.length === 6).
//   current   always an action (the shell lights the first as it opens), never -1.
//   time      his ambient seconds, ~30 fps, only for scenes that ask (`ambient`) and only while
//             there was input in the last 25 s: a menu left open stops moving.
//   world     the desktop as the menu opened (ctx.world, loaded here as a texture provider).
//   uptime    read from /proc/uptime as it opens, then counted on by the minute clock.
// The ceremony's last frame stays up as the menu closes after it (his did the same): the shell
// clears `chosen` when the ceremony ends, so it's held here until the menu opens again.
Item {
    id: menu

    required property var ctx
    // Whether the scene wants `time` ticking (his `ambient`).
    property bool ambient: false

    width: 0
    height: 0

    // ── The actions ───────────────────────────────────────────────────
    readonly property var actions: (ctx?.actions ?? []).map(a => ({
        id: a.key === "shutdown" ? "poweroff" : a.key,
        key: a.key,
        icon: a.icon,
        label: a.label,
        quick: !a.ceremony
    }))
    readonly property int current: ctx?.current ?? 0
    readonly property real intro: ctx?.intro ?? 0

    // The chosen action's key: the shell's, or the finished ceremony's while the menu closes.
    property string _done: ""
    property string _last: ""
    property real _lastIntro: 0
    readonly property string chosenKey: _done || (ctx?.chosen ?? "")
    readonly property int chosen: chosenKey === "" ? -1 : actions.findIndex(a => a.key === chosenKey)
    readonly property real rite: _done !== "" ? 1 : (ctx?.rite ?? 0)
    readonly property string phase: chosen >= 0 ? "rite" : "open"
    readonly property bool interactive: (ctx?.chosen ?? "") === "" && _done === ""

    Connections {
        target: menu.ctx
        function onChosenChanged() {
            const k = menu.ctx.chosen;
            if (k !== "") {
                menu._done = "";
                menu._last = k;
                menu.poke();
            } else if (menu.ctx.rite > 0.98 && menu._last !== "") {
                menu._done = menu._last; // ran to the end: hold its last frame
            }
        }
        function onIntroChanged() {
            if (menu.ctx.intro > menu._lastIntro && menu._done !== "")
                menu._done = ""; // opening again
            menu._lastIntro = menu.ctx.intro;
        }
        function onCurrentChanged() { menu.poke() }
    }

    // ── The pointer (PowerHit) ────────────────────────────────────────
    function hover(i) {
        poke();
        if (interactive && i >= 0 && i < actions.length && i !== current)
            ctx.pick(i);
    }
    function choose(i) {
        if (i >= 0 && i < actions.length)
            ctx.choose(actions[i].key);
    }
    function cancel() { ctx.cancel() }
    function close() { ctx.close() }

    // ── Idle ──────────────────────────────────────────────────────────
    // `awake` drops after 25 s without input (and no ceremony): ambient motion stops then.
    property bool awake: true
    function poke() {
        if (!awake)
            awake = true;
        idleTimer.restart();
    }
    Timer {
        id: idleTimer
        interval: 25000
        running: true
        onTriggered: {
            if (menu.chosen >= 0)
                restart();
            else
                menu.awake = false;
        }
    }

    // ── Time ──────────────────────────────────────────────────────────
    property real time: 0
    Timer {
        property double last: 0
        interval: 33
        repeat: true
        running: menu.ambient && menu.awake && menu.visible
        onRunningChanged: last = Date.now()
        onTriggered: {
            const t = Date.now();
            menu.time += Math.min(0.1, (t - last) / 1000);
            last = t;
        }
    }

    readonly property date now: clock.date
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // ── You and the machine ───────────────────────────────────────────
    readonly property string userName: Quickshell.env("USER") || "you"
    property string hostName: ""
    readonly property real _openedAt: Date.now()
    property real _bootUptime: 0
    // Seconds the machine has been up.
    readonly property real uptime: _bootUptime + Math.max(0, (now.getTime() - _openedAt) / 1000)
    readonly property string avatar: "file://" + Directories.userAvatarPath
    readonly property string wallpaper: {
        const p = Config.options?.background?.wallpaperPath ?? "";
        return p.length ? (p.startsWith("file://") ? p : "file://" + p) : "";
    }

    FileView {
        path: "/proc/uptime"
        printErrors: false
        onLoaded: menu._bootUptime = parseFloat(text().split(" ")[0]) || 0
    }
    FileView {
        path: "/etc/hostname"
        printErrors: false
        onLoaded: menu.hostName = text().trim().split(".")[0]
    }

    // ── The desktop, as the menu opened ───────────────────────────────
    property real screenWidth: 0
    property real screenHeight: 0
    readonly property Item world: worldImage.image
    readonly property bool hasWorld: worldImage.ready && (ctx?.world ?? "") !== ""

    CaptureImage {
        id: worldImage
        source: menu.ctx?.world ?? ""
        imageWidth: menu.screenWidth
        imageHeight: menu.screenHeight
    }
}

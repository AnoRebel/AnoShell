import QtQuick
import Quickshell
import qs.services as S

// Ported from dhrruvsharma's quickshell config (modules/lock/LockContext.qml), GPL-3.0.
// His lock themes read a LockContext of his own (PAM, faillock, the reward, timers). This is
// that context's shape over AnoShell's ctx (docs/lockscreens.md), so his themes run as lock
// screen packages almost unchanged. It never checks anything itself: the password goes to
// ctx.submit(), the shell runs PAM and holds the lock; this only follows ctx and draws.
//
// Phases, as his: intro -> ready <-> verifying -> granted -> exiting.
//   verifying  from submit() until ctx says busy is over (a wrong one: ctx.failed())
//   granted    ctx.leaving with a reward read-out (ctx.reward); his reward shape is built from it
//   exiting    the last `outroMs` before the lock goes (or at once, with no read-out)
// What AnoShell doesn't have is substituted: lives come from ctx.game.live (hidden when
// unknown, a wrong password's taken at once), a lockout's length is anod's unlockTime (its end
// isn't known: lockoutClock ""),
// the reward has no streak multiplier (1) and its awayMs counts from when this screen was made,
// power actions run systemctl (never in a preview).
Item {
    id: dh

    required property var ctx
    readonly property bool preview: ctx?.preview ?? false

    visible: false

    // ── Lifecycle ────────────────────────────────────────────────────
    property string phase: "intro"
    readonly property bool inputLocked: phase === "verifying" || phase === "granted" || phase === "exiting"
    readonly property double lockedAt: _lockedAt
    property double _lockedAt: Date.now()

    // Choreography lengths, set by the package (his registry entry's values).
    property int introMs: 1250
    // His exit animation's length: the end of the read-out, or the outro (the shell gives an
    // outro at most 600 ms).
    property int outroMs: 600
    property int rewardBaseMs: 1150
    property int rewardLevelUpMs: 900
    property int rewardAchievementMs: 450
    // The theme draws the unlock's reward (his read-out): ask the shell for one, up to 3 s.
    property bool wantsReward: false
    readonly property int rewardCapMs: 3000

    signal previewExit
    signal released
    signal denied(bool costLife)
    signal granted
    signal typed(int index)
    signal erased(int index)

    Component.onCompleted: {
        introTimer.start();
        ctx?.wantStats(); // every ported theme shows lives (and most the player's stats)
        ctx?.wantOutro(Math.min(600, outroMs));
        if (wantsReward)
            ctx?.wantReward(rewardCapMs);
    }

    // ── Passcode input ───────────────────────────────────────────────
    // `buffer` is this screen's typed secret (its LockInput mirrors it); `cells` is how many
    // cells to draw: the buffer's length here, ctx.typedLength mirrored from the screen being
    // typed on otherwise. Only lengths ever leave this screen.
    property string buffer: ""
    property int cells: 0
    property int combo: 0
    property bool denying: false
    property int failures: 0
    // Set by LockInput: this screen's field has the keys.
    property bool focused: false

    onFocusedChanged: if (focused) ctx?.reportTyped(buffer.length)
    Connections {
        target: dh.ctx
        function onTypedLengthChanged() {
            if (!dh.focused && !dh.inputLocked && !dh.denying)
                dh.cells = dh.ctx.typedLength
        }
    }

    function setBuffer(text) {
        if (inputLocked || text === buffer)
            return;
        const old = buffer;
        buffer = text;
        poke();
        if (denying) {
            denying = false;
            deniedTimer.stop();
            cells = 0;
        }
        if (text.length > old.length && text.startsWith(old)) {
            for (let i = old.length; i < text.length; i++) {
                combo += 1;
                cells = i + 1;
                typed(i);
            }
        } else if (text.length < old.length && old.startsWith(text)) {
            combo = 0;
            for (let i = old.length - 1; i >= text.length; i--) {
                cells = i;
                erased(i);
            }
        } else {
            combo = text.length;
            cells = text.length;
        }
        if (focused || text.length === 0)
            ctx?.reportTyped(text.length);
    }

    function clearInput() {
        if (inputLocked || buffer.length === 0)
            return;
        setBuffer("");
    }

    function submit() {
        if (inputLocked || buffer.length === 0 || (ctx?.busy ?? false))
            return;
        const response = buffer;
        phase = "verifying";
        buffer = "";
        verifyGuard.restart();
        ctx.submit(response);
    }

    // Nothing came of a submit (no check started, or a preview that ended): back to ready.
    Timer {
        id: verifyGuard
        interval: 1500
        onTriggered: {
            if (dh.phase === "verifying" && !(dh.ctx?.busy ?? false) && !(dh.ctx?.leaving ?? false)) {
                dh.phase = "ready";
                dh.cells = 0;
                dh.combo = 0;
            }
        }
    }

    Connections {
        target: dh.ctx
        function onBusyChanged() {
            if (dh.ctx.busy) {
                dh.phase = "verifying";
                verifyGuard.stop();
            } else if (dh.phase === "verifying") {
                verifyGuard.restart();
            }
        }
        function onFailed() { dh._fail() }
        function onLeavingChanged() { if (dh.ctx.leaving) Qt.callLater(dh._succeed) }
        function onRewardChanged() {
            if (dh.ctx.reward && dh.phase === "exiting" && !dh.reward) Qt.callLater(dh._succeed)
        }
        function onFellBack() { verifyGuard.stop() }
    }

    function _fail() {
        verifyGuard.stop();
        failures += 1;
        if (maxLives > 0 && lives > 0) {
            if (_spent === 0)
                _spentFrom = _live.lives;
            _spent += 1;
        }
        combo = 0;
        buffer = "";
        if (focused)
            ctx?.reportTyped(0); // the other screens' dots go too
        denying = true;
        deniedTimer.restart();
        phase = "ready";
        if (preview)
            console.log(`[dh] denied: lives ${lives}/${maxLives}`); // scripts/dev/test-lockscreens.sh
        denied(maxLives > 0);
    }

    // The right password: the read-out (if the shell shows one) then the exit.
    function _succeed() {
        if (reward)
            return;
        verifyGuard.stop();
        const r = ctx?.reward ? _rewardOf(ctx.reward) : null;
        reward = r;
        buffer = "";
        const first = phase !== "granted" && phase !== "exiting";
        if (r) {
            phase = "granted";
            if (first) granted();
            cells = 0;
            // His hold: longer for a level-up and each trophy; the shell caps it at what we asked.
            let hold = rewardBaseMs;
            if (r.levelAfter > r.levelBefore)
                hold += rewardLevelUpMs;
            hold += Math.min(r.achievements.length, 3) * rewardAchievementMs;
            exitTimer.interval = Math.max(1, Math.min(hold, rewardCapMs - outroMs));
            exitTimer.restart();
        } else {
            if (first) granted();
            cells = 0;
            phase = "exiting";
        }
    }

    // During the read-out: any key or click jumps to the exit (the shell's catcher has the keys
    // then; this is for the theme's own clicks).
    function skip() {
        if (phase === "granted")
            ctx?.skipReward();
    }

    // The theme's exit plays for outroMs, then the read-out is ended (the lock goes).
    Timer {
        id: exitTimer
        onTriggered: {
            dh.phase = "exiting";
            doneTimer.restart();
        }
    }
    Timer {
        id: doneTimer
        interval: dh.outroMs
        onTriggered: if (dh.ctx?.reward) dh.ctx.skipReward()
    }

    // His reward shape, from AnoShell's { xp, lines, levelUp, newTrophies }.
    property var reward: null
    property int _xpAtLock: -1
    function _rewardOf(r) {
        const st = ctx?.game?.state ?? null;
        const before = _xpAtLock >= 0 ? _xpAtLock : Math.max(0, (st?.xp ?? 0) - (r.xp ?? 0));
        const after = before + (r.xp ?? 0);
        const lb = S.Game.profile ? LockStats.levelFor(before) : 1;
        const la = S.Game.profile ? LockStats.levelFor(after) : 1;
        return {
            total: r.xp ?? 0,
            lines: r.lines ?? [],
            multiplier: 1,
            xpBefore: before,
            xpAfter: after,
            levelBefore: lb,
            levelAfter: r.levelUp ? Math.max(la, lb + 1) : la,
            // How long the lock was up (from when this screen was made).
            awayMs: Math.max(0, Date.now() - _lockedAt),
            achievements: (r.newTrophies ?? []).map(t => ({ name: t.name ?? "", desc: t.desc ?? "", icon: t.icon ?? "emoji_events" }))
        };
    }
    // The XP before this unlock, once the stats are in.
    readonly property int _xpNow: ctx?.game?.state?.xp ?? -1
    on_XpNowChanged: if (_xpAtLock < 0 && _xpNow >= 0 && !reward) _xpAtLock = _xpNow

    Timer {
        id: introTimer
        interval: dh.introMs
        onTriggered: if (dh.phase === "intro") dh.phase = "ready"
    }

    Timer {
        id: deniedTimer
        interval: 650
        onTriggered: {
            dh.denying = false;
            if (dh.buffer.length === 0)
                dh.cells = 0;
        }
    }

    // ── Lives (pam_faillock, through anod) ───────────────────────────
    // ctx.game.live: lives -1 is unknown and maxLives 0 is faillock off: no lives then. The live
    // stats come every 2 s, so a wrong password's life is taken here at once (_spent) until the
    // next push changes the count.
    readonly property var _live: ctx?.game?.live ?? null
    property int _spent: 0
    property int _spentFrom: -1
    on_LiveChanged: if (_spent > 0 && (_live?.lives ?? -1) !== _spentFrom) { _spent = 0; _spentFrom = -1 }
    readonly property int maxLives: (_live && (_live.maxLives ?? 0) > 0 && (_live.lives ?? -1) >= 0) ? _live.maxLives : 0
    readonly property int lives: maxLives > 0 ? Math.max(0, Math.min(maxLives, _live.lives) - _spent) : 0
    // Lives are known (anod read faillock): with maxLives 0 then, faillock is off.
    readonly property bool livesKnown: !!_live && (_live.lives ?? -1) >= 0
    readonly property bool lockedOut: maxLives > 0 && lives === 0
    readonly property bool lastLife: maxLives > 1 && lives === 1 && !lockedOut
    // When a lockout ends isn't known: "".
    readonly property string lockoutClock: ""
    // faillock.conf's unlock_time (s) from anod: -1 unknown, 0 only an admin unlocks it.
    readonly property int unlockTime: _live?.unlockTime ?? -1
    readonly property bool lockoutForever: unlockTime === 0
    readonly property int lockoutMinutes: unlockTime > 0 ? Math.max(1, Math.round(unlockTime / 60)) : -1
    // How long a lockout lasts, for "locked for …" / "opens in …": "up to 10 min" or "a while".
    readonly property string lockoutLeft: lockoutClock || (lockoutMinutes > 0 ? "up to " + lockoutMinutes + " min" : "a while")
    // Why the last try failed (PAM's words), "" none.
    readonly property string message: ctx?.error ?? ""

    readonly property string userName: ctx?.user ?? "user"
    readonly property string avatar: ctx?.avatar ?? ""
    readonly property string wallpaper: ctx?.wallpaper ?? ""

    // ── Idle ─────────────────────────────────────────────────────────
    // `awake` drops after 25 s without input; themes then stop their ambient motion. Previews
    // never doze.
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
            if (!dh.preview && dh.buffer.length === 0 && dh.phase === "ready")
                dh.awake = false;
            else
                restart();
        }
    }

    // ── Ambient clock ────────────────────────────────────────────────
    // Seconds of ambient animation for themes that want it (set `ambient`): ~30 fps, only
    // while awake.
    property bool ambient: false
    property real ambientTime: 0

    Timer {
        property double last: 0

        interval: 33
        repeat: true
        running: dh.ambient && dh.awake
        onRunningChanged: last = Date.now()
        onTriggered: {
            const t = Date.now();
            dh.ambientTime += Math.min(0.1, (t - last) / 1000);
            last = t;
        }
    }

    // ── Keyboard state ───────────────────────────────────────────────
    readonly property bool capsLock: ctx?.capsLock ?? false
    readonly property string layout: (S.KeyboardLayoutService.currentLayoutCode || "").slice(0, 2).toUpperCase()
    readonly property bool multiLayout: (S.KeyboardLayoutService.layoutCodes?.length ?? 0) > 1
    function refreshCaps() {}

    // ── Clock ────────────────────────────────────────────────────────
    readonly property date now: clock.date

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    // ── System actions (his hold-to-confirm buttons) ─────────────────
    // As the session menu runs them (SessionScreen.run): reboot and power off tell anod first
    // (its rebooting / shutting_down hooks, S.PowerMenus.endSession), sleep at once. Never in a
    // preview; with ANOSHELL_POWER_DRYRUN=1 only logged.
    function _run(key, cmd, event) {
        if (preview) {
            console.log(`[lock] preview: ${cmd.join(" ")} not run`);
            return;
        }
        if (S.PowerMenus.dryRun) {
            console.log(`[power] run ${key} (lock screen)`);
            return;
        }
        if (event)
            S.PowerMenus.endSession(event, () => Quickshell.execDetached(cmd));
        else
            Quickshell.execDetached(cmd);
    }
    function suspend() { _run("sleep", ["systemctl", "suspend"], "") }
    function reboot() { _run("reboot", ["systemctl", "reboot"], "rebooting") }
    function poweroff() { _run("shutdown", ["systemctl", "poweroff"], "shutting_down") }
}

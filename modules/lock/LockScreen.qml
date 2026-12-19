import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs
import qs.modules.common
import qs.services
import "."

/**
 * The lock screen. With lock.locker "shell" (the default) the shell locks the
 * session itself on every compositor that has the session lock protocol
 * (ext-session-lock: Hyprland, niri, sway, labwc, mango…), so the compositor
 * keeps every screen covered even if the shell dies. With "external", IPC
 * `lock lock` runs lock.externalCommand (hyprlock, swaylock…) instead and only
 * the preview runs here.
 *
 * Every screen shows the chosen lock screen (LockScreens: the built-in one or
 * a package, through LockSurfaceHost); they share one password check, PAM's
 * "login" service, and, when lock.fingerprint is on and fprintd has your
 * print, a fingerprint check beside it (pam/fprint). Locks on IPC `lock lock` and when logind asks
 * (`loginctl lock-session`, the session menu, idle tools).
 *
 * Preview (IPC `lock preview [id]`, Settings → Atelier): the lock screen in an
 * ordinary window on the focused screen. Nothing is checked: Escape, a
 * password or 60 s close it.
 */
Scope {
    id: root

    readonly property bool lockEnabled: (Config.options?.lock?.locker ?? "shell") === "shell"

    // ── The latch ───────────────────────────────────────────────────────
    // The lock is held from a lock request until PAM says yes, and nothing
    // else releases it: GlobalStates.screenLocked only mirrors it (the bars
    // hide on it), so config changes, IPC, a package or any other code
    // setting it false don't unlock. It survives a shell reload
    // (PersistentProperties) and a crash: a marker in $XDG_RUNTIME_DIR, read
    // synchronously at start, locks again (the compositor keeps the screens
    // covered meanwhile).
    readonly property string markerPath: `${Quickshell.env("XDG_RUNTIME_DIR")}/ano/locked`
    FileView { id: marker; path: root.markerPath; blockLoading: true; printErrors: false }
    readonly property bool _bootMarker: marker.text().trim() === "1"
    property bool _booting: true
    PersistentProperties {
        id: persist
        reloadableId: "anoSessionLock"
        property bool held: false
    }
    readonly property bool held: persist.held || (root._booting && root.lockEnabled && root._bootMarker)
    Component.onCompleted: {
        if (root.held) persist.held = true
        root._booting = false
        GlobalStates.screenLocked = persist.held
        // Already held (a reload or crash while locked): held won't change,
        // so do here what onHeldChanged would.
        if (persist.held) { fp.detect(); root._lockedHint(); root._resetAttempt() }
        root._syncGame(root._wantsGame)
    }
    function _lockedHint() {
        if (root.sessionPath) Quickshell.execDetached(["gdbus", "call", "--system", "--dest", "org.freedesktop.login1",
            "--object-path", root.sessionPath, "--method", "org.freedesktop.login1.Session.SetLockedHint", root.held ? "true" : "false"])
    }
    function _lock() {
        if (!root.lockEnabled || persist.held || root.capturing) return
        // An intro first takes a still of each screen (the capture windows below), then locks.
        root.introFrom = Date.now() - (GlobalStates.lockShotFrom?.at ?? 0) < 4000 ? (GlobalStates.lockShotFrom?.corner ?? "") : ""
        if (root.introWanted) {
            root.stills = ({})
            root.capturing = true
            captureLimit.restart()
            return
        }
        root._engage()
    }
    function _engage() {
        root.capturing = false
        captureLimit.stop()
        if (persist.held) return
        root.introKind = root.introWanted ? root.intro : "none"
        root.outroMs = 0
        root.rewardMs = 0
        root.statsWanted = false
        persist.held = true
        markerProc.command = ["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf 1 > "$1"', "sh", root.markerPath]
        markerProc.running = true
    }
    // A right password: a lock screen that asked for an outro (ctx.wantOutro) gets that long to play it.
    property bool leaving: false
    function _release() {
        if (root.leaving || root.reward || root._rewardWait) return
        if (root.outroMs > 0 && AnimationConfig.transitions && !AnimationConfig.reducedMotion) {
            root.leaving = true
            outroTimer.interval = root.outroMs
            outroTimer.restart()
        } else root._unlocked()
    }
    Timer { id: outroTimer; onTriggered: root._unlocked() }
    function _unlocked() {
        if (root._successAt) console.log(`[lock] released after ${Date.now() - root._successAt} ms`)
        root._successAt = 0
        root.leaving = false
        root.introKind = "none"
        root.stills = ({})
        persist.held = false
        markerProc.command = ["rm", "-f", "--", root.markerPath]
        markerProc.running = true
    }
    Process { id: markerProc }

    // ── The unlock's reward (services/Game.qml) ─────────────────────────
    // Every unlock reports the attempt to anod (XP, trophies). A lock screen that asked
    // (ctx.wantReward) then shows what it earned for up to its hold (≤ 3 s), if anod answers
    // within 300 ms and animations are on; any key or click ends it. The session is already
    // unlocked in PAM terms: the hold is only visual, and its timer always releases.
    property int rewardMs: 0           // the longest a lock screen asked for (0: none asked)
    property var reward: null          // showing: ctx.reward
    property bool _rewardWait: false   // asked anod, ≤ 300 ms
    property var _rewardDone: null
    property double _successAt: 0
    signal rewardEnded()
    // The attempt, for game.unlock: corrections (the field got shorter), typing time (first
    // key → submit) and failed tries this lock; only lengths, never the text.
    property string _lockedAt: ""
    property double _firstKeyAt: 0
    property int _lastLen: 0
    property int _corrections: 0
    property int _failures: 0
    property int _typeMs: 0
    property int _length: 0
    function _resetAttempt() {
        root._lockedAt = new Date().toISOString()
        root._firstKeyAt = 0; root._lastLen = 0; root._corrections = 0; root._failures = 0; root._typeMs = 0; root._length = 0
    }
    function _typed(n) {
        if (n < root._lastLen) root._corrections++
        if (n > 0 && !root._firstKeyAt) root._firstKeyAt = Date.now()
        root._lastLen = n
    }
    function _submitted(password) {
        root._length = password.length
        root._typeMs = root._firstKeyAt ? Date.now() - root._firstKeyAt : 0
    }
    function _failedTry() { root._failures++; root._firstKeyAt = 0; root._lastLen = 0 }
    // Lives for Clutch: faillock's deny minus this lock's failures, never a pushed value (up to 2 s
    // old, or reset by faillock after the success). maxLives 0 (no live stats: the built-in lock
    // screen holds no game lease) lets anod read deny from faillock.conf itself.
    function _attempt() {
        const maxLives = Math.max(0, Game.live?.maxLives ?? 0)
        return { lockedAt: root._lockedAt || new Date().toISOString(), unlockedAt: new Date().toISOString(),
            failures: root._failures, corrections: root._corrections, typeMs: root._typeMs, length: root._length,
            livesLeft: Math.max(0, maxLives - root._failures), maxLives: maxLives }
    }
    // A right password (or finger): report it, then the read-out or the plain outro.
    function _succeeded() {
        if (root.leaving || root.reward || root._rewardWait) return
        root._successAt = Date.now()
        root._offerReward(root.rewardMs, root._attempt(), false, shown => shown ? root._unlocked() : root._release())
    }
    // done(shown) once the read-out is over or skipped. A preview passes no attempt and earns nothing.
    // Each offer has its own number (_rewardGen): a late or stale answer (a closed preview's, one
    // Game cut short) finds a newer number and does nothing, so it can never eat this one's release.
    property int _rewardGen: 0
    function _offerReward(wantMs, attempt, preview, done) {
        const gen = ++root._rewardGen
        const hold = wantMs > 0 && AnimationConfig.transitions && !AnimationConfig.reducedMotion
        if (!hold) {
            if (wantMs > 0) console.log("[lock] reward skipped (animations off or reduced)")
            done(false) // the release first: the report below can't hold it up
            if (!preview) { try { Game.unlock(attempt, () => {}, false) } catch (e) { console.warn(`[lock] game.unlock: ${e}`) } }
            return
        }
        root._rewardWait = true
        root._rewardDone = done
        rewardCap.gen = gen
        rewardCap.restart() // started before asking: releases even if Game never calls back
        const answer = r => {
            if (gen !== root._rewardGen || !root._rewardWait) return
            root._rewardWait = false
            if (!r) { rewardCap.stop(); root._rewardDone = null; console.log("[lock] reward skipped (no reward from anod within 300 ms)"); done(false); return }
            root.reward = r
            rewardTimer.interval = Math.max(preview ? 0 : root.outroMs, wantMs)
            rewardTimer.restart()
            console.log(`[lock] reward shown (+${r.xp ?? 0} XP, up to ${rewardTimer.interval} ms)`)
        }
        try { Game.unlock(attempt, answer, preview) } catch (e) { console.warn(`[lock] game.unlock: ${e}`); answer(null) }
    }
    function _endReward() {
        if (!root.reward) return
        root._rewardGen++
        rewardTimer.stop()
        rewardCap.stop()
        const done = root._rewardDone
        root._rewardDone = null
        root.reward = null
        root.rewardEnded()
        if (done) done(true)
    }
    // Drop a read-out without its done (the preview closed, or a real lock starting under it).
    function _cancelReward() {
        root._rewardGen++
        Game.cancelUnlock()
        rewardTimer.stop(); rewardCap.stop()
        root._rewardWait = false; root._rewardDone = null; root._successAt = 0
        if (root.reward) { root.reward = null; root.rewardEnded() }
    }
    // "ran out" tells a read-out that ended on its own from one a key ended (scripts/dev/test-lockscreens.sh).
    Timer { id: rewardTimer; onTriggered: { console.log("[lock] reward ran out"); root._endReward() } }
    // Whatever happens (Game never answering, a package misbehaving), the lock goes by 3.5 s.
    Timer {
        id: rewardCap
        property int gen: 0
        interval: 3500
        onTriggered: {
            if (rewardCap.gen !== root._rewardGen) return
            if (root.reward) { console.log("[lock] reward ran out (cap)"); root._endReward(); return }
            if (!root._rewardWait) return
            root._rewardWait = false
            root._rewardGen++
            console.warn("[lock] reward: no answer; releasing")
            const done = root._rewardDone
            root._rewardDone = null
            if (done) done(false)
        }
    }
    // Stats for ctx.game only while a lock screen that shows them (ctx.wantStats) is up, the lock
    // or its preview: the built-in one and the plain packages hold no game lease, so nothing is
    // sampled for hours behind them.
    property bool statsWanted: false
    property bool previewStatsWanted: false
    readonly property bool _wantsGame: (root.held && root.statsWanted) || (LockScreens.previewId !== "" && root.previewStatsWanted)
    property bool _gameHeld: false
    function _syncGame(want) { if (want !== root._gameHeld) { root._gameHeld = want; Game.hold(want) } }
    on_WantsGameChanged: root._syncGame(root._wantsGame)
    Component.onDestruction: root._syncGame(false)
    // The focused surface's field length, mirrored on every screen (ctx.typedLength).
    property int typedLength: 0
    onHeldChanged: {
        root.typedLength = 0
        if (root.held) { root._cancelReward(); root._resetAttempt() }
        GlobalStates.screenLocked = root.held
        auth.reset()
        if (pam.active) pam.abort()
        fp.reset()
        if (root.held) fp.detect()
        root._lockedHint()
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked === root.held) return
            if (GlobalStates.screenLocked) {
                root._lock()
                if (!root.held) GlobalStates.screenLocked = false // nothing to lock with here
            } else {
                GlobalStates.screenLocked = true // only a password unlocks
            }
        }
    }
    // A lock the compositor refused (another locker holds the session) leaves
    // nothing to protect: let go rather than hide the bars for good.
    Timer {
        running: root.held && !sessionLock.secure
        interval: 5000
        onTriggered: {
            console.warn("[lock] the compositor didn't confirm the lock; letting go")
            root._unlocked()
            Quickshell.execDetached(["notify-send", "-a", "AnoShell", "Couldn't lock the screen", "The compositor refused the lock (is another locker running?)."])
        }
    }

    // ── Password check (one for all screens) ────────────────────────────
    QtObject {
        id: auth
        property bool busy: false
        property string error: ""
        property string _pending: ""
        signal failed()
        function submit(password) {
            if (auth.busy || !root.held || root.leaving || root.reward || root._rewardWait) return
            auth._pending = password
            auth.busy = true
            auth.error = ""
            if (!pam.start()) {
                auth._pending = ""
                auth.busy = false
                auth.error = "Couldn't start the password check"
            }
        }
        function reset() { auth.busy = false; auth.error = ""; auth._pending = "" }
    }
    PamContext {
        id: pam
        config: "login"
        onPamMessage: {
            if (pam.responseRequired) {
                if (auth._pending !== "") { pam.respond(auth._pending); auth._pending = "" }
                else {
                    // A second question (a code, a token): not supported here.
                    // abort() signals nothing, so this try ends now.
                    auth.error = pam.message || "PAM asked for more than a password"
                    pam.abort()
                    auth.busy = false
                    root._failedTry()
                    auth.failed()
                }
            } else if (pam.messageIsError && pam.message) {
                auth.error = pam.message
            }
        }
        onCompleted: result => {
            auth.busy = false
            auth._pending = ""
            if (result === PamResult.Success) {
                auth.error = ""
                root._succeeded()
                return
            }
            auth.error = result === PamResult.MaxTries ? "Too many tries: wait a moment" : (auth.error || "Wrong password")
            root._failedTry()
            auth.failed()
        }
        // completed(PamResult.Error) follows, which ends the try.
        onError: err => { auth.error = `Password check failed: ${PamError.toString(err)}` }
    }

    // ── Fingerprint (beside the password; never instead of it) ──────────
    // Found once per lock: pam_fprintd installed and a print row in
    // `fprintd-list` (locale-independent). The scan restarts after each try
    // until maxTries failed scans; a scan that just timed out doesn't count,
    // reader errors back off. Any trouble only removes this way in.
    readonly property int fprintTimeoutMs: 60000 // pam/fprint's timeout
    QtObject {
        id: fp
        readonly property bool wanted: Config.options?.lock?.fingerprint?.enable ?? false
        readonly property int maxTries: Math.max(1, Config.options?.lock?.fingerprint?.maxTries ?? 3)
        property bool found: false
        property string state: "off"   // off | scanning | fail | max | error
        property int tries: 0
        property int errors: 0
        property string message: ""
        property double startedAt: 0
        readonly property bool available: fp.wanted && fp.found
        readonly property var view: ({ available: fp.available, state: fp.state, tries: fp.tries, maxTries: fp.maxTries, message: fp.message })
        function reset() {
            if (fprint.active) fprint.abort()
            fpRetry.stop()
            fp.state = "off"; fp.tries = 0; fp.errors = 0; fp.message = ""
        }
        function detect() {
            if (!fp.wanted || fpDetect.running) return
            fp.found = false
            fpDetect.running = true
        }
        function start() {
            if (!fp.available || !root.held || !sessionLock.secure || fprint.active) return
            if (fp.state === "max") return
            fp.startedAt = Date.now()
            if (fprint.start()) { fp.state = "scanning"; fp.message = "" }
            else fp.fault("Couldn't start the fingerprint reader")
        }
        function fault(msg) {
            fp.state = "error"; fp.message = msg
            // 2 s, 10 s, 35 s (past fprintd's idle exit), then every 60 s, 20 times at most
            if (++fp.errors <= 20) { fpRetry.interval = [2000, 10000, 35000][fp.errors - 1] ?? 60000; fpRetry.restart() }
        }
    }
    Process {
        id: fpDetect
        command: ["sh", "-c", '[ -e /usr/lib/security/pam_fprintd.so ] || [ -e /usr/lib64/security/pam_fprintd.so ] || exit 3; exec fprintd-list "$1"',
            "sh", Quickshell.env("USER") || ""]
        stdout: StdioCollector { id: fpList }
        onExited: code => {
            fp.found = code === 0 && /^\s*-\s+#\d+:/m.test(fpList.text)
            fp.start()
        }
    }
    Timer { id: fpRetry; onTriggered: fp.start() }
    // After a resume the reader often stops answering the scan that was
    // running before sleep (it'd only come back at the timeout): start a
    // fresh one. Watched only while locked with a fingerprint in use.
    Process {
        id: sleepWatch
        running: root.held && fp.available
        command: ["setpriv", "--pdeathsig", "TERM", "--", "gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.includes("Manager.PrepareForSleep (false")) return
                if (fprint.active) fprint.abort()
                fp.state = "off"; fp.message = ""
                fpRetry.interval = 1500; fpRetry.restart()
            }
        }
    }
    Connections { target: sessionLock; function onSecureChanged() { fp.start() } }
    Connections { target: fp; function onWantedChanged() { if (root.held) { fp.reset(); fp.detect() } } }
    PamContext {
        id: fprint
        config: "fprint"
        configDirectory: Quickshell.shellPath("modules/lock/pam")
        property string _error: ""
        // pam_fprintd only talks ("Place your finger…"); a question means a
        // stack we don't know: end the try (abort() signals nothing).
        onPamMessage: if (fprint.responseRequired) { fprint.abort(); fp.fault("The fingerprint check asked for something else") }
        onCompleted: result => {
            const err = fprint._error
            fprint._error = ""
            if (!root.held) return
            if (result === PamResult.Success) {
                if (pam.active) pam.abort()
                auth.reset()
                root._length = 0; root._typeMs = 0 // a finger, not typing
                root._succeeded()
                return
            }
            // The scan ran out of time with no finger: start again, uncounted.
            if (Date.now() - fp.startedAt >= root.fprintTimeoutMs - 5000) { fp.state = "off"; fp.start(); return }
            if (result === PamResult.Error) { fp.fault(err || "The fingerprint reader isn't answering"); return }
            fp.errors = 0
            if (++fp.tries >= fp.maxTries) { fp.state = "max"; fp.message = "Fingerprint tries used up: use your password"; return }
            fp.state = "fail"
            fp.message = `Fingerprint not recognised (${fp.tries}/${fp.maxTries})`
            fpRetry.interval = 1200; fpRetry.restart()
        }
        // completed(PamResult.Error) follows and handles it.
        onError: err => { fprint._error = `Fingerprint check failed: ${PamError.toString(err)}` }
    }

    // ── Intro (lock.intro) ──────────────────────────────────────────────
    readonly property string intro: Config.options?.lock?.intro ?? "none"
    readonly property bool introWanted: ["waves", "padlock", "portal"].includes(root.intro)
        && AnimationConfig.transitions && !AnimationConfig.reducedMotion
    property string introKind: "none"   // what this lock plays, picked as it locks
    property string introFrom: ""       // the revolver's corner when its bullet locked
    property var stills: ({})           // screen name -> ItemGrabResult of the screen just before locking
    property bool capturing: false
    // How long a lock screen asked to play its outro for after the right password (≤ 600 ms).
    property int outroMs: 0
    function _shot(name, result) {
        const s = Object.assign({}, root.stills)
        s[name] = result
        root.stills = s
        if (Quickshell.screens.every(sc => !!s[sc.name])) root._engage()
    }
    // A still that doesn't come quickly isn't waited for (the intro uses the wallpaper).
    Timer { id: captureLimit; interval: 400; onTriggered: root._engage() }
    // The stills (whole screens in memory) go once the intro has had its time.
    Timer {
        running: root.held && Object.keys(root.stills).length > 0
        interval: 4000
        onTriggered: root.stills = ({})
    }
    // One frozen frame per screen: a transparent overlay that draws the screen over itself (so nothing
    // changes on screen), read back once it has a frame. Gone as soon as the lock takes over.
    // The overlays stay (empty) a second after the frame is read, so the grab goes first (CaptureLinger).
    CaptureLinger { id: shotLinger; want: root.capturing }
    Variants {
        model: shotLinger.alive ? Quickshell.screens : []
        PanelWindow {
            id: shotWin
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            WlrLayershell.namespace: "quickshell:lockShot"
            WlrLayershell.layer: WlrLayer.Overlay
            Loader {
                id: shotLoader
                anchors.fill: parent
                active: root.capturing
                sourceComponent: ScreencopyView {
                    captureSource: shotWin.modelData
                    live: false
                    onHasContentChanged: if (hasContent) grabSoon.restart()
                }
            }
            Timer {
                id: grabSoon
                interval: 32
                onTriggered: {
                    const shot = shotLoader.item
                    if (!shot || !shot.grabToImage(r => root._shot(shotWin.modelData.name, r), shot.sourceSize))
                        root._shot(shotWin.modelData.name, { url: "" })
                }
            }
        }
    }

    // ── The lock ────────────────────────────────────────────────────────
    WlSessionLock {
        id: sessionLock
        locked: root.held
        WlSessionLockSurface {
            id: surface
            color: "black"
            LockSurfaceHost {
                id: lockHost
                anchors.fill: parent
                focus: true
                ctx: LockContext {
                    screen: surface.screen
                    busy: auth.busy
                    error: auth.error
                    fingerprint: fp.view
                    typedLength: root.typedLength
                    leaving: root.leaving || !!root.reward
                    reward: root.reward
                    onSubmitted: password => { root._submitted(password); auth.submit(password) }
                    onTypedLengthReported: length => { root._typed(length); root.typedLength = length }
                    onOutroRequested: ms => root.outroMs = Math.min(600, Math.max(root.outroMs, ms))
                    onRewardRequested: ms => root.rewardMs = Math.min(3000, Math.max(root.rewardMs, ms))
                    onRewardSkipRequested: root._endReward()
                    onStatsRequested: root.statsWanted = true
                    // The built-in lock screen asks for none of these (one screen falling back is enough).
                    onFellBack: { root.outroMs = 0; root.rewardMs = 0; root.statsWanted = false }
                }
                Connections { target: auth; function onFailed() { lockHost.ctx.failed() } }
                Connections { target: root; function onRewardEnded() { lockHost.ctx.rewardDone() } }
            }
            LockIntro {
                anchors.fill: parent
                kind: root.introKind
                from: root.introFrom
                still: root.stills[surface.screen?.name ?? ""]?.url ?? ""
                fallback: lockHost.ctx.wallpaper
            }
        }
    }

    // logind's Lock for this session (loginctl lock-session, idle tools):
    // signals come from the session's object path, the id escaped as
    // systemd does (anything but a letter, or a digit after the first
    // character, becomes _xx).
    readonly property string sessionPath: {
        const id = Quickshell.env("XDG_SESSION_ID") ?? ""
        if (!id) return ""
        let s = ""
        for (let i = 0; i < id.length; i++) {
            const c = id[i]
            s += /[A-Za-z]/.test(c) || (i > 0 && /[0-9]/.test(c)) ? c : "_" + c.charCodeAt(0).toString(16).padStart(2, "0")
        }
        return `/org/freedesktop/login1/session/${s}`
    }
    property int _watchFails: 0
    // logind asks this session to lock (loginctl lock-session, idle managers):
    // anod's events, or gdbus monitor without them.
    EventWatch {
        id: logindEvents
        source: "logind"
        active: root.lockEnabled
        onEvent: data => { if (data?.what === "lock") root._lock() }
    }
    Process {
        id: logindWatch
        running: root._watchWanted
        // pdeathsig: it goes with the shell (it outlived a stopped shell, e.g. in rig tests).
        command: ["setpriv", "--pdeathsig", "TERM", "--", "gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", root.sessionPath]
        stdout: SplitParser {
            onRead: line => {
                root._watchFails = 0
                if (line.includes("org.freedesktop.login1.Session.Lock (")) root._lock()
            }
        }
        // gdbus exits if the bus restarts: watch again, giving up after a
        // few quick failures (no gdbus: anos doctor says so).
        onExited: if (root.lockEnabled && ++root._watchFails <= 5) rewatch.restart()
    }
    // Re-bound, not assigned: an assignment would end the hand-over to anod's events.
    readonly property bool _watchWanted: root.lockEnabled && root.sessionPath !== "" && logindEvents.fallback
    Timer { id: rewatch; interval: 5000; onTriggered: logindWatch.running = Qt.binding(() => root._watchWanted) }

    // ── Preview ─────────────────────────────────────────────────────────
    property int previewRewardMs: 0
    // The preview's field length (ctx.typedLength there; `typed` in status, for tests).
    property int previewTyped: 0
    // Plays a wrong password in the open preview (IPC previewDenied, for tests): ctx.failed() only,
    // nothing goes to PAM or faillock.
    signal previewDeniedRequested()
    PanelWindow {
        id: previewWin
        visible: LockScreens.previewId !== ""
        // Closed (Escape, 60 s), maybe during the read-out: the next preview's lock screen asks afresh.
        onVisibleChanged: if (!visible) { if (!root.held) root._cancelReward(); root.previewRewardMs = 0; root.previewTyped = 0; root.previewStatsWanted = false }
        screen: Quickshell.screens.find(s => s.name === CompositorService.focusedMonitorName) ?? Quickshell.screens[0]
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "black"
        WlrLayershell.namespace: "quickshell:lockPreview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: previewWin.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Loader {
            anchors.fill: parent
            active: previewWin.visible
            focus: true
            sourceComponent: LockSurfaceHost {
                focus: true
                packageId: LockScreens.previewId
                id: previewHost
                ctx: LockContext {
                    preview: true
                    screen: previewWin.screen
                    leaving: !!root.reward
                    reward: root.reward
                    typedLength: root.previewTyped
                    onTypedLengthReported: length => root.previewTyped = length
                    // Nothing is checked: the reward path plays with a sample (no XP), then the preview ends.
                    onSubmitted: {
                        if (root.reward || root._rewardWait) return
                        root._successAt = Date.now()
                        root._offerReward(root.previewRewardMs, null, true, () => {
                            console.log(`[lock] released after ${Date.now() - root._successAt} ms`)
                            root._successAt = 0
                            LockScreens.endPreview()
                        })
                    }
                    onRewardRequested: ms => root.previewRewardMs = Math.min(3000, Math.max(root.previewRewardMs, ms))
                    onStatsRequested: root.previewStatsWanted = true
                    onFellBack: { root.previewRewardMs = 0; root.previewStatsWanted = false }
                    onRewardSkipRequested: root._endReward()
                }
                Connections { target: root; function onRewardEnded() { previewHost.ctx.rewardDone() } }
                Connections { target: root; function onPreviewDeniedRequested() { previewHost.ctx.failed() } }
                // Ctrl+Shift+Escape goes on to the host (switch to the built-in lock screen, as when locked).
                Keys.onEscapePressed: event => {
                    if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier)) event.accepted = false
                    else LockScreens.endPreview()
                }
            }
        }
        Rectangle {
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 16 }
            width: note.implicitWidth + 24; height: note.implicitHeight + 12
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.6)
            z: 10
            visible: Quickshell.env("ANOSHELL_SHOT") !== "1" // package preview pictures (scripts/dev/test-lockscreens.sh)
            Text {
                id: note
                anchors.centerIn: parent
                color: "white"
                text: "Preview: nothing is checked. Escape or any password closes it."
            }
        }
        Timer { running: previewWin.visible; interval: 60000; onTriggered: LockScreens.endPreview() }
    }

    LockLayoutEditor {}

    IpcHandler {
        target: "lock"
        function lock(): void {
            if (root.lockEnabled) root._lock()
            else {
                const cmd = (Config.options?.lock?.externalCommand ?? "").trim()
                if (cmd) Quickshell.execDetached(["sh", "-c", cmd])
            }
        }
        function unlock(): void { /* only a password unlocks */ }
        function preview(id: string): void { LockScreens.preview(id) }
        // The layout editor for this lock screen ("" the chosen one); see LockLayoutEditor.
        function editLayout(id: string): void { LockScreens.editLayout(id) }
        function endEditLayout(): void { LockScreens.endEdit() }
        function layout(id: string): string { return JSON.stringify({ editing: LockScreens.editingId, layout: LockScreens.layoutOf(id || LockScreens.selected) }) }
        function endPreview(): void { LockScreens.endPreview() }
        // Tests: a wrong password in the open preview (only the lock screen's failed(); never PAM).
        function previewDenied(): void { if (LockScreens.previewId !== "" && !root.reward && !root._rewardWait) root.previewDeniedRequested() }
        function status(): string {
            return JSON.stringify({ enabled: root.lockEnabled, locker: Config.options?.lock?.locker ?? "shell", locked: root.held,
                secure: sessionLock.secure, intro: root.introKind, stills: Object.keys(root.stills).length, leaving: root.leaving, outroMs: root.outroMs,
                rewardMs: root.rewardMs, reward: !!root.reward, game: Game.profile !== null, gameHeld: root._gameHeld, preview: LockScreens.previewId,
                screen: LockScreens.selected, using: LockScreens.current?.id ?? "default",
                typed: root.previewTyped, previewRewardMs: root.previewRewardMs })
        }
    }
}

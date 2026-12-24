pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.modules.common
import qs.services

/**
 * Screenshots: region, window or screen, now or after a delay, written to a
 * temp file (the preview card copies, saves or edits it from there).
 *
 *   Hyprland (and other wlroots-likes): slurp + grim; the window's geometry
 *     comes from the compositor backend (Hyprland, sway, mango, umbriel; not on the
 *     generic and labwc backends).
 *   niri: its own actions (screenshot / screenshot-window / screenshot-screen
 *     --path); the region is niri's interactive screenshot UI.
 *
 *   qs -c ano ipc call screenshot region|window|screen|ocr
 *   qs -c ano ipc call screenshot delayed screen 5
 *   qs -c ano ipc call screenshot edit <path|last>
 *
 * ocr: a region read by tesseract (screenshot.ocrLanguages); the picture is
 * deleted and the text comes out of recognised() (the card copies it).
 */
Singleton {
    id: root

    // Private to you (0700 in the runtime dir), not world-readable /tmp.
    readonly property string dir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/anoshell/screenshots`
    readonly property string _mk: 'mkdir -p -m 700 -- "$DIR" && chmod 700 -- "$DIR" && umask 077 && ' 
    property bool busy: false
    property string lastFile: ""
    property string _mode: ""
    property string _out: ""
    property int countdown: 0          // seconds left of a delayed capture (0 = none)
    // A beat before the shot: the countdown pill and any open card leave the
    // screen first (they were in the picture).
    property bool preparing: false

    signal captured(string path, string mode)
    signal failed(string mode, string reason)
    // warning: languages tesseract had no data for (it read with the rest).
    signal recognised(string text, string warning)
    // The region is picked (region, and ocr which reads it afterwards).
    readonly property bool _region: _mode === "region" || _mode === "ocr"

    // A capture for another part of the shell (services/ScreenSearch.qml): done(path)
    // instead of the card ("" when cancelled or failed). Also takes "all", every screen in one picture.
    property var _done: null
    function captureFor(mode, done) {
        if (root.busy || root.preparing || root.countdown > 0) return
        root._done = done
        root._mode = mode
        root._cancelled = false
        root._prepare()
    }
    function capture(mode: string, delaySec: int): void {
        // niri's own screenshot UI says nothing when it's cancelled (Esc), so we'd
        // wait out the 2 min: asking again means that one was dropped.
        if (waitFile.running) { waitFile.stop(); root._finish(1) }
        if (root.busy || root.preparing || root.countdown > 0 || !["region", "window", "screen", "ocr"].includes(mode)) return
        root._done = null
        root._mode = mode
        root._cancelled = false
        if (delaySec > 0) { root.countdown = Math.min(60, delaySec); delayTick.start() }
        else root._prepare()
    }
    function cancel(): void {
        delayTick.stop(); root.countdown = 0
        if (waitFile.running) { waitFile.stop(); root._finish(1) }
        else if (freezeGrab.running) root._cancelled = true // finishes when the grab ends
        else if (regionPick.running) regionPick.signal(15) // the region selection (onExited finishes it)
        else if (freezeSettle.running) { freezeSettle.stop(); root._finish(1) }
        else if (ocrProc.running) { root._cancelled = true; ocrProc.signal(15) } // onExited reports it
    }

    Timer {
        id: delayTick
        interval: 1000; repeat: true
        onTriggered: { if (--root.countdown <= 0) { stop(); root._prepare() } }
    }
    function _prepare() { root.preparing = true; prepareTimer.restart() }
    Timer { id: prepareTimer; interval: 200; onTriggered: { root.preparing = false; root._run() } }

    function _run() {
        const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH.mm.ss.zzz")
        root._out = `${root.dir}/Screenshot_${stamp}.png`
        root.busy = true
        if (CompositorService.isNiri && root._mode !== "all") {
            // The folder first (shot), then the action over niri's socket
            // (no `niri msg` process; onExited sends it).
            shot.exec({ command: ["bash", "-c", root._mk + 'true'], environment: ({ DIR: root.dir }) })
        } else if (root._mode === "window") {
            // Geometry first (the backend's focused window), then grim. A
            // request the backend drops (socket gone, bad reply) never calls
            // back: the guard finishes it so the service isn't left busy.
            geometryGuard.restart()
            const asked = CompositorService.focusedWindowGeometry(w => {
                if (!geometryGuard.running) return // already given up
                geometryGuard.stop()
                if (!w || !(w.width > 0) || !(w.height > 0)) { root._finish(1); return }
                const g = `${Math.round(w.x)},${Math.round(w.y)} ${Math.round(w.width)}x${Math.round(w.height)}`
                shot.exec({ command: ["bash", "-c", root._mk + 'grim -g "$G" "$OUT"'],
                    environment: ({ DIR: root.dir, OUT: root._out, G: g }) })
            })
            if (!asked) { geometryGuard.stop(); root._finish(1) } // this backend can't say which window is focused
        } else if (root._region) {
            // slurp alone first (cancel signals it directly), then grim.
            // screenshot.freezeRegion: each screen is captured first and shown
            // still while you pick, so the shot is that moment (grim then
            // captures the still picture).
            if (root.freezeRegion) { freezeGrab.exec({ command: ["bash", "-c", root._mk + 'for o in "$@"; do grim -o "$o" "$DIR/.freeze-$o.png" || exit 1; done', "bash", ...Quickshell.screens.map(x => x.name)],
                environment: ({ DIR: root.dir }) }); return }
            regionPick.running = true
        } else {
            const output = root._mode === "all" ? "" : CompositorService.focusedMonitorName
            shot.exec({ command: ["bash", "-c", root._mk + 'if [ -n "$MON" ]; then grim -o "$MON" "$OUT"; else grim "$OUT"; fi'],
                environment: ({ DIR: root.dir, OUT: root._out, MON: output }) })
        }
    }

    Timer { id: geometryGuard; interval: 3000; onTriggered: root._finish(1) }

    readonly property bool freezeRegion: Config.options?.screenshot?.freezeRegion ?? false
    property bool frozen: false
    Process {
        id: freezeGrab
        onExited: code => {
            if (code !== 0 || root._cancelled) { root._finish(1); return }
            root.frozen = true
            freezeSettle.restart()
        }
    }
    // The still picture is up (layer animations included) before slurp starts.
    Timer { id: freezeSettle; interval: 350; onTriggered: regionPick.running = true }
    property bool _cancelled: false
    // After every freeze capture (also one whose grab failed half way).
    function _unfreeze() {
        if (!root.freezeRegion || !root._region) return
        root.frozen = false
        Quickshell.execDetached(["sh", "-c", 'rm -f -- "$1"/.freeze-*.png', "sh", root.dir])
    }
    Variants {
        model: root.frozen ? Quickshell.screens : []
        PanelWindow {
            required property var modelData
            screen: modelData
            color: "black"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:freeze"
            mask: Region { item: null } // slurp takes the pointer
            Image {
                anchors.fill: parent
                source: `file://${root.dir}/.freeze-${modelData.name}.png`
                cache: false
                smooth: false
            }
        }
    }

    Process {
        id: regionPick
        // slurp reads predefined boxes from a non-terminal stdin: give it none,
        // or it waits on the pipe and never shows its selection overlay.
        // It prints the region on success and nothing when cancelled.
        command: ["sh", "-c", "exec slurp < /dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const g = text.trim()
                if (!/^-?\d+,-?\d+ \d+x\d+$/.test(g)) { root._finish(1); return }
                shot.exec({ command: ["bash", "-c", root._mk + 'grim -g "$G" "$OUT"'],
                    environment: ({ DIR: root.dir, OUT: root._out, G: g }) })
            }
        }
    }

    Process {
        id: shot
        onExited: code => {
            // niri writes the file when its UI is confirmed (the region) or a
            // moment later: wait for it rather than assume.
            if (CompositorService.isNiri && root._mode !== "all" && code === 0) {
                const p = root._out
                const act = root._region ? { Screenshot: { show_pointer: true, path: p } }
                    : root._mode === "window" ? { ScreenshotWindow: { id: null, write_to_disk: true, show_pointer: true, path: p } }
                    : { ScreenshotScreen: { write_to_disk: true, show_pointer: true, path: p } }
                niriShot.request = JSON.stringify({ Action: act })
                niriShotGuard.restart()
                niriShot.connected = true // sends on connect; the reply decides (niriShot)
            }
            else root._finish(code)
        }
    }
    // The niri action on its own connection, reading niri's reply: an Err
    // (or no answer) fails the capture at once instead of waiting for a
    // file that never comes.
    Socket {
        id: niriShot
        property string request: ""
        path: Quickshell.env("NIRI_SOCKET")
        parser: SplitParser {
            onRead: line => {
                niriShot.connected = false
                if (!niriShotGuard.running) return // already given up
                niriShotGuard.stop()
                let ok = false
                try { ok = JSON.parse(line)?.Ok !== undefined } catch (e) {}
                if (!ok) { console.warn("[Screenshot] niri refused the capture:", line); root._finish(1); return }
                waitFile.tries = 0; waitFile.start()
            }
        }
        onConnectedChanged: if (connected) { write(request + "\n"); flush() }
    }
    Timer { id: niriShotGuard; interval: 3000; onTriggered: { niriShot.connected = false; root._finish(1) } }

    Timer {
        id: waitFile
        property int tries: 0
        interval: 250; repeat: true
        // The region (niri's own UI) waits for you up to 2 min, the others 5 s;
        // cancel() stops waiting.
        onTriggered: { if (++tries > (root._region ? 480 : 20)) { stop(); root._finish(1) } else if (!exists.running) exists.running = true }
    }
    Process {
        id: exists
        command: ["test", "-s", root._out]
        onExited: code => { if (code === 0) { waitFile.stop(); root._finish(0) } }
    }

    function _finish(code) {
        root._unfreeze()
        if (code === 0 && root._mode === "ocr") { root._ocr(); return } // still busy until it's read
        root.busy = false
        const done = root._done
        root._done = null
        if (done) { done(code === 0 ? root._out : ""); return }
        if (code === 0) { root.lastFile = root._out; root.captured(root._out, root._mode) }
        else root.failed(root._mode, root._region ? "cancelled" : "capture failed")
    }

    // ── Text recognition ────────────────────────────────────────────────
    // Language codes as tesseract names them (eng, deu, chi_sim…), joined by +.
    readonly property string ocrLanguages: {
        const l = (Config.options?.screenshot?.ocrLanguages ?? ["eng"]).filter(x => /^[A-Za-z_]+$/.test(String(x)))
        return l.length ? l.join("+") : "eng"
    }
    function _ocr() {
        // A missing binary never makes Process exit: check in the shell first.
        ocrProc.exec({ command: ["bash", "-c", 'trap \'rm -f -- "$F"\' EXIT; trap \'kill "$p" 2>/dev/null; exit 143\' TERM; '
            + 'command -v tesseract >/dev/null || exit 127; tesseract "$F" - -l "$L" & p=$!; wait "$p"'],
            // One thread: on a busy machine its threads wait on each other for seconds.
            environment: ({ F: root._out, L: root.ocrLanguages, OMP_THREAD_LIMIT: "1" }) })
    }
    Process {
        id: ocrProc
        stdout: StdioCollector { id: ocrOut }
        stderr: StdioCollector { id: ocrErr }
        onExited: code => {
            root.busy = false
            if (root._cancelled) { root.failed("ocr", "cancelled"); return }
            const text = ocrOut.text.replace(/\f/g, "").trim()
            const langs = (ocrErr.text.match(/Failed loading language '[^']+'/g) ?? []).map(m => m.split("'")[1]) // (no matchAll in Qt's JS)
            if (code === 0 && text) {
                root.recognised(text, langs.length ? `Copied · no ${langs.join(", ")} data (tesseract-data-${langs.join(", tesseract-data-")})` : "")
                return
            }
            const lang = langs.join(", ")
            root.failed("ocr", code === 127 ? "tesseract isn't installed (the tesseract package, and a language such as tesseract-data-eng)"
                : lang ? `No ${lang} language data for tesseract (install tesseract-data-${langs.join(", tesseract-data-")})`
                : code === 0 ? "No text found in the region"
                : `tesseract failed: ${ocrErr.text.trim().split("\n").pop() || "exit " + code}`)
        }
    }

    // ── The editor (modules/screenshot/editor) ─────────────────────────
    // `edit(path)` (the card's Edit button, `screenshot edit <path|last>`)
    // opens a shot in the editor screenshot.editor names: builtin, satty or
    // swappy. The built-in editor is up while `session` is set: { file, dir,
    // draft, screen }: the image, the folder Save writes into (screenshot.saveDir
    // for a temp shot, else its own), whether it's a temp shot, and the screen
    // it opens on (the focused one when it was asked for; it stays there).
    property var session: null
    // The editor has changes nobody saved (another edit then waits).
    property bool unsaved: false
    property var editorView: null // the open editor (editorState)
    // What the editor was left with, for the next shot.
    property string tool: "arrow"
    property color ink: "#ff3b30"
    property int size: 1
    property bool fill: false

    function edit(path: string): string {
        let file = String(path ?? "").trim()
        if (file.startsWith("~/")) file = Quickshell.env("HOME") + file.slice(1)
        if (root.session && root.unsaved) return "the editor has unsaved changes"
        if (file === "last") {
            if (root.lastFile) { root._edit(root.lastFile); return "ok" }
            // The newest temp shot (a shell started after the capture).
            root._job(["sh", "-c", 'ls -t -- "$1"/Screenshot_*.png 2>/dev/null | head -n 1', "sh", root.dir], (code, out) => {
                if (out.trim()) root._edit(out.trim())
                else Quickshell.execDetached(["notify-send", "-a", "AnoShell", "Screenshot", "No screenshot to edit yet"])
            })
            return "ok"
        }
        if (!file.startsWith("/")) return "give the image's full path, or last"
        root._edit(file)
        return "ok"
    }
    function _edit(file) {
        const kind = Config.options?.screenshot?.editor ?? "builtin"
        if (kind === "satty" || kind === "swappy") {
            // Not installed: the built-in editor instead.
            root._job({ command: ["sh", "-c", 'command -v "$E" >/dev/null || exit 127; if [ "$E" = satty ]; then setsid -f satty --filename "$F"; else setsid -f swappy -f "$F"; fi >/dev/null 2>&1'],
                environment: ({ E: kind, F: file }) }, code => { if (code === 127) root._builtin(file) })
            return
        }
        root._builtin(file)
    }
    function _builtin(file) {
        const screen = CompositorService.focusedMonitorName
        if (!file.startsWith(root.dir + "/")) { root.session = { file: file, dir: root.dirOf(file), draft: false, screen: screen }; return }
        // A temp shot goes into the screenshots folder, as the card's Save.
        root._job({ command: ["bash", "-c", 'P=$(xdg-user-dir PICTURES 2>/dev/null); [ -z "$P" ] || [ "$P" = "$HOME" ] && P="$HOME/Pictures"; D="${SAVE:-$P/Screenshots}"; printf "%s" "${D/#\\~/$HOME}"'],
            environment: ({ SAVE: Config.options?.screenshot?.saveDir ?? "" }) }, (code, out) => {
            root.session = { file: file, dir: out.trim() || Quickshell.env("HOME") + "/Pictures/Screenshots", draft: true, screen: screen }
        })
    }
    function closeEditor(): void { root.session = null; root.unsaved = false }

    // Files, for the editor. Paths go in as arguments, never into the script.
    // removeAfter: a render made only for the clipboard (wl-copy has read it).
    // The type from the extension (renders are PNG).
    function copyFile(file: string, removeAfter: bool): void {
        const ext = root.extOf(file).toLowerCase()
        const type = ext === ".jpg" || ext === ".jpeg" ? "image/jpeg" : ext === ".webp" ? "image/webp" : ext === ".bmp" ? "image/bmp" : "image/png"
        Quickshell.execDetached({ command: ["bash", "-c", 'wl-copy -t "$T" < "$F"; [ "$RM" != 1 ] || rm -f -- "$F"'], environment: ({ F: file, T: type, RM: removeAfter ? "1" : "" }) })
    }
    function fileExists(path: string, done): void { root._job(["test", "-e", path], code => done(code === 0)) }
    function makeDir(path: string, done): void { root._job(["mkdir", "-p", "--", path], code => done(code === 0)) }
    function removeFile(path: string): void { root._job(["rm", "-f", "--", path], null) }
    // `from` onto `to`, in one rename (`to` is replaced whole or not at all).
    function replaceWith(from: string, to: string, done): void { root._job(["mv", "-f", "--", from, to], code => done(code === 0)) }
    // Renamed to dir/stem+ext unless that's taken (3).
    function moveTo(from: string, dir: string, stem: string, ext: string, done): void {
        root._job(["sh", "-c", 'to=$2/$3$4; [ -e "$to" ] && exit 3; mkdir -p -- "$2" && mv -n -- "$1" "$to" && printf %s "$to"', "sh", from, dir, stem, ext], done)
    }
    // To the trash (gio, else trash-cli); 4 when neither could (the editor then
    // asks before deleting for good). A temp shot is just deleted.
    function trash(path: string, done): void {
        root._job(path.startsWith(root.dir + "/") ? ["rm", "-f", "--", path]
            : ["sh", "-c", 'command -v gio >/dev/null && gio trash -- "$1" 2>/dev/null && exit 0; command -v trash-put >/dev/null && trash-put -- "$1" && exit 0; exit 4', "sh", path], done)
    }

    function dirOf(path: string): string { const i = path.lastIndexOf("/"); return i > 0 ? path.slice(0, i) : "/" }
    function nameOf(path: string): string { return path.slice(path.lastIndexOf("/") + 1) }
    function extOf(path: string): string { const n = root.nameOf(path); const i = n.lastIndexOf("."); return i > 0 ? n.slice(i) : "" }
    function stemOf(path: string): string { const n = root.nameOf(path); return n.slice(0, n.length - root.extOf(path).length) }
    // A typed name as a file name without its extension: trimmed, slashes made
    // dashes, the extension dropped if typed too, no leading dots. "" when empty.
    function cleanStem(text: string, ext: string): string {
        let s = String(text ?? "").replace(/[\/\x00-\x1f]/g, "-").trim()
        if (ext && s.toLowerCase().endsWith(ext.toLowerCase())) s = s.slice(0, s.length - ext.length).trim()
        return s.replace(/^\.+/, "").trim()
    }
    function pretty(path: string): string {
        const home = Quickshell.env("HOME")
        return path === home ? "~" : path.startsWith(home + "/") ? "~" + path.slice(home.length) : path
    }

    // A command run to its end; `done` gets its exit code and output.
    function _job(command, done) {
        const job = jobComp.createObject(root, { done: done })
        job.exec(Array.isArray(command) ? { command: command } : command)
    }
    Component {
        id: jobComp
        Process {
            id: job
            property var done: null
            stdout: StdioCollector { id: jobOut }
            onExited: code => {
                const d = job.done, text = jobOut.text
                job.destroy()
                if (d) d(code, text)
            }
        }
    }

    // The window and everything in it exist only while a shot is open.
    LazyLoader {
        active: root.session !== null
        component: Loader { source: Qt.resolvedUrl("../modules/screenshot/editor/Editor.qml") }
    }

    // Temp shots older than a day go (saved ones were moved out already).
    Component.onCompleted: Quickshell.execDetached(["find", root.dir, "-maxdepth", "1", "-name", "Screenshot_*.png", "-mmin", "+1440", "-delete"])

    // Keybinds (bundled hyprland.lua: Super+Shift+S region, Super+Shift+X text).
    Loader {
        active: CompositorService.compositor === "hyprland"
        sourceComponent: Item {
            GlobalShortcut { name: "regionScreenshot"; description: "Screenshot a region"; onPressed: root.capture("region", 0) }
            GlobalShortcut { name: "regionOcr"; description: "Copy the text in a region (OCR)"; onPressed: root.capture("ocr", 0) }
        }
    }

    IpcHandler {
        target: "screenshot"
        function region(): void { root.capture("region", 0) }
        function window(): void { root.capture("window", 0) }
        function screen(): void { root.capture("screen", 0) }
        function ocr(): void { root.capture("ocr", 0) }
        function delayed(mode: string, seconds: int): void { root.capture(mode, seconds) }
        function cancel(): void { root.cancel() }
        function last(): string { return root.lastFile }
        // An image in the editor (screenshot.editor); `last` the newest shot.
        function edit(path: string): string { return root.edit(path) }
        // The open editor, for tests: tool, marks, crop, buttons on screen.
        function editorState(): string { return JSON.stringify(root.editorView ? root.editorView.state() : { open: false }) }
    }
}

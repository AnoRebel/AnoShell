pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.modules.sidebars

/**
 * Search what's in a picture (modules/screenshot/SearchCard.qml, Super+Shift+G):
 * a part of the screen, a file, a copied or dropped image, or a link to one.
 * Its text is read here with tesseract; it is only sent anywhere when you press
 * Search or Ask the AI. A link to an image is downloaded from where it points.
 */
Singleton {
    id: root
    property bool open: false
    property string image: ""         // the picture being read (a file)
    property string note: ""
    property bool choosing: false     // the file dialog is up
    property string text: ""          // what's in the field (set by the card)
    // Opened by a script, not by you: the card takes no keys until you move the
    // pointer over it, so nothing you are typing elsewhere lands (or is searched) here.
    property bool passive: false
    readonly property bool busy: fetch.running || read.running
    property string _temp: ""         // ours to delete

    signal gotText(string text)       // read, dropped or pasted: into the field
    // The separate pieces of text found (paragraphs), when there are several.
    property var blocks: []
    readonly property string allText: root.blocks.join("\n")

    function toggle() { if (root.open) root.close(); else root.show() }
    function show() { root.passive = false; root.note = ""; root.open = true }
    function close() {
        root.open = false
        root.passive = false
        fetch.running = false; read.running = false; picker.running = false
        root._drop()
    }
    function _drop() {
        root.blocks = []
        if (root._temp) Quickshell.execDetached(["rm", "-f", "--", root._temp])
        root._temp = root.image = ""
    }

    // From a script. Refused while you are using the card.
    function _byScript() {
        if (root.busy || root.choosing || (root.open && !root.passive && root.text.trim() !== "")) return false
        if (!root.open) { root.note = ""; root.passive = true; root.open = true }
        return true
    }
    function takeScripted(what) {
        if (!root._byScript()) return "the picture search card is in use"
        root.take(what)
        return "ok"
    }
    // `anos lookup`: its private file, .img or .txt. Shown only: a link in the text
    // is neither fetched nor opened.
    function piped(path) {
        const p = String(path)
        if (!p.startsWith(Screenshot.dir + "/") || !/^search-\d+\.(img|txt)$/.test(p.slice(Screenshot.dir.length + 1))) return "not a file from anos lookup"
        if (!root._byScript()) return "the picture search card is in use"
        if (p.endsWith(".img")) root._readImage(p, true)
        else { root._drop(); pipedText.exec(["sh", "-c", 'head -c 65536 -- "$1"; rm -f -- "$1"', "sh", p]) }
        return "ok"
    }
    Process {
        id: pipedText
        stdout: StdioCollector { onStreamFinished: if (root.open && text.trim()) root.gotText(text.trim()) }
    }

    // region | window | screen | all | file | paste
    function from(source) {
        switch (source) {
        case "region": case "window": case "screen": case "all":
            root.open = true; root.note = ""
            Screenshot.captureFor(source, path => {
                if (!path) { root.note = source === "window" ? "Nothing captured: no focused window, or this compositor can't capture one" : "Nothing captured"; return }
                if (!root.open) Quickshell.execDetached(["rm", "-f", "--", path]); else root._readImage(path, true)
            })
            return true
        case "file": root.open = true; if (!picker.running) { root.choosing = true; picker.running = true } return true
        case "paste": root.open = true; root._fetch(["clipboard", Screenshot.dir]); return true
        }
        return false
    }

    // Something dropped or pasted: a file, a link (picture: known to be one) or text.
    function take(s, picture) {
        const t = String(s ?? "").trim()
        if (/^file:\/\//i.test(t)) { let p = t.replace(/^file:\/\/(localhost)?/i, ""); try { p = decodeURIComponent(p) } catch (e) {} root._readImage(p, false) }
        else if ((picture && /^https?:\/\/\S+$/i.test(t)) || /^https?:\/\/\S+\.(png|jpe?g|webp|gif|bmp|tiff?)([?#]\S*)?$/i.test(t)) { root._drop(); root._url = t; root._fetch(["link", Screenshot.dir, t]) }
        else if (t) { root._drop(); root.gotText(t) }
    }
    property string _url: ""
    function _fetch(args) {
        if (root.busy) return
        root.note = args[0] === "link" ? "Getting the image…" : ""
        fetch.kind = args[0]
        fetch.exec(["bash", `${Directories.scriptPath}/read-image.sh`].concat(args))
    }
    Process {
        id: fetch
        property string kind: ""
        stdout: StdioCollector { id: fetched }
        onExited: code => {
            const r = fetched.text
            if (!root.open) { if (r.startsWith(Screenshot.dir + "/search-")) Quickshell.execDetached(["rm", "-f", "--", r]); return }
            root.note = ""
            if (r.startsWith(Screenshot.dir + "/search-")) root._readImage(r, true)
            else if (fetch.kind === "link") { root.note = "That link isn't an image that can be read"; root.gotText(root._url) }
            else if (code !== 0) root.note = "Nothing to paste"
            else if (r === "text") root.gotText(Quickshell.clipboardText)
            else root.take(r)
        }
    }

    function _readImage(path, temp) {
        if (read.running) read.running = false
        root._drop()
        root.image = path
        if (temp) root._temp = path
        root.note = "Reading…"
        read.exec(["bash", `${Directories.scriptPath}/read-image.sh`, "text", path, Screenshot.ocrLanguages])
    }
    Process {
        id: read
        stdout: StdioCollector { id: readOut }
        stderr: StdioCollector { id: readErr }
        onExited: code => {
            if (!root.open) return
            const found = root.paragraphs(readOut.text)
            root.blocks = found.length > 1 ? found : []
            const text = found.join("\n")
            const langs = (readErr.text.match(/Failed loading language '[^']+'/g) ?? []).map(m => m.split("'")[1])
            root.note = code === 127 ? "tesseract isn't installed"
                : code === 3 ? "That isn't an image that can be read"
                : langs.length ? `No ${langs.join(", ")} data for tesseract (tesseract-data-${langs.join(", tesseract-data-")})`
                : code !== 0 ? "Couldn't read the image"
                : text ? "" : "No text found in this image"
            if (text) root.gotText(text)
        }
    }
    // Lines joined (and words split by a hyphen at a line's end), for a search box.
    function oneLine(t) { return String(t).replace(/\f/g, "").replace(/(\w)-\n(?=[a-z])/g, "$1").replace(/\s+/g, " ").trim() }

    // Specks read as a letter or two are left out.
    function paragraphs(t) { return String(t).replace(/\f/g, "").replace(/(\w)-\s*\n\s*(?=[a-z])/g, "$1").split(/\n\s*\n/).map(root.oneLine).filter(p => /[^\W_]{2}/.test(p) || /[^\x00-\x7f]/.test(p)) }

    // What the AI can be asked; the words go into its message field with the text.
    // (anod is running and the AI panel is in a sidebar, not on the shelf).
    readonly property bool ai: Ai.available && Arrange.whereIs("ai").side !== "shelf"
    readonly property var aiActions: [
        { label: "Ask…", icon: "auto_awesome", words: "" },
        { label: "Explain", icon: "lightbulb", words: "Explain this:" },
        { label: "Translate", icon: "translate", words: `Translate this into ${Qt.locale(Config.options?.language?.translator?.targetLanguage ?? "en").nativeLanguageName || "English"}:` },
        { label: "Summarise", icon: "short_text", words: "Summarise this:" }
    ]
    function askAi(words, text) {
        const t = String(text).trim()
        if (!t) return
        Ai.draftText(words ? `${words}\n\n${t}` : t)
        root.close()
    }
    function copy(text) { Quickshell.clipboardText = text; root.note = "Copied" }

    Process {
        id: picker
        command: ["zenity", "--file-selection", "--title=Search an image", "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.gif *.bmp *.tif *.tiff"]
        stdout: StdioCollector { id: picked }
        onRunningChanged: if (!running) root.choosing = false
        onExited: code => { const p = picked.text.trim(); if (code === 0 && p && root.open) root._readImage(p, false) }
    }

    // The web address the text is, if it is one.
    function linkIn(text) {
        const t = String(text).trim()
        return /^https?:\/\/\S+$/i.test(t) ? t : /^www\.[\w-]+(\.[\w-]+)+(\/\S*)?$/i.test(t) ? "https://" + t : ""
    }
    function search(text) {
        const q = String(text).trim().replace(/\s+/g, " ").slice(0, 500), link = root.linkIn(q)
        if (!q) return
        if (link) Qt.openUrlExternally(link)
        else if (!Scratchpad.webSearch(`${Config.options?.screenshot?.searchEngine ?? "ddg"} ${q}`)) { root.note = "No search engine"; return }
        root.close()
    }
}

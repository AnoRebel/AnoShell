pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services.ai
import Quickshell
import Quickshell.Io
import QtQuick

/**
 * AI chat: a thin client of anod's `ai` engine (anod/internal/ai, IPC `ai.*`,
 * broadcast event `ai_event`). anod owns the chats, their history, keys and
 * engines; this keeps the open tabs (config `ai.tabs`, ids only), the open
 * chats' messages as live objects, and the sidebar's own bits (notes, the
 * close-while-working question, the conversations list).
 *
 * Nothing runs while idle: no polling, no timers. Tabs are opened (ai.open)
 * the first time an AI panel is shown, or at once for a chat that is still
 * working or waiting. ai.attach (connection-scoped in anod: it holds until
 * the connection closes) is sent once per connection when a panel is shown or
 * a tab is busy, and again with {shown} when panels are shown or hidden (no
 * panel shown: anod stops agent processes that aren't working).
 */
Singleton {
    id: root

    readonly property bool available: Anod.available
    property var chats: []              // ai.chats: ChatMeta, newest first
    property var tabs: []               // open chat ids, in tab order (config ai.tabs)
    property string current: ""
    property var open: ({})             // id → AiChatData
    property int openVersion: 0         // bumped when `open` gains or loses a chat
    readonly property var currentChat: { root.openVersion; return root.open[root.current] ?? null }
    readonly property bool anyBusy: { root.openVersion; return root.tabs.some(id => root.open[id]?.busy ?? false) }
    readonly property bool shown: root._views.some(v => v.shownNow) // an AI panel is on screen
    readonly property bool showStats: Config.options?.ai?.showStats ?? false
    property bool creating: false       // an ai.new is in flight
    property string notice: ""          // a problem with no chat to show it in ("" = none)
    property string closeAsk: ""        // a chat whose tab close, /clear or /cd waits for a yes
    property string askKind: "close"    // what closeAsk will do: close | clear | move
    property string askFolder: ""       // move: where to
    property bool sessionsOpen: false
    property var models: []             // ai.models for modelsEngine: "<provider>/<model>"
    property string modelsEngine: ""    // the engine `models` lists (http, or pi for a pi chat)
    // The open chat's engine; with no chat open, the default engine a new chat gets (Settings → AI).
    readonly property string pickerEngine: {
        const e = root.currentChat ? root.currentChat.meta?.engine : (Config.options?.ai?.defaultEngine ?? "http")
        return ["pi", "acp"].indexOf(e) >= 0 ? e : "http"
    }
    property var agents: []             // ai.models for acp: the agents' ids (ai.harnesses + presets on PATH)
    property bool modelsLoading: false
    property string modelsError: ""

    property Component chatComponent: AiChatData {}
    property Component messageComponent: AiMessageData {}
    property int _localSeq: 0
    property bool _attached: false
    property bool _indexed: false       // ai.chats fetched this connection

    // anod's provider presets (http.ProviderPresets), for /key's check.
    readonly property var presetIds: ["openai", "anthropic", "gemini", "openrouter", "groq", "mistral", "deepseek", "xai", "opencode-go", "opencode-go-anthropic", "ollama", "lmstudio"]
    readonly property var commands: [
        { name: "model", description: "Model for this chat (no name: list)" },
        { name: "key", description: "Save a provider's key: /key <provider> <key>" },
        { name: "clear", description: "Start this tab over as a new chat" },
        { name: "temp", description: "Temperature (0–2)" },
        { name: "prompt", description: "System prompt (no text: show it)" },
        { name: "save", description: "Name this chat (find it in Conversations)" },
        { name: "load", description: "Open a chat by name" },
        { name: "engine", description: "New chat with an engine: http, pi, acp" },
        { name: "mode", description: "New chat in a mode: chat, work" },
        { name: "cd", description: "Work chats: move to a folder" }
    ]

    // ── Connection, restore, attach ─────────────────────────────────────────
    readonly property bool _ready: root.available && Config.ready
    on_ReadyChanged: {
        if (!root._ready) {
            // anod went away: what we hold may be stale (a restart marks busy chats
            // interrupted), so the tabs load again from anod when it is back.
            root._attached = false; root._indexed = false
            root.scratchChat = null
            const old = Object.values(root.open)
            root.open = ({}); root.openVersion++
            for (const c of old) c.destroy()
            return
        }
        root.tabs = (Config.options?.ai?.tabs ?? []).filter(id => typeof id === "string" && id)
        if (root.tabs.indexOf(root.current) < 0) root.current = root.tabs[0] ?? ""
        root.refreshChats()
    }
    readonly property bool _wantAttach: root._ready && (root.shown || root.anyBusy)
    on_WantAttachChanged: root._attach()
    onShownChanged: {
        if (root.shown) root._restore()
        // anod keeps a pi process between turns only while a panel is shown.
        if (root._attached) Anod.call("ai.attach", { shown: root.shown }, (r, e) => {})
    }
    function _attach() {
        if (!root._wantAttach || root._attached) return
        root._attached = true
        Anod.call("ai.attach", { shown: root.shown }, (r, e) => { if (e) root._attached = false })
    }
    // Opens every tab (once per connection). Without a panel shown, only busy ones.
    function _restore() {
        if (!root._ready || !root._indexed) return
        const all = root.shown
        for (const id of root.tabs) {
            const meta = root.chats.find(m => m.id === id)
            if (!meta) { root._dropTab(id); continue }        // gone from anod's index
            if (all || meta.state === "working" || meta.state === "waiting") root._load(id, meta)
        }
    }

    function refreshChats(cb) {
        Anod.call("ai.chats", {}, (r, e) => {
            if (e) return
            root.chats = r ?? []
            const first = !root._indexed
            root._indexed = true
            if (first || root.shown) root._restore()
            if (cb) cb()
        })
    }

    // ── Chats and tabs ───────────────────────────────────────────────────────
    function _chat(meta) {
        let c = root.open[meta.id]
        if (c) return c
        c = root.chatComponent.createObject(root, { meta: meta })
        const o = Object.assign({}, root.open); o[meta.id] = c
        root.open = o; root.openVersion++
        return c
    }
    // _load(id, meta): the tab's chat with its history (ai.open), once.
    function _load(id, meta) {
        const c = root._chat(meta ?? root.open[id]?.meta ?? { id: id, title: "…", state: "idle" })
        if (c.loaded || c._loading) return c
        c._loading = true
        Anod.call("ai.open", { id: id }, (r, e) => {
            c._loading = false
            if (!root.open[id]) return
            if (e) { c.loadError = e.message ?? "couldn't open this chat"; return }
            c.meta = root._metaOf(r)
            c.loaded = true
            c.loadError = ""
            for (const m of r.messages ?? []) root._upsert(c, m)
            if (c._note) { root._local(c, c._note, "note"); c._note = "" }
            c.approvals = r.approvals ?? []
            for (const a of c.approvals) root._notifyApproval(id, a)   // a card waiting since before this shell
            c.stats = r.stats ?? null
            root._noteChat(c.meta)
            // Events that came while ai.open was on its way: anod numbers each chat's
            // events (seq); the snapshot holds every one up to r.seq, so only later ones apply.
            c.seq = r.seq ?? 0
            const q = c._queue
            c._queue = []
            for (const ev of q) root._onEvent(ev)
        })
        return c
    }
    function _metaOf(r) {
        return { id: r.id, title: r.title, engine: r.engine, mode: r.mode, model: r.model, folder: r.folder,
            protection: r.protection ?? "", updated: r.updated, state: r.state }
    }
    function _noteChat(meta) {   // keep the index row in step
        const i = root.chats.findIndex(m => m.id === meta.id)
        const list = root.chats.slice()
        if (i < 0) list.unshift(meta); else list[i] = Object.assign({}, list[i], meta)
        root.chats = list
    }
    function _saveTabs() { Config.setNestedValue("ai.tabs", root.tabs.slice()) }
    function _addTab(id, after) {
        if (root.tabs.indexOf(id) < 0) {
            const t = root.tabs.slice()
            const at = after ? t.indexOf(after) : -1
            if (at < 0) t.push(id); else t.splice(at + 1, 0, id)
            root.tabs = t
            root._saveTabs()
        }
        root.current = id
    }
    function _dropTab(id) {
        const i = root.tabs.indexOf(id)
        if (i < 0) return
        root.tabs = root.tabs.filter(t => t !== id)
        if (root.current === id) root.current = root.tabs[Math.min(i, root.tabs.length - 1)] ?? ""
        const c = root.open[id]
        if (c) {
            const o = Object.assign({}, root.open); delete o[id]
            root.open = o; root.openVersion++
            c.destroy()
        }
        root._saveTabs()
    }

    function select(id) { if (root.tabs.indexOf(id) >= 0) { root.current = id; root._load(id) } }
    // openChat(id): a chat from the index in a tab (switches to it if already open).
    function openChat(id) {
        const meta = root.chats.find(m => m.id === id)
        root._load(id, meta)
        root._addTab(id, root.current)
        root.sessionsOpen = false
    }
    // newChat({engine, mode, model, folder}, cb(chat)): a new chat in a new tab.
    function newChat(opts, cb, replace) {
        if (!root.available) { root.notice = "anod isn't running"; return }
        root.creating = true
        Anod.call("ai.new", opts ?? {}, (r, e) => {
            root.creating = false
            if (e) { root._say(e.message ?? "couldn't start a chat"); return }
            const meta = root._metaOf(r)
            const c = root._chat(meta)
            c.loaded = true
            root._noteChat(meta)
            if (replace && root.tabs.indexOf(replace) >= 0) {
                const t = root.tabs.slice(); t[t.indexOf(replace)] = meta.id
                root.tabs = t; root.current = meta.id
                root._saveTabs()
                root._closeChat(replace)
            } else root._addTab(meta.id, root.current)
            if (r.modelNote) root._local(c, r.modelNote, "note")
            if (cb) cb(c)
        }, 60000)
    }
    function _closeChat(id) {
        const c = root.open[id]
        Anod.call("ai.close", { id: id })
        if (c) { const o = Object.assign({}, root.open); delete o[id]; root.open = o; root.openVersion++; c.destroy() }
    }
    // _clear(c): a new chat with the same engine, mode and model in c's place.
    function _clear(c) {
        const m = c?.meta
        root.newChat(m ? { engine: m.engine, mode: m.mode, model: m.model, protection: m.protection, folder: m.mode === "work" ? m.folder : undefined } : {}, null, c?.cid)
    }
    // answerAsk(yes): the answer to closeAsk.
    function answerAsk(yes) {
        const id = root.closeAsk, kind = root.askKind, folder = root.askFolder
        root.closeAsk = ""; root.askKind = "close"; root.askFolder = ""
        if (!yes || !id) return
        if (kind === "clear") root._clear(root.open[id])
        else if (kind === "move") root.move(folder, id)
        else root.closeTab(id, true)
    }
    // closeTab(id): asks first when a turn is running (closeAsk); force skips that.
    function closeTab(id, force) {
        const c = root.open[id]
        if (!force && c?.busy) { root.closeAsk = id; root.askKind = "close"; return }
        if (root.closeAsk === id) root.closeAsk = ""
        Anod.call("ai.close", { id: id })
        root._dropTab(id)
    }
    function moveTab(from, to) {
        if (from === to || from < 0 || to < 0 || from >= root.tabs.length || to >= root.tabs.length) return
        const t = root.tabs.slice(); const [id] = t.splice(from, 1); t.splice(to, 0, id)
        root.tabs = t
        root._saveTabs()
    }
    function rename(id, title) {
        title = String(title ?? "").trim()
        if (!title) return
        Anod.call("ai.rename", { id: id, title: title }, (r, e) => {
            if (e) { root._say(e.message, id); return }
            const c = root.open[id]
            if (c) c.meta = Object.assign({}, c.meta, { title: title })
            root._noteChat(Object.assign({}, c?.meta ?? root.chats.find(m => m.id === id) ?? { id: id }, { title: title }))
        })
    }

    // ask(text): the Scratchpad's "??" question, in a chat of its own (not a tab; listed in
    // Conversations as "Scratchpad"). Its reply is scratchAnswer; the return value says what happened.
    property var scratchChat: null
    readonly property var scratchAnswer: {
        const c = root.scratchChat
        if (!c || !c.count) return null
        for (let i = c.rows.count - 1; i >= 0; i--) {
            const m = c.byId[c.rows.get(i).mid]
            if (m?.role === "assistant") return m
            if (m?.role === "user") return null   // asked, no reply yet
        }
        return null
    }
    property bool _scratchStarting: false
    function ask(text) {
        if (!root.available) return "anod isn't running"
        if (root._scratchStarting || root.scratchChat?.busy) return "The AI is still answering"
        if (root.scratchChat) { root._sendTo(root.scratchChat, text); return "Asking…" }
        root._scratchStarting = true
        Anod.call("ai.new", { mode: "chat" }, (r, e) => {   // never work mode, whatever ai.defaultMode says
            root._scratchStarting = false
            if (e) { root.notice = e.message ?? "couldn't start a chat"; return }
            const c = root._chat(root._metaOf(r))
            c.loaded = true
            root.scratchChat = c
            root._noteChat(c.meta)
            root.rename(c.cid, "Scratchpad")
            if (r.modelNote) root._local(c, r.modelNote, "note")
            root._sendTo(c, text)
        }, 60000)
        return "Asking…"
    }

    // send(text): to the current chat (a new one when there is none).
    function send(text) {
        if (!String(text ?? "").trim()) return
        const c = root.currentChat
        if (!c && root.creating) { root.notice = "Starting a chat… send it again in a moment."; return }
        if (!c) { root.newChat({}, nc => root._sendTo(nc, text)); return }
        root._sendTo(c, text)
    }
    function _sendTo(c, text) {
        const id = c.cid
        if (c.busy) { root._local(c, "Wait for the reply (or Stop it) before sending again.", "note"); return }
        const firstUser = !Object.values(c.byId).some(m => m.role === "user")
        Anod.call("ai.send", { id: id, text: text }, (r, e) => {
            if (e) { root._say(e.message, id); return }
            // A chat is named after its first message until you name it.
            if (firstUser && c.meta.title === "New chat") root.rename(id, root._titleFrom(text))
        })
    }
    function _titleFrom(text) {
        const t = String(text).replace(/\s+/g, " ").trim()
        return t.length > 40 ? t.slice(0, 39) + "…" : t
    }
    function stop(id) { Anod.call("ai.stop", { id: id ?? root.current }) }
    function fork(mid, id) {
        const src = id ?? root.current
        Anod.call("ai.fork", { id: src, msgId: mid }, (r, e) => {
            if (e) { root._say(e.message, src); return }
            const meta = root._metaOf(r)
            root._noteChat(meta)
            const c = root._load(meta.id, meta)
            root._addTab(meta.id, src)
            if (meta.engine === "acp" && c) c._note = "Your agent starts a new session for this fork; AnoShell hands it the conversation up to here as text."
        })
    }
    // ── Approval notifications (sidebar closed) ──────────────────────────────
    // A card that comes while no AI panel is shown also pops a notification; its
    // Open action shows the sidebar on that chat (showChat: SidebarLeft opens the
    // sidebar holding the AI panel). Once per card; closed (gdbus) once the card
    // is answered or withdrawn.
    signal showChat(string id)
    // Text for the message field, not sent: the AI panel opens with it.
    property string draft: ""
    function draftText(t) { root.draft = String(t ?? ""); root.showChat("") }
    // Enter / Ctrl+Enter on a card count only from this time on (ms): a card
    // that just appeared (or just came into view) can't be allowed by a key
    // pressed for something else. Esc always works.
    property real cardArmedAt: 0
    property int cardKeysIgnored: 0   // (state: the rig checks an early Enter was seen and ignored)
    function cardKeyOk(event) {
        const ok = !event.isAutoRepeat && Date.now() >= root.cardArmedAt
        if (!ok) root.cardKeysIgnored++
        return ok
    }
    property var _notified: ({})   // approval id → its notify-send Process (null once gone)
    function showCard(id) {
        if (root.tabs.indexOf(id) < 0) root.openChat(id); else root.select(id)
        root.showChat(id)
    }
    function _notifyApproval(chatId, a) {
        if (root.shown || !a?.id || root._notified[a.id]) return
        root._notified[a.id] = true
        const meta = root.open[chatId]?.meta ?? root.chats.find(m => m.id === chatId)
        const who = ({ pi: "pi", acp: "Your agent" })[meta?.engine] ?? "The AI"
        const d = a.detail ?? {}
        const what = ({ command: "run a command", read: "read a file", write: "write a file", edit: "change a file" })[d.kind]
            ?? (d.tool ? `use ${d.tool}` : "do something")
        root._notified[a.id] = approvalNote.createObject(root, { chatId: chatId, approvalId: a.id, title: `${who} wants to ${what}`,
            body: "Open it to see what and answer." })   // never the command or path: notifications are kept in history
    }
    // _unnotify(ids): cards no longer pending; their notifications go.
    function _unnotify(ids) {
        for (const id of ids) {
            const p = root._notified[id]
            if (!p) continue
            root._notified[id] = null
            if (p.nid) Quickshell.execDetached(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path",
                "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications.CloseNotification", p.nid])
        }
    }
    Component {
        id: approvalNote
        Process {
            id: proc
            property string chatId
            property string approvalId
            property string title
            property string body
            property string nid: ""   // the server's notification id (-p prints it first)
            // notify-send --wait then prints the action taken; "default" is a click on the notification.
            command: ["timeout", "1800", "notify-send", "-a", "AnoShell", "-i", "dialog-question", "-p", "--wait", "-A", "default=Open", "--", proc.title, proc.body]
            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (!proc.nid && /^\d+$/.test(line.trim())) proc.nid = line.trim()
                    else if (line.trim() === "default") root.showCard(proc.chatId)
                }
            }
            onExited: { if (root._notified[proc.approvalId] === proc) root._notified[proc.approvalId] = null; proc.destroy() }
        }
    }

    function approve(approvalId, answer, id) {
        const cid = id ?? root.current
        Anod.call("ai.approve", { id: cid, approvalId: approvalId, answer: answer }, (r, e) => { if (e) root._say(e.message, cid) })
    }
    function setModel(model, id) {
        const cid = id ?? root.current
        Anod.call("ai.setModel", { id: cid, model: model }, (r, e) => {
            if (e) { root._say(e.message, cid); return }
            const c = root.open[cid]
            if (c) c.meta = root._metaOf(r)
            root._noteChat(root._metaOf(r))
        })
    }
    function move(folder, id) {
        const cid = id ?? root.current
        Anod.call("ai.move", { id: cid, folder: folder }, (r, e) => {
            if (e) { root._say(e.message, cid); return }
            const c = root.open[cid]
            if (c) { c.meta = Object.assign({}, c.meta, { folder: folder }); root._local(c, `Folder: ${folder}`, "note") }
        })
    }
    function loadModels(refresh) {
        const engine = root.pickerEngine
        if (engine !== root.modelsEngine) { root.models = []; root.modelsEngine = engine }
        root.modelsLoading = true
        Anod.call("ai.models", { engine: engine, refresh: !!refresh }, (r, e) => {
            if (engine !== root.modelsEngine) return   // the tab changed engine meanwhile
            root.modelsLoading = false
            root.modelsError = e ? (e.message ?? "couldn't list models") : ""
            if (!e) root.models = r ?? []
        }, 60000)
    }
    // loadAgents(): the ACP agents for the new-chat menu.
    function loadAgents() {
        if (!root.available) return
        Anod.call("ai.models", { engine: "acp" }, (r, e) => { if (!e) root.agents = r ?? [] })
    }
    function toggleStats() { Config.setNestedValue("ai.showStats", !root.showStats) }

    // ── Events ───────────────────────────────────────────────────────────────
    Connections {
        target: Anod
        function onEvent(name, data) { if (name === "ai_event") root._onEvent(data) }
    }
    function _onEvent(ev) {
        const c = root.open[ev.chat]
        if (ev.kind === "state") {
            const row = root.chats.find(m => m.id === ev.chat)
            if (row) root._noteChat(Object.assign({}, row, { state: ev.data }))
            if (c) c.meta = Object.assign({}, c.meta, { state: ev.data })
            // A tab working from another shell (or after a reload) opens so its reply shows.
            if ((!c || !c.loaded) && (ev.data === "working" || ev.data === "waiting") && root.tabs.indexOf(ev.chat) >= 0) root._load(ev.chat)
        }
        if (ev.kind === "meta" && ev.data?.id) {
            root._noteChat(root._metaOf(ev.data))
            if (c) c.meta = root._metaOf(ev.data)
            return
        }
        if (c?._loading) { c._queue = c._queue.concat([ev]); return }
        if (!c || !c.loaded) return
        if ((ev.seq ?? 0) > 0 && ev.seq <= c.seq) return   // already in the ai.open snapshot
        const d = ev.data
        if (ev.kind !== "delta" && ev.kind !== "thinking") root._flush()   // keep the order
        switch (ev.kind) {
        case "delta":
        case "thinking": {
            // Coalesced: a fast stream sends hundreds of deltas a second; the text is set
            // at most every 50 ms (the timer runs only while deltas arrive).
            let m = c.byId[ev.msgId]
            if (!m) m = root._upsert(c, { id: ev.msgId, role: "assistant", state: "streaming", model: c.meta.model })
            const k = `${ev.chat}\n${ev.msgId}`
            const p = root._pend[k] ?? (root._pend[k] = { m: m, content: "", thinking: "" })
            p[ev.kind === "delta" ? "content" : "thinking"] += d ?? ""
            if (!flushTimer.running) flushTimer.start()
            return
        }
        case "message": root._upsert(c, Object.assign({}, d, { id: d?.id || ev.msgId })); break
        case "tool":
        case "plan": root._upsert(c, { id: ev.msgId || `t${++root._localSeq}`, role: "tool", kind: ev.kind, data: d }); break
        case "approval": c.approvals = c.approvals.filter(a => a.id !== d.id).concat([d]); root._notifyApproval(ev.chat, d); break
        case "approval_done": c.approvals = c.approvals.filter(a => a.id !== d?.id); root._unnotify([d?.id]); break
        case "error":
            if (ev.msgId && c.byId[ev.msgId]) { const m = c.byId[ev.msgId]; m.state = "error"; m.error = String(d ?? "") }
            else if (ev.msgId) root._upsert(c, { id: ev.msgId, role: "assistant", state: "error", error: String(d ?? ""), model: c.meta.model })
            else root._upsert(c, { id: `e${++root._localSeq}`, role: "interface", state: "error", content: String(d ?? "") })
            break
        case "stats": {
            c.stats = d
            const t = Object.assign({}, c.totals)
            for (const k of ["inTokens", "outTokens", "cachedTokens", "cost"])
                if (d?.[k] !== null && d?.[k] !== undefined) t[k] = (t[k] ?? 0) + d[k]
            t.turns = (t.turns ?? 0) + 1
            c.totals = t
            break
        }
        case "state":
            if (d !== "working" && d !== "waiting") {
                root._unnotify(c.approvals.map(a => a.id))
                c.approvals = []
                for (const id in c.byId) {
                    const m = c.byId[id]
                    if (m.state === "streaming") m.state = d === "stopped" ? "stopped" : ""
                }
            }
            break
        }
    }
    property var _pend: ({})   // "<chat>\n<msgId>" → { m, content, thinking } not yet shown
    function _flush() {
        const p = root._pend
        root._pend = {}
        for (const k in p) {
            try {
                if (p[k].content) p[k].m.content += p[k].content
                if (p[k].thinking) p[k].m.thinking += p[k].thinking
            } catch (e) {}   // its chat was closed meanwhile
        }
    }
    Timer { id: flushTimer; interval: 50; onTriggered: root._flush() }
    function _upsert(c, m) {
        let o = c.byId[m.id]
        const fields = { role: m.role ?? "assistant", content: m.content ?? "", thinking: m.thinking ?? "", model: m.model ?? "",
            state: m.state ?? "", error: m.error ?? "", kind: m.kind ?? "", data: m.data ?? null, time: m.time ?? 0, local: !!m.local }
        if (o) { for (const k in fields) if (k in m) o[k] = fields[k]; return o }
        o = root.messageComponent.createObject(c, Object.assign({ mid: m.id }, fields))
        c.byId[m.id] = o
        c.rows.append({ mid: m.id })
        c.count = c.rows.count
        return o
    }
    // A note in a chat (the sidebar's only; anod never sees it).
    function _local(c, text, kind) {
        return root._upsert(c, { id: `local${++root._localSeq}`, role: "interface", content: text, kind: kind ?? "", local: true })
    }
    // _say(text, chatId?): in that chat, or the current one, else as the panel's notice.
    function _say(text, id) {
        const c = root.open[id ?? root.current]
        if (c?.loaded) root._local(c, String(text), "error")
        else root.notice = String(text)
    }

    // ── Input: text or a slash command ───────────────────────────────────────
    function input(text) {
        text = String(text ?? "")
        if (!text.trim()) return
        if (!text.startsWith("/")) { root.send(text); return }
        const parts = text.trim().split(/\s+/)
        const cmd = parts[0].slice(1), args = parts.slice(1), rest = text.trim().slice(parts[0].length).trim()
        const c = root.currentChat
        const say = s => { if (c) root._local(c, s); else root.notice = s }
        switch (cmd) {
        case "model":
            if (!rest) {
                root.loadModels(false)
                say(`Model: ${c?.meta.model || "(picked by anod)"}. Pick one in the header, or \`/model <provider>/<model>\`.`)
            } else if (!c) root.newChat({ model: rest })
            else root.setModel(rest)
            break
        case "key": {
            // /key <provider> <key>, or /key <key> for this chat's provider. The key goes
            // to anod and nowhere else: not kept here, not logged, not shown.
            const provider = args.length >= 2 ? args[0] : String(c?.meta.model ?? "").split("/")[0]
            const key = args.length >= 2 ? args.slice(1).join(" ") : (args[0] ?? "")
            // One word that names a provider is a mistyped "/key <provider> <key>", not a key.
            const known = root.presetIds.concat((Config.options?.ai?.providers ?? []).map(p => p.id), [provider])
            if (!provider || !key || (args.length === 1 && known.indexOf(key) >= 0)) { say("Use `/key <provider> <key>` (e.g. `/key openai sk-…`)."); break }
            Anod.call("ai.setKey", { provider: provider, key: key }, (r, e) => say(e ? `Key not saved: ${e.message}` : "Key saved"))
            break
        }
        case "clear": {
            if (c?.busy) { root.closeAsk = c.cid; root.askKind = "clear"; break }
            root._clear(c)
            break
        }
        case "temp": {
            if (!args.length) { say(`Temperature: ${Number(Config.options?.ai?.temperature ?? 0.5).toFixed(1)}`); break }
            const v = Math.max(0, Math.min(2, parseFloat(args[0])))
            if (isNaN(v)) { say("Use `/temp <0–2>`."); break }
            Config.setNestedValue("ai.temperature", v)
            say(`Temperature: ${v.toFixed(1)}`)
            break
        }
        case "prompt":
            if (!rest) { say(`System prompt:\n\n${Config.options?.ai?.systemPrompt ?? ""}`); break }
            Config.setNestedValue("ai.systemPrompt", rest)
            say(`System prompt set (${rest.length} characters).`)
            break
        case "save":
            if (!c) { say("Nothing to save yet."); break }
            if (!rest) { say("Use `/save <name>`; chats are kept anyway, the name finds it in Conversations."); break }
            root.rename(c.cid, rest)
            say(`Saved as "${rest}"; it's in Conversations.`)
            break
        case "load":
            if (!rest) { root.sessionsOpen = true; break }
            root.refreshChats(() => {
                const q = rest.toLowerCase()
                const hit = root.chats.find(m => m.title.toLowerCase() === q) ?? root.chats.find(m => m.title.toLowerCase().startsWith(q))
                if (hit) root.openChat(hit.id); else say(`No chat called "${rest}".`)
            })
            break
        case "engine":
            if (["http", "pi", "acp"].indexOf(args[0]) < 0) { say("Use `/engine http|pi|acp`."); break }
            root.newChat({ engine: args[0] })
            break
        case "mode":
            if (["chat", "work"].indexOf(args[0]) < 0) { say("Use `/mode chat|work`."); break }
            root.newChat({ engine: c?.meta.engine, mode: args[0] })
            break
        case "cd":
            if (!c || c.meta.mode !== "work") { say("Folders are for work chats (`/mode work`)."); break }
            if (!rest.startsWith("/")) { say("Use `/cd /absolute/folder`."); break }
            if (c.busy) { say("Wait for the reply (or Stop it) before moving this chat."); break }
            // A started chat moves only after a yes (the move card): pi forks it into the folder.
            if (Object.values(c.byId).some(m => m.role === "user" && !m.local)) { root.closeAsk = c.cid; root.askKind = "move"; root.askFolder = rest; break }
            root.move(rest)
            break
        default:
            say(`Unknown command: /${cmd}`)
        }
    }

    // ── IPC (and rig tests) ──────────────────────────────────────────────────
    property var _views: []   // AiChat panels, for state()
    function register(view, on) { root._views = on ? root._views.concat([view]) : root._views.filter(v => v !== view) }
    function state() {
        const c = root.currentChat
        const msgs = []
        if (c) for (let i = 0; i < c.rows.count; i++) {
            const m = c.byId[c.rows.get(i).mid]
            if (m) msgs.push({ id: m.mid, role: m.role, content: m.content, thinking: m.thinking, model: m.model, state: m.state, error: m.error, kind: m.kind, local: m.local })
        }
        const v = root._views.find(x => x.visible) ?? null
        return {
            available: root.available, shown: root.shown, attached: root._attached, creating: root.creating, notice: root.notice,
            closeAsk: root.closeAsk, askKind: root.askKind, askFolder: root.askFolder, notified: Object.keys(root._notified).length, cardKeysIgnored: root.cardKeysIgnored, notesOpen: Object.values(root._notified).filter(p => !!p).length, sessionsOpen: root.sessionsOpen, showStats: root.showStats,
            tabs: root.tabs.map(id => { const x = root.open[id]; return { id: id, loaded: x?.loaded ?? false, title: x?.meta.title ?? "", state: x?.state ?? "", model: x?.meta.model ?? "" } }),
            current: root.current, meta: c?.meta ?? null, messages: msgs, approvals: c?.approvals ?? [], stats: c?.stats ?? null, totals: c?.totals ?? null,
            chats: root.chats.length, models: root.models, ui: v ? v.dump() : null,
            scratch: root.scratchAnswer ? { state: root.scratchAnswer.state, content: root.scratchAnswer.content, chat: root.scratchChat?.cid ?? "" } : null
        }
    }
    IpcHandler {
        target: "ai"
        function run(text: string): void { root.input(text) }
        function state(): string { return JSON.stringify(root.state()) }
        function newChat(engine: string, mode: string): void { root.newChat({ engine: engine || undefined, mode: mode || undefined }) }
        function select(index: int): void { root.select(root.tabs[index] ?? "") }
        function stop(): void { root.stop() }
        function fork(index: int): void {
            const c = root.currentChat
            if (c && index >= 0 && index < c.rows.count) root.fork(c.rows.get(index).mid)
        }
        function closeTab(index: int): void { root.closeTab(root.tabs[index] ?? "") }
        function answerClose(yes: bool): void { root.answerAsk(yes) }
        function sessions(on: bool): void { root.sessionsOpen = on; if (on) root.refreshChats() }
        function openChat(id: string): void { root.openChat(id) }
        function moveTab(from: int, to: int): void { root.moveTab(from, to) }
        function toggleStats(): void { root.toggleStats() }
        function setModel(model: string): void { root.setModel(model) }
        function pickModels(): void { root._views.find(v => v.visible)?.openModels() }
        function newMenu(): void { root._views.find(v => v.visible)?.openNew() }
        // Rig only (ANOSHELL_AI_TEST=1): answers the current chat's first card as its button
        // would (for answers with no key, like "outside").
        function answerCard(answer: string): void {
            if (Quickshell.env("ANOSHELL_AI_TEST") !== "1" || !root.currentChat?.approvals?.length) return
            root.approve(root.currentChat.approvals[0].id, answer)
        }
        // Rig only (ANOSHELL_AI_TEST=1): shows an approval card in the current chat without
        // an engine asking, to check its layout and keys (anod refuses the answer: nothing pends).
        function testApproval(json: string): void {
            if (Quickshell.env("ANOSHELL_AI_TEST") !== "1" || !root.currentChat) return
            root.currentChat.approvals = root.currentChat.approvals.concat([JSON.parse(json)])
        }
    }
}

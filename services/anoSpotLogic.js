.pragma library

// The pill's decisions (services/PillTransient, modules/anoSpot): which
// transient may replace the one on show, which timer the timer activity
// shows, which downloads just finished. Pure; tested in
// scripts/dev/test-anospot-logic.js.

// A transient on show is only replaced by one of at least its rank. Levels
// (volume, brightness, mic, keyboard) are the user's own hand: rank 0, so
// anything replaces them, and they replace anything (always shown at once).
const RANK = { notification: 1, device: 1, charging: 2, recording: 3, download: 3, screenshot: 3, media: 1 }
const LEVELS = ["volume", "brightness", "mic", "keyboard"]

function replaces(current, next) {
    if (!current || LEVELS.includes(next)) return true
    return (RANK[next] ?? 0) >= (RANK[current] ?? 0)
}

// "4:05", "1:02:03"
function clock(s) {
    s = Math.max(0, Math.floor(s))
    const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), sec = s % 60
    return (h ? `${h}:${String(m).padStart(2, "0")}` : `${m}`) + `:${String(sec).padStart(2, "0")}`
}

// The running timer to show (services/Pomodoro's state), or null. A countdown
// first (it ends), then the pomodoro, then the stopwatch.
//   p: { enabled, running, phase, remaining (s), cdRunning, cdLeft (ms), swRunning, swElapsed (ms) }
//   → { mode: "countdown" | "focus" | "stopwatch", icon, text }
function timer(p) {
    if (!p || !p.enabled) return null
    if (p.cdRunning) return { mode: "countdown", icon: "hourglass_bottom", text: clock(Math.ceil(p.cdLeft / 1000)) }
    if (p.running) return { mode: "focus", icon: p.phase === "focus" ? "self_improvement" : "coffee", text: clock(p.remaining) }
    if (p.swRunning) return { mode: "stopwatch", icon: "timer", text: clock(p.swElapsed / 1000) }
    return null
}

// Finished downloads not seen before (newest first, as given). `seen` is the
// previous list of paths, or null the first time (that list is what was
// already there: nothing is new).
function newlyFinished(seen, finished) {
    if (!seen) return []
    return (finished || []).filter(f => !seen.includes(f.path))
}

// ── The shelf (services/AnoSpotStash, the stash popout) ──────────────────

// A path as a file:// URI ("#", "?", spaces encoded; slashes kept).
function fileUri(path) {
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
}

// Recent screenshots, newest first, at most n: [{ path, at }].
function addShot(shots, path, at, n) {
    return [{ path: path, at: at }].concat((shots || []).filter(s => s.path !== path)).slice(0, Math.max(0, n))
}

// The shelf's rows: every pin first, then the n newest screenshots, then the
// n newest clipboard entries, leaving out what a pin already holds (a pin
// remembers its screenshot's path as `source`, its entry's id as `from`; a
// text pin also matches by its text).
//   pins:  services/Cliphist pins   shots: [{ path, at }]
//   clips: [{ line, info }] (info: Cliphist.entryInfo), newest first
//   → [{ key, src: "pin" | "shot" | "clip", pin? | path? | line?, info? }]
function shelf(pins, shots, clips, n) {
    pins = pins || []
    n = Math.max(0, n | 0)
    const sources = new Set(pins.map(p => p.source).filter(s => s))
    const froms = new Set(pins.map(p => p.from).filter(s => s))
    const texts = new Set(pins.filter(p => p.kind === "text").map(p => p.text))
    const out = pins.map(p => ({ key: "pin:" + p.key, src: "pin", pin: p }))
    for (const s of (shots || []).filter(s => !sources.has(s.path)).slice(0, n))
        out.push({ key: "shot:" + s.path, src: "shot", path: s.path })
    for (const c of (clips || []).filter(c => !froms.has(c.info.id) && !(c.info.kind === "text" && texts.has(c.info.text))).slice(0, n))
        out.push({ key: "clip:" + c.info.id, src: "clip", line: c.line, info: c.info })
    return out
}

// ── Auto-hide (modules/anoSpot: anoSpot.autoHide) ─────────────────────────

// The mode from the config value: "off", "always" or "smart". true (the old
// switch) is "always". Smart needs window geometry (`geometry`: the
// compositor reports where windows are); without it, it is "always".
function hideMode(v, geometry) {
    const m = v === true || v === "true" ? "always" : (v === "always" || v === "smart") ? v : "off"
    return m === "smart" && !geometry ? "always" : m
}

// The pill's resting box in layout px. (ox, oy): its window's origin on the
// screen; (ww, wh): the window's size (the pill is centred along its edge in
// it); (sx, sy): the screen's position in the layout; len, thick: the resting
// pill's length along the edge and its thickness.
function restRect(edge, ox, oy, ww, wh, sx, sy, len, thick) {
    const vertical = edge === "left" || edge === "right"
    const w = vertical ? thick : len, h = vertical ? len : thick
    const x = edge === "left" ? 0 : edge === "right" ? ww - w : (ww - w) / 2
    const y = edge === "top" ? 0 : edge === "bottom" ? wh - h : (wh - h) / 2
    return { x: sx + ox + x, y: sy + oy + y, w: w, h: h }
}

// Some window overlaps the box r ({ x, y, w, h }); windows are
// { x, y, width, height } in layout px.
function covered(windows, r) {
    return (windows || []).some(w => w && w.width > 0 && w.height > 0
        && w.x < r.x + r.w && w.x + w.width > r.x && w.y < r.y + r.h && w.y + w.height > r.y)
}

// A touch on the edge strip or the pill, by its travel (dx, dy px) on the
// pill's edge: "tap" (hardly moved), "in" (a swipe away from the edge:
// bring it out), "out" (toward the edge: tuck it), "" (along the edge, or
// too short to count).
function touchGesture(edge, dx, dy) {
    if (Math.hypot(dx, dy) < 10) return "tap"
    const inward = ({ top: dy, bottom: -dy, left: dx, right: -dx })[edge] ?? 0
    const along = edge === "left" || edge === "right" ? Math.abs(dy) : Math.abs(dx)
    if (Math.abs(inward) < 24 || along > Math.abs(inward)) return ""
    return inward > 0 ? "in" : "out"
}

// Whether an event briefly brings a hidden pill out. kind: "notification",
// "track", "workspace", "volume", "brightness"; o: { mode, on (that event's
// switch), fullscreen (a fullscreen window has the focus on this screen),
// critical (a critical notification) }.
function eventReveals(kind, o) {
    if (!o || o.mode === "off" || !o.on) return false
    return !o.fullscreen || (kind === "notification" && !!o.critical)
}

// toggleHide: the override that flips what is shown now ("shown" or
// "hidden"), or "" when that is what the pill would do by itself anyway.
function toggleOverride(tuckedNow, autoTucked) {
    const want = tuckedNow ? "shown" : "hidden"
    return (want === "hidden") === autoTucked ? "" : want
}

// What a click on the pill opens. button: "left", "right" or "middle"; item:
// the clicked item's own target ("power" on the battery, "weatherPanel" on the
// temperature, "calendar" on the time; "" elsewhere); actions: anoSpot.actions. A left click on an
// item opens that item's surface; every other click keeps the configured action.
function clickTarget(button, item, actions) {
    const a = actions || {}
    if (button === "left") return item || (a.leftClick ?? "mediaControls")
    if (button === "right") return a.rightClick ?? "controlPanel"
    if (button === "middle") return a.middleClick ?? "anoview"
    return ""
}

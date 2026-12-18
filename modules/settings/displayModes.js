.pragma library
// Settings → Displays: the mode list and the typed-in scale.
// Check: node scripts/dev/test-display-modes.js

// "60.000" → "60", "59.940" → "59.94": two decimals, the precision shown.
function rateLabel(r) {
    return String(+(+r).toFixed(2))
}

// modes: anod's strings ("1920x1080@59.940"); cur: the output (width,
// height, refresh). Modes whose label would read the same are merged (the
// current one is kept when it's among them), and only the one nearest the
// current refresh is selected. → [{ mode, label, width, height, refresh, selected }]
function list(modes, cur) {
    const out = [], seen = {}
    for (const m of modes || []) {
        const r = /^(\d+)x(\d+)@([\d.]+)/.exec(m)
        if (!r) continue
        const it = { mode: m, width: +r[1], height: +r[2], refresh: +r[3], selected: false }
        it.label = `${it.width}×${it.height} @ ${rateLabel(it.refresh)} Hz`
        const same = cur && it.width === cur.width && it.height === cur.height
        if (it.label in seen) {
            const prev = out[seen[it.label]]
            if (same && Math.abs(it.refresh - cur.refresh) < Math.abs(prev.refresh - cur.refresh)) out[seen[it.label]] = it
            continue
        }
        seen[it.label] = out.length
        out.push(it)
    }
    let best = -1
    out.forEach((it, i) => {
        if (!cur || it.width !== cur.width || it.height !== cur.height) return
        const d = Math.abs(it.refresh - cur.refresh)
        if (d < 0.5 && (best < 0 || d < Math.abs(out[best].refresh - cur.refresh))) best = i
    })
    if (best >= 0) out[best].selected = true
    return out
}

// A typed scale → { ok, scale, note }. Every supported compositor takes
// 0.25–4 (Umbriel's range, the narrowest); the value goes to 1/120 steps
// (Wayland's fractional-scale unit). Hyprland also wants the logical size
// whole (width and height divide cleanly) and otherwise moves to the nearest
// scale that does, as here; note says so.
function checkScale(text, width, height, compositor) {
    const s = parseFloat(String(text).replace(",", "."))
    if (!isFinite(s) || !/^\s*\d*[.,]?\d+\s*$/.test(String(text))) return { ok: false, scale: 0, note: "Type a number, e.g. 1.333" }
    if (s < 0.25 || s > 4) return { ok: false, scale: 0, note: "Between 0.25 and 4" }
    let n = Math.round(s * 120)
    if (compositor === "hyprland" && width > 0 && height > 0) {
        const clean = k => k > 0 && (width * 120) % k === 0 && (height * 120) % k === 0
        if (!clean(n)) {
            for (let i = 1; i < 90; i++) {
                if (clean(n + i)) { n += i; break }
                if (clean(n - i)) { n -= i; break }
            }
        }
    }
    const scale = n / 120
    const shown = +scale.toFixed(4)
    const note = Math.abs(scale - s) > 0.0005
        ? `${compositor === "hyprland" ? "Hyprland" : "The compositor"} will use ${shown}${compositor === "hyprland" ? `, which divides ${width}×${height} evenly` : ""}`
        : ""
    return { ok: true, scale: scale, note: note } // full n/120: rounding it would undo the clean divide
}

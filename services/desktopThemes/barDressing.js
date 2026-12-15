.pragma library
// Bar dressing geometry (bar.dressing, drawn by services/BarDressing.qml's users): the theme's
// tag shape and the workspace pip that goes with it. Ported from dhrruvsharma's HudFrame,
// NeonFrame, BarPill (print trim) and Workspaces (https://github.com/dhrruvsharma, GPL-3.0). Checked by
// scripts/dev/test-bar-dressing.js.

// chamfer: HUD, top-left and bottom-right cut. boxed: Mainframe, square with a hairline.
// neon: Neon Noir, top-right cut. print: Broadsheet, ruled above and below. Anything else: no dressing.
function kindOf(v) { return v === "chamfer" || v === "boxed" || v === "neon" || v === "print" ? v : "" }

function _cut(w, h, cut) { return Math.max(0, Math.min(cut, w / 2, h / 2)) }

// The tag's outline as [x, y] points, `inset` in from its box so a hairline stays inside.
function outline(kind, w, h, cut, inset) {
    const c = _cut(w, h, cut), l = inset, t = inset, r = w - inset, b = h - inset
    switch (kind) {
    case "chamfer": return [[l + c, t], [r, t], [r, b - c], [r - c, b], [l, b], [l, t + c]]
    case "neon": return [[l, t], [r - c, t], [r, t + c], [r, b], [l, b]]
    case "boxed": case "print": return [[l, t], [r, t], [r, b], [l, b]]
    default: return []
    }
}

// The accent mark along the tag's cut (an open polyline), none for boxed.
function mark(kind, w, h, cut, inset) {
    const c = _cut(w, h, cut), i = inset
    switch (kind) {
    case "chamfer": return [[i, c + 7], [i, c], [c, i], [c + 12, i]]
    case "neon": return [[w - c - 4, i], [w - c, i], [w - i, c], [w - i, c + 4]]
    default: return []
    }
}

// Rules across the tag as [y, thickness]: print's thin rule above and heavy one below (in place
// of a hairline round it); none for the others.
function rules(kind, h) { return kind === "print" ? [[0, 1], [h - 2, 2]] : [] }

// A workspace pip: chamfer diamonds, boxed squares, neon bars (taller when the workspace has
// windows; across the bar, so swapped on a vertical one). null: no dressing, the plain pip.
function pip(kind, occupied, vertical) {
    switch (kind) {
    case "chamfer": case "boxed": case "print": { const s = occupied ? 6 : 4; return { w: s, h: s, rotation: kind === "chamfer" ? 45 : 0 } }
    case "neon": { const l = occupied ? 12 : 6; return { w: vertical ? l : 3, h: vertical ? 3 : l, rotation: 0 } }
    default: return null
    }
}

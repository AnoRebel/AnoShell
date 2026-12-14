.pragma library

// Edge maths for the two sidebars, which each open from the left or right screen edge
// (sidebar.leftSide / sidebar.rightSide). Pure, so scripts/dev/test-sidebar-edge.js can check it.

function norm(v, fallback) { return v === "left" || v === "right" ? v : fallback }

// The way the body slides when it leaves: -1 off the left edge, +1 off the right.
function dir(side) { return side === "left" ? -1 : 1 }

// The screen columns the body covers, for asking the registry what lies beside it.
function range(side, screenW, w) { return side === "left" ? { from: 0, to: w } : { from: screenW - w, to: screenW } }

// The body's left edge on screen: inset in from its own edge, by the frame margin, plus the slide.
function leftX(side, screenW, inset, margin, w, slideX) {
    return side === "left" ? inset + margin + slideX : screenW - inset - margin - w + slideX
}

// 0 fully slid away, 1 fully open.
function progress(slideX, away) { return 1 - Math.abs(slideX) / Math.max(1, away) }

// Two sidebars on one edge would overlap: opening one closes the other.
function clash(a, b) { return a === b }

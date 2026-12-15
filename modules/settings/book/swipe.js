.pragma library
// The Style Book's swipe decision (Book.qml's DragHandler): what a drag across a
// spread does when it's let go. dx, dy: how far it went (page units, + right/down);
// vx: its speed at release (page units/s); pageWidth: one page's width.
// Mostly vertical: the right page scrolls, nothing turns. Past a third of the page,
// or a quick flick, turns: leftward to the next page, rightward to the previous.
// Reduced motion turns on distance only (no flicks). Anything else springs back.

var flickSpeed = 1100;   // page units per second
var flickMin = 24;       // a flick still has to move this far: Swipe.qml's dragThreshold

function decide(dx, dy, vx, pageWidth, reducedMotion) {
    if (Math.abs(dy) > Math.abs(dx)) return "scroll";
    var far = pageWidth / 3;
    if (dx <= -far) return "turn-next";
    if (dx >= far) return "turn-prev";
    if (!reducedMotion && Math.abs(vx) >= flickSpeed && Math.abs(dx) >= flickMin && (vx < 0) === (dx < 0))
        return vx < 0 ? "turn-next" : "turn-prev";
    return "cancel";
}

// How far over the leaf is while the finger drags it (0..1): a leaf turns fully
// over a page and a half of travel.
function progress(dx, dir, pageWidth) {
    return Math.max(0, Math.min(1, -dx * dir / (pageWidth * 1.5)));
}

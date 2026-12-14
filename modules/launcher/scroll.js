.pragma library

// Scrolling in the launcher's stage views (wheel, trie, catalogue), one way for all three:
// a mouse notch (120 units) is one step; a touchpad's pixel deltas glide, `pxPerStep` pixels
// to a step, adding up across events. `spun` is what's left over from the last event.
// Returns [whole steps to take now, the new leftover]. Checked by scripts/dev/test-launcher-scroll.js.
function steps(spun, wheel, pxPerStep) {
    if (wheel.pixelDelta.y !== 0 && wheel.angleDelta.y % 120 !== 0)
        spun -= wheel.pixelDelta.y / pxPerStep
    else
        spun -= wheel.angleDelta.y / 120
    const whole = spun > 0 ? Math.floor(spun) : Math.ceil(spun)
    return [whole, spun - whole]
}

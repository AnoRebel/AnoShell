// Check for modules/launcher/scroll.js (scrolling in the launcher's wheel, trie and catalogue). Run: node scripts/dev/test-launcher-scroll.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/launcher/scroll.js'), 'utf8').replace('.pragma library', '')
const { steps } = new Function(src + ';return {steps};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const ev = (angle, pixel) => ({ angleDelta: { y: angle }, pixelDelta: { y: pixel } })
let [w, s] = steps(0, ev(-120, 0), 50)
a(w === 1 && s === 0, `a notch down is one step: ${w},${s}`)
;[w, s] = steps(0, ev(240, 0), 50)
a(w === -2 && s === 0, `two notches up: ${w},${s}`)
// A mouse that also reports pixels (angle a whole notch) still steps by notches.
;[w, s] = steps(0, ev(-120, -15), 50)
a(w === 1, `a notch with pixels is a notch: ${w}`)
// A touchpad: small pixel steps add up, 50 px to a step.
let spun = 0, total = 0
for (let i = 0; i < 10; i++) { [w, spun] = steps(spun, ev(-12, -12), 50); total += w }
a(total === 2 && Math.abs(spun - 0.4) < 1e-9, `120 px of touchpad is 2 steps, 0.4 left: ${total},${spun}`)
// Partial notches (a high-resolution wheel) add up too.
spun = 0; total = 0
for (let i = 0; i < 4; i++) { [w, spun] = steps(spun, ev(-30, 0), 50); total += w }
a(total === 1 && spun === 0, `four quarter notches are one step: ${total},${spun}`)
console.log('launcher scroll ok')

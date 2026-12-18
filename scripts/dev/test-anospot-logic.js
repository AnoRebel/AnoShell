// Check for services/anoSpotLogic.js (pill transient ranks, the timer
// activity, finished downloads). Run: node scripts/dev/test-anospot-logic.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../services/anoSpotLogic.js'), 'utf8').replace('.pragma library', '')
const L = new Function(src + ';return {replaces, clock, timer, newlyFinished};')()
const a = (c, m) => { if (!c) throw new Error(m) }

// Transient ranks
a(L.replaces('', 'notification'), 'anything shows on an idle pill')
a(L.replaces('volume', 'notification'), 'a notification replaces a level')
a(L.replaces('download', 'volume'), 'a level replaces a job-done transient')
a(!L.replaces('download', 'notification'), 'a notification does not hide a download')
a(!L.replaces('recording', 'notification'), "the recorder's own notification does not hide 'Recording saved'")
a(!L.replaces('screenshot', 'charging'), 'charging does not hide a screenshot')
a(L.replaces('notification', 'notification'), 'a newer notification replaces the last')
a(L.replaces('charging', 'screenshot'), 'a job-done transient replaces charging')
a(L.replaces('download', 'screenshot'), 'job-done transients replace each other')

// Clock
a(L.clock(0) === '0:00' && L.clock(65) === '1:05' && L.clock(3723) === '1:02:03', 'clock format')

// Timer activity
const idle = { enabled: true, running: false, phase: 'focus', remaining: 1500, cdRunning: false, cdLeft: 300000, swRunning: false, swElapsed: 0 }
a(L.timer(idle) === null, 'nothing runs: no activity')
a(L.timer(Object.assign({}, idle, { running: true, enabled: false })) === null, 'service off: no activity')
let t = L.timer(Object.assign({}, idle, { running: true, remaining: 61 }))
a(t.mode === 'focus' && t.text === '1:01' && t.icon === 'self_improvement', 'pomodoro focus')
a(L.timer(Object.assign({}, idle, { running: true, phase: 'break' })).icon === 'coffee', 'pomodoro break icon')
t = L.timer(Object.assign({}, idle, { running: true, swRunning: true, cdRunning: true, cdLeft: 1500 }))
a(t.mode === 'countdown' && t.text === '0:02', 'countdown wins, rounded up')
t = L.timer(Object.assign({}, idle, { swRunning: true, swElapsed: 125900 }))
a(t.mode === 'stopwatch' && t.text === '2:05', 'stopwatch')

// Finished downloads
const f = [{ path: '/d/b.zip' }, { path: '/d/a.iso' }]
a(L.newlyFinished(null, f).length === 0, 'the first list is not news')
a(L.newlyFinished(['/d/a.iso'], f).length === 1 && L.newlyFinished(['/d/a.iso'], f)[0].path === '/d/b.zip', 'one new')
a(L.newlyFinished(['/d/a.iso', '/d/b.zip'], f.slice(1)).length === 0, 'cleared ones are not news')

// ── Shelf ──
const S = new Function(src + ';return {fileUri, addShot, shelf};')()
a(S.fileUri('/tmp/a b/#1?.png') === 'file:///tmp/a%20b/%231%3F.png', 'file uri encodes')
let shots = []
for (let i = 1; i <= 10; i++) shots = S.addShot(shots, `/s/${i}.png`, i, 8)
a(shots.length === 8 && shots[0].path === '/s/10.png' && shots[7].path === '/s/3.png', 'shots: newest first, pruned to n')
shots = S.addShot(shots, '/s/5.png', 11, 8)
a(shots.length === 8 && shots[0].path === '/s/5.png' && shots.filter(s => s.path === '/s/5.png').length === 1, 'a shot again moves to the front, once')
a(S.addShot(shots, '/s/x.png', 12, 0).length === 0, 'n = 0 keeps none')

const pins = [
    { key: 'p1', kind: 'image', file: '/pins/p1.png', source: '/s/5.png' },
    { key: 'p2', kind: 'text', text: 'hello', from: '41' },
    { key: 'p3', kind: 'text', text: 'pinned elsewhere' },
]
const clip = (id, kind, text) => ({ line: `${id}\t${text}`, info: { id: id, kind: kind, text: text } })
const clips = [clip('42', 'text', 'new'), clip('41', 'text', 'hello'), clip('40', 'text', 'pinned elsewhere'), clip('39', 'image', '[[ binary ]]'), clip('38', 'text', 'old')]
const rows = S.shelf(pins, shots, clips, 3)
const keys = rows.map(r => r.key)
a(keys.slice(0, 3).join() === 'pin:p1,pin:p2,pin:p3', 'pins first, all of them')
a(!keys.includes('shot:/s/5.png'), 'a pinned screenshot is not listed twice')
a(rows.filter(r => r.src === 'shot').length === 3 && keys[3] === 'shot:/s/10.png', 'n newest screenshots')
a(!keys.includes('clip:41') && !keys.includes('clip:40'), 'pinned entries (by id or text) are not listed twice')
a(rows.filter(r => r.src === 'clip').map(r => r.key).join() === 'clip:42,clip:39,clip:38', 'n newest other entries, in order')
a(S.shelf(pins, shots, clips, 0).length === 3, 'n = 0: pins only')
a(S.shelf(null, null, null, 8).length === 0, 'empty')

console.log('anoSpotLogic: ok')

// Auto-hide
const H = new Function(src + ';return {hideMode, restRect, covered, touchGesture, eventReveals, toggleOverride};')()
a(H.hideMode(true, true) === 'always' && H.hideMode(false, true) === 'off', 'the old switch: true is always, false off')
a(H.hideMode(undefined, true) === 'off' && H.hideMode('bogus', true) === 'off', 'unknown is off')
a(H.hideMode('smart', true) === 'smart' && H.hideMode('smart', false) === 'always', 'smart without window geometry is always')
a(H.hideMode('always', false) === 'always', 'always is always')

let r = H.restRect('bottom', 0, 0, 820, 600, 0, 0, 400, 36)
a(r.x === 210 && r.y === 564 && r.w === 400 && r.h === 36, 'bottom: centred, on the edge')
r = H.restRect('top', 20, 6, 820, 600, 1920, 0, 400, 36)
a(r.x === 1920 + 20 + 210 && r.y === 6 && r.w === 400, 'top, on a second screen, past an inset')
r = H.restRect('left', 0, 100, 600, 820, 0, 0, 300, 36)
a(r.x === 0 && r.y === 100 + 260 && r.w === 36 && r.h === 300, 'left: vertical')
r = H.restRect('right', 1300, 0, 600, 820, 0, 0, 300, 36)
a(r.x === 1300 + 564 && r.w === 36, 'right: vertical, on the far side')

const pill = { x: 760, y: 1044, w: 400, h: 36 }
a(!H.covered([], pill) && !H.covered(null, pill), 'no windows: not covered')
a(H.covered([{ x: 0, y: 0, width: 1920, height: 1080 }], pill), 'a maximised window covers it')
a(!H.covered([{ x: 0, y: 0, width: 1920, height: 1044 }], pill), 'a window that stops at its edge does not')
a(!H.covered([{ x: 1160, y: 900, width: 300, height: 300 }], pill), 'one just beside it does not')
a(H.covered([{ x: 1159, y: 900, width: 300, height: 300 }], pill), 'one pixel in does')
a(!H.covered([{ x: 760, y: 1044, width: 0, height: 0 }], pill), 'an empty window does not')

for (const [edge, ix, iy] of [['top', 0, 1], ['bottom', 0, -1], ['left', 1, 0], ['right', -1, 0]]) {
    a(H.touchGesture(edge, ix * 60, iy * 60) === 'in', `${edge}: a swipe away from the edge brings it out`)
    a(H.touchGesture(edge, -ix * 60, -iy * 60) === 'out', `${edge}: a swipe toward the edge tucks it`)
    a(H.touchGesture(edge, ix * 4, iy * 4) === 'tap', `${edge}: hardly moved is a tap`)
    a(H.touchGesture(edge, ix * 20, iy * 20) === '', `${edge}: 20 px is too short for a swipe`)
    a(H.touchGesture(edge, iy * 80 + ix * 30, ix * 80 + iy * 30) === '', `${edge}: mostly along the edge is neither`)
}

const ev = (k, o) => H.eventReveals(k, Object.assign({ mode: 'smart', on: true, fullscreen: false, critical: false }, o))
a(ev('track') && ev('workspace') && ev('volume'), 'events reveal a hidden pill')
a(!ev('track', { mode: 'off' }) && !ev('track', { on: false }), 'not with hiding off, or the event switched off')
a(!ev('volume', { fullscreen: true }) && !ev('notification', { fullscreen: true }), 'never over a focused fullscreen window')
a(ev('notification', { fullscreen: true, critical: true }) && !ev('track', { fullscreen: true, critical: true }), 'except a critical notification')

a(H.toggleOverride(true, true) === 'shown' && H.toggleOverride(false, true) === '', 'hidden by itself: out, then back to automatic')
a(H.toggleOverride(false, false) === 'hidden' && H.toggleOverride(true, false) === '', 'shown by itself: in, then back to automatic')
console.log('anoSpotLogic auto-hide: ok')

// Clicks: an item's own target on a left click, the configured action otherwise.
const C = new Function(src + ';return {clickTarget};')()
a(C.clickTarget('left', 'power', {}) === 'power', 'left click on the battery: power')
a(C.clickTarget('left', 'weatherPanel', { leftClick: 'calendar' }) === 'weatherPanel', 'left click on the temperature: weather, whatever leftClick is')
a(C.clickTarget('left', '', {}) === 'mediaControls', 'left click elsewhere: the default')
a(C.clickTarget('left', '', { leftClick: 'calendar' }) === 'calendar', 'left click elsewhere: anoSpot.actions.leftClick')
a(C.clickTarget('right', 'power', {}) === 'controlPanel', 'right click on the battery keeps the right action')
a(C.clickTarget('middle', 'weatherPanel', { middleClick: '' }) === '', 'middle click keeps its action (here none)')
a(C.clickTarget('back', 'power', {}) === '', 'other buttons: nothing')
a(C.clickTarget('left', 'calendar', { leftClick: 'mediaControls' }) === 'calendar', 'left click on the time: the calendar')
a(C.clickTarget('right', 'calendar', { rightClick: 'controlPanel' }) === 'controlPanel', 'right click on the time keeps the right action')
console.log('anoSpotLogic clicks: ok')

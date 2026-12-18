// Check for modules/settings/displayModes.js (Settings → Displays: mode list
// and typed scale). Run: node scripts/dev/test-display-modes.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/settings/displayModes.js'), 'utf8').replace('.pragma library', '')
const D = new Function(src + ';return {list, checkScale, rateLabel};')()
const a = (c, m) => { if (!c) throw new Error(m) }

// niri's HDMI-A-1 as the user saw it: three 1080p "@ 60" and two 720p "@ 60".
const modes = ['1920x1080@60.000', '1920x1080@59.940', '1920x1080@59.934', '1920x1080@50.000',
    '1280x720@60.000', '1280x720@59.940', '1280x720@60.000', 'junk']
let l = D.list(modes, { width: 1920, height: 1080, refresh: 60 })
a(l.filter(x => x.selected).length === 1 && l.find(x => x.selected).mode === '1920x1080@60.000', 'only 60.000 is selected')
a(l.map(x => x.label).join('|') === '1920×1080 @ 60 Hz|1920×1080 @ 59.94 Hz|1920×1080 @ 59.93 Hz|1920×1080 @ 50 Hz|1280×720 @ 60 Hz|1280×720 @ 59.94 Hz',
    'distinct rates are told apart, exact duplicates merged: ' + l.map(x => x.label).join('|'))
l = D.list(modes, { width: 1920, height: 1080, refresh: 59.94 })
a(l.filter(x => x.selected).length === 1 && l.find(x => x.selected).mode === '1920x1080@59.940', 'the current 59.94 is the selected one')
// Two rates that only differ past the shown precision: one entry, the current one kept.
l = D.list(['1920x1200@59.998', '1920x1200@60.001'], { width: 1920, height: 1200, refresh: 60.001 })
a(l.length === 1 && l[0].mode === '1920x1200@60.001' && l[0].selected, 'merged entry is the current mode')
a(D.list(modes, { width: 800, height: 600, refresh: 60 }).every(x => !x.selected), 'no match: nothing selected')
a(D.list(null, null).length === 0, 'no modes')

// Typed scale
let s = D.checkScale('1.333', 1920, 1200, 'niri')
a(s.ok && Math.abs(s.scale - 4 / 3) < 1e-9 && s.note === '', '1.333 → 160/120, no note')
s = D.checkScale('1.25', 1920, 1200, 'hyprland')
a(s.ok && s.scale === 1.25 && s.note === '', '1.25 divides 1920×1200')
s = D.checkScale('1.3', 1920, 1080, 'hyprland')
a(s.ok && (1920 / s.scale) % 1 === 0 && (1080 / s.scale) % 1 === 0 && /Hyprland will use/.test(s.note), 'hyprland moves 1.3 to a clean divisor: ' + JSON.stringify(s))
a(D.checkScale('1,5', 1920, 1080, 'sway').scale === 1.5, 'comma decimal')
a(!D.checkScale('5', 1920, 1080, 'niri').ok && !D.checkScale('0.1', 1920, 1080, 'niri').ok, 'range 0.25–4')
a(!D.checkScale('abc', 1920, 1080, 'niri').ok && !D.checkScale('1.2.3', 1920, 1080, 'niri').ok, 'not a number')
console.log('display-modes: ok')

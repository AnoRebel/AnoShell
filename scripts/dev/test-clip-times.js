// Check for services/clipTimes.js (clipboard copy times: stamping, labels,
// the filter chips). Run: node scripts/dev/test-clip-times.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../services/clipTimes.js'), 'utf8').replace('.pragma library', '')
const T = new Function(src + ';return {stamp, label, matches, daysAgo, FILTERS};')()
const a = (c, m) => { if (!c) throw new Error(m) }

// A fixed "now": Friday 18 Dec 2026, 15:30 local time.
const now = new Date(2026, 11, 18, 15, 30).getTime()
const at = (d, h, mi) => new Date(2026, 11, d, h, mi).getTime()

// Stamping
let r = T.stamp({}, ['5', '4', '3'], now, true)
a(r.changed && r.times['5'] === 0 && r.times['3'] === 0, 'a new times file: listed ids get no time')
r = T.stamp(r.times, ['6', '5', '4', '3'], now, false)
a(r.changed && r.times['6'] === now && r.times['5'] === 0, 'a new id is stamped now, known ones kept')
r = T.stamp(r.times, ['6', '5', '4', '3'], now + 1000, false)
a(!r.changed && r.times['6'] === now, 'nothing new: unchanged, not re-stamped')
r = T.stamp(r.times, ['6', '4'], now, false)
a(r.changed && !('5' in r.times) && !('3' in r.times) && Object.keys(r.times).length === 2, 'ids no longer listed are pruned')
r = T.stamp({ '1': 5 }, [], now, false)
a(r.changed && Object.keys(r.times).length === 0, 'a wiped history prunes everything')
a(!T.stamp({}, ['', '7'], now, false).times[''], 'empty ids ignored')

// Labels
a(T.label(0, now) === '', 'no time: no label')
a(T.label(now - 20000, now) === 'Just now', 'under a minute')
a(T.label(now - 2 * 60000 - 5000, now) === '2 min ago', 'minutes')
a(T.label(now - 59 * 60000, now) === '59 min ago', 'still minutes under an hour')
a(T.label(at(18, 14, 2), now) === '14:02', 'today: the time')
a(T.label(at(18, 0, 5), now) === '00:05', 'today, padded')
a(T.label(at(17, 9, 7), now) === 'Thu 09:07', 'yesterday: day and time')
a(T.label(at(12, 22, 0), now) === 'Sat 22:00', 'six days ago: day and time')
a(T.label(at(11, 22, 0), now) === '11 Dec', 'a week ago: the date')
a(T.label(new Date(2025, 11, 12, 8, 0).getTime(), now) === '12 Dec 2025', 'another year: with the year')
a(T.label(now + 5 * 60000, now) === '15:35', 'a clock ahead (future stamp) still labels')

// Filters
const f = k => [0, at(18, 9, 0), at(17, 23, 59), at(13, 12, 0), at(11, 12, 0)].filter(ms => T.matches(ms, k, now)).length
a(f('all') === 5, 'all')
a(f('today') === 1, 'today')
a(f('yesterday') === 1, 'yesterday')
a(f('week') === 3, 'this week: the last 7 days, today included')
a(f('older') === 2, 'older: before the week, and no time')
a(T.matches(at(18, 0, 0), 'today', now) && !T.matches(at(17, 23, 59), 'today', now), 'today starts at midnight')
a(T.FILTERS.map(x => x.label).join(',') === 'All,Today,Yesterday,This week,Older', 'chip order')

console.log('clip-times: ok')

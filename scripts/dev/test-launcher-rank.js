// Check for modules/launcher/rank.js (the launcher's app matching and home list). Run: node scripts/dev/test-launcher-rank.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/launcher/rank.js'), 'utf8').replace('.pragma library', '')
const R = new Function(src + ';return {matchApps, homeList, bumpCount, appRecords};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const ids = list => list.map(x => x.id).join()

const apps = [
    { id: 'c', name: 'My Term', comment: '', execString: 'myterm' },
    { id: 'b', name: 'Term B', comment: '', execString: 'termb' },
    { id: 'a', name: 'Term A', comment: '', execString: 'terma' },
    { id: 'z', name: 'Zed', comment: 'An editor', execString: 'zed-editor --new' },
    { id: 'n', name: undefined, comment: undefined, execString: undefined }
]

// Today's matching: name, comment, command line (execString) or id contains the query; prefix matches first, then A–Z.
a(ids(R.matchApps(apps, 'term', {}, 30)) === 'a,b,c', `prefix first, A–Z: ${ids(R.matchApps(apps, 'term', {}, 30))}`)
a(ids(R.matchApps(apps, 'TERM', {}, 30)) === 'a,b,c', 'case-insensitive')
a(ids(R.matchApps(apps, 'editor', {}, 30)) === 'z', 'matches the comment')
a(ids(R.matchApps(apps, 'term', {}, 2)) === 'a,b', 'limit')
a(ids(R.matchApps(apps, 'zed-editor', {}, 30)) === 'z', 'matches the command line (execString, as appRecords holds it)')
// Launch counts break ties among equal prefix matches, before A–Z; never over a prefix match.
a(ids(R.matchApps(apps, 'term', { b: 5 }, 30)) === 'b,a,c', `count before A–Z: ${ids(R.matchApps(apps, 'term', { b: 5 }, 30))}`)
a(ids(R.matchApps(apps, 'term', { c: 100 }, 30)) === 'a,b,c', 'a prefix match still beats a count')

// Home: recents (in their order), then most-used, then A–Z; stale ids skipped.
const home = R.homeList(apps, ['gone', 'z', 'a'], { gone: 9, b: 1, c: 3 }, 50)
a(ids(home) === 'z,a,c,b,n', `home order: ${ids(home)}`)
a(home.every(x => !!x), 'no blank rows')
a(ids(R.homeList(apps, [], {}, 50)) === 'n,c,a,b,z', `A–Z (a nameless entry first, as today) with no recents or counts: ${ids(R.homeList(apps, [], {}, 50))}`)
a(R.homeList(apps, ['z'], {}, 2).length === 2, 'home limit')
a(R.homeList(apps, undefined, undefined, 50).length === 5, 'no recents/counts setting yet')
a(ids(R.homeList(apps, ['z', 'a', 'z'], {}, 50)) === 'z,a,n,c,b', `a recent id listed twice shows once: ${ids(R.homeList(apps, ['z', 'a', 'z'], {}, 50))}`)

// bumpCount returns a new object; the input is left alone.
const before = { a: 2 }
const after = R.bumpCount(before, 'a'), fresh = R.bumpCount(after, 'q')
a(after.a === 3 && before.a === 2 && after !== before, 'bump does not mutate')
a(fresh.q === 1 && fresh.a === 3 && after.q === undefined, 'new id starts at 1')
a(R.bumpCount(undefined, 'x').x === 1, 'no counts yet')
// appRecords: one plain record per id (the first seen, as in XDG_DATA_DIRS order), the same data for
// a rescan that re-created the entries, so the launcher can tell nothing changed.
const entry = (id, name, extra) => Object.assign({ id, name, comment: 'c', icon: 'i', execString: id, command: [id], categories: ['Utility'], keywords: [], actions: [{ name: 'New', icon: '', command: [id, '--new'] }] }, extra)
const first = [entry('a', 'A'), entry('b', 'B'), entry('a', 'A from the second data dir'), null, { id: '' }]
const recs = R.appRecords(first)
a(ids(recs) === 'a,b', `one record per id: ${ids(recs)}`)
a(recs[0].name === 'A', 'the first data dir wins')
a(Array.isArray(recs[0].command) && recs[0].actions[0].command.join(' ') === 'a --new', 'commands and actions copied as arrays')
const again = R.appRecords([entry('a', 'A'), entry('b', 'B'), entry('a', 'A again')])
a(JSON.stringify(again) === JSON.stringify(recs), 're-created entries: the same records')
a(JSON.stringify(R.appRecords([entry('a', 'A'), entry('b', 'B2')])) !== JSON.stringify(recs), 'a changed name: different records')
a(R.appRecords(undefined).length === 0, 'no entries yet')
a(ids(R.homeList(recs, ['a'], {}, 50)) === 'a,b', 'records rank as entries do')
console.log('launcher rank ok')

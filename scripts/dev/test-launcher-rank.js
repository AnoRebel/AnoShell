// Check for modules/launcher/rank.js (the launcher's app matching and home list). Run: node scripts/dev/test-launcher-rank.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/launcher/rank.js'), 'utf8').replace('.pragma library', '')
const R = new Function(src + ';return {matchApps, homeList, bumpCount};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const ids = list => list.map(x => x.id).join()

const apps = [
    { id: 'c', name: 'My Term', comment: '', exec: 'myterm' },
    { id: 'b', name: 'Term B', comment: '', exec: 'termb' },
    { id: 'a', name: 'Term A', comment: '', exec: 'terma' },
    { id: 'z', name: 'Zed', comment: 'An editor', exec: 'zed' },
    { id: 'n', name: undefined, comment: undefined, exec: undefined }
]

// Today's matching: name, comment, exec or id contains the query; prefix matches first, then A–Z.
a(ids(R.matchApps(apps, 'term', {}, 30)) === 'a,b,c', `prefix first, A–Z: ${ids(R.matchApps(apps, 'term', {}, 30))}`)
a(ids(R.matchApps(apps, 'TERM', {}, 30)) === 'a,b,c', 'case-insensitive')
a(ids(R.matchApps(apps, 'editor', {}, 30)) === 'z', 'matches the comment')
a(ids(R.matchApps(apps, 'term', {}, 2)) === 'a,b', 'limit')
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
console.log('launcher rank ok')

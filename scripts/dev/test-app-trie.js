// Check for modules/launcher/appTrie.js (the trie style's tree). Run: node scripts/dev/test-app-trie.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/launcher/appTrie.js'), 'utf8').replace('.pragma library', '')
const T = new Function(src + ';return {keysFor, build, walk, view, place, branch, forkAbove};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const keys = list => list.map(d => d.key).join()

const apps = [
    { id: 'firefox', name: 'Firefox', genericName: 'Web Browser', command: ['firefox', '%u'], keywords: ['internet', 'www'] },
    { id: 'org.gnome.Nautilus', name: 'Files', command: ['nautilus', '--new-window'] },
    { id: 'foot', name: 'Foot', genericName: 'Terminal', command: ['foot'] },
    { id: 'code', name: 'Visual Studio Code', command: ['/usr/bin/code', '--unity-launch'] },
    { id: 'com.spotify.Client', name: 'Spotify', command: ['/usr/bin/flatpak', 'run', 'com.spotify.Client'] }
]
const trie = T.build(apps, [], () => 1)
const at = (t, q, g) => T.view(t, T.walk(t, q), 40, g ?? [])

// Filed under several roots, as his are: the name, each later word, the command, what it is, keywords.
const ck = T.keysFor(apps[3]).map(k => k.key + ':' + k.via).join()
a(ck === 'visual studio code:name,studio code:word,code:word', `keys for VS Code: ${ck}`)
a(T.keysFor(apps[1]).some(k => k.key === 'nautilus' && k.via === 'exec'), 'the command is a root')
a(T.keysFor(apps[4]).some(k => k.key === 'client' && k.via === 'exec'), "a flatpak's app id ends its command")
a(keys(at(trie, 'code').top) === 'Lcode', `"code" finds VS Code by a word: ${keys(at(trie, 'code').top)}`)
a(keys(at(trie, 'nau').top) === 'Lorg.gnome.Nautilus', '"nau" finds Files by its command')
a(keys(at(trie, 'we').top) === 'Lfirefox', `"we" finds Firefox by what it is: ${keys(at(trie, 'we').top)}`)
a(!keys(at(trie, 'w').top).includes('Lfirefox'), 'what it is counts from the second letter')

// "fi" walks to Firefox's branch and rules the others out.
const fi = T.walk(trie, 'fi')
a(fi.path === 'fi' && fi.matched === 2 && !fi.offTree && !fi.group, `fi walk: ${JSON.stringify({ path: fi.path, matched: fi.matched })}`)
a(fi.ruledOut === 3, `fi rules out 3 of 5: ${fi.ruledOut}`)
const fiv = T.view(trie, fi, 40, [])
a(keys(fiv.top) === 'Lorg.gnome.Nautilus,Lfirefox', `fi: Files and Firefox: ${keys(fiv.top)}`)
a(fiv.top[1].label === 'refox', `the rest of the branch on Firefox's leaf: ${fiv.top[1].label}`)
a(T.walk(trie, '').ruledOut === 0, 'nothing ruled out at the root')
a(T.forkAbove(T.walk(trie, 'firefox').node).path === 'fi', 'climbing from firefox stops at the fork "fi"')
const off = T.walk(trie, 'fiq')
a(off.offTree && off.matched === 2 && off.path === 'fi', 'off the tree: the letters past it are not walked')
a(keys(T.view(trie, off, 40, [apps[0]]).top) === 'Ffirefox', 'off the tree: the fallback apps are grafted on')

// A group with a prefix is a branch from the root; the letters after it are in that branch.
const tr = { id: 'test-results', label: 'Test', icon: 'science', prefix: 'tr ', trailing: false,
    results: [{ title: 'Test result one: x' }, { title: 'Test result two' }] }
const tt = T.build(apps, [tr], () => 1)
const trw = T.walk(tt, 'tr x')
a(trw.group?.id === 'test-results' && trw.path === 'tr', `tr x walks into the group's branch: ${trw.path} ${trw.group?.id}`)
a(trw.ruledOut === 5 && !trw.offTree, 'every app ruled out in a group branch')
const trv = T.view(tt, trw, 40, [])
a(trv.top.length === 2 && trv.top.every(d => d.kind === 'leaf' && d.result), `its results are its leaves: ${keys(trv.top)}`)
a(trv.top[0].result.title === 'Test result one: x' && trv.best === trv.top[0].key, 'the first result is chosen')
a(T.walk(tt, 'TR x').group?.id === 'test-results', 'case does not matter')
a(!T.walk(T.build(apps, [Object.assign({}, tr, { results: [] })], () => 1), 'tr x').group, 'no group without its results')

// A group summoned by a keyword (Providers sets `keyword` when a plugin's manifest keyword is typed first).
const web = { id: 'websearch', label: 'Web', icon: 'travel_explore', prefix: '', keyword: 'g', trailing: false, results: [{ title: 'Search for cats' }] }
const tk = T.build(apps, [web], () => 1)
const gw = T.walk(tk, 'g cats')
a(gw.group?.id === 'websearch' && gw.path === 'g' && !gw.offTree, `"g cats" walks into the keyword's branch: ${gw.path} ${gw.group?.id}`)
a(T.view(tk, gw, 40, []).top.map(d => d.result?.title).join() === 'Search for cats', 'its results are its leaves')
a(!T.walk(T.build(apps, [Object.assign({}, web, { keyword: '' })], () => 1), 'g cats').group, 'no keyword typed: no branch')

// No prefix (or one not typed): a bud on the trunk, leading before the apps, trailing after.
const any = { id: 'test-results-any', label: 'Any', icon: 'science', prefix: '', trailing: true, results: [{ title: 'Any one' }, { title: 'Any two' }] }
const emoji = { id: 'emoji', label: 'Emoji', icon: 'mood', prefix: ':', trailing: true, results: [{ title: 'fire', text: '🔥' }] }
const ta = T.build(apps, [any, emoji], () => 1)
const fav = T.view(ta, T.walk(ta, 'fi'), 2, [])
a(keys(fav.top) === 'Lorg.gnome.Nautilus,Lfirefox,Btest-results-any,Bemoji', `fi with groups: ${keys(fav.top)}`)
a(fav.top[2].kind === 'bud' && fav.top[2].label === 'Any', 'a group bud is labelled with the group')
a(T.view(ta, T.walk(ta, 'fi'), 40, []).top[2].kind === 'inner', 'a bud opens when it fits')
a(T.walk(ta, ':fi').group?.id === 'emoji', '":" typed walks into the emoji branch')
a(T.view(ta, T.walk(ta, 'fi'), 2, [], { 'Bemoji': true }).top[3].kind === 'inner', 'a bud asked for opens even past the budget')

// A sum: one leaf with the answer.
const calc = { id: 'calculator', label: 'Calculator', icon: 'calculate', prefix: '', trailing: false, results: [{ title: '= 4' }] }
const tc = T.build(apps, [calc], () => 1)
const cv = T.view(tc, T.walk(tc, '2+2'), 40, [])
a(cv.top.length === 1 && cv.top[0].kind === 'leaf' && cv.top[0].result.title === '= 4', `2+2: one calculator leaf: ${JSON.stringify(cv.top)}`)
a(cv.best === cv.top[0].key && cv.rows === 1, '2+2: the answer is chosen')

// Weights: the most used app is offered first.
const tw = T.build(apps, [], x => x.id === 'foot' ? 5 : 1)
a(T.view(tw, T.walk(tw, 'f'), 40, []).best === 'Lfoot', 'the heaviest app is best')

// Layout and the four branch styles.
const p = T.place(fiv.top, { x: 100, y: 400, colW: 140, rowH: 56, selH: 56, room: 800, sel: 'Lfirefox' })
a(p.rows.join() === 'Lorg.gnome.Nautilus,Lfirefox' && p.nodes.find(n => n.key === 'Lfirefox').lit, 'place: rows in order, the chosen lit')
for (const s of ['organic', 'circuit', 'chart', 'constellation'])
    a(/^M [\d.]+ [\d.]+ [LHC]/.test(T.branch(s, 0, 0, 200, 80)), `branch ${s}: ${T.branch(s, 0, 0, 200, 80)}`)
a(T.branch('organic', 0, 0, 200, 80) !== T.branch('circuit', 0, 0, 200, 80), 'styles differ')
console.log('app trie ok')

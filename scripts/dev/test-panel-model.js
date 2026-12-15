// Checks for modules/common/panelModel.js (sidebar panels: tidy, mutations, migration). Run: node scripts/dev/test-panel-model.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../modules/common/panelModel.js'), 'utf8').replace('.pragma library', '')
const P = new Function(src + ';return {PANEL_IDS, tidy, movePanel, newTab, leaveOut, moveTab, renameTab, setTabIcon, removeTab, migrate, clampSizes, isMigrated};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const eq = (x, y, m) => a(JSON.stringify(x) === JSON.stringify(y), `${m}: ${JSON.stringify(x)} != ${JSON.stringify(y)}`)
const all = m => [].concat(...['left', 'right'].map(s => [].concat(...m[s].tabs.map(t => t.panels))), m.shelf)
const once = (m, why) => { const x = all(m).slice().sort(); eq(x, P.PANEL_IDS.slice().sort(), `each panel exactly once (${why})`); a(m.left.tabs.every(t => t.panels.length) && m.right.tabs.every(t => t.panels.length), `no empty tabs (${why})`) }
const tabs = m => ({ l: m.left.tabs.map(t => t.panels.join('+')), r: m.right.tabs.map(t => t.panels.join('+')) })

// tidy
let t = P.tidy({ left: { tabs: [{ name: 'A', panels: ['ai', 'ai', 'nope'] }, { panels: [] }, null], active: 9 },
    right: { tabs: [{ name: '  ', panels: ['ai', 'media'] }], active: -3 }, shelf: ['todo', 'todo', 'zzz', 'media'], known: ['ai', 'media'] })
once(t, 'tidy')
eq(tabs(t), { l: ['ai'], r: ['media'] }, 'dupes/unknown/empty dropped')
eq([t.left.active, t.right.active], [0, 0], 'active clamped')
eq(t.right.tabs[0].name, 'Media', 'blank name falls back to the first panel')
a(t.shelf[0] === 'todo' && t.shelf.length === 12, 'kept shelf order, unknown and unplaced ids land on the shelf')
eq(P.tidy(null).shelf.length, P.PANEL_IDS.length, 'null model: everything on the shelf')
a(P.tidy({ left: { tabs: [] }, right: { tabs: [] }, shelf: [], known: ['ai'] }, ['ai', 'newOne']).shelf.includes('newOne'), 'id not in known goes to the shelf')
const nw = P.tidy({ left: { tabs: [{ name: 'x', panels: ['ai', 'newOne'] }], active: 0 }, right: { tabs: [], active: 0 }, shelf: [], known: ['ai'] }, ['ai', 'newOne'])
eq([nw.left.tabs[0].panels, nw.shelf], [['ai'], ['newOne']], 'an unseen id found in a tab goes to the shelf')
eq(P.tidy({ left: { tabs: [{ name: 'x', panels: ['ai'] }] } }).left.tabs[0].panels, ['ai'], 'unmigrated (known empty): ids stay where they are')
eq(P.tidy({ left: { tabs: [{ name: 'x', panels: { length: 1, 0: 'ai' } }] } }).left.tabs[0].panels, ['ai'], 'array-like lists')

// migration
const d = P.migrate(undefined, {})
once(d, 'default'); a(P.isMigrated(d) && !P.isMigrated({ known: [] }), 'isMigrated')
eq(tabs(d), { l: ['ai', 'translator'], r: ['systemButtons+quickSliders+quickToggles+networkDetail+media+notifications+calendar+systemInfo+screenTime+pomodoro+todo+notepad'] }, 'defaults')
eq(d.shelf, [], 'defaults: nothing on the shelf')
eq(d.right.tabs[0].panels.slice(-4), ['screenTime', 'pomodoro', 'todo', 'notepad'], 'feature panels follow in the controls tab even when off (they show once the feature is on)')
const c = P.migrate(['calendar', 'quickToggles', 'media', 'notifications'], {})
once(c, 'custom'); eq(tabs(c).r, ['calendar+quickToggles+media+notifications+screenTime+pomodoro+todo+notepad'], 'custom order kept, feature panels after')
eq(c.shelf, ['systemButtons', 'quickSliders', 'networkDetail', 'systemInfo'].sort((x, y) => P.PANEL_IDS.indexOf(x) - P.PANEL_IDS.indexOf(y)), 'unlisted on the shelf')
const n = P.migrate(['systemButtons', 'calendar', 'media'], {})
once(n, 'notifications off'); eq(tabs(n), { l: ['ai', 'translator', 'notifications'], r: ['systemButtons+calendar+media+screenTime+pomodoro+todo+notepad'] }, 'notifications moves to a left tab')
eq(n.left.tabs[2].name, 'Notifications', 'named Notifications')
const nm = P.migrate(['systemButtons'], {})
eq(tabs(nm).l, ['ai', 'translator', 'notifications', 'media'], 'media and notifications both off')
const f = P.migrate(['systemButtons', 'todo'], { screenTime: true, pomodoro: true, todo: true })
once(f, 'features'); eq(tabs(f).r, ['systemButtons+todo+screenTime+pomodoro+notepad'], 'listed order, then the other feature panels appended')
eq(P.migrate(['systemButtons', 'todo'], {}).shelf.includes('todo'), false, 'a listed feature panel stays in the tab, off or not')
eq(tabs(P.migrate([], {})).r, ['screenTime+pomodoro+todo+notepad'], 'nothing listed: only the feature panels on the right'); once(P.migrate([], {}), 'empty')
a(P.isMigrated({ left: { tabs: [{ name: 'x', panels: ['ai'] }] } }) && !P.isMigrated({ left: { tabs: [] }, right: { tabs: [] }, known: [] }), 'a model with tabs counts as migrated')
once(P.migrate(['calendar', 'calendar', 'bogus', 'ai'], {}), 'dupes/bogus/ai in enabledWidgets')

// mutations keep every panel once
const base = d
let m = P.movePanel(base, 'calendar', 'left', 0, 0); once(m, 'move'); eq(tabs(m).l[0], 'calendar+ai', 'moved across sides to a left tab')
a(m.right.tabs[0].panels.indexOf('calendar') < 0, 'removed from the old tab')
m = P.movePanel(base, 'todo', 'right', 0); once(m, 'shelf to tab'); a(m.right.tabs[0].panels.slice(-1)[0] === 'todo' && !m.shelf.includes('todo'), 'shelf panel joins at the end')
m = P.movePanel(base, 'ai', 'left', 1, 5); eq(tabs(m).l, ['translator+ai'], 'only panel of its tab moved: tab removed, target tab kept')
eq(m.left.active, 0, 'active follows the target tab')
m = P.movePanel(base, 'systemButtons', 'right', 0, 99); eq(tabs(m).r[0].split('+')[0], 'quickSliders', 'within a tab: at past the end'); a(m.right.tabs[0].panels.slice(-1)[0] === 'systemButtons', 'goes to the end')
m = P.movePanel(base, 'networkDetail', 'right', 0, 0); eq(m.right.tabs[0].panels.slice(0, 2), ['networkDetail', 'systemButtons'], 'within a tab: to the front')
m = P.movePanel(base, 'systemButtons', 'right', 0, 2); eq(m.right.tabs[0].panels.slice(0, 3), ['quickSliders', 'systemButtons', 'quickToggles'], 'within a tab: forward move accounts for its own removal')
a(P.movePanel(base, 'ai', 'left', 9, 0) === null && P.movePanel(base, 'bogus', 'left', 0) === null && P.movePanel(base, 'ai', 'top', 0) === null, 'bad tab/id/side refused')
const before = JSON.stringify(base); P.movePanel(base, 'ai', 'right', 0); a(JSON.stringify(base) === before, 'input not mutated')
m = P.newTab(base, 'calendar', 'left', 1); once(m, 'newTab'); eq(tabs(m).l, ['ai', 'calendar', 'translator'], 'new tab at position'); eq(m.left.active, 1, 'new tab active')
m = P.newTab(base, 'todo', 'right'); eq(tabs(m).r[1], 'todo', 'new tab from the shelf, at the end')
m = P.newTab(base, 'ai', 'right', 0); once(m, 'newTab solo'); eq(tabs(m), { l: ['translator'], r: ['ai', base.right.tabs[0].panels.join('+')] }, 'a sole panel can become a tab on the other side')
m = P.leaveOut(base, 'media'); once(m, 'leaveOut'); a(m.shelf.includes('media') && !m.right.tabs[0].panels.includes('media'), 'to the shelf')
m = P.leaveOut(base, 'ai'); a(tabs(m).l.join() === 'translator' && m.shelf.includes('ai') && m.left.active === 0, 'sole panel: tab goes, active clamped')
m = P.removeTab(base, 'left', 0); once(m, 'removeTab'); eq(tabs(m).l, ['translator'], 'tab removed'); a(m.shelf.includes('ai'), 'its panels go to the shelf')
a(P.removeTab(base, 'left', 5) === null, 'bad index refused')
m = P.moveTab(base, 'left', 0, 1); eq(tabs(m).l, ['translator', 'ai'], 'moveTab'); eq(m.left.active, 1, 'active follows'); a(P.moveTab(base, 'left', 0, 0) === null, 'noop refused')
m = P.renameTab(base, 'left', 0, '  Assistant of very long names indeed  '); eq(m.left.tabs[0].name, 'Assistant of very long n', 'rename trims and caps at 24')
m = P.renameTab(base, 'left', 0, '  '); eq(m.left.tabs[0].name, 'AI', 'blank rename falls back')
m = P.setTabIcon(base, 'right', 0, 'star'); eq(m.right.tabs[0].icon, 'star', 'setTabIcon'); eq(P.setTabIcon(base, 'right', 0, '').right.tabs[0].icon, 'power_settings_new', 'blank icon falls back')
// a long random walk never loses or doubles a panel
let w = base, seed = 7; const rnd = k => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % k
for (let i = 0; i < 400; i++) {
    const id = P.PANEL_IDS[rnd(P.PANEL_IDS.length)], side = ['left', 'right'][rnd(2)], nt = w[side].tabs.length
    const r = [() => P.movePanel(w, id, side, rnd(nt + 1), rnd(6) - 1), () => P.newTab(w, id, side, rnd(nt + 2) - 1), () => P.leaveOut(w, id),
        () => P.removeTab(w, side, rnd(nt + 1)), () => P.moveTab(w, side, rnd(nt + 1), rnd(nt + 1))][rnd(5)]()
    if (r) { w = r; once(w, 'walk ' + i) }
}

// clampSizes
eq(P.clampSizes({ a: 10, b: 900, c: 'x', d: 300, e: 50 }, { a: { min: 120, max: 800 }, b: { min: 120, max: 800 }, e: { min: 0, max: 80 } }), { a: 120, b: 800, d: 300, e: 50 }, 'clampSizes')
eq(P.clampSizes(null, null), {}, 'clampSizes null')

// Config.qml's default is the "never migrated" sentinel, so first run migrates once.
const cfg = fs.readFileSync(path.join(__dirname, '../../modules/common/Config.qml'), 'utf8')
const lit = cfg.match(/property var panels: (\(\{[^\n]*\}\))/)
a(lit, 'Config.qml has sidebar.panels'); a(!P.isMigrated(new Function('return ' + lit[1])()), 'Config default is unmigrated')
console.log('panel model: ok')

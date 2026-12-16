.pragma library
// Editing a bar's groups (Settings and the in-bar right-click menu share this).
// Pure: callers write the result with Config.setNestedValue(`bars.${i}.groups`, …).

.import "BarLayout.js" as BarLayout

// A deep copy of the bar's groups, migrating legacy modules on first edit.
function editable(barConfig) {
    var groups = (barConfig && barConfig.groups && barConfig.groups.length) ? barConfig.groups
        : BarLayout.groupsFromModules(barConfig ? barConfig.modules : null);
    return JSON.parse(JSON.stringify(groups));
}

function patch(groups, id, fields) {
    return groups.map(function (g) {
        if (g.id !== id) return g;
        var c = JSON.parse(JSON.stringify(g));
        for (var k in fields) { if (fields[k] === undefined) delete c[k]; else c[k] = fields[k]; }
        return c;
    });
}

// Move a module to a group (at index, default end); no-op onto itself.
function moveModule(groups, moduleId, fromId, toId, index) {
    var out = JSON.parse(JSON.stringify(groups));
    var from = out.filter(function (g) { return g.id === fromId; })[0];
    var to = out.filter(function (g) { return g.id === toId; })[0];
    if (!from || !to) return out;
    var i = from.modules.indexOf(moduleId);
    if (i < 0) return out;
    from.modules.splice(i, 1);
    var at = index === undefined || index < 0 || index > to.modules.length ? to.modules.length : index;
    to.modules.splice(at, 0, moduleId);
    return out;
}

function addGroup(groups, zone) {
    var n = 1, ids = groups.map(function (g) { return g.id; });
    while (ids.indexOf("group" + n) >= 0) n++;
    return groups.concat([{ id: "group" + n, zone: zone || "end", modules: [], attached: true }]);
}

// Removing a group hands its modules to the first remaining group in its zone
// (or the first group), so nothing silently disappears.
function removeGroup(groups, id) {
    var gone = groups.filter(function (g) { return g.id === id; })[0];
    var rest = JSON.parse(JSON.stringify(groups.filter(function (g) { return g.id !== id; })));
    if (!gone || rest.length === 0) return gone ? groups : rest;
    var heir = rest.filter(function (g) { return g.zone === gone.zone; })[0] || rest[0];
    heir.modules = heir.modules.concat(gone.modules || []);
    return rest;
}

// ── In-bar drag (BarContent) ──
// On-screen order is zone order, then array order within a zone (BarLayout.place).
var ZONES = ["start", "center", "end"];

// Where a drop between groups lands: { zone, before } (before = a group id, or "" for the end of
// the zone). rects: the shown groups in on-screen order, [{ gid, zone, from, to }] along the bar.
// The groups either side of the pointer (by their middles) decide; between two zones the nearer
// one wins, unless a zone with nothing shown lies between them and the pointer is in its third.
function gapSlot(rects, at, length) {
    var L = null, R = null;
    for (var i = 0; i < rects.length; i++) {
        if ((rects[i].from + rects[i].to) / 2 <= at) L = rects[i];
        else { R = rects[i]; break; }
    }
    var third = at < length / 3 ? "start" : at > length * 2 / 3 ? "end" : "center";
    if (!L && !R) return { zone: third, before: "" };
    // At a far edge with that edge's zone empty: a new group in it.
    if (!L) return third === "start" && R.zone !== "start" ? { zone: "start", before: "" } : { zone: R.zone, before: R.gid };
    if (!R) return third === "end" && L.zone !== "end" ? { zone: "end", before: "" } : { zone: L.zone, before: "" };
    if (L.zone === R.zone) return { zone: L.zone, before: R.gid };
    var t = ZONES.indexOf(third);
    if (t > ZONES.indexOf(L.zone) && t < ZONES.indexOf(R.zone)) return { zone: third, before: "" };
    return at - L.to <= R.from - at ? { zone: L.zone, before: "" } : { zone: R.zone, before: R.gid };
}

// Insert group g at slot (out is mutated): before its group, else after the zone's last group,
// else ahead of the first group of a later zone.
function _insert(out, g, slot) {
    var i, at = -1;
    for (i = 0; i < out.length && slot.before; i++) if (out[i].id === slot.before) { at = i; break; }
    if (at < 0) for (i = out.length - 1; i >= 0; i--) if (out[i].zone === slot.zone) { at = i + 1; break; }
    if (at < 0) for (i = 0; i < out.length; i++) if (ZONES.indexOf(out[i].zone) > ZONES.indexOf(slot.zone)) { at = i; break; }
    if (at < 0) at = out.length;
    g.zone = slot.zone;
    out.splice(at, 0, g);
    return out;
}

function moveGroup(groups, gid, slot) {
    var out = JSON.parse(JSON.stringify(groups));
    var i = out.map(function (g) { return g.id; }).indexOf(gid);
    if (i < 0 || slot.before === gid) return out;
    var g = out.splice(i, 1)[0];
    return _insert(out, g, slot);
}

// A group that a drag emptied goes (it would only sit invisibly in the bar).
function dropEmpty(groups, id) {
    return groups.filter(function (g) { return g.id !== id || (g.modules || []).length > 0; });
}

// The module leaves its group for a new one at slot.
function spawnGroup(groups, moduleId, fromId, slot) {
    var out = JSON.parse(JSON.stringify(groups));
    var from = out.filter(function (g) { return g.id === fromId; })[0];
    if (!from || from.modules.indexOf(moduleId) < 0) return out;
    from.modules.splice(from.modules.indexOf(moduleId), 1);
    var id = addGroup(out, slot.zone)[out.length].id;
    return dropEmpty(_insert(out, { id: id, zone: slot.zone, modules: [moduleId], attached: true }, slot), fromId);
}

// Modules whose length along the bar can be set by dragging (bars[i].moduleWidths, px: the
// length along the bar, so a height on a vertical bar), with their limits; def is the length they
// had before it could be set (defV on a vertical bar, where that differs).
var WIDTHS = { activeWindow: { min: 80, max: 600, def: 300, defV: 160 }, media: { min: 60, max: 400, def: 150 } };
function clampWidth(id, px) {
    var w = WIDTHS[id];
    return w ? Math.round(Math.max(w.min, Math.min(w.max, px))) : null;
}
function defWidth(id, vertical) {
    var w = WIDTHS[id];
    return w ? (vertical && w.defV !== undefined ? w.defV : w.def) : null;
}

// ── Group lengths (groups[k].length, px along the bar) ──
var GROUP_MAX = 0.6;   // of the bar's length
// A dragged length: at least the group's content, at most GROUP_MAX of the bar (or the content,
// if that is longer).
function clampLength(px, natural, along) {
    return Math.round(Math.max(natural, Math.min(along * GROUP_MAX, px)));
}
// What each group adds past its content to reach its length, so the groups fit the bar:
// opts { length, padding, spacing }, groups [{ id, natural, length }] (natural 0: not shown).
// Lengths are capped (clampLength); if the groups still overflow, every group's extra shrinks by
// the same share, down to its content (past that the bar's squeeze acts). Returns { id: px }.
function fitLengths(opts, groups) {
    var out = {}, live = groups.filter(function (g) { return g.natural > 0; });
    var used = 2 * (opts.padding || 0) + (opts.spacing || 0) * Math.max(0, live.length - 1), extra = 0;
    live.forEach(function (g) {
        var want = g.length > 0 ? clampLength(g.length, g.natural, opts.length) : g.natural;
        out[g.id] = want - g.natural;
        used += g.natural; extra += out[g.id];
    });
    var room = opts.length - used, k = extra > 0 && room < extra ? Math.max(0, room) / extra : 1;
    for (var id in out) out[id] = Math.floor(out[id] * k);
    return out;
}
// Every saved size gone: groups without a length (the module lengths are a separate key).
function resetLengths(groups) {
    return groups.map(function (g) { return patch([g], g.id, { length: undefined })[0]; });
}

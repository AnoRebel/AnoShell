.pragma library

// Bar form geometry (bar-forms spec, design D12e). Pure functions over one
// axis: "pos"/"len" run along the bar, "off" is the distance from the screen
// edge. The caller animates group positions and each group's `sep` (0 =
// attached to the bar body, 1 = its own island); bodies() is evaluated on the
// live values every frame, so attach/detach is continuous.

var FORMS = ["full", "fit", "islands", "notch"];

function formOf(f) {
    return FORMS.indexOf(f) >= 0 ? f : "full";
}

// Default groups from the legacy modules.{left,center,right} lists.
function groupsFromModules(modules) {
    var m = modules || {};
    return [
        { id: "start", zone: "start", modules: m.left || [], attached: true },
        { id: "center", zone: "center", modules: m.center || [], attached: true },
        { id: "end", zone: "end", modules: m.right || [], attached: true }
    ];
}

// Each group's separation target: islands detaches everything, otherwise the
// group's own attached flag decides.
function sepTarget(form, group) {
    return formOf(form) === "islands" || group.attached === false ? 1 : 0;
}

// Target positions along the axis.
//   opts: { length, padding, spacing, form, margin, hole }
//   groups: [{ id, zone, len, flex, extra }] (empty groups have len 0 and are skipped;
//   extra: a centre group's length past its content, given up first)
// Returns { id: pos }.
function place(opts, groups) {
    var L = opts.length, p = opts.padding, s = opts.spacing;
    var form = formOf(opts.form);
    var out = {};
    var live = groups.filter(function (g) { return g.len > 0; });
    if (form === "notch") {
        // Everything packed together and centred: the body shrinks to it.
        var order = ["start", "center", "end"];
        var packed = [];
        order.forEach(function (z) { live.forEach(function (g) { if (g.zone === z) packed.push(g); }); });
        var total = packed.reduce(function (a, g) { return a + g.len; }, 0) + s * Math.max(0, packed.length - 1);
        var x = (L - total) / 2;
        packed.forEach(function (g) { out[g.id] = x; x += g.len + s; });
        return out;
    }
    // Floating forms keep their margin from the ends too (islands sat 2 px
    // from the frame band).
    var inset = form === "fit" || form === "islands" ? opts.margin || 0 : 0;
    var x0 = inset + p;
    live.forEach(function (g) { if (g.zone === "start") { out[g.id] = x0; x0 += g.len + s; } });
    var x1 = L - inset - p;
    live.slice().reverse().forEach(function (g) { if (g.zone === "end") { x1 -= g.len; out[g.id] = x1; x1 -= s; } });
    var mids = live.filter(function (g) { return g.zone === "center"; });
    var midTotal = mids.reduce(function (a, g) { return a + g.len; }, 0) + s * Math.max(0, mids.length - 1);
    var xm = (L - midTotal) / 2;
    // Centre groups longer than their content (g.extra: px of length past it, groups[k].length)
    // give that up first: down to what fits centred between the start and end groups and clear
    // of a pill hole, or beside the hole. Only then do the squeeze and $hideCenter below act, so
    // a centre group's length never hides it or runs over its neighbours. The px given show in
    // $squeeze, as for the window title.
    var cx = mids.reduce(function (a, g) { return a + (g.extra || 0); }, 0);
    if (cx > 0) {
        var room = Math.min(L - 2 * x0, 2 * x1 - L);
        var hh = opts.hole;
        if (hh) room = Math.max(Math.min(room, Math.max(2 * (hh[0] - s) - L, L - 2 * (hh[1] + s))),
                                x1 - (hh[1] + s), (hh[0] - s) - x0);
        var over = Math.min(cx, midTotal - Math.max(0, room));
        if (over > 0) {
            var given = {};
            var r0 = place(opts, groups.map(function (g) {
                if (g.zone !== "center" || !(g.extra > 0) || !(g.len > 0)) return g;
                var d = Math.round(over * g.extra / cx * 1000) / 1000; given[g.id] = d;
                return { id: g.id, zone: g.zone, len: g.len - d, flex: g.flex };   // no extra left
            }));
            var sq0 = r0.$squeeze || {};
            for (var k0 in given) sq0[k0] = (sq0[k0] || 0) + given[k0];
            r0.$squeeze = sq0;
            return r0;
        }
    }
    // A pill inside the bar (opts.hole = [from, to] along the bar): the
    // centre groups move just past it instead of running under it, to the
    // side that has room (after it first). Without room, groups that can give
    // way (g.flex: px a module like the window title can shrink) squeeze on
    // the start side, then the end side: the result carries $squeeze
    // ({id: px}). Still no room: $hideCenter.
    var h = opts.hole;
    if (h && midTotal > 0 && xm < h[1] + s && xm + midTotal > h[0] - s) {
        var after = x1 - (h[1] + s), before = (h[0] - s) - x0;
        if (after >= midTotal) xm = h[1] + s;
        else if (before >= midTotal) xm = h[0] - s - midTotal;
        else {
            var zones = [["start", before], ["end", after]];
            for (var i = 0; i < zones.length; i++) {
                var z = zones[i][0], need = midTotal - zones[i][1];
                var flex = live.reduce(function (a, g) { return a + (g.zone === z ? g.flex || 0 : 0); }, 0);
                if (flex < need) continue;
                var sq = {};
                var squeezed = groups.map(function (g) {
                    if (g.zone !== z || !g.flex || need <= 0) return g;
                    var d = Math.min(g.flex, need); need -= d; sq[g.id] = d;
                    return { id: g.id, zone: g.zone, len: g.len - d };
                });
                var r = place(opts, squeezed);
                r.$squeeze = sq;
                return r;
            }
            out.$hideCenter = true;
        }
    }
    // A start or end zone running into the centre groups: its flexible modules (the window
    // title) give way by the overlap, as for the pill.
    if (mids.length && !out.$hideCenter) {
        var give = {}, any = false;
        [["start", x0 - xm], ["end", xm + midTotal - x1]].forEach(function (z) {
            var need = z[1];
            live.forEach(function (g) {
                if (g.zone !== z[0] || !g.flex || need <= 0) return;
                var d = Math.min(g.flex, need); need -= d; give[g.id] = d; any = true;
            });
        });
        if (any) {
            var r = place(opts, groups.map(function (g) {
                return give[g.id] ? { id: g.id, zone: g.zone, len: g.len - give[g.id] } : g;
            }));
            var both = r.$squeeze || {};
            for (var k in give) both[k] = (both[k] || 0) + give[k];
            r.$squeeze = both;
            return r;
        }
    }
    mids.forEach(function (g) { out[g.id] = xm; xm += g.len + s; });
    return out;
}

// Bodies from live geometry.
//   opts: { length, padding, form, gap, islandPad, margin, minLen, open }
//   live: [{ id, pos, len, sep }]
// Returns [{ pos, len, island, id, sep }]: the attached bar body (possibly split
// into segments around islands) followed by the islands. Separation opens a
// gap of gap*sep on each side of an island; below sep 0.02 the group counts as
// attached so the shapes merge without a sliver.
function bodies(opts, live) {
    var form = formOf(opts.form);
    var L = opts.length, g = opts.gap, ip = opts.islandPad || 0;
    var minLen = opts.minLen || 2 * ip;
    var items = live.filter(function (it) { return it.len > 0; })
                    .sort(function (a, b) { return a.pos - b.pos; });
    var islands = [], attached = [];
    items.forEach(function (it) { (it.sep > 0.02 ? islands : attached).push(it); });

    var span = null;
    var lo = items.length ? items[0].pos - opts.padding : 0;
    var hi = items.length ? items[items.length - 1].pos + items[items.length - 1].len + opts.padding : L;
    // opts.open (0..1, default 1): how far a full or fit body has spread from
    // the groups' own extent to its span, so switching from notch or islands
    // grows the body with the groups instead of snapping it edge to edge.
    var t = opts.open === undefined ? 1 : Math.max(0, Math.min(1, opts.open));
    var blend = function (a, b) { return items.length ? a + (b - a) * t : b; };
    if (form === "full") span = [blend(lo, 0), blend(hi, L)];
    else if (form === "fit") span = [blend(lo, opts.margin || 0), blend(hi, L - (opts.margin || 0))];
    else if (form === "notch" && items.length) span = [lo, hi];
    // islands form: no body, only islands (span stays null).

    var out = [];
    if (span) {
        var holes = islands.map(function (it) {
            var cut = g * Math.min(1, it.sep);
            return [it.pos - ip - cut, it.pos + it.len + ip + cut];
        }).sort(function (a, b) { return a[0] - b[0]; });
        var cur = span[0];
        holes.forEach(function (h) {
            if (h[0] - cur >= minLen) out.push({ pos: cur, len: h[0] - cur, island: false });
            cur = Math.max(cur, h[1]);
        });
        if (span[1] - cur >= minLen) out.push({ pos: cur, len: span[1] - cur, island: false });
    }
    islands.forEach(function (it) {
        out.push({ pos: it.pos - ip, len: it.len + 2 * ip, island: true, id: it.id, sep: Math.min(1, it.sep) });
    });
    return out;
}

// The liquid neck between an island and its neighbours: full while the group
// is still joined, gone once it is fully separated (so a k larger than the gap
// can't keep bridging it).
function neckK(base, sep) {
    var t = Math.max(0, Math.min(1, sep === undefined ? 1 : sep));
    return base * (1 - t);
}

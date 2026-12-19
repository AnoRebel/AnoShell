pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.services
import "ConnectedSurfaceGeometry.js" as SurfaceGeometry
import QtQuick
import Quickshell

/**
 * ConnectedFrame — the whole connected-corners silhouette, drawn in ONE SDF pass.
 *
 * Ported from DMS's `connected_arc.frag`. The shader computes
 *
 *     frame ring = screen box  minus  a rounded inner cutout
 *     silhouette = ring  smin-unioned with each active "chrome" surface
 *
 * where every surface carries per-corner radii AND per-corner junction-fillet
 * radii `k`. Wherever `k > 0` the smooth-minimum yields the CONCAVE ARC that
 * makes the surface look carved out of the frame — analytically, at any DPR, in
 * a single pass. The same pass renders the M3 key + ambient elevation shadow.
 *
 * This replaces the old stacked-opaque-RoundCorner carve, which could not
 * animate, z-fought panel content, and only handled horizontal bars.
 *
 * Feed `surfaces` a list of descriptors in item-local px:
 *     { side: "top"|"bottom"|"left"|"right",
 *       x, y, w, h,                       // the surface body rect
 *       surfaceRadius,                    // its own convex rounding (optional)
 *       omitStartConnector, omitEndConnector }   // flush against a frame corner
 * At most 8 (the shader's slot capacity); extras are dropped.
 */
Item {
    id: root

    /// Radius of the rounded inner cutout — i.e. the screen-corner rounding.
    property real cornerRadius: 18
    /// Thickness of the frame band on each edge. 0 ⇒ the ring collapses to the
    /// four corner arcs, which is the "rounded screen corners only" look.
    property real frameThickness: 0
    /// Junction fillet radius: how far the concave arc reaches where a surface
    /// meets the frame. This is DMS's `connectedRadius`.
    property real connectedRadius: 18
    /// Default convex rounding for a surface's far corners.
    property real surfaceRadius: 12
    property color surfaceColor: Appearance?.colors.colLayer0 ?? "#1C1B1F"
    /// Overall opacity of the silhouette (the shader folds this into alpha).
    property real surfaceOpacity: 1.0

    // The shader derives the shadow from the CHROME surfaces only (the frame ring
    // is excluded — it's the outermost surface, so a ring shadow would just bleed
    // inward over windows). That makes the shadow valid at any frame thickness:
    // the bar/sidebars cast onto the desktop, the ring casts nothing.
    property bool shadowEnabled: (Config.options?.appearance?.shadows?.enable ?? false) && !GameMode.stopShadows
    property real shadowIntensity: Config.options?.appearance?.shadows?.intensity ?? 1.0
    property real shadowOpacity: Config.options?.appearance?.shadows?.opacity ?? 1.0
    property color shadowColor: "#000000"

    /// Up to 8 surface descriptors to fuse into the frame.
    property var surfaces: []

    // Cutout edges in px: left, top, right, bottom. Clamped so a thick frame on
    // a small screen can never invert the cutout.
    // Below 2 px the ring's inner edge moves out past the window (−2 px at 0):
    // a ring of no thickness sat on the window's border, and anti-aliasing
    // drew it as a half-covered line along every free edge (the floating
    // bar's top and bottom rows). Continuous with the real ring at 2 px.
    readonly property real _inset: frameThickness >= 2 ? frameThickness : 2 * frameThickness - 2
    readonly property real _cutL: Math.min(_inset, width / 2)
    readonly property real _cutT: Math.min(_inset, height / 2)
    readonly property real _cutR: Math.max(_cutL, width - Math.min(_inset, width / 2))
    readonly property real _cutB: Math.max(_cutT, height - Math.min(_inset, height / 2))
    readonly property real _cutRadius: Math.max(0, Math.min(cornerRadius,
        Math.floor(Math.min(_cutR - _cutL, _cutB - _cutT) / 2)))

    readonly property int slotCount: 8

    /// Pack the descriptors into the shader's slots, one mat4 per slot whose
    /// columns are rect, corner radii, junction k and (active, 0, 0, 0).
    /// Mirrors DMS FrameWindow._sdfSlots.
    readonly property var _packed: {
        const dpr = Screen.devicePixelRatio || 1
        const src = root.surfaces ?? []
        const ctx = {
            cutL: root._cutL, cutT: root._cutT, cutR: root._cutR, cutB: root._cutB,
            connectedRadius: root.connectedRadius,
            surfaceRadius: root.surfaceRadius,
            dpr: dpr
        }
        const out = []
        for (let i = 0; i < root.slotCount; i++) {
            const s = (i < src.length) ? src[i] : null
            out.push(s ? SurfaceGeometry.packSlot(s, ctx) : SurfaceGeometry.emptySlot())
        }
        const flat = []
        const cut = { cutL: ctx.cutL, cutT: ctx.cutT, cutR: ctx.cutR, cutB: ctx.cutB, width: root.width, height: root.height }
        SurfaceGeometry.fillets(out, cut, flat)
        return SurfaceGeometry.squareFlush(out, flat, cut)
    }

    readonly property var _slots: root._packed.map((p, i) => {
        const r = p.rect, c = p.corner, k = p.k
        const side = (root.surfaces ?? [])[i]?.side ?? "top"
        const vertical = side === "top" || side === "bottom"
        const anchor = side === "top" ? r[1] : side === "bottom" ? r[1] + r[3] : side === "left" ? r[0] : r[0] + r[2]
        const give = p.active ? root._give[i] : 0
        // Qt.matrix4x4 takes rows; the shader reads columns.
        return Qt.matrix4x4(r[0], c[0], k[0], p.active,
                            r[1], c[1], k[1], give,
                            r[2], c[2], k[2], vertical ? 1 : 0,
                            r[3], c[3], k[3], anchor)
    })

    // ── Jelly (appearance.connectedCorners.jelly) ─────────────────────────
    // A surface whose free edge moves gives along its depth and springs back.
    // Ported from Ryoku's BlobRect (GPL-3.0): an underdamped spring toward a
    // target set by the speed, integrated in ≤8 ms steps with implicit
    // damping (stable at any frame time), snapped to rest when invisible.
    // Ryoku stretches a free blob about its centre; these bodies grow out of
    // the band, so the stretch is anchored there (the shader) and in pixels.
    readonly property bool jelly: (Config.options?.appearance?.connectedCorners?.jelly ?? false) && AnimationConfig.continuous
    readonly property real jellyAmount: Math.max(0, Math.min(3, Config.options?.appearance?.connectedCorners?.jellyAmount ?? 1))
    property var _give: [0, 0, 0, 0, 0, 0, 0, 0]   // px past the free edge
    property var _giveVel: [0, 0, 0, 0, 0, 0, 0, 0]
    property var _edge: []                          // free edge last frame
    property real _lastT: 0                         // its time, s
    property int _hitches: 0
    property bool _awake: false
    onJellyChanged: if (!root.jelly) root._rest()
    function _rest() {
        root._awake = false
        root._hitches = 0
        root._edge = []
        root._giveVel = [0, 0, 0, 0, 0, 0, 0, 0]
        if (root._give.some(g => g !== 0)) root._give = [0, 0, 0, 0, 0, 0, 0, 0]
    }
    function _step() {
        const now = Date.now() / 1000, dt = now - root._lastT
        root._lastT = now
        // Frames this slow can't be animated: after a few in a row, rest
        // rather than hold the give frozen on screen.
        root._hitches = dt > 0.1 ? root._hitches + 1 : 0
        if (root._hitches > 3) { root._rest(); return }
        const g = root._give.slice(), v = root._giveVel.slice(), e = root._edge.slice()
        const src = root.surfaces ?? []
        const stiffness = 200, damping = 16
        let moving = false
        for (let i = 0; i < root.slotCount; i++) {
            const p = root._packed[i], side = src[i]?.side ?? "top"
            // inactive, or a detached island (nothing to anchor the stretch to)
            if (!p.active || p.junction === null) { g[i] = 0; v[i] = 0; e[i] = undefined; continue }
            const r = p.rect
            const free = side === "top" ? r[1] + r[3] : side === "bottom" ? r[1] : side === "left" ? r[0] + r[2] : r[0]
            // A first frame, a hitch (> 100 ms) or a jump this fast (a surface
            // swapped into the slot) is not motion: just remember the edge.
            const first = e[i] === undefined || dt > 0.1 || dt <= 0
            // outward speed of the free edge (into the screen is +)
            const out = first ? 0 : (side === "top" || side === "left" ? free - e[i] : e[i] - free) / dt
            const speed = Math.abs(out)
            e[i] = free
            if (first) { moving = true; continue } // measure from the next frame
            // The edge lags its motion (short while growing, long while
            // shrinking) and overshoots when it stops: that ring is the jelly.
            const target = speed > 5 && speed < 8000 ? -Math.max(-24, Math.min(24, out * 0.012)) * root.jellyAmount : 0
            const steps = Math.max(1, Math.ceil(dt / 0.008)), h = Math.min(dt, 0.1) / steps
            const invDamp = 1 / (1 + damping * h)
            for (let s = 0; s < steps; s++) {
                v[i] = (v[i] - stiffness * (g[i] - target) * h) * invDamp
                g[i] += v[i] * h
            }
            if (!isFinite(g[i]) || Math.abs(g[i]) > 200) { g[i] = 0; v[i] = 0 }
            // never more than a third of the body: a body closing to nothing
            // takes its give with it instead of popping at the last frame
            const depth = side === "top" || side === "bottom" ? r[3] : r[2]
            g[i] = Math.max(-depth / 3, Math.min(depth / 3, g[i]))
            if (speed > 5 || Math.abs(g[i]) > 0.25 || Math.abs(v[i]) > 2) moving = true
            else { g[i] = 0; v[i] = 0 }
        }
        root._give = g; root._giveVel = v; root._edge = e
        if (!moving) root._awake = false
    }
    FrameAnimation {
        running: root.jelly && root._awake
        onTriggered: root._step()
    }

    /// Blur that follows the drawn silhouette (ext-background-effect-v1): the
    /// ring (window minus the rounded cutout), every active slot with its own
    /// corner radii, and the concave fillets joining them, so the whole
    /// silhouette is one material.
    // The blur region follows the silhouette at most every 100 ms (and once
    // exactly when it settles): rebuilt every frame, the compositor re-blurs a
    // new region per frame and every sliding panel stutters.
    // A throttled region is stale while things move, and a stale one blurs
    // where the silhouette no longer is (a dark, stair-stepped patch trailing
    // a closing panel or a settling meniscus). So the region only takes what
    // has held still since the previous snapshot: a moving or still-growing
    // surface, or a ring that is retracting, joins once it settles.
    property var _b: ({ cutL: 0, cutT: 0, cutR: width, cutB: height, cutRadius: 0,
        packed: [0, 1, 2, 3, 4, 5, 6, 7].map(() => SurfaceGeometry.emptySlot()), fillets: [] })
    property bool _blurDirty: false
    property bool _blurPending: true    // something is left out until it settles
    property var _prev: null
    function _snapshotBlur() {
        const prev = root._prev, src = root.surfaces ?? []
        const ring = [root._cutL, root._cutT, root._cutR, root._cutB, root._cutRadius]
        const same = (a, b) => !!a && !!b && a.every((v, j) => Math.abs(v - b[j]) < 0.5)
        let pending = false
        const progress = root._packed.map((p, i) => src[i]?.progress ?? 1)
        const still = root._packed.map((p, i) => {
            const held = prev && same(p.rect, prev.packed[i]?.rect) && progress[i] === prev.progress[i]
            // Opening, the body only grows: where it was at the last snapshot is
            // inside where it is now, so it blurs as it slides in instead of
            // showing see-through until it settles. Closing ones wait (they shrink).
            const growing = prev && progress[i] < 1 && (!prev.packed[i]?.active || progress[i] > prev.progress[i])
            const ok = p.active && ((held && progress[i] >= 1) || growing)
            // Wait for it only while it changes: a surface parked part-way
            // (an auto-hidden bar keeps its slot) stays out without polling.
            if (p.active && !held) pending = true
            return ok ? p : SurfaceGeometry.emptySlot()
        })
        const ringStill = prev && same(ring, prev.ring)
        if (!ringStill) pending = true
        root._prev = { packed: root._packed, ring: ring, progress: progress }
        root._blurPending = pending
        const cut = ringStill ? { cutL: ring[0], cutT: ring[1], cutR: ring[2], cutB: ring[3], cutRadius: ring[4] }
            : { cutL: 0, cutT: 0, cutR: root.width, cutB: root.height, cutRadius: 0 }
        root._b = Object.assign(cut, { packed: still, fillets: SurfaceGeometry.fillets(still, { cutL: cut.cutL,
            cutT: cut.cutT, cutR: cut.cutR, cutB: cut.cutB, width: root.width, height: root.height }) })
    }
    Component.onCompleted: blurThrottle.start()
    function _blurChanged() { root._blurDirty = true; if (!blurThrottle.running) blurThrottle.start() }
    on_PackedChanged: { _blurChanged(); if (root.jelly) root._awake = true }
    on_CutRadiusChanged: _blurChanged()
    on_CutLChanged: _blurChanged()
    on_CutTChanged: _blurChanged()
    on_CutRChanged: _blurChanged()
    on_CutBChanged: _blurChanged()
    Timer {
        id: blurThrottle
        interval: 100
        onTriggered: {
            if (!root._blurDirty && !root._blurPending) return
            root._blurDirty = false
            root._snapshotBlur()
            restart() // one more look: changes since, or what is waiting to settle
        }
    }
    readonly property Region blurShape: Region {
        width: root.width; height: root.height
        Region {
            intersection: Intersection.Subtract
            x: root._b.cutL; y: root._b.cutT
            width: root._b.cutR - root._b.cutL; height: root._b.cutB - root._b.cutT
            radius: root._b.cutRadius
        }
        SlotRegion { p: root._b.packed[0] }
        SlotRegion { p: root._b.packed[1] }
        SlotRegion { p: root._b.packed[2] }
        SlotRegion { p: root._b.packed[3] }
        SlotRegion { p: root._b.packed[4] }
        SlotRegion { p: root._b.packed[5] }
        SlotRegion { p: root._b.packed[6] }
        SlotRegion { p: root._b.packed[7] }
        FilletRegion { f: root._b.fillets[0] }
        FilletRegion { f: root._b.fillets[1] }
        FilletRegion { f: root._b.fillets[2] }
        FilletRegion { f: root._b.fillets[3] }
        FilletRegion { f: root._b.fillets[4] }
        FilletRegion { f: root._b.fillets[5] }
        FilletRegion { f: root._b.fillets[6] }
        FilletRegion { f: root._b.fillets[7] }
        FilletRegion { f: root._b.fillets[8] }
        FilletRegion { f: root._b.fillets[9] }
        FilletRegion { f: root._b.fillets[10] }
        FilletRegion { f: root._b.fillets[11] }
        FilletRegion { f: root._b.fillets[12] }
        FilletRegion { f: root._b.fillets[13] }
        FilletRegion { f: root._b.fillets[14] }
        FilletRegion { f: root._b.fillets[15] }
        // Last: clip the union to the window. A slot moving out of the window
        // leaves a region partly or wholly offscreen, which Hyprland can treat
        // as unrestricted blur over the whole surface (tide-island 81c67bd).
        Region { intersection: Intersection.Intersect; width: root.width; height: root.height }
    }
    // k×k square minus the circle the fillet is tangent to.
    component FilletRegion: Region {
        property var f
        intersection: Intersection.Combine
        x: f ? f.x : 0; y: f ? f.y : 0
        width: f ? f.w : 0; height: f ? f.h : 0
        Region {
            shape: RegionShape.Ellipse
            intersection: Intersection.Subtract
            x: f ? f.cx - f.r : 0; y: f ? f.cy - f.r : 0
            width: f ? f.r * 2 : 0; height: f ? f.r * 2 : 0
        }
    }
    component SlotRegion: Region {
        property var p
        intersection: Intersection.Combine
        x: p.active ? p.rect[0] : 0; y: p.active ? p.rect[1] : 0
        width: p.active ? p.rect[2] : 0; height: p.active ? p.rect[3] : 0
        topLeftRadius: p.corner[0]; topRightRadius: p.corner[1]
        bottomRightRadius: p.corner[2]; bottomLeftRadius: p.corner[3]
    }

    ShaderEffect {
        anchors.fill: parent
        // The shader emits premultiplied-alpha coverage; it must composite over
        // the (transparent) layershell surface rather than replace it.
        blending: true
        fragmentShader: Qt.resolvedUrl(Quickshell.shellPath("shaders/qsb/connected_arc.frag.qsb"))

        property real widthPx: width
        property real heightPx: height
        property real cutoutRadius: root._cutRadius
        property vector4d cutout: Qt.vector4d(root._cutL, root._cutT, root._cutR, root._cutB)

        // Straight (non-premultiplied) rgba; .a is the overall silhouette opacity.
        property vector4d surfaceColor: Qt.vector4d(
            root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b, root.surfaceOpacity)
        // .a == 0 disables BOTH shadow terms in the shader.
        property vector4d shadowColor: Qt.vector4d(
            root.shadowColor.r, root.shadowColor.g, root.shadowColor.b,
            root.shadowEnabled ? 0.30 * root.shadowOpacity : 0)
        // key: x=blur px, y=spread px, zw=offset px
        property vector4d shadowParam: Qt.vector4d(12 * root.shadowIntensity, 0, 0, 3)
        // ambient: x=blur px, y=spread px, z=alpha
        property vector4d ambientParam: Qt.vector4d(
            20 * root.shadowIntensity, 0, root.shadowEnabled ? 0.15 * root.shadowOpacity : 0, 0)

        property matrix4x4 slot0: root._slots[0]
        property matrix4x4 slot1: root._slots[1]
        property matrix4x4 slot2: root._slots[2]
        property matrix4x4 slot3: root._slots[3]
        property matrix4x4 slot4: root._slots[4]
        property matrix4x4 slot5: root._slots[5]
        property matrix4x4 slot6: root._slots[6]
        property matrix4x4 slot7: root._slots[7]

        // The look's texture, static on the frame (the frame spans the screen,
        // so it isn't tied to hovering one surface).
        readonly property var _tex: Looks.current.texture ?? null
        readonly property real _k: { const p = _tex?.params ?? {}; return p.strength ?? p.grain ?? p.light ?? 0.2 }
        property real texMode: (Config.options?.appearance?.lookTextures ?? true)
            ? (({ caustics: 1, paper_grain: 2, ink_bleed: 2, grid_scan: 3, clay_soft: 4 })[_tex?.shader] ?? 0) : 0
        property real texStrength: _k
        property real texParam: _tex?.params?.spacing ?? 24
        readonly property color _tint: ColorUtils.mix(Appearance.colors.colPrimary, Appearance.colors.colOnSurface, 0.5)
        property vector4d texTint: Qt.vector4d(_tint.r, _tint.g, _tint.b, 1)
        property vector4d texShade: Qt.vector4d(Appearance.m3colors.m3shadow.r, Appearance.m3colors.m3shadow.g, Appearance.m3colors.m3shadow.b, 1)
        // Glass (appearance.glass): an edge light on the silhouette.
        readonly property color _glassLight: ColorUtils.mix(Appearance.colors.colOnSurface, Appearance.colors.colPrimary, 0.7)
        property vector4d glassEdge: Qt.vector4d(_glassLight.r, _glassLight.g, _glassLight.b, Glass.enabled ? Glass.edgeLight : 0)
        // appearance.border: one outline around the whole fused shape.
        readonly property color _outline: Appearance.borders.color
        property vector4d outline: Qt.vector4d(_outline.r, _outline.g, _outline.b, Appearance.borders.forStroke(Looks.current.shape?.stroke))
    }
}

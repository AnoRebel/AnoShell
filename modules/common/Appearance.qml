import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.services
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property QtObject m3colors
    property QtObject animation
    property QtObject animationCurves
    property QtObject colors
    property QtObject rounding
    property QtObject font
    property QtObject sizes
    property QtObject glassTokens
    property string syntaxHighlightingTheme

    // Transient theme preview overlay. When non-null, StaticThemeLoader
    // applies these tokens INSTEAD of reading from the configured
    // `appearance.theme.name` path. Used by AppearanceConfig's theme
    // grid hover-preview so disk writes don't fire on every cell-enter.
    //
    // Contract:
    //   - Set to a parsed-JSON theme object (same shape as files in
    //     assets/themes/) to preview that theme.
    //   - Set to null or {} to clear the preview (revert to the
    //     committed static theme or Material You).
    //   - Click-commit must clear previewTokens synchronously *before*
    //     calling Config.setNestedValue to avoid a stale-preview tick.
    property var previewTokens: null

    // ═══════════════════════════════════════════════════════════════════════
    // Wallpaper-based transparency (Material You dynamic transparency)
    // ═══════════════════════════════════════════════════════════════════════
    ColorQuantizer {
        id: wallColorQuant
        property string wallpaperPath: Config.options.background.wallpaperPath
        property bool wallpaperIsVideo: FileUtils.isVideo(wallpaperPath)
        // A video is measured by its still (anod's palette cache).
        property string videoStill: ""
        onWallpaperPathChanged: {
            videoStill = ""
            if (!wallpaperIsVideo) return
            const want = wallpaperPath
            Anod.call("palette.get", { path: want }, (res) => { if (want === wallpaperPath && res?.still) videoStill = res.still })
        }
        source: FileUtils.fileUrl(wallpaperIsVideo ? videoStill : wallpaperPath)
        depth: 0
        rescaleSize: 10
    }
    property real wallpaperVibrancy: (wallColorQuant.colors[0]?.hslSaturation + wallColorQuant.colors[0]?.hslLightness) / 2
    property real autoBackgroundTransparency: {
        let x = wallpaperVibrancy;
        let y = 0.5768 * (x * x) - 0.759 * (x) + 0.2896;
        return Math.max(0, Math.min(0.22, y)) - 0.12 * (m3colors.darkmode ? 0 : 1);
    }
    property real autoContentTransparency: 0.9
    // Optional-chained throughout: during initial load these bindings fire
    // before Config.options.appearance.transparency is populated, and an
    // undefined here NaN-poisons the entire colLayer* color pipeline (bar
    // backgrounds vanish). Default to a fully opaque, non-automatic state.
    readonly property var _transparency: Config?.options?.appearance?.transparency
    property real backgroundTransparency: (_transparency?.enable ?? false)
        ? ((_transparency?.automatic ?? false) ? autoBackgroundTransparency : (_transparency?.backgroundTransparency ?? 0))
        : 0
    property real contentTransparency: (_transparency?.automatic ?? false) ? autoContentTransparency : (_transparency?.contentTransparency ?? 0)

    // ═══════════════════════════════════════════════════════════════════════
    // Material Design 3 Color Tokens (defaults — overridden by MaterialThemeLoader)
    // ═══════════════════════════════════════════════════════════════════════
    m3colors: QtObject {
        property bool darkmode: Config?.options.appearance.colors.darkMode ?? true
        property bool transparent: false
        property color m3background: "#141313"
        property color m3onBackground: "#e6e1e1"
        property color m3surface: "#141313"
        property color m3surfaceDim: "#141313"
        property color m3surfaceBright: "#3a3939"
        property color m3surfaceContainerLowest: "#0f0e0e"
        property color m3surfaceContainerLow: "#1c1b1c"
        property color m3surfaceContainer: "#201f20"
        property color m3surfaceContainerHigh: "#2b2a2a"
        property color m3surfaceContainerHighest: "#363435"
        property color m3onSurface: "#e6e1e1"
        property color m3surfaceVariant: "#49464a"
        property color m3onSurfaceVariant: "#cbc5ca"
        property color m3inverseSurface: "#e6e1e1"
        property color m3inverseOnSurface: "#313030"
        property color m3outline: "#948f94"
        property color m3outlineVariant: "#49464a"
        property color m3shadow: "#000000"
        property color m3scrim: "#000000"
        property color m3surfaceTint: "#cbc4cb"
        property color m3primary: "#cbc4cb"
        property color m3onPrimary: "#322f34"
        property color m3primaryContainer: "#2d2a2f"
        property color m3onPrimaryContainer: "#bcb6bc"
        property color m3inversePrimary: "#615d63"
        property color m3secondary: "#cac5c8"
        property color m3onSecondary: "#323032"
        property color m3secondaryContainer: "#4d4b4d"
        property color m3onSecondaryContainer: "#ece6e9"
        property color m3tertiary: "#d1c3c6"
        property color m3onTertiary: "#372e30"
        property color m3tertiaryContainer: "#31292b"
        property color m3onTertiaryContainer: "#c1b4b7"
        property color m3error: "#ffb4ab"
        property color m3onError: "#690005"
        property color m3errorContainer: "#93000a"
        property color m3onErrorContainer: "#ffdad6"
        property color m3primaryFixed: "#e7e0e7"
        property color m3primaryFixedDim: "#cbc4cb"
        property color m3onPrimaryFixed: "#1d1b1f"
        property color m3onPrimaryFixedVariant: "#49454b"
        property color m3secondaryFixed: "#e6e1e4"
        property color m3secondaryFixedDim: "#cac5c8"
        property color m3onSecondaryFixed: "#1d1b1d"
        property color m3onSecondaryFixedVariant: "#484648"
        property color m3tertiaryFixed: "#eddfe1"
        property color m3tertiaryFixedDim: "#d1c3c6"
        property color m3onTertiaryFixed: "#211a1c"
        property color m3onTertiaryFixedVariant: "#4e4447"
        property color m3success: "#B5CCBA"
        property color m3onSuccess: "#213528"
        property color m3successContainer: "#374B3E"
        property color m3onSuccessContainer: "#D1E9D6"
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Layered Color System (L0-L4 with hover/active states)
    // ═══════════════════════════════════════════════════════════════════════
    colors: QtObject {
        property color colSubtext: m3colors.m3outline
        // Layer 0. transparentize(c, a) sets alpha a, so a transparency t is 1 - t.
        property color colLayer0Base: ColorUtils.mix(m3colors.m3background, m3colors.m3primary, Config.options.appearance.extraBackgroundTint ? 0.99 : 1)
        property color colLayer0: ColorUtils.transparentize(colLayer0Base, 1 - root.backgroundTransparency)
        property color colOnLayer0: m3colors.m3onBackground
        property color colLayer0Hover: ColorUtils.mix(colLayer0, colOnLayer0, 0.9)
        property color colLayer0Active: ColorUtils.mix(colLayer0, colOnLayer0, 0.8)
        property color colLayer0Border: ColorUtils.mix(root.m3colors.m3outlineVariant, colLayer0, 0.4)
        // Layer 1
        property color colLayer1Base: m3colors.m3surfaceContainerLow
        property color colLayer1: ColorUtils.solveOverlayColor(colLayer0Base, colLayer1Base, 1 - root.contentTransparency)
        property color colOnLayer1: m3colors.m3onSurfaceVariant
        property color colOnLayer1Inactive: ColorUtils.mix(colOnLayer1, colLayer1, 0.45)
        property color colLayer1Hover: ColorUtils.transparentize(ColorUtils.mix(colLayer1, colOnLayer1, 0.92), 1 - root.contentTransparency)
        property color colLayer1Active: ColorUtils.transparentize(ColorUtils.mix(colLayer1, colOnLayer1, 0.85), 1 - root.contentTransparency)
        // Layer 2
        property color colLayer2Base: m3colors.m3surfaceContainer
        property color colLayer2: ColorUtils.solveOverlayColor(colLayer1Base, colLayer2Base, 1 - root.contentTransparency)
        property color colLayer2Hover: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, colOnLayer2, 0.90), 1 - root.contentTransparency)
        property color colLayer2Active: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, colOnLayer2, 0.80), 1 - root.contentTransparency)
        property color colLayer2Disabled: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, m3colors.m3background, 0.8), 1 - root.contentTransparency)
        property color colOnLayer2: m3colors.m3onSurface
        property color colOnLayer2Disabled: ColorUtils.mix(colOnLayer2, m3colors.m3background, 0.4)
        // Layer 3
        property color colLayer3Base: m3colors.m3surfaceContainerHigh
        property color colLayer3: ColorUtils.solveOverlayColor(colLayer2Base, colLayer3Base, 1 - root.contentTransparency)
        property color colLayer3Hover: ColorUtils.solveOverlayColor(colLayer2Base, ColorUtils.mix(colLayer3Base, colOnLayer3, 0.90), 1 - root.contentTransparency)
        property color colLayer3Active: ColorUtils.solveOverlayColor(colLayer2Base, ColorUtils.mix(colLayer3Base, colOnLayer3, 0.80), 1 - root.contentTransparency)
        property color colOnLayer3: m3colors.m3onSurface
        // Layer 4
        property color colLayer4Base: m3colors.m3surfaceContainerHighest
        property color colLayer4: ColorUtils.solveOverlayColor(colLayer3Base, colLayer4Base, 1 - root.contentTransparency)
        property color colLayer4Hover: ColorUtils.solveOverlayColor(colLayer3Base, ColorUtils.mix(colLayer4Base, colOnLayer4, 0.90), 1 - root.contentTransparency)
        property color colLayer4Active: ColorUtils.solveOverlayColor(colLayer3Base, ColorUtils.mix(colLayer4Base, colOnLayer4, 0.80), 1 - root.contentTransparency)
        property color colOnLayer4: m3colors.m3onSurface
        // Primary
        property color colPrimary: m3colors.m3primary
        property color colOnPrimary: m3colors.m3onPrimary
        property color colPrimaryHover: ColorUtils.mix(colPrimary, colLayer1Hover, 0.87)
        property color colPrimaryActive: ColorUtils.mix(colPrimary, colLayer1Active, 0.7)
        property color colPrimaryContainer: m3colors.m3primaryContainer
        property color colPrimaryContainerHover: ColorUtils.mix(colPrimaryContainer, colOnPrimaryContainer, 0.9)
        property color colPrimaryContainerActive: ColorUtils.mix(colPrimaryContainer, colOnPrimaryContainer, 0.8)
        property color colOnPrimaryContainer: m3colors.m3onPrimaryContainer
        // Secondary
        property color colSecondary: m3colors.m3secondary
        property color colSecondaryHover: ColorUtils.mix(m3colors.m3secondary, colLayer1Hover, 0.85)
        property color colSecondaryActive: ColorUtils.mix(m3colors.m3secondary, colLayer1Active, 0.4)
        property color colOnSecondary: m3colors.m3onSecondary
        property color colSecondaryContainer: m3colors.m3secondaryContainer
        property color colSecondaryContainerHover: ColorUtils.mix(m3colors.m3secondaryContainer, m3colors.m3onSecondaryContainer, 0.90)
        property color colSecondaryContainerActive: ColorUtils.mix(m3colors.m3secondaryContainer, m3colors.m3onSecondaryContainer, 0.54)
        property color colOnSecondaryContainer: m3colors.m3onSecondaryContainer
        // Tertiary
        property color colTertiary: m3colors.m3tertiary
        property color colTertiaryHover: ColorUtils.mix(m3colors.m3tertiary, colLayer1Hover, 0.85)
        property color colTertiaryActive: ColorUtils.mix(m3colors.m3tertiary, colLayer1Active, 0.4)
        property color colTertiaryContainer: m3colors.m3tertiaryContainer
        property color colOnTertiary: m3colors.m3onTertiary
        property color colOnTertiaryContainer: m3colors.m3onTertiaryContainer
        // Surface
        property color colBackgroundSurfaceContainer: ColorUtils.transparentize(m3colors.m3surfaceContainer, 1 - root.backgroundTransparency)
        property color colSurfaceContainerLow: ColorUtils.solveOverlayColor(m3colors.m3background, m3colors.m3surfaceContainerLow, 1 - root.contentTransparency)
        property color colSurfaceContainer: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainerLow, m3colors.m3surfaceContainer, 1 - root.contentTransparency)
        property color colSurfaceContainerHigh: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainer, m3colors.m3surfaceContainerHigh, 1 - root.contentTransparency)
        property color colSurfaceContainerHighest: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainerHigh, m3colors.m3surfaceContainerHighest, 1 - root.contentTransparency)
        property color colOnSurface: m3colors.m3onSurface
        property color colOnSurfaceVariant: m3colors.m3onSurfaceVariant
        // Misc
        property color colTooltip: m3colors.m3inverseSurface
        property color colOnTooltip: m3colors.m3inverseOnSurface
        property color colScrim: ColorUtils.transparentize(m3colors.m3scrim, 0.5)
        property color colShadow: ColorUtils.transparentize(m3colors.m3shadow, 0.7)
        property color colOutline: m3colors.m3outline
        property color colOutlineVariant: m3colors.m3outlineVariant
        property color colError: m3colors.m3error
        property color colErrorHover: ColorUtils.mix(m3colors.m3error, colLayer1Hover, 0.85)
        property color colErrorActive: ColorUtils.mix(m3colors.m3error, colLayer1Active, 0.7)
        property color colOnError: m3colors.m3onError
        // Status colours, pulled a quarter of the way toward the primary so they
        // sit with any wallpaper's palette.
        property color colSuccess: ColorUtils.mix(Qt.color(m3colors.darkmode ? "#81C784" : "#2E7D32"), m3colors.m3primary, 0.75)
        property color colWarning: ColorUtils.mix(Qt.color(m3colors.darkmode ? "#FFB74D" : "#B26A00"), m3colors.m3primary, 0.75)
        property color colInfo: ColorUtils.mix(Qt.color(m3colors.darkmode ? "#64B5F6" : "#1565C0"), m3colors.m3primary, 0.75)
        // Signature accent (design D6): violet leads, teal follows. Fixed, not
        // wallpaper-derived: for brand moments (logo, focus ring, pill glow).
        // In the "dynamic" colour mode the wallpaper's own colours stand in.
        readonly property bool _wallpaperAccent: Config.options?.appearance?.theme?.colorMode === "dynamic"
        property color colAnoAccent: _wallpaperAccent ? m3colors.m3primary : m3colors.darkmode ? "#8B5CF6" : "#6D28D9"
        property color colAnoAccent2: _wallpaperAccent ? m3colors.m3tertiary : m3colors.darkmode ? "#2DD4BF" : "#0D9488"
        property color colErrorContainer: m3colors.m3errorContainer
        property color colOnErrorContainer: m3colors.m3onErrorContainer
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Rounding (corner radius values)
    // ═══════════════════════════════════════════════════════════════════════
    // Outline of every shell surface (appearance.border): on by default, at
    // least `width` px; a look with a thicker stroke keeps its own. In connected
    // mode the frame draws it once around the whole shape.
    readonly property QtObject borders: QtObject {
        readonly property bool enabled: Config.options?.appearance?.border?.enable ?? true
        readonly property real width: enabled ? Math.max(0.5, Config.options?.appearance?.border?.width ?? 1) : 0
        readonly property color color: root.colors.colOutlineVariant
        function forStroke(stroke) { return enabled ? Math.max(width, stroke ?? 0) : 0 }
    }

    // Scaled by the active look's shape.radiusScale (Looks.qml); `full` stays a pill.
    // A desktop theme's corners win over appearance.radius (DesktopThemes).
    rounding: QtObject {
        id: rnd
        // appearance.radius: the switch, the global scale, and per-level outer corners.
        readonly property var _cfg: Config.options?.appearance?.radius
        // A desktop theme's value wins over yours (DesktopThemes.override); `sub` is under appearance.radius.
        function _get(sub, saved) { const o = DesktopThemes.override(`appearance.radius.${sub}`); return o !== undefined ? o : saved }
        readonly property bool enabled: rnd._get("enable", rnd._cfg?.enable ?? true)
        // Eased, so switching looks (or the scale) morphs every corner instead of snapping.
        property real _s: rnd.enabled ? (Looks.current.shape?.radiusScale ?? 1) * Math.max(0, rnd._get("scale", rnd._cfg?.scale ?? 1)) : 0
        Behavior on _s { NumberAnimation { duration: AnimationConfig.scaledDuration(420); easing.type: Easing.OutCubic } }
        // A level's own px when set (>= 0), else `fallback`; 0 with the switch off.
        function level(name, fallback) {
            if (!rnd.enabled) return 0
            const v = rnd._get(`levels.${name}`, rnd._cfg?.levels?.[name] ?? -1)
            return v >= 0 ? v : fallback
        }
        // Outer corner of a SurfaceMaterial by its surface kind: popups,
        // widgets (pieces), dock; everything else is a panel. A pill (radius at
        // least half the short side) stays a pill.
        readonly property var _kinds: ({
            popout: "popups", trayMenu: "popups", osd: "popups", notification: "popups",
            piece: "widgets", clock: "widgets", stickyNote: "widgets",
            dock: "dock"
        })
        function forSurface(surface, r, w, h) {
            if (w > 0 && h > 0 && r >= Math.min(w, h) / 2 - 0.5) return r
            if (!rnd.enabled) return 0
            const lv = rnd._kinds[surface] ?? "panels"
            const v = rnd._get(`levels.${lv}`, rnd._cfg?.levels?.[lv] ?? -1)
            return v >= 0 ? v : r
        }
        // A corner inside a container: never rounder than the container allows.
        function inner(outer, pad, token) { return Math.max(0, Math.min(token, outer - pad)) }
        property int unsharpen: rnd.enabled ? 2 : 0
        property int unsharpenmore: rnd.enabled ? 6 : 0
        property int verysmall: Math.round(8 * _s)
        property int small: Math.round(12 * _s)
        property int normal: Math.round(17 * _s)
        property int large: Math.round(23 * _s)
        property int verylarge: Math.round(30 * _s)
        property int full: 9999
        property int screenRounding: large
        // The panels' outer corner (most panels use it directly).
        property int windowRounding: level("panels", Math.round(18 * _s))
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Typography
    // ═══════════════════════════════════════════════════════════════════════
    font: QtObject {
        id: fnt
        // appearance.fonts.levels: a family for one surface kind (bar, panels,
        // popups, widgets, dock); "" follows the main font. A window says its
        // kind with `property string fontLevel` (none: panels).
        // A desktop theme's font wins over yours (DesktopThemes.override).
        readonly property var _levels: {
            const mine = Config.options?.appearance?.fonts?.levels, out = {}
            for (const k of ["bar", "panels", "popups", "widgets", "dock"]) {
                const o = DesktopThemes.override(`appearance.fonts.levels.${k}`)
                out[k] = o !== undefined ? o : (mine?.[k] ?? "")
            }
            return out
        }
        readonly property bool levelsActive: ["bar", "panels", "popups", "widgets", "dock"].some(k => (fnt._levels?.[k] ?? "") !== "")
        function forLevel(level) {
            const f = fnt._levels?.[level || "panels"] ?? ""
            return f !== "" ? f : fnt.family.main
        }
        // appearance.fonts.scale: every text size.
        readonly property real _sc: Math.max(0.6, Math.min(1.8, Config.options?.appearance?.fonts?.scale ?? 1))
        property QtObject family: QtObject {
            // The look's typography applies where you haven't chosen a font yourself.
            function _pick(role, key) {
                const theme = DesktopThemes.override(`appearance.fonts.${key}`)
                if (theme !== undefined) return theme
                void Config.deltaRevision
                const mine = Config.options.appearance.fonts[key]
                if (Config.originOf(`appearance.fonts.${key}`) === "user") return mine
                // You chose a main font but not this one: follow your main font,
                // so titles and numbers don't switch family mid-row.
                if (key !== "main" && Config.originOf("appearance.fonts.main") === "user")
                    return Config.options.appearance.fonts.main
                return Looks.font(role, mine)
            }
            property string main: _pick("main", "main")
            property string numbers: _pick("numbers", "numbers")
            property string title: _pick("title", "title")
            property string iconMaterial: "Material Symbols Rounded"
            property string iconNerd: Config.options.appearance.fonts.iconNerd
            property string monospace: Config.options.appearance.fonts.monospace
            // Many call sites use `font.family.mono` — alias it to monospace so
            // they get the configured mono font instead of always hitting their
            // "monospace" string fallback.
            property string mono: Config.options.appearance.fonts.monospace
            property string reading: Config.options.appearance.fonts.reading
            property string expressive: Config.options.appearance.fonts.expressive
        }
        property QtObject variableAxes: QtObject {
            property var main: ({ "wght": 450, "wdth": 100 })
            property var numbers: ({ "wght": 450 })
            property var title: ({ "wght": 550 })
        }
        property QtObject pixelSize: QtObject {
            property int smallest: Math.round(10 * fnt._sc)
            property int smaller: Math.round(12 * fnt._sc)
            property int smallie: Math.round(13 * fnt._sc)
            property int small: Math.round(15 * fnt._sc)
            property int normal: Math.round(16 * fnt._sc)
            property int large: Math.round(17 * fnt._sc)
            property int larger: Math.round(19 * fnt._sc)
            property int huge: Math.round(22 * fnt._sc)
            property int hugeass: Math.round(23 * fnt._sc)
            property int title: huge
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Animation Curves (Material Design 3 expressive motion)
    // ═══════════════════════════════════════════════════════════════════════
    animationCurves: QtObject {
        readonly property list<real> expressiveFastSpatial: [0.42, 1.67, 0.21, 0.90, 1, 1]
        readonly property list<real> expressiveDefaultSpatial: [0.38, 1.21, 0.22, 1.00, 1, 1]
        readonly property list<real> expressiveSlowSpatial: [0.39, 1.29, 0.35, 0.98, 1, 1]
        readonly property list<real> expressiveEffects: [0.34, 0.80, 0.34, 1.00, 1, 1]
        readonly property list<real> emphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedFirstHalf: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82]
        readonly property list<real> emphasizedLastHalf: [5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedAccel: [0.3, 0, 0.8, 0.15, 1, 1]
        readonly property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property list<real> standard: [0.2, 0, 0, 1, 1, 1]
        readonly property list<real> standardAccel: [0.3, 0, 1, 1, 1, 1]
        readonly property list<real> standardDecel: [0, 0, 0, 1, 1, 1]
        readonly property real expressiveFastSpatialDuration: 350
        readonly property real expressiveDefaultSpatialDuration: 500
        readonly property real expressiveSlowSpatialDuration: 650
        readonly property real expressiveEffectsDuration: 200
    }

    // Spring tokens (Qt SpringAnimation: spring = stiffness, damping 0..1).
    // Springs retarget smoothly mid-flight, which is what makes shape motion
    // feel liquid. Speed scales stiffness (slower motion = softer spring).
    readonly property QtObject springs: QtObject {
        readonly property real _k: 1 / Math.pow(AnimationConfig.speed, 2)
        // From the active look's motion profile (Looks.qml); speed scales stiffness.
        readonly property var _m: Looks.current.motion ?? ({})
        // Surfaces growing out of an edge / morphing shapes: soft, slight give.
        // Damping at least 0.3 (a look may ask for less): lower wobbles visibly.
        // epsilon 0.5 px: the sub-pixel tail ended in irregular frames.
        readonly property QtObject liquid: QtObject { readonly property real spring: (root.springs._m.liquid?.spring ?? 3.2) * root.springs._k; readonly property real damping: Math.max(0.3, root.springs._m.liquid?.damping ?? 0.42); readonly property real mass: root.springs._m.liquid?.mass ?? 1.0; readonly property real epsilon: 0.5 }
        // Retracting into an edge: firm, settles flush without a long tail.
        readonly property QtObject settle: QtObject { readonly property real spring: (root.springs._m.settle?.spring ?? 7.0) * root.springs._k; readonly property real damping: root.springs._m.settle?.damping ?? 0.65; readonly property real mass: root.springs._m.settle?.mass ?? 1.0; readonly property real epsilon: 0.5 }
        // Small UI elements (chips, toggles, indicators).
        readonly property QtObject snappy: QtObject { readonly property real spring: (root.springs._m.snappy?.spring ?? 6.0) * root.springs._k; readonly property real damping: root.springs._m.snappy?.damping ?? 0.55; readonly property real mass: root.springs._m.snappy?.mass ?? 0.8; readonly property real epsilon: 0.5 }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Animation Presets (ready-to-use animation configs with speed multiplier)
    // ═══════════════════════════════════════════════════════════════════════
    readonly property real animSpeedMultiplier: AnimationConfig.enabled ? AnimationConfig.speed : 0.001 // same clamp as AnimationConfig

    animation: QtObject {
        property QtObject elementMove: QtObject {
            property int duration: animationCurves.expressiveDefaultSpatialDuration * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveDefaultSpatial
            property int velocity: 650
            property Component numberAnimation: Component { NumberAnimation {
                duration: root.animation.elementMove.duration
                easing.type: root.animation.elementMove.type
                easing.bezierCurve: root.animation.elementMove.bezierCurve
            }}
        }

        property QtObject elementMoveEnter: QtObject {
            property int duration: 400 * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasizedDecel
            property int velocity: 650
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.elementMoveEnter.duration
                easing.type: root.animation.elementMoveEnter.type
                easing.bezierCurve: root.animation.elementMoveEnter.bezierCurve
            }}
        }

        property QtObject elementMoveExit: QtObject {
            property int duration: 200 * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasizedAccel
            property int velocity: 650
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.elementMoveExit.duration
                easing.type: root.animation.elementMoveExit.type
                easing.bezierCurve: root.animation.elementMoveExit.bezierCurve
            }}
        }

        property QtObject elementMoveFast: QtObject {
            property int duration: animationCurves.expressiveEffectsDuration * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveEffects
            property int velocity: 850
            property Component colorAnimation: Component { ColorAnimation {
                duration: root.animation.elementMoveFast.duration
                easing.type: root.animation.elementMoveFast.type
                easing.bezierCurve: root.animation.elementMoveFast.bezierCurve
            }}
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.elementMoveFast.duration
                easing.type: root.animation.elementMoveFast.type
                easing.bezierCurve: root.animation.elementMoveFast.bezierCurve
            }}
        }

        property QtObject elementResize: QtObject {
            property int duration: 300 * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasized
            property int velocity: 650
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.elementResize.duration
                easing.type: root.animation.elementResize.type
                easing.bezierCurve: root.animation.elementResize.bezierCurve
            }}
        }

        property QtObject clickBounce: QtObject {
            property int duration: 400 * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveDefaultSpatial
            property int velocity: 850
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.clickBounce.duration
                easing.type: root.animation.clickBounce.type
                easing.bezierCurve: root.animation.clickBounce.bezierCurve
            }}
        }

        property QtObject scroll: QtObject {
            property int duration: 200 * root.animSpeedMultiplier
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.standardDecel
        }

        property QtObject menuDecel: QtObject {
            property int duration: 350 * root.animSpeedMultiplier
            property int type: Easing.OutExpo
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // Sizes (layout constants, bezel-aware)
    // ═══════════════════════════════════════════════════════════════════════
    sizes: QtObject {
        // Global bezel (gap from screen edges for ALL elements)
        property real bezel: Config.options.appearance.bezel

        property real baseBarHeight: 40
        property real barHeight: Config.options.bar.cornerStyle === 1 ?
            (baseBarHeight + bezel * 2) : baseBarHeight
        property real barCenterSideModuleWidth: Config.options?.bar.verbose ? 360 : 140
        property real barCenterSideModuleWidthShortened: 280
        property real barCenterSideModuleWidthHellaShortened: 190
        property real barShortenScreenWidthThreshold: 1200
        property real barHellaShortenScreenWidthThreshold: 1000
        property real elevationMargin: 10
        property real fabShadowRadius: 5
        property real fabHoveredShadowRadius: 7
        property real mediaControlsWidth: 440
        property real mediaControlsHeight: 160
        property real notificationPopupWidth: 410
        property real osdWidth: 180
        property real searchWidthCollapsed: 210
        property real searchWidth: 360
        property real sidebarWidth: 460
        property real sidebarWidthExtended: 750
        property real baseVerticalBarWidth: 46
        property real verticalBarWidth: Config.options.bar.cornerStyle === 1 ?
            (baseVerticalBarWidth + bezel * 2) : baseVerticalBarWidth
        property real wallpaperSelectorWidth: 1200
        property real wallpaperSelectorHeight: 690
    }

    syntaxHighlightingTheme: root.m3colors.darkmode ? "Monokai" : "ayu Light"

    // Glass tokens — populated by StaticThemeLoader when a static theme
    // ships glass values, otherwise stay at sensible defaults so consuming
    // modules can opt in unconditionally. The Material You pipeline does
    // NOT touch these (Material You themes can still set them via the
    // generated colors.json by adding glass_* keys, but typically don't).
    glassTokens: QtObject {
        // Surface translucency for popups/pills/cards opting into glass
        property real opacity: 0.96
        // Backdrop blur radius (used by surfaces that wire a blur effect)
        property real blur: 0
        // Border tint for the glass edge
        property color borderColor: root.colors.colOutlineVariant
        // Border thickness
        property real borderWidth: 1
    }
}

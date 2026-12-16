pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import "desktopThemes/tone.js" as Tone

/**
 * DesktopThemes: desktop theme packages (docs/desktop-themes.md), bundled in
 * the shell's desktop-themes/ and yours in ~/.config/anoshell/desktop-themes/
 * (a folder with theme.json). desktopTheme.id picks one, "" none.
 *
 * A theme is a layer over your settings, never written into them: its
 * theme.json `overrides` (config key -> value, grouped by part) plus its
 * lock screen, power menu and launcher face become a flat map that the places resolving
 * those values read first (override(key) ?? saved). Each part can be switched
 * off on its own (desktopTheme.parts.<part>). A theme whose theme.json is
 * invalid is logged and counts as no theme.
 */
Singleton {
    id: root

    readonly property PackageRegistry registry: PackageRegistry { kind: "desktop-themes"; manifest: "theme.json"; entryKey: "layer" }
    readonly property string packageDir: root.registry.entries[root.active]?.dir ?? ""

    readonly property string selected: Config.options?.desktopTheme?.id ?? ""
    readonly property var _entry: root.selected ? (root.registry.entries[root.selected] ?? null) : null
    // The theme's own checks on top of the registry's (the manifest's shape).
    readonly property var _errors: {
        if (!root._entry) return []
        const e = root._entry.errors.slice()
        const ov = root._entry.manifest.overrides
        if (ov !== undefined && (!ov || typeof ov !== "object" || Array.isArray(ov)))
            e.push("theme.json: overrides must be an object of parts")
        else for (const part in (ov ?? {})) {
            if (!ov[part] || typeof ov[part] !== "object" || Array.isArray(ov[part])) {
                e.push(`theme.json: overrides.${part} must be an object of settings`)
                continue
            }
            // Each value must be a setting's own type, so a string can't NaN a radius.
            for (const key in ov[part]) {
                if (!Config.isDeclared(key)) { e.push(`theme.json: overrides.${part}: ${key} is not a setting`); continue }
                const mine = root._saved(key)
                if (mine !== undefined && mine !== null && typeof ov[part][key] !== typeof mine)
                    e.push(`theme.json: overrides.${part}: ${key} must be a ${typeof mine}`)
            }
        }
        return e
    }
    function _saved(key: string): var {
        let v = Config.options
        for (const k of key.split(".")) { if (v === undefined || v === null) return undefined; v = v[k] }
        return v
    }
    readonly property string active: root._entry && root._errors.length === 0 ? root.selected : ""
    readonly property var current: root.active ? root._entry.manifest : null
    // Logged once per distinct problem (the registry re-reads packages on every change).
    readonly property string _problem: root._errors.length ? root._errors.join("; ") : ""
    on_ProblemChanged: if (root._problem) console.warn(`[desktopTheme] ${root.selected}: ${root._problem}; no theme`)
    // A missing package: once both folders have had time to list it.
    // ponytail: fixed grace period, PackageRegistry has no "scanned" signal; add one if this misfires.
    property int _switches: 0       // selected changes, for rig tests (a preview mustn't flicker it)
    onSelectedChanged: { root._switches++; missingCheck.restart() }
    Timer {
        id: missingCheck
        interval: 3000
        running: true
        onTriggered: if (root.selected && !root._entry) console.warn(`[desktopTheme] ${root.selected}: no desktop-themes package of that id; no theme`)
    }

    // theme.json `fonts`: font files (relative to the package; a bundled one may reuse the
    // shell's copies by ../ path) loaded while the theme is on, so its overrides and dressing
    // can name their families. Gone with the theme.
    readonly property var fontUrls: root.active && Array.isArray(root.current?.fonts)
        ? root.current.fonts.filter(f => typeof f === "string" && /\.(ttf|otf)$/i.test(f)).map(f => `file://${root._normal(`${root.packageDir}/${f}`)}`) : []
    // A path with its ".." resolved: the same URL a package QML's own FontLoader resolves to, so
    // Qt's font loader cache registers the file once.
    function _normal(path: string): string {
        const out = []
        for (const p of path.split("/")) { if (p === "..") out.pop(); else if (p !== "." && p !== "") out.push(p) }
        return "/" + out.join("/")
    }
    Instantiator {
        id: fontLoaders
        model: root.fontUrls
        delegate: FontLoader {
            required property string modelData
            source: modelData
            onStatusChanged: if (status === FontLoader.Error) console.warn(`[desktopTheme] ${root.active}: font ${modelData} didn't load`)
        }
    }

    function partOn(part: string): bool {
        return root.active !== "" && (Config.options?.desktopTheme?.parts?.[part] ?? true)
    }

    // config key -> value, from the parts that are on.
    readonly property var overrides: {
        const out = {}
        if (!root.current) return out
        const ov = root.current.overrides ?? {}
        for (const part in ov) if (root.partOn(part)) Object.assign(out, ov[part])
        // The window block's rounding is the Corners part's (as anod reads it).
        const wr = root.current.window?.rounding
        if (typeof wr === "number" && root.partOn("corners") && out["appearance.radius.levels.windows"] === undefined)
            out["appearance.radius.levels.windows"] = wr
        if (root.current.lockscreen && root.partOn("lock")) out["lock.screen"] = root.current.lockscreen
        if (root.current.powermenu && root.partOn("power")) out["session.powerMenu"] = root.current.powermenu
        // theme.json `launcher`: { face, branchStyle } over search.face and search.branchStyle.
        const l = root.current.launcher
        if (l && typeof l === "object" && root.partOn("launcher")) {
            if (typeof l.face === "string") out["search.face"] = l.face
            if (typeof l.branchStyle === "string") out["search.branchStyle"] = l.branchStyle
        }
        return out
    }
    // The theme's two accents from the palette (theme.json `tone`, the same
    // transform anod uses for window colours; the palette's own primary and
    // tertiary while the Colours part is off or no theme is on).
    function _hex(c: color): string {
        return "#" + [c.r, c.g, c.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("")
    }
    readonly property var _toned: Tone.tone(root.partOn("colours") ? (root.current?.tone ?? "") : "", {
        primary: root._hex(Appearance.m3colors.m3primary), tertiary: root._hex(Appearance.m3colors.m3tertiary),
        background: root._hex(Appearance.m3colors.m3background)
    })
    readonly property color accent: root._toned.accent
    readonly property color accent2: root._toned.accent2
    // A colour role by name (theme.json bar.borderRole, dressing.labelRole): the toned accents or the palette's.
    function roleColor(name: string): color {
        switch (name) {
        case "accent2": return root.accent2
        case "primary": return Appearance.m3colors.m3primary
        case "tertiary": return Appearance.m3colors.m3tertiary
        case "secondary": return Appearance.m3colors.m3secondary
        case "on_surface": return Appearance.m3colors.m3onSurface
        case "on_surface_variant": return Appearance.m3colors.m3onSurfaceVariant
        default: return root.accent
        }
    }

    // The desktop layer's QML (modules/background/ShellBackground.qml draws it) while the theme
    // and its Layer part are on, once it compiled; "" otherwise. A layer that doesn't compile
    // drops only this part.
    readonly property string layerUrl: root.partOn("layer") && root.registry.usable(root.active) ? (root._entry?.url ?? "") : ""
    readonly property string _layerProblem: root.partOn("layer") ? (root.registry.qmlErrors[root._entry?.url] ?? "") : ""
    on_LayerProblemChanged: if (root._layerProblem) console.warn(`[desktopTheme] ${root._entry?.id}: the layer didn't compile, the theme goes on without it`)

    // True for a moment each time a theme layer window maps: the shell's other
    // Bottom-layer surfaces hide and show again (re-map) so they stack above it
    // (surfaces of one layer stack in map order).
    property bool restack: false
    function restackBottom(): void { root.restack = true; Qt.callLater(() => root.restack = false) }

    // The theme clock while the theme and its Clock part are on, else null: theme.json `clock`,
    // { "face": "terminal" } (a clock-faces face) or { "file": "Clock.qml" } (its own, in the
    // theme's folder; takes `now`), and "spot": { x, y, w, h } in piece cells (negative x/y
    // count from the right/bottom) where it's placed when no clock piece is. The `clock` and
    // `clock-faces` pieces show it (ThemeClockFace).
    readonly property var _faces: ["Zen", "Plain", "Terminal", "Cosmos", "Wavy"]
    readonly property var clock: root._clock.value
    // { value, bad } in one binding, all from _entry (active and packageDir may lag a switch by one).
    readonly property var _clock: {
        const e = root._entry
        const c = root.partOn("clock") && e ? e.manifest.clock : undefined
        if (c === undefined || c === null) return { value: null, bad: "" }
        const face = root._faces.find(f => f.toLowerCase() === String(c?.face ?? "").toLowerCase()) ?? ""
        const file = typeof c?.file === "string" && /^[A-Za-z0-9_.-]+\.qml$/.test(c.file) ? c.file : ""
        if (!face && !file) return { value: null, bad: e.id }
        const s = c.spot ?? {}
        const n = (v, d) => Number.isInteger(v) ? v : d
        return { bad: "", value: { face, url: face ? `file://${Quickshell.shellPath(`pieces/clock-faces/${face}Face.qml`)}` : `file://${e.dir}/${file}`,
                 spot: { x: n(s.x, 0), y: n(s.y, 0), w: Math.max(1, n(s.w, 5)), h: Math.max(1, n(s.h, 3)) } } }
    }
    readonly property string _badClock: root._clock.bad
    on_BadClockChanged: if (root._badClock) console.warn(`[desktopTheme] ${root._badClock}: clock needs a clock-faces "face" or a .qml "file"; no theme clock`)

    // Widget dressing while the theme and its Dressing part are on, else null: theme.json `dressing`
    // (his WidgetStyle entry), read by the pieces that take it (PieceHost.dressing). Values it
    // doesn't know are dropped (logged once), so a typo costs one field, not the theme.
    //   frame chamfer | console | neon | clipping     bar segments | ascii | neon | rule     art chamfer | square | neon
    //   font, display, mono, ui (families), weight light | normal | medium | demibold | bold,
    //   labelCase upper | lower | small (small capitals) | none, labelSpacing (px), labelRole (a colour role), pad (px),
    //   fillAlpha (0..1, the frame's fill; -1/absent: the frame's own),
    //   labels { music, musicIdle, sysmon, cpu, ram, temp, disk, uptime } (wording)
    readonly property var dressing: root._dressing.value
    readonly property var _dressing: {
        const e = root._entry
        const d = root.partOn("dressing") && e ? e.manifest.dressing : undefined
        if (d === undefined || d === null) return { value: null, bad: "" }
        if (typeof d !== "object" || Array.isArray(d)) return { value: null, bad: "must be an object" }
        const bad = []
        const pick = (k, allowed) => {
            const v = d[k]
            if (v === undefined || v === "") return ""
            if (allowed.includes(v)) return v
            bad.push(`${k} "${v}" is not understood`); return ""
        }
        const fam = k => typeof d[k] === "string" ? d[k] : ""
        const num = (k, lo, hi, def) => Number.isFinite(d[k]) ? Math.max(lo, Math.min(hi, d[k])) : def
        const roles = ["accent", "accent2", "primary", "tertiary", "secondary", "on_surface", "on_surface_variant"]
        if (d.labelRole !== undefined && !roles.includes(d.labelRole)) bad.push(`labelRole "${d.labelRole}" is not understood`)
        if (d.weight !== undefined && !["light", "normal", "medium", "demibold", "bold"].includes(d.weight)) bad.push(`weight "${d.weight}" is not understood`)
        const weights = { light: Font.Light, normal: Font.Normal, medium: Font.Medium, demibold: Font.DemiBold, bold: Font.Bold }
        const labels = {}
        for (const k in (d.labels ?? {})) if (typeof d.labels[k] === "string") labels[k] = d.labels[k]
        const font = fam("font")
        const frame = pick("frame", ["chamfer", "console", "neon", "clipping"])
        // A clipping is newsprint whatever the scheme (his WidgetStyle paper): its text is printer's
        // ink (Press.ink) and its accent the spot colour printed dark.
        const paper = frame === "clipping"
        const a = root.accent
        const accent = paper ? Qt.hsla(Math.max(0, a.hslHue), 0.68, 0.4, 1) : a
        const value = {
            frame, bar: pick("bar", ["segments", "ascii", "neon", "rule"]),
            art: pick("art", ["chamfer", "square", "neon"]),
            ink: paper ? Qt.color("#1b1a17") : null,
            font, display: fam("display") || font, mono: fam("mono") || font, ui: fam("ui") || font,
            weight: weights[d.weight] ?? Font.Normal, labelCase: pick("labelCase", ["upper", "lower", "small", "none"]) || "none",
            labelSpacing: num("labelSpacing", 0, 8, 0), labelColor: paper && (d.labelRole ?? "accent") === "accent" ? accent : root.roleColor(roles.includes(d.labelRole) ? d.labelRole : "accent"),
            pad: num("pad", 6, 32, 16), fillAlpha: num("fillAlpha", 0, 1, -1), labels, accent, accent2: root.accent2
        }
        return { value, bad: bad.join(", ") }
    }
    readonly property string _badDressing: root._dressing.bad
    on_BadDressingChanged: if (root._badDressing) console.warn(`[desktopTheme] ${root.selected}: dressing ${root._badDressing}; left out`)

    // The picker's action (Atelier, IPC pick): the theme on, or off when it's the one on.
    function pick(id: string): void { Config.setNestedValue("desktopTheme.id", root.selected === id ? "" : id) }

    // The parts, in the order Settings lists them (desktopTheme.parts.<id>).
    readonly property var partList: [
        { id: "windows", name: "Windows", what: "The focused window's glow, shadows, dimming and borders" },
        { id: "bar", name: "Bar", what: "The bar's tags and workspace pips" },
        { id: "layer", name: "Desktop layer", what: "What the theme draws over the wallpaper" },
        { id: "clock", name: "Clock", what: "The theme's clock in your clock piece, or in its own spot" },
        { id: "effect", name: "Screen effect", what: "A colour grade over the whole screen, in place of your screen filter" },
        { id: "colours", name: "Colours", what: "The theme's two accents from your palette (Neon Noir pushes them to neon)" },
        { id: "fonts", name: "Fonts", what: "The bar's and the panels' fonts" },
        { id: "corners", name: "Corners", what: "Square corners on windows and every shell surface" },
        { id: "lock", name: "Lock screen", what: "The theme's lock screen" },
        { id: "power", name: "Power menu", what: "The theme's power menu" },
        { id: "launcher", name: "Launcher face", what: "The theme's face on the launcher's wheel and its branch style on the app tree" },
        { id: "dressing", name: "Widget dressing", what: "Frames, meters and type on the clock, media, system and lyrics pieces" }
    ]
    readonly property string compositorName: ({ hyprland: "Hyprland", niri: "niri", sway: "sway", mango: "mango", labwc: "labwc", umbriel: "Umbriel" })[CompositorService.compositor] ?? "this compositor"
    // "" where a part works fully on this compositor; else what it does here (docs/compositors.md).
    // Starts with "not available" where it does nothing.
    function availability(part: string): string {
        const c = CompositorService.compositor
        if (part === "windows") return ({
            hyprland: "", niri: "Partial on niri: glow and borders, no dimming",
            sway: "Partial on sway: border colours only", mango: "Partial on mango: one shadow for every window, dimming and border colours",
            umbriel: "Partial on Umbriel: border colours and a shadow, no dimming or gradients"
        })[c] ?? `not available on ${root.compositorName}`
        if (part === "effect") return CompositorService.supports?.screenShader ? "" : `not available on ${root.compositorName}`
        return ""
    }

    // undefined when the theme doesn't set `key`.
    function override(key: string): var { return root.overrides[key] }
    // The theme's name when it sets `key`, else "".
    function overriddenBy(key: string): string {
        return root.overrides[key] !== undefined ? (root.current?.name || root.active) : ""
    }

    IpcHandler {
        target: "desktopTheme"
        function set(id: string): void { Config.setNestedValue("desktopTheme.id", id) }
        function pick(id: string): void { root.pick(id) }
        function overriddenBy(key: string): string { return root.overriddenBy(key) }
        // What the shell resolves with the theme as it is (rig tests, anos).
        function status(): string {
            return JSON.stringify({
                selected: root.selected, active: root.active, switches: root._switches, errors: root._errors, overrides: root.overrides,
                parts: root.partList.reduce((o, p) => (o[p.id] = { on: root.partOn(p.id), note: root.availability(p.id) }, o), {}),
                windowRounding: Appearance.rounding.windowRounding, barFont: Appearance.font.forLevel("bar"), barDressing: BarDressing.kind, barTags: BarDressing.tagReport(),
                lockScreen: LockScreens.selected, powerMenu: PowerMenus.selected, launcherFace: LauncherFaces.selected,
                layerUrl: root.layerUrl, clock: root.clock, dressing: root.dressing, gameHolds: Game._holds,
                fonts: Array.from({ length: fontLoaders.count }, (_, i) => fontLoaders.objectAt(i)?.status === FontLoader.Ready ? fontLoaders.objectAt(i).name : "?"),
                radiusScale: Looks.current.shape?.radiusScale ?? 1,
                accent: root._toned.accent, accent2: root._toned.accent2, palette: {
                    primary: root._hex(Appearance.m3colors.m3primary), tertiary: root._hex(Appearance.m3colors.m3tertiary),
                    background: root._hex(Appearance.m3colors.m3background)
                }
            })
        }
    }
}

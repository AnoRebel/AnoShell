.pragma library
// Desktop theme tones: how a theme wears the palette's accents (theme.json `tone`).
// Ported from dhrruvsharma's accentOf / accent2Of (services/DesktopTheme.qml,
// https://github.com/dhrruvsharma, GPL-3.0). anod has the same port in Go
// (anod/internal/desktoptheme/tone.go); both are checked against
// scripts/dev/fixtures/desktop-themes/tone-vectors.json, made with Qt's own
// colour conversions, which these follow step for step (16-bit channels,
// hue in hundredths of a degree).
//
// tone(name, { primary, tertiary, background }) -> { accent, accent2 } ("#rrggbb").
//   "":   the palette's primary and tertiary as they are
//   neon: full saturation, lit like a tube, and always a duotone: if the two
//         hues are too close, the second swings round the wheel
//   print: a newspaper's spot colour (the primary's hue, red for a grey) and the ink it's
//         printed with: newsprint on a dark scheme, ink on a light one

const U = 65535

function _parse(hex) {
    const m = /^#?([0-9a-f]{6})$/i.exec(String(hex ?? ""))
    if (!m) return null
    const n = parseInt(m[1], 16)
    return [(n >> 16) & 255, (n >> 8) & 255, n & 255].map(v => v / 255)
}

// QColor::toHsl: hue 0..1 (-1 for a grey), saturation and lightness 0..1.
function _hsl(hex) {
    const c = _parse(hex)
    if (!c) return { h: -1, s: 0, l: 0 }
    const [r, g, b] = c
    const max = Math.max(r, g, b), min = Math.min(r, g, b)
    const delta = max - min, delta2 = max + min
    const l = 0.5 * delta2
    if (Math.abs(delta) <= 1e-12) return { h: -1, s: 0, l: Math.round(l * U) / U }
    const s = l < 0.5 ? delta / delta2 : delta / (2 - delta2)
    let h = r === max ? (g - b) / delta : g === max ? 2 + (b - r) / delta : 4 + (r - g) / delta
    h *= 60
    if (h < 0) h += 360
    return { h: Math.round(h * 100) / 36000, s: Math.round(s * U) / U, l: Math.round(l * U) / U }
}

// Qt.hsla(h, s, l, 1) as "#rrggbb" (QColor::fromHslF, then QColor::toRgb).
function _fromHsl(h, s, l) {
    const hue = Math.round(h * 36000), sat = Math.round(s * U) / U, light = Math.round(l * U) / U
    let rgb
    if (sat === 0) rgb = [light, light, light]
    else {
        const hh = hue === 36000 ? 0 : hue / 36000
        const t2 = light < 0.5 ? light * (1 + sat) : light + sat - light * sat
        const t1 = 2 * light - t2
        rgb = [hh + 1 / 3, hh, hh - 1 / 3].map(t => {
            if (t < 0) t += 1
            else if (t > 1) t -= 1
            if (t * 6 < 1) return t1 + (t2 - t1) * t * 6
            if (t * 2 < 1) return t2
            if (t * 3 < 2) return t1 + (t2 - t1) * (2 / 3 - t) * 6
            return t1
        })
    }
    return "#" + rgb.map(v => Math.round(Math.round(v * U) / U * 255).toString(16).padStart(2, "0")).join("")
}

function _hex(c) {
    const p = _parse(c)
    return p ? "#" + p.map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("") : "#000000"
}

// Hue of `c` (0..1), or `fallback` when it's a grey.
function _hue(c, fallback) {
    const q = _hsl(c)
    return q.h < 0 || q.s < 0.06 ? fallback : q.h
}

function _hueGap(a, b) {
    const d = Math.abs(a - b)
    return Math.min(d, 1 - d)
}

function tone(name, palette) {
    const p = palette ?? {}
    const dark = _hsl(p.background).l < 0.5
    switch (name) {
    case "neon": {
        const neon = h => _fromHsl(h, 1, dark ? 0.62 : 0.42)
        const a = _hue(p.primary, 0.86)
        const b = _hue(p.tertiary, 0.52)
        return { accent: neon(a), accent2: neon(_hueGap(a, b) < 0.2 ? (a + 0.42) % 1 : b) }
    }
    case "print":
        return { accent: _fromHsl(_hue(p.primary, 0), 0.66, dark ? 0.62 : 0.42), accent2: dark ? "#ece6d6" : "#1c1b19" }
    default:
        return { accent: _hex(p.primary), accent2: _hex(p.tertiary) }
    }
}

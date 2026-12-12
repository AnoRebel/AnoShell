pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common

// Ported from dhrruvsharma's quickshell config (modules/lock/LockTheme.qml), GPL-3.0.
// Palette and type for his lock themes, on AnoShell's colours (Appearance.m3colors, the same
// matugen roles he used). The HUD always sits on a darkened backdrop, so on a light scheme the
// ink/base roles flip to their inverse and the accents use the *FixedDim tones, which are the
// same in light and dark schemes. Fonts he used that AnoShell doesn't ship fall back to the
// shell's own (see each package's description).
Singleton {
    id: root

    readonly property var m3: Appearance.m3colors

    // His "Orbitron" (display) isn't installed with AnoShell: the shell's title font stands in.
    readonly property string display: Appearance.font.family.title
    readonly property string mono: Appearance.font.family.monospace
    readonly property string icons: Appearance.font.family.iconMaterial

    readonly property bool dark: Qt.color(m3.m3background).hslLightness < 0.5

    readonly property color base: dark ? m3.m3background : m3.m3inverseSurface
    readonly property color ink: dark ? m3.m3onSurface : m3.m3inverseOnSurface
    readonly property color inkDim: alpha(ink, 0.62)
    readonly property color inkFaint: alpha(ink, 0.32)
    readonly property color accent: m3.m3primaryFixedDim
    readonly property color accentSoft: alpha(accent, 0.18)
    readonly property color gold: m3.m3tertiaryFixedDim
    readonly property color danger: dark ? m3.m3error : "#ffb4ab"
    readonly property color panel: alpha(base, 0.58)
    readonly property color panelHi: alpha(base, 0.78)
    readonly property color line: alpha(ink, 0.14)

    function alpha(c, a) {
        const q = Qt.color(c);
        return Qt.rgba(q.r, q.g, q.b, a);
    }

    // Eased 0..1 slice of a 0..1 timeline: how far an element whose entrance
    // runs from `from` to `to` has got when the whole choreography is at `p`.
    function seg(p, from, to) {
        const x = Math.max(0, Math.min(1, (p - from) / (to - from)));
        return 1 - Math.pow(1 - x, 3);
    }

    // A font a theme names: the copy its package bundles (`loader`, a FontLoader on the package's
    // fonts/), else the system's when fontconfig has it, else `fallback` (one of the shell's
    // fonts). Faces a package can't bundle are listed by `anos doctor`.
    readonly property var _families: Qt.fontFamilies()
    function font(family, fallback, loader) {
        if (loader && loader.status === FontLoader.Ready)
            return loader.name;
        return _families.indexOf(family) >= 0 ? family : fallback;
    }

    // His desktop themes' tones of the wallpaper's accents (his services/DesktopTheme.qml
    // accentOf/accent2Of), on Appearance's colours: "dusty", "gilt", "neon", "jewel".
    function accentOf(tone) {
        const p = m3.m3primary;
        switch (tone) {
        case "neon":
            return _neon(_hue(p, 0.86));
        case "gilt":
            return Qt.tint(Qt.hsla(0.118, 0.62, dark ? 0.62 : 0.4, 1), alpha(p, 0.08));
        case "jewel":
            return _jewel(_hue(p, 0.62));
        case "dusty":
            return _weathered(p);
        default:
            return Qt.color(p);
        }
    }
    function accent2Of(tone) {
        const p = m3.m3primary, t = m3.m3tertiary;
        switch (tone) {
        case "neon": {
            const a = _hue(p, 0.86), b = _hue(t, 0.52);
            return _neon(_hueGap(a, b) < 0.2 ? (a + 0.42) % 1 : b);
        }
        case "gilt": {
            // A jewel beside the gold: never gold itself.
            const golden = h => h > 0.06 && h < 0.18;
            const hp = _hue(p, -1), ht = _hue(t, -1);
            const h = hp >= 0 && !golden(hp) ? hp : ht >= 0 && !golden(ht) ? ht : 0.47;
            return Qt.hsla(h, 0.58, dark ? 0.5 : 0.34, 1);
        }
        case "jewel": {
            const g = _hue(p, 0.62), b = _hue(t, 0.95);
            return _jewel(_hueGap(g, b) < 0.12 ? (g + 0.36) % 1 : b);
        }
        case "dusty":
            return Qt.tint(Qt.hsla(0.118, 0.82, dark ? 0.56 : 0.42, 1), alpha(t, 0.1));
        default:
            return Qt.color(t);
        }
    }
    function _hue(c, fallback) {
        const q = Qt.color(c);
        return q.hslHue < 0 || q.hslSaturation < 0.06 ? fallback : q.hslHue;
    }
    function _hueGap(a, b) {
        const d = Math.abs(a - b);
        return Math.min(d, 1 - d);
    }
    function _neon(h) { return Qt.hsla(h, 1, dark ? 0.62 : 0.42, 1) }
    function _jewel(h) { return Qt.hsla(h, 0.74, dark ? 0.6 : 0.42, 1) }
    function _weathered(c) {
        const q = Qt.color(c);
        const m = Qt.hsla(_hue(c, 0.07), Math.min(0.42, 0.14 + q.hslSaturation * 0.3), dark ? 0.58 : 0.4, 1);
        // Sun-bleached and dusted: a warm, chalky cast.
        return Qt.tint(m, Qt.rgba(0.75, 0.52, 0.28, 0.22));
    }

    // A shader of his, compiled here (modules/lock/dh/shaders/<name>.frag.qsb): packages may
    // live outside the shell, so they ask for it by name.
    function shader(name) {
        return Qt.resolvedUrl("shaders/" + name + ".frag.qsb");
    }
}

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

    // A shader of his, compiled here (modules/lock/dh/shaders/<name>.frag.qsb): packages may
    // live outside the shell, so they ask for it by name.
    function shader(name) {
        return Qt.resolvedUrl("shaders/" + name + ".frag.qsb");
    }
}

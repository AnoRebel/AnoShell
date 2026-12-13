pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.lock.dh

// Ported from dhrruvsharma's quickshell config (modules/lock/themes/cyberpunk/Neon.qml), GPL-3.0.
// Palette, type and street lore for the Neon Noir desktop theme and its
// "Black ICE" lock screen. The two neons are the wallpaper's accents toned
// by the theme (his services/DesktopTheme.qml, here LockTheme's copy on AnoShell's colours: accentOf/accent2Of): full
// saturation, and always a duotone.
Singleton {
    id: root

    // The package's own copies of its fonts (fonts/, licences beside them); LockTheme.font()
    // prefers them. Qt keeps a loaded font for the rest of the session.
    // JetBrains Mono is shared with the Pause Menu lock (modules/lock/dh/fonts/).
    readonly property JetBrainsMono _jetbrains: JetBrainsMono {}
    readonly property FontLoader _kana: FontLoader { source: "fonts/NotoSansJP-Bold-subset.otf" }
    // Fragile Bombers (Ray Larabie, CC0; also the Neon power menu's and Neon Noir desktop theme's).
    readonly property FontLoader _bombers: FontLoader { source: "fonts/FragileBombers.otf" }

    // Numbers and big type; `logo` (katakana-shaped Latin) only for words.
    readonly property string display: LockTheme.font("KogniGear", Appearance.font.family.title)
    readonly property string logo: LockTheme.font("Electroharmonix", Appearance.font.family.title)
    readonly property string ui: LockTheme.font("Fragile Bombers", Appearance.font.family.main, _bombers)
    readonly property string mono: LockTheme.font("JetBrains Mono", Appearance.font.family.monospace, _jetbrains.regular)
    readonly property string kana: LockTheme.font("Noto Sans CJK JP", Appearance.font.family.main, _kana)

    readonly property color a: LockTheme.accentOf("neon")
    readonly property color b: LockTheme.accent2Of("neon")
    // The night everything glows in: near black, with a breath of neon.
    readonly property color night: Qt.tint("#05060a", alpha(b, 0.05))
    readonly property color ink: "#e8ecf6"
    readonly property color inkDim: "#8d93a8"
    readonly property color danger: "#ff2e63"
    readonly property color hazard: "#f7e018"

    function alpha(c, x) {
        return Qt.rgba(c.r, c.g, c.b, x);
    }

    readonly property var weekdays: ["日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"]

    // The city's clock.
    function shift(d) {
        const h = d.getHours();
        return h < 5 ? "DEAD HOURS" : h < 9 ? "MORNING SHIFT" : h < 17 ? "DAY CYCLE" : h < 21 ? "PRIME TIME" : "NIGHT SHIFT";
    }

    // Breach buffer codes. Chosen by position and a per-lock seed only, so
    // they never say anything about what was typed.
    readonly property var codes: ["1C", "55", "BD", "E9", "7A", "FF"]

    function code(i, seed) {
        const h = Math.sin((i + 1) * 12.9898 + seed * 78.233) * 43758.5453;
        return codes[Math.floor((h - Math.floor(h)) * codes.length)];
    }
}

pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.lock.dh

// Ported from dhrruvsharma's quickshell config (modules/lock/themes/gothic/Gothic.qml), GPL-3.0.
// Palette, type and the old reckoning of time for the Cathedral desktop
// theme and its "Rose Window" lock screen: the wallpaper's colours as
// stained glass (his services/DesktopTheme.qml, here LockTheme's copy on AnoShell's colours: accentOf/accent2Of, tone
// "jewel") with gold and a counter-pane beside them, lead and stone; the
// canonical hours the bells rang; the seasons of the church year (reckoned
// from Easter); dates Anno Domini; and the ranks of the masons' lodge that
// built the place, for the shared lock level.
Singleton {
    id: root

    // The package's own copies of its fonts (fonts/, licences beside them); LockTheme.font()
    // prefers them. Qt keeps a loaded font for the rest of the session.
    readonly property FontLoader _blackletter: FontLoader { source: "fonts/UnifrakturMaguntia-Book.ttf" }
    readonly property FontLoader _gotisch: FontLoader { source: "fonts/GrenzeGotisch-Medium.ttf" }
    readonly property FontLoader _caps: FontLoader { source: "fonts/Cinzel-Bold.ttf" }
    readonly property FontLoader _book: FontLoader { source: "fonts/Alegreya-Regular.ttf" }
    readonly property FontLoader _bookItalic: FontLoader { source: "fonts/Alegreya-Italic.ttf" }

    readonly property string blackletter: LockTheme.font("UnifrakturMaguntia", Appearance.font.family.title, _blackletter)
    readonly property string gotisch: LockTheme.font("Grenze Gotisch", Appearance.font.family.title, _gotisch)
    readonly property string caps: LockTheme.font("Cinzel", Appearance.font.family.title, _caps)
    readonly property string book: LockTheme.font("Alegreya", Appearance.font.family.reading, _book)

    // The glass: two panes from the wallpaper, gold, and a counter-pane
    // across the wheel from the first.
    readonly property color glassA: LockTheme.accentOf("jewel")
    readonly property color glassB: LockTheme.accent2Of("jewel")
    readonly property color glassC: "#e0a83e"
    readonly property color glassD: Qt.hsla((Math.max(0, glassA.hslHue) + 0.5) % 1, 0.7, 0.46, 1)
    readonly property color lead: "#121110"
    readonly property color stone: "#948c7d"
    readonly property color stoneDark: "#29251f"
    readonly property color candle: "#ffc56a"
    readonly property color parchment: "#ece1c6"
    readonly property color ink: "#2a2017"

    function alpha(c, x) {
        return Qt.rgba(c.r, c.g, c.b, x);
    }

    // The canonical hours, as the bells rang them, three hours apiece.
    readonly property var hours: [
        { en: "Matins", la: "Matutinum", gloss: "the night office" },
        { en: "Lauds", la: "Laudes", gloss: "praise at dawn" },
        { en: "Prime", la: "Prima", gloss: "the first hour" },
        { en: "Terce", la: "Tertia", gloss: "the third hour" },
        { en: "Sext", la: "Sexta", gloss: "the sixth hour" },
        { en: "None", la: "Nona", gloss: "the ninth hour" },
        { en: "Vespers", la: "Vesperae", gloss: "the evening office" },
        { en: "Compline", la: "Completorium", gloss: "the close of day" }
    ]

    function canonicalHour(d) {
        return hours[Math.floor(d.getHours() / 3)];
    }

    // The season of the church year (Clocks.season, shared with the Portcullis lock).
    function season(now) {
        return Clocks.season(now);
    }

    // "Saturday, the 27th of September"
    function date(d) {
        return Qt.formatDate(d, "dddd") + ", the " + Clocks.ordinal(d.getDate()) + " of " + Qt.formatDate(d, "MMMM");
    }

    // "Anno Domini MMXXVI"
    function year(d) {
        return "Anno Domini " + Clocks.roman(d.getFullYear());
    }

    // The masons' lodge, by lock level (thresholds as LockStats' ranks).
    readonly property var ranks: [
        [1, "Quarryman"], [3, "Apprentice"], [5, "Rough Mason"], [8, "Journeyman"],
        [12, "Setter"], [16, "Carver"], [20, "Master Mason"], [25, "Master Carver"],
        [30, "Warden of the Lodge"], [40, "Master of the Works"], [50, "Master Builder"]
    ]

    function rank(level) {
        let name = ranks[0][1];
        for (let i = 0; i < ranks.length; i++)
            if (level >= ranks[i][0])
                name = ranks[i][1];
        return name;
    }
}

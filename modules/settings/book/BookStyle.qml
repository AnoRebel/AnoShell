pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.services
import "chapters.js" as Chapters

// How the Style Book is bound under each desktop theme ("" = none): its title, the
// stock its pages are printed on, the ink, the type, how its pages are numbered and
// how its rules are drawn. HUD reads as an instruction manual, Mainframe as a man
// page, Neon Noir as a neon zine, Broadsheet as newsprint; with no theme the pages
// are the palette's own surfaces set in a book face. Fonts are the shell's bundled
// ones: a theme's own (loaded while it's on, DesktopThemes.fontUrls) or the lock
// screens' EB Garamond and Playfair Display for the plain book.
// Ported from dhrruvsharma's BookStyle.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Singleton {
    id: root

    readonly property string themeId: DesktopThemes.active
    readonly property var dressing: DesktopThemes.dressing

    //   paper: "scheme" (the palette's surfaces) | "night" (a dark page) | a colour
    //   rule:  single | double | thick (thick over thin) | dashed
    //   folio: the page number's setting, %n where the numeral goes; roman: i, ii (else 1, 2)
    readonly property var bindings: ({
        "": { title: "Settings", subtitle: "A handbook for your desktop", paper: "scheme", display: root.playfair.name, body: root.garamond.name, rule: "single", folio: "— %n —", roman: true, radius: 6, caps: false },
        "hud": { title: "INSTRUCTION MANUAL", subtitle: "Read this before you play", paper: "night", rule: "dashed", folio: "PAGE %n", roman: false, radius: 0, caps: true },
        "mainframe": { title: "ANOSHELL(7)", subtitle: "AnoShell Programmer's Manual", paper: "night", rule: "dashed", folio: "%n", roman: false, radius: 0, caps: false },
        "neon-noir": { title: "NEON NOIR", subtitle: "// a zine of settings after dark", paper: "night", rule: "single", folio: "// %n", roman: false, radius: 0, caps: true },
        "broadsheet": { title: "The Style Book", subtitle: "Rules of the house · printed for the desk", paper: "#ebe5d4", ink: "#1b1a17", rule: "thick", folio: "Page %n", roman: false, radius: 0, caps: false }
    })
    readonly property var b: root.bindings[root.themeId] ?? root.bindings[""]
    // Which binding is on ("" for the plain book, also for a theme it has none for).
    readonly property string binding: root.bindings[root.themeId] ? root.themeId : ""

    // The plain book's faces: the lock screens' copies, loaded only once the book is used.
    readonly property FontLoader garamond: FontLoader { source: Quickshell.shellPath("lockscreens/observatory/fonts/EBGaramond-Regular.ttf") }
    readonly property FontLoader playfair: FontLoader { source: Quickshell.shellPath("lockscreens/newspaper/fonts/PlayfairDisplay-Black.otf") }

    // ── Stock and ink ────────────────────────────────────────────────────────
    readonly property color _surface: Appearance.m3colors.m3surfaceContainerLow
    readonly property bool lightPaper: root.b.paper === "scheme" ? Qt.color(root._surface).hslLightness >= 0.5 : root.b.paper !== "night"
    readonly property color paper: root.b.paper === "scheme" ? root._surface
        : root.b.paper === "night" ? Qt.tint("#0d0d10", Qt.alpha(root.accent, 0.05))
        : Qt.color(root.b.paper)
    readonly property color ink: root.b.ink ? root.b.ink : root.b.paper === "night" ? "#e4e1e6" : Appearance.m3colors.m3onSurface
    readonly property color inkSoft: Qt.alpha(root.ink, 0.66)
    readonly property color inkFaint: Qt.alpha(root.ink, 0.4)
    readonly property color line: Qt.alpha(root.ink, root.lightPaper ? 0.26 : 0.2)
    readonly property color accent: root.themeId ? DesktopThemes.accent : Appearance.colors.colPrimary
    readonly property color onAccent: Qt.color(root.accent).hslLightness > 0.55 ? "#16130f" : "#fbf8f3"
    readonly property color cover: root.b.paper === "scheme" ? Appearance.m3colors.m3primaryContainer : Qt.darker(root.paper, 1.4)
    readonly property color coverInk: root.b.paper === "scheme" ? Appearance.m3colors.m3onPrimaryContainer : root.accent
    readonly property color ribbon: root.accent

    // ── Type ─────────────────────────────────────────────────────────────────
    readonly property string display: root.b.display || root.dressing?.display || Appearance.font.family.main
    readonly property string body: root.b.body || root.dressing?.font || Appearance.font.family.main
    readonly property string ui: root.dressing?.ui || root.body

    function folio(n) {
        return root.b.folio.replace("%n", root.b.roman ? Chapters.roman(n) : String(n));
    }
    function numeral(n) {
        return root.b.roman ? Chapters.roman(n).toUpperCase() : String(n);
    }
}

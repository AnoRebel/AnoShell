.pragma library
// The Style Book's contents: its chapters and its spreads in order. A spread
// is a pair of facing pages: a plate on the left (a live preview or a figure)
// and, on the right, a Settings page (`page`, a name from
// SettingsRegistry.pages) showing only the cards whose configKeys meet the
// spread's `keys` ("*" = the whole page). The appendix holds every page that
// no chapter shows whole, so search can always turn to a key's card.
// The chapter/spread model and its numbering follow dhrruvsharma's
// BookContents.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).

var pageFiles = {
    Home: "AboutPage.qml", Player: "PlayerPage.qml", General: "GeneralConfig.qml", Modules: "ModulesConfig.qml",
    Bar: "BarConfig.qml", Dock: "DockConfig.qml", Sidebars: "SidebarsConfig.qml", AnoSpot: "AnoSpotConfig.qml",
    Appearance: "AppearanceConfig.qml", Overview: "OverviewConfig.qml", Services: "ServicesConfig.qml",
    Displays: "DisplaysPage.qml", Keybinds: "KeybindsPage.qml", Gestures: "GesturesPage.qml", Atelier: "AtelierPage.qml", Actions: "ActionsPage.qml",
    Updates: "UpdatesPage.qml"
};

var chapters = [
    { n: 1, id: "opening", title: "How things open", icon: "animation" },
    { n: 2, id: "bar", title: "The bar", icon: "toolbar" },
    { n: 3, id: "disc", title: "The workspace disc", icon: "donut_large" },
    { n: 4, id: "windows", title: "Windows & corners", icon: "select_window" },
    { n: 5, id: "theme", title: "Theme & colour", icon: "palette" },
    { n: 6, id: "desktop", title: "The desktop", icon: "wallpaper" },
    { n: 7, id: "notices", title: "Notices", icon: "notifications" },
    { n: 8, id: "sidebars", title: "The sidebars", icon: "view_sidebar" },
    { n: 9, id: "launcher", title: "The launcher", icon: "search" },
    { n: 10, id: "player", title: "The player", icon: "sports_esports" },
    { n: 11, id: "appendix", title: "Everything else", icon: "more_horiz" }
];

// plate: "bar" | "notices" | "launcher" | "screen" | "palette" | "figure"
var _main = [
    { id: "opening", chapter: 1, section: "Motion and the connected frame", page: "Appearance", keys: ["animations", "appearance.connectedCorners"], plate: "figure",
      intro: "How fast things move, whether they move at all, and whether the bar and panels join the screen's edge as one frame." },
    { id: "bar", chapter: 2, section: "The bar and the pill", page: "Bar", keys: "*", plate: "bar",
      intro: "Where the bar sits, what it carries and how it looks. Drag a module on the plate to move it." },
    { id: "disc", chapter: 3, section: "Its corner and its form", page: "Modules", keys: ["workspaceDisc"], plate: "figure",
      intro: "A dial of workspaces in a corner of the screen, turned with the wheel." },
    { id: "windows", chapter: 4, section: "Corners, shadows and the bezel", page: "Appearance", keys: ["appearance.radius", "appearance.shadows", "appearance.bezel"], plate: "figure",
      intro: "How round the corners are, how deep the shadows fall and how wide a margin the shell keeps." },
    { id: "corners", chapter: 4, section: "Hot corners and switching", page: "Modules", keys: ["screenCorners", "revolver", "altSwitcher", "taskView"], plate: "figure",
      intro: "What the screen's corners do, and how you move between windows." },
    { id: "theme", chapter: 5, section: "Colours, look and type", page: "Appearance", keys: ["appearance.theme", "appearance.colors", "appearance.look", "appearance.fonts", "appearance.extraBackgroundTint"], plate: "palette",
      intro: "Where the colours come from, the look surfaces wear, and the fonts." },
    { id: "desktop", chapter: 6, section: "Wallpaper and desktop theme", page: "Appearance", keys: ["desktopTheme", "background"], plate: "screen",
      intro: "The picture behind everything, how it changes, and the desktop theme laid over it." },
    { id: "pieces", chapter: 6, section: "Pieces and the pet", page: "Modules", keys: ["pieces", "widgets", "pet"], plate: "screen",
      intro: "Clocks, notes and the rest that live on the desktop, and the companion that walks along your windows." },
    { id: "notices", chapter: 7, section: "Notifications", page: "General", keys: ["notifications"], plate: "notices",
      intro: "How notices arrive, how long they stay and where they go after." },
    { id: "osd", chapter: 7, section: "On-screen indicators", page: "Modules", keys: ["osd", "deviceEvents"], plate: "figure",
      intro: "The small signs for volume, brightness and devices coming and going." },
    { id: "sidebars", chapter: 8, section: "Sides, panels and tabs", page: "Sidebars", keys: "*", plate: "figure",
      intro: "The two sidebars: which edge each opens from and the panels they hold." },
    { id: "launcher", chapter: 9, section: "Finding and starting things", page: "Modules", keys: ["search"], plate: "launcher",
      intro: "The launcher's style, what it searches and what it remembers." },
    { id: "player", chapter: 10, section: "Your level and trophies", page: "Player", keys: "*", plate: "figure",
      intro: "The game laid over your days at the desk: the level you've reached and what you've earned." }
];

var _whole = {};
_main.forEach(function (s) { if (s.keys === "*") _whole[s.page] = true; });
var _appendix = ["Home", "General", "Modules", "Dock", "AnoSpot", "Appearance", "Overview", "Services", "Displays", "Keybinds", "Gestures", "Atelier", "Actions", "Updates"]
    .filter(function (p) { return !_whole[p]; })
    .map(function (p) { return { id: "page:" + p, chapter: 11, section: p, page: p, keys: "*", plate: "figure", intro: "" }; });

var spreads = [{ id: "contents", chapter: 0, section: "Contents", page: "", keys: [], plate: "" }].concat(_main, _appendix);

function pageFile(name) { return pageFiles[name] || ""; }

function chapter(n) {
    for (var i = 0; i < chapters.length; i++) if (chapters[i].n === n) return chapters[i];
    return null;
}

// The first spread of a chapter (-1: none).
function chapterStart(n) {
    for (var i = 0; i < spreads.length; i++) if (spreads[i].chapter === n) return i;
    return -1;
}

// A spread's id, a chapter's id or its number ("3") -> a spread index, -1 for none.
function resolve(what) {
    if (what === undefined || what === null || what === "") return -1;
    var s = String(what);
    for (var i = 0; i < spreads.length; i++) if (spreads[i].id === s) return i;
    for (var j = 0; j < chapters.length; j++)
        if (chapters[j].id === s || String(chapters[j].n) === s) return chapterStart(chapters[j].n);
    return -1;
}

function _meets(a, b) { return a === b || a.indexOf(b + ".") === 0 || b.indexOf(a + ".") === 0; }

// Does a card with these configKeys show on a spread with these keys?
function cardMatches(cardKeys, keys) {
    if (keys === "*") return true;
    if (!cardKeys || !cardKeys.length || !keys) return false;
    for (var i = 0; i < cardKeys.length; i++)
        for (var j = 0; j < keys.length; j++) if (_meets(String(cardKeys[i]), keys[j])) return true;
    return false;
}

// The spread holding a search entry's key on its page: a chapter's spread when
// one covers the key, else the page's own spread (whole, in a chapter or the
// appendix). -1 when the page has none.
function spreadForKey(key, page) {
    var whole = -1;
    for (var i = 1; i < spreads.length; i++) {
        var s = spreads[i];
        if (s.page !== page) continue;
        if (s.keys === "*") { if (whole < 0) whole = i; continue; }
        if (key.indexOf("card:") !== 0 && cardMatches([key], s.keys)) return i;
    }
    return whole;
}

function roman(n) {
    var r = "", t = [[1000, "m"], [900, "cm"], [500, "d"], [400, "cd"], [100, "c"], [90, "xc"], [50, "l"], [40, "xl"], [10, "x"], [9, "ix"], [5, "v"], [4, "iv"], [1, "i"]];
    for (var i = 0; i < t.length; i++) while (n >= t[i][0]) { r += t[i][1]; n -= t[i][0]; }
    return r;
}

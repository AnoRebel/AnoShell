// Check for the Style Book's contents (modules/settings/book/chapters.js). Run: node scripts/dev/test-book-chapters.js
const fs = require("fs"), path = require("path");
const src = fs.readFileSync(path.join(__dirname, "../../modules/settings/book/chapters.js"), "utf8").replace(".pragma library", "");
const B = new Function(src + "; return { chapters, spreads, chapterStart, resolve, spreadForKey, cardMatches, roman, pageFile };")();
const a = (c, m) => { if (!c) throw new Error(m) };
const ids = B.spreads.map(s => s.id);

a(B.spreads[0].id === "contents" && B.spreads[0].chapter === 0, "the contents come first");
a(new Set(ids).size === ids.length, "spread ids are unique");
a(B.chapters.length >= 10 && B.chapters.slice(0, 10).map(c => c.id).join() === "opening,bar,disc,windows,theme,desktop,notices,sidebars,launcher,player", "the ten chapters in order");
// Every chapter has spreads, each on a real page.
for (const c of B.chapters) a(B.chapterStart(c.n) > 0, `chapter ${c.id} has a spread`);
for (const s of B.spreads.slice(1)) a(B.pageFile(s.page), `spread ${s.id}: no file for page ${s.page}`);
// Keys 1-9 and 0: chapters 1..10.
a(B.spreads[B.chapterStart(1)].chapter === 1 && B.spreads[B.chapterStart(10)].chapter === 10, "chapter starts");
a(B.chapterStart(99) === -1, "no such chapter");

// IPC: a spread id, a chapter id or its number.
a(B.resolve("bar") === B.chapterStart(2), "resolve a chapter id");
a(B.resolve("2") === B.chapterStart(2), "resolve a chapter number");
a(B.resolve("contents") === 0, "resolve a spread id");
a(B.resolve("") === -1 && B.resolve("nope") === -1 && B.resolve(undefined) === -1, "resolve nothing");

// Cards: a card shows on a spread when its keys meet the spread's.
a(B.cardMatches(["bar.layout"], "*"), "a whole page keeps every card");
a(B.cardMatches(["background.engine", "settings.softenWallpaper"], ["background"]), "a key under a spread key");
a(B.cardMatches(["appearance.colors"], ["appearance.colors.darkMode"]), "a spread key under a card key");
a(!B.cardMatches(["appearance.colorsX"], ["appearance.colors"]), "no prefix without a dot");
a(!B.cardMatches([], ["animations"]) && !B.cardMatches(undefined, ["animations"]), "a card with no keys");

// Ctrl+K: a key turns to the chapter holding it, else the page's whole spread in the appendix.
const sp = (key, page) => B.spreads[B.spreadForKey(key, page)]?.id;
a(sp("bar.layout.height", "Bar") === "bar", "bar height is in the bar chapter");
a(sp("workspaceDisc.corner", "Modules") === "disc", "the disc");
a(sp("animations.speed", "Appearance") === "opening", "animations open things");
a(sp("notifications.timeout", "General") === "notices", "notices");
a(sp("search.style", "Modules") === "launcher", "the launcher");
a(sp("audio.volumeStep", "General") === "page:General", "an unmapped key goes to its page");
a(sp("card:Credits & Sources", "Home") === "page:Home", "a card title goes to its page");
a(B.spreadForKey("x", "Nope") === -1, "an unknown page");

a(B.roman(4) === "iv" && B.roman(14) === "xiv" && B.roman(2026) === "mmxxvi", "roman");
console.log("book chapters ok");

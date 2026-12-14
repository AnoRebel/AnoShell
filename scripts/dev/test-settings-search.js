// node scripts/dev/test-settings-search.js — plain-language Settings search.
const fs = require("fs"), path = require("path");
const src = fs.readFileSync(path.join(__dirname, "../../modules/settings/search.js"), "utf8").replace(".pragma library", "");
const S = new Function(src + "; return { terms, rank };")();
const idx = JSON.parse(fs.readFileSync(path.join(__dirname, "../../modules/settings/settings-index.json"), "utf8"));
const entries = [];
for (const it of idx) for (const k of (it.keys || [])) entries.push({ key: k, label: it.card ? "" : it.label, haystack: [k, it.card, it.label, it.sublabel].join(" ").toLowerCase() });
// as SettingsRegistry: every card is a result of its own, found by its title
for (const it of idx) if (it.card && it.label === it.card) entries.push({ key: "card:" + it.card, label: it.card, haystack: [it.card, it.sublabel].join(" ").toLowerCase() });
let fail = 0;
const expect = (q, keyPart, within) => {
    const r = S.rank(entries, q, 100).slice(0, within || 5).map(e => e.key);
    if (!r.some(k => k.includes(keyPart))) { fail++; console.log(`FAIL "${q}" → wanted ${keyPart} in top ${within || 5}, got ${JSON.stringify(r)}`); }
};
expect("make the bar smaller", "bar.");
expect("rounded corners", "appearance.radius");
expect("square corners", "appearance.radius.enable", 8);
expect("dark mode", "appearance");
expect("text size", "appearance.fonts.scale");
expect("plain colour instead of patterns", "appearance.lookTextures");
expect("wifi", "network");
expect("hide the dock", "dock");
expect("Bar layout", "card:Bar layout", 1);
expect("bar modules", "card:Bar modules", 1);
expect("level", "card:Profile", 3);
expect("xp", "card:Profile", 3);
expect("avatar", "card:Profile", 3);
expect("profile picture", "card:Profile", 3);
expect("trophies", "card:Trophies", 3);
// Desktop themes, in plain words.
expect("desktop theme", "card:Desktop theme", 1);
expect("neon theme", "card:Desktop theme", 3);
expect("hud", "card:Desktop theme", 3);
expect("neon", "card:Desktop theme", 3);
expect("mainframe", "card:Desktop theme", 3);
expect("cyberpunk", "card:Desktop theme", 3);
expect("terminal look", "card:Desktop theme", 5);
expect("screen effect", "desktopTheme.screenEffect", 5);
process.exit(fail ? 1 : (console.log("settings search ok"), 0));

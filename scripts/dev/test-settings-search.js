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
expect("broadsheet", "card:Desktop theme", 3);
expect("newspaper look", "card:Desktop theme", 5);
expect("screen effect", "desktopTheme.screenEffect", 5);
// The launcher's styles and faces. expectCard: a result within the top N opens the card (the card
// itself, or one of its keys, which the palette opens on the card listing it in configKeys).
const cardKeys = {};
for (const it of idx) if (it.card) cardKeys[it.card] = new Set(["card:" + it.card].concat(it.keys || []));
const expectCard = (q, card, within) => {
    const r = S.rank(entries, q, 100).slice(0, within).map(e => e.key);
    if (!r.some(k => cardKeys[card].has(k))) { fail++; console.log(`FAIL "${q}" → wanted the ${card} card in top ${within}, got ${JSON.stringify(r)}`); }
};
expect("launcher style", "card:Launcher style", 1);
expectCard("wheel", "Launcher style", 3);
expectCard("app tree", "Launcher style", 1);
expectCard("card catalogue", "Launcher style", 1);
expect("launcher face", "search.face", 3);
expect("wheel face", "search.face", 3);
// The pill's auto-hide.
expectCard("auto hide", "Auto-hide", 3);
expectCard("hide pill", "Auto-hide", 3);
expectCard("intellihide", "Auto-hide", 3);
expectCard("bar auto hide", "Bar auto-hide", 3);
expectCard("hide bar", "Bar auto-hide", 3);
expectCard("bar intellihide", "Bar auto-hide", 3);
// Which edge each sidebar opens from.
expectCard("sidebar side", "Sidebar Side", 3);
expectCard("sidebar on the right", "Sidebar Side", 3);
// Panels, tabs and widths of the sidebars.
expectCard("sidebar panels", "Sidebar Panels", 3);
expectCard("sidebar tabs", "Sidebar Panels", 3);
expectCard("sidebar width", "Sidebar Panels", 3);
expectCard("move panels", "Sidebar Panels", 3);
// The AI sidebar's cards (Services → AI).
expectCard("ai model", "AI chat", 3);
expectCard("api key", "AI chat providers", 3);
expectCard("chat provider", "AI chat providers", 3);
expectCard("pi", "pi", 3);
expectCard("agent", "AI: your agents (harnesses)", 3);
expectCard("approve commands", "AI approval rules", 3);
expectCard("sandbox", "AI work mode protection", 3);
process.exit(fail ? 1 : (console.log("settings search ok"), 0));

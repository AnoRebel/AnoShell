// node scripts/dev/test-changelog.js — changelog search and rendering (modules/settings/changelog.js).
const fs = require("fs"), path = require("path"), assert = require("assert");
const src = fs.readFileSync(path.join(__dirname, "../../modules/settings/changelog.js"), "utf8").replace(".pragma library", "");
const C = new Function(src + "; return { matches, hits, toHtml };")();
const s = { version: "0.3.3", date: "2026-12-18", body: "### Fixed\n- **Wallpaper** hung <sometimes>\n- `anod` fix\n\nA wallpaper note." };
assert(C.matches(s, "WALLPAPER") && C.matches(s, "0.3.3") && C.matches(s, "") && !C.matches(s, "bluetooth"));
assert.strictEqual(C.hits(s, "wallpaper"), 2);
const h = C.toHtml(s.body, "wallpaper", "#ff0");
assert(h.includes("<p><b>Fixed</b></p>"), h);
assert(h.includes("<ul><li><b><span style=\"background-color:#ff0\">Wallpaper</span></b> hung &lt;sometimes&gt;</li><li><code>anod</code> fix</li></ul>"), h);
assert(h.includes("<p>A <span style=\"background-color:#ff0\">wallpaper</span> note.</p>"), h);
assert(C.toHtml("a.b", ".", "#ff0").includes("a<span style=\"background-color:#ff0\">.</span>b")); // searched literally
assert.strictEqual(C.hits({ body: "a.b" }, "."), 1);
console.log("changelog: ok");

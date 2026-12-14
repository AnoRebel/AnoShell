// Check for the sidebar edge maths. Run: node scripts/dev/test-sidebar-edge.js
const fs = require("fs"), path = require("path");
const src = fs.readFileSync(path.join(__dirname, "../../modules/common/SidebarEdge.js"), "utf8").replace(".pragma library", "");
const E = new Function(src + "; return { norm, dir, range, leftX, progress, clash };")();
const a = (c, m) => { if (!c) throw new Error(m) };
a(E.norm("left", "right") === "left" && E.norm("up", "right") === "right" && E.norm(undefined, "left") === "left", "norm");
a(E.dir("left") === -1 && E.dir("right") === 1, "dir");
a(JSON.stringify(E.range("left", 1280, 420)) === '{"from":0,"to":420}', "range left");
a(JSON.stringify(E.range("right", 1280, 420)) === '{"from":860,"to":1280}', "range right");
// body 400 wide, margin 10, inset 6: opens flush to its own edge, slides out by `away` past that edge
a(E.leftX("left", 1280, 6, 10, 400, 0) === 16, "left open x");
a(E.leftX("right", 1280, 6, 10, 400, 0) === 864, "right open x");
a(E.leftX("left", 1280, 6, 10, 400, -420) === -404, "left slid x");
a(E.leftX("right", 1280, 6, 10, 400, 420) === 1284, "right slid x is past the screen");
a(E.progress(0, 420) === 1 && E.progress(-420, 420) === 0 && E.progress(210, 420) === 0.5, "progress");
a(E.clash("left", "left") && !E.clash("left", "right"), "clash");
console.log("sidebar edge ok");

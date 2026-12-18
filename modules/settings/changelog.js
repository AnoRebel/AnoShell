.pragma library
// Changelog sections (anod's updates.changelog / updates.status: {version,
// date, body}) as rich text for Settings → Updates and the update card, with
// search: matches() filters sections, toHtml() highlights the hits.
// Test: node scripts/dev/test-changelog.js

function _esc(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function _reEsc(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

// Whether a section has the query in its version, date or text (any case).
function matches(section, query) {
    var q = String(query || "").trim().toLowerCase();
    if (!q) return true;
    return [section.version, section.date, section.body].join("\n").toLowerCase().indexOf(q) >= 0;
}

// How many times the query occurs in the section's text.
function hits(section, query) {
    var q = String(query || "").trim();
    if (!q) return 0;
    var m = String(section.body || "").match(new RegExp(_reEsc(q), "gi"));
    return m ? m.length : 0;
}

// The small markdown CHANGELOG.md uses (### headings, - lists, **bold**,
// `code`, [text](url)) as Qt rich text; query hits get a highlight colour.
function toHtml(body, query, highlight) {
    var q = String(query || "").trim();
    var text = _esc(body || "");
    if (q) text = text.replace(new RegExp(_reEsc(_esc(q)), "gi"), function (m) { return "\u0001" + m + "\u0002"; });
    var out = [], inList = false;
    text.split("\n").forEach(function (line) {
        var li = /^\s*[-*]\s+(.*)$/.exec(line);
        if (inList && !li) { out.push("</ul>"); inList = false; }
        var h = /^#{3,6}\s+(.*)$/.exec(line);
        if (h) out.push("<p><b>" + h[1] + "</b></p>");
        else if (li) { if (!inList) { out.push("<ul>"); inList = true; } out.push("<li>" + li[1] + "</li>"); }
        else if (line.trim()) out.push("<p>" + line + "</p>");
    });
    if (inList) out.push("</ul>");
    return out.join("")
        .replace(/\*\*(.+?)\*\*/g, "<b>$1</b>")
        .replace(/`([^`]+)`/g, "<code>$1</code>")
        .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, '<a href="$2">$1</a>')
        .replace(/\u0001/g, '<span style="background-color:' + (highlight || "#806a00") + '">')
        .replace(/\u0002/g, "</span>");
}


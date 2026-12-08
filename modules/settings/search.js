.pragma library
// Plain-language matching for the Settings search: filler words are dropped,
// each word also matches its synonyms, and an entry is kept when it holds
// every meaningful word (or all but one, for queries of three words or more).
// Ranked by matched words, then by how well the label itself matches.

const STOP = new Set(["a", "an", "the", "my", "me", "i", "to", "of", "for", "in", "on", "at", "is", "it",
    "make", "set", "change", "want", "how", "do", "can", "where", "turn", "get", "use", "with", "and", "or",
    "please", "be", "more", "less", "too", "very", "this", "that", "should", "would"]);

// Word → words that mean the same here. Both directions are looked up.
const SYN = {
    smaller: ["size", "height", "width", "scale", "compact"], bigger: ["size", "height", "width", "scale"],
    larger: ["size", "height", "width", "scale"], size: ["height", "width", "scale"], tall: ["height"], wide: ["width"],
    dark: ["darkmode", "scheme", "theme"], light: ["darkmode", "scheme", "theme"],
    round: ["radius", "rounding", "corner"], rounded: ["radius", "rounding", "corner"], corners: ["radius", "rounding", "corner"],
    corner: ["radius", "rounding"], square: ["radius", "rounding", "corner"],
    font: ["font", "fonts", "text", "typeface", "family"], text: ["font", "size"], typeface: ["font"],
    wallpaper: ["wallpaper", "background"], background: ["wallpaper"],
    notification: ["notifications", "notify", "popup"], notifications: ["notify", "popup"],
    volume: ["audio", "sound"], sound: ["audio", "sounds", "volume"], audio: ["volume", "sound"],
    brightness: ["backlight", "screen"], dim: ["brightness", "backlight"],
    transparent: ["opacity", "transparency", "translucent", "glass"], transparency: ["opacity", "glass"],
    shortcut: ["keybind", "keybinds", "key", "bind"], shortcuts: ["keybind", "keybinds"], hotkey: ["keybind"], hotkeys: ["keybinds"],
    keys: ["keybinds", "keyboard"], wifi: ["network", "wi-fi", "wireless"], internet: ["network"],
    battery: ["power", "charge"], power: ["battery", "session"], clock: ["time", "clock"], time: ["clock"],
    launcher: ["search", "apps", "launcher"], apps: ["launcher", "applications"], pattern: ["texture", "textures", "patterns"],
    patterns: ["texture", "textures"], texture: ["patterns"], plain: ["patterns", "texture"],
    animation: ["animations", "motion"], animations: ["motion"], speed: ["duration", "motion"], fast: ["speed", "duration"],
    slow: ["speed", "duration"], screen: ["display", "monitor"], monitor: ["display", "displays"], display: ["monitor"],
    lock: ["lockscreen", "lock"], sleep: ["idle", "suspend"], idle: ["sleep"], widgets: ["pieces"], widget: ["pieces", "piece"],
    desktop: ["pieces", "desktop"], colors: ["colours", "palette", "theme"], colours: ["colors", "palette", "theme"],
    color: ["colour", "palette", "theme"], colour: ["color", "palette", "theme"], blur: ["glass", "blur"],
    gap: ["gaps", "bezel", "margin"], gaps: ["gap", "bezel"], hide: ["autohide", "hide"], weather: ["weather", "location"],
    music: ["media", "mpris", "player"], media: ["music", "player"], bar: ["bar", "panel"], dock: ["dock", "taskbar"],
    taskbar: ["dock", "bar"], cursor: ["pointer", "mouse"], mouse: ["cursor", "pointer"], pointer: ["cursor"],
    terminal: ["terminal", "kitty", "foot"], night: ["nightlight", "warm"], warm: ["night", "nightlight", "temperature"],
};

const squash = t => t.replace(/[^a-z0-9]+/g, "");

// Words of the query worth matching, each with its alternatives (squashed).
function terms(query) {
    const words = String(query || "").toLowerCase().split(/\s+/).map(w => w.replace(/^[^a-z0-9]+|[^a-z0-9]+$/g, "")).filter(w => w.length > 0);
    const kept = words.filter(w => !STOP.has(w));
    const use = kept.length ? kept : words;
    return use.map(w => {
        const alts = [w].concat(SYN[w] || []);
        // Plural / singular.
        if (w.endsWith("s") && w.length > 3) alts.push(w.slice(0, -1)); else alts.push(w + "s");
        return { word: w, alts: alts.map(squash).filter(a => a.length > 0) };
    });
}

// Matched-term count of one entry (haystack lower-cased; squashed copy cached by the caller).
function hits(ts, haystack, squashed) {
    let n = 0;
    for (const t of ts)
        if (t.alts.some(a => haystack.indexOf(a) >= 0 || squashed.indexOf(a) >= 0)) n++;
    return n;
}

function needed(ts) { return ts.length >= 3 ? ts.length - 1 : ts.length; }

// entries: [{ key, label, haystack }] → ranked matches.
function rank(entries, query, limit) {
    const ts = terms(query);
    if (ts.length === 0) return [];
    const need = needed(ts);
    const scored = [];
    for (const e of entries) {
        if (e._squashed === undefined) e._squashed = squash(e.haystack);
        const h = hits(ts, e.haystack, e._squashed);
        if (h < need) continue;
        const label = squash(String(e.label || "").toLowerCase());
        const inLabel = label.length ? ts.filter(t => t.alts.some(a => label.indexOf(a) >= 0)).length : 0;
        const exact = label.length && label === ts.map(t => squash(t.word)).join("") ? 1 : 0;
        scored.push({ e, s: h * 10 + exact * 8 + inLabel * 3 - Math.min(5, e.key.length / 20) });
    }
    scored.sort((a, b) => b.s - a.s);
    return scored.slice(0, limit || 100).map(x => x.e);
}

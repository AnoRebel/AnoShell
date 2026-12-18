.pragma library

// Reading EasyEffects' command line (services/EasyEffects.qml). Pure;
// checked by scripts/dev/test-easyeffects.js.

// The reader's output: "off" when EasyEffects isn't running, else the answers
// of `-b 3`, `-p`, `-s`, `--audio-sharing 3` and `--microphone-monitoring 3`,
// in that order, each section ended by a "---" line. A toggle EasyEffects
// doesn't know (an older version) reads as null.
function parse(text) {
    const parts = String(text ?? "").split(/^---$/m)
    if (parts.length < 3) return { available: false }
    const state = s => { const t = String(s ?? "").trim(); return t === "1" ? true : t === "2" ? false : null }
    // -p: "Output presets:" then "N<tab>name" lines, then "Input presets:" and its own.
    const names = s => String(s ?? "").split("\n").map(l => l.match(/^\s*\d+\t(.+)$/)).filter(m => !!m).map(m => m[1].trim())
    const p = parts[1]
    const i = p.search(/Input presets:/)
    const out = i < 0 ? p : p.slice(0, i), inp = i < 0 ? "" : p.slice(i)
    // -s: "input: <name>" and "output: <name>" (empty when none was loaded).
    const last = k => ((parts[2].match(new RegExp("^\\s*" + k + ":[ \\t]*(.*)$", "m")) ?? [])[1] ?? "").trim()
    return {
        available: true,
        bypassed: state(parts[0]) === true,
        outputPresets: names(out),
        inputPresets: names(inp),
        output: last("output"),
        input: last("input"),
        audioSharing: state(parts[3]),
        micMonitoring: state(parts[4]),
    }
}

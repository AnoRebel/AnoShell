.pragma library
// The options a user adds to `netbird up` / `tailscale up` in Settings: read
// from what they typed or pasted (a whole "sudo netbird up …" works too), kept
// as separate arguments and never run through a shell.
// Check: node scripts/dev/test-vpn-options.js

function words(text) {
    var m = String(text || "").replace(/\\\r?\n/g, " ").match(/(?:[^\s"']+|"[^"]*"|'[^']*')+/g) || [];
    return m.map(function (w) { return w.replace(/"([^"]*)"|'([^']*)'/g, function (_, a, b) { return a !== undefined ? a : b; }); });
}

// { args, admin, server, setupKey, error }: admin, server and setupKey are set
// only when the text holds them; they are kept elsewhere, not in args.
function parse(text, program) {
    var w = words(text), out = { args: [], admin: false, server: "", setupKey: "", error: "" };
    if (w[0] === "sudo" || w[0] === "doas" || w[0] === "pkexec") { out.admin = true; w.shift(); }
    if (w[0] !== undefined && w[0].split("/").pop() === program) { w.shift(); if (w[0] === "up") w.shift(); }
    if (w.length && w[0].charAt(0) !== "-") { out.error = "Options start with a dash, like --allow-server-ssh"; return out; }
    for (var i = 0; i < w.length; i++) {
        var eq = w[i].charAt(0) === "-" ? w[i].indexOf("=") : -1;
        var flag = eq > 0 ? w[i].slice(0, eq) : w[i];
        var value = function () { return eq > 0 ? w[i].slice(eq + 1) : (w[++i] || ""); };
        if (program === "netbird" && (flag === "--setup-key" || /^-k/.test(flag))) {
            out.setupKey = /^-k./.test(flag) ? w[i].slice(2).replace(/^=/, "") : value();
            if (!out.setupKey || out.setupKey.charAt(0) === "-") { out.error = "The setup key is missing after " + flag; return out; }
        } else if (program === "netbird" && (flag === "--management-url" || flag === "-m")) {
            out.server = value();
        } else if (flag === "--preshared-key" || flag === "--auth-key" || flag === "--authkey") {
            out.error = flag + " is a secret, and these options are saved in config.json: use it once in a terminal instead"; return out;
        } else if (flag === "--foreground-mode" || flag === "-F") {
            out.error = flag + " would never finish connecting"; return out;
        } else if (flag !== "--no-browser") out.args.push(w[i]);
    }
    return out;
}

// Back to one line for the text field.
function join(args) {
    return (args || []).map(function (a) { return /[\s"']/.test(a) || a === "" ? (a.indexOf('"') < 0 ? '"' + a + '"' : "'" + a + "'") : a; }).join(" ");
}

// The command that connects. As administrator it goes through pkexec, which asks
// for your password; NetBird picks the profile by SUDO_USER, which only sudo
// sets, and would use root's own profile without it.
function upCommand(program, args, opts) {
    var cmd = [program, "up"].concat(program === "netbird" ? ["--no-browser"] : [], args || []);
    if (opts.keyFile && !(args || []).some(function (a) { return a.indexOf("--setup-key-file") === 0; })) cmd.push("--setup-key-file", opts.keyFile);
    if (opts.server) cmd.push("--management-url", opts.server);
    return opts.admin ? ["pkexec", "env", "SUDO_USER=" + opts.user].concat(cmd) : cmd;
}

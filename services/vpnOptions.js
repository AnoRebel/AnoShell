.pragma library
// The options a user adds to `netbird up` / `tailscale up` in Settings: read
// from what they typed or pasted (a whole "sudo netbird up …" works too), kept
// as separate arguments and never run through a shell.
// Check: node scripts/dev/test-vpn-options.js

// The options Settings shows as boxes (and short fields: `ask`). The rest are
// typed. Names from `netbird up --help` (0.85) and Tailscale's cmd/tailscale/cli/up.go;
// `def`: on unless turned off.
var KNOWN = {
    netbird: [
        { title: "SSH server on this computer", items: [
            { flag: "--allow-server-ssh", label: "Allow SSH from your network" },
            { flag: "--enable-ssh-root", label: "Allow logging in as root" },
            { flag: "--enable-ssh-sftp", label: "File transfer (SFTP)" },
            { flag: "--enable-ssh-local-port-forwarding", label: "Local port forwarding" },
            { flag: "--enable-ssh-remote-port-forwarding", label: "Remote port forwarding" },
            { flag: "--disable-ssh-auth", label: "No SSH login check", hint: "Anyone your network's rules let in gets a shell" }] },
        { title: "Network", items: [
            { flag: "--disable-dns", label: "Leave DNS alone" },
            { flag: "--disable-client-routes", label: "Don't use routes from others" },
            { flag: "--disable-server-routes", label: "Don't route for others" },
            { flag: "--disable-ipv6", label: "No IPv6" },
            { flag: "--force-relay", label: "Always connect through a relay" },
            { flag: "--network-monitor", short: "-N", label: "Reconnect when the network changes" },
            { flag: "--disable-auto-connect", label: "Don't connect when NetBird starts" }] },
        { title: "Protection", items: [
            { flag: "--block-inbound", label: "Block incoming connections" },
            { flag: "--block-lan-access", label: "Keep others off your local network" },
            { flag: "--disable-firewall", label: "Leave the firewall alone", silent: true },
            { flag: "--allow-remote-jobs", label: "Let the server run jobs here", hint: "Such as collecting debug files" }] },
        { title: "", items: [
            { flag: "--hostname", short: "-n", label: "Name of this computer", ask: "my-laptop" },
            { flag: "--mtu", label: "MTU", ask: "1280" },
            { flag: "--wireguard-port", label: "Port", ask: "51820" }] }
    ],
    tailscale: [
        { title: "Network", items: [
            { flag: "--accept-dns", label: "Use the network's DNS", def: true },
            { flag: "--accept-routes", label: "Use routes from others" },
            { flag: "--exit-node-allow-lan-access", label: "Reach your local network while using an exit node" },
            { flag: "--shields-up", label: "Block incoming connections" }] },
        { title: "Offered to others", items: [
            { flag: "--ssh", label: "Tailscale SSH server" },
            { flag: "--advertise-exit-node", label: "Offer this computer as an exit node" },
            { flag: "--advertise-connector", label: "Offer it as an app connector" },
            { flag: "--snat-subnet-routes", label: "Hide the source address on shared routes", def: true },
            { flag: "--stateful-filtering", label: "Stateful filtering of forwarded traffic" },
            { flag: "--report-posture", label: "Report device posture" }] },
        { title: "", items: [
            { flag: "--exit-node", label: "Exit node", ask: "name, IP or auto:any" },
            { flag: "--advertise-routes", label: "Shared routes", ask: "10.0.0.0/8,192.168.0.0/24" },
            { flag: "--hostname", label: "Name of this computer", ask: "my-laptop" },
            { flag: "--operator", label: "User allowed without sudo", ask: "your user name" },
            { flag: "--login-server", label: "Control server", ask: "https://headscale.example.com" }] }
    ]
};
function _items(program) {
    return (KNOWN[program] || []).reduce(function (all, g) { return all.concat(g.items); }, []);
}

// Saved args → { set: { flag: true | false | "value" }, extra: [the others] }.
function split(args, program) {
    var out = { set: {}, extra: [] }, items = _items(program);
    for (var i = 0; i < (args || []).length; i++) {
        var a = args[i], eq = a.charAt(0) === "-" ? a.indexOf("=") : -1, name = eq > 0 ? a.slice(0, eq) : a;
        var it = items.filter(function (x) { return x.flag === name || x.short === name; })[0];
        if (!it) out.extra.push(a);
        else if (it.ask) out.set[it.flag] = eq > 0 ? a.slice(eq + 1) : (args[++i] || "");
        else out.set[it.flag] = eq < 0 || !/^(false|f|0)$/i.test(a.slice(eq + 1));
    }
    return out;
}
// And back. A box turned off stays as --flag=false: both programs remember the
// last value, so leaving it out would change nothing.
function build(program, set, extra) {
    return _items(program).filter(function (x) { return set[x.flag] !== undefined && set[x.flag] !== ""; }).map(function (x) {
        return set[x.flag] === true ? x.flag : x.flag + "=" + set[x.flag];
    }).concat(extra || []);
}

// What the program uses now, from `netbird debug config` / `tailscale debug prefs`
// (JSON): { set: { flag: value } for the known ones it reports, others: [flags on
// that have no box] }. null when it can't be read. Keys and secrets are left out.
var NETBIRD_CONFIG = {
    "--allow-server-ssh": "serverSSHAllowed", "--enable-ssh-root": "enableSSHRoot", "--enable-ssh-sftp": "enableSSHSFTP",
    "--enable-ssh-local-port-forwarding": "enableSSHLocalPortForwarding", "--enable-ssh-remote-port-forwarding": "enableSSHRemotePortForwarding",
    "--disable-ssh-auth": "disableSSHAuth", "--disable-dns": "disableDns", "--disable-client-routes": "disableClientRoutes",
    "--disable-server-routes": "disableServerRoutes", "--disable-ipv6": "disableIpv6", "--force-relay": "forceRelay",
    "--network-monitor": "networkMonitor", "--disable-auto-connect": "disableAutoConnect", "--block-inbound": "blockInbound",
    "--block-lan-access": "blockLanAccess", "--allow-remote-jobs": "remoteJobsAllowed", "--mtu": "mtu", "--wireguard-port": "wireguardPort"
};
var NETBIRD_OTHER = { "--enable-rosenpass": "rosenpassEnabled", "--allow-server-vnc": "serverVNCAllowed", "--disable-vnc-approval": "disableVNCApproval",
    "--enable-pq-mlkem": "pqMlkemEnabled", "--pq-mlkem-strict": "pqMlkemStrict" };
function active(program, text) {
    var c, out = { set: {}, others: [] }, f;
    try { c = JSON.parse(text); } catch (e) { return null; }
    if (!c || typeof c !== "object") return null;
    if (program === "netbird") {
        for (f in NETBIRD_CONFIG) {
            var v = c[NETBIRD_CONFIG[f]];
            if (typeof v === "boolean") out.set[f] = v;
            else if (typeof v === "number" && v > 0) out.set[f] = String(v);
        }
        for (f in NETBIRD_OTHER) if (c[NETBIRD_OTHER[f]] === true) out.others.push(f);
        return out;
    }
    if (program !== "tailscale" || typeof c.CorpDNS !== "boolean") return null;
    var routes = c.AdvertiseRoutes || [], all = function (r) { return r === "0.0.0.0/0" || r === "::/0"; };
    out.set = {
        "--accept-dns": c.CorpDNS, "--accept-routes": !!c.RouteAll, "--exit-node-allow-lan-access": !!c.ExitNodeAllowLANAccess,
        "--shields-up": !!c.ShieldsUp, "--ssh": !!c.RunSSH, "--advertise-exit-node": routes.some(all),
        "--advertise-connector": !!(c.AppConnector && c.AppConnector.Advertise), "--snat-subnet-routes": !c.NoSNAT,
        "--stateful-filtering": c.NoStatefulFiltering === false, "--report-posture": !!c.PostureChecking,
        "--exit-node": c.AutoExitNode ? "auto:" + c.AutoExitNode : c.ExitNodeIP || "",
        "--advertise-routes": routes.filter(function (r) { return !all(r); }).join(","),
        "--hostname": c.Hostname || "", "--operator": c.OperatorUser || "",
        "--login-server": /^https:\/\/(controlplane|login)\.tailscale\.com\/?$/.test(c.ControlURL || "") ? "" : c.ControlURL || ""
    };
    return out;
}
// Saved options that aren't in use yet. A computer's name can come back altered
// ("my pc" as "my-pc"), so it isn't compared.
function pending(program, set, now) {
    return _items(program).map(function (x) { return x.flag; }).filter(function (f) {
        return f !== "--hostname" && set[f] !== undefined && now[f] !== undefined && String(set[f]) !== String(now[f]);
    });
}
// NetBird keeps what isn't mentioned, so what it already uses needn't be saved.
function prune(program, set, now) {
    var out = {};
    for (var f in set) if (program !== "netbird" || now[f] === undefined || String(set[f]) !== String(now[f])) out[f] = set[f];
    return out;
}
// `tailscale up` with any option refuses to run unless every other one that is
// not at its default is given too.
function complete(program, args, now) {
    if (program !== "tailscale" || !(args || []).length) return args || [];
    var s = split(args, program), set = {};
    _items(program).forEach(function (x) {
        var d = x.ask ? "" : !!x.def;
        if (s.set[x.flag] !== undefined) set[x.flag] = s.set[x.flag];
        else if (now[x.flag] !== undefined && now[x.flag] !== d) set[x.flag] = now[x.flag];
    });
    return build(program, set, s.extra);
}

// Whether connecting with these needs administrator rights. NetBird (client/server/
// ssh_gate.go) refuses other users only a change that opens the computer: turning one
// of these on, or, while its SSH or VNC server is on, another server or unblocking
// incoming connections. Repeating what it already has is fine. Tailscale takes
// commands from root and its operator only.
function needsAdmin(program, args, now, others, opts) {
    if (program === "tailscale") return !now["--operator"] || now["--operator"] !== opts.user;
    if (program !== "netbird") return false;
    var s = split(args, program), has = function (f) { return (others || []).indexOf(f) >= 0; };
    var turnsOn = ["--allow-server-ssh", "--enable-ssh-root", "--disable-ssh-auth", "--allow-remote-jobs"].some(function (f) { return s.set[f] === true && now[f] !== true; })
        || s.extra.some(function (a) {
            var f = a.split("=")[0], off = /=(false|f|0)$/i.test(a);
            return (f === "--allow-server-vnc" || f === "--disable-vnc-approval") && !off && !has(f) || f === "--local-metrics-address";
        });
    var remote = now["--allow-server-ssh"] === true || has("--allow-server-vnc");
    return turnsOn || remote && (!!opts.server || now["--block-inbound"] === true && s.set["--block-inbound"] === false);
}

function words(text) {
    var m = String(text || "").replace(/\\\r?\n/g, " ").match(/(?:[^\s"']+|"[^"]*"|'[^']*')+/g) || [];
    return m.map(function (w) { return w.replace(/"([^"]*)"|'([^']*)'/g, function (_, a, b) { return a !== undefined ? a : b; }); });
}

// { args, admin, server, setupKey, whole, error }: whole = a full command, not
// just options; admin, server and setupKey are set
// only when the text holds them; they are kept elsewhere, not in args.
function parse(text, program) {
    var w = words(text), out = { args: [], admin: false, server: "", setupKey: "", whole: false, error: "" };
    if (w[0] === "sudo" || w[0] === "doas" || w[0] === "pkexec") { out.admin = true; w.shift(); }
    if (w[0] !== undefined && w[0].split("/").pop() === program) { out.whole = true; w.shift(); if (w[0] === "up") w.shift(); }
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
        } else if (flag === "--preshared-key" || flag === "--auth-key" || flag === "--authkey" || flag === "--client-secret" || flag === "--id-token") {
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

// The VPN shown when none is picked. One that has just come up wins over one
// that is down; one you disconnect stays (so it can be connected again) even
// while another is up. `was`/`up`: names up before and now.
function pickAuto(found, was, up, installed) {
    if (up.includes(found)) return found
    const fresh = up.filter(n => !was.includes(n))
    if (fresh.length) return fresh[0]
    if (installed.includes(found)) return found
    return up[0] ?? (installed.length === 1 ? installed[0] : "")
}

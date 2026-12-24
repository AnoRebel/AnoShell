pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "vpnOptions.js" as Options

/**
 * VPN connection status + control for the active configured provider.
 *
 * Supported providers: tailscale, netbird, warp (Cloudflare), wireguard,
 * plus a "custom" provider that lets users specify connectCmd /
 * disconnectCmd / interface in config. The active provider is the first
 * entry in Config.options.vpn.providers with enabled=true. NetBird and
 * Tailscale entries also take `args` (options added to `up`) and `admin`
 * (connect as administrator, through pkexec).
 *
 * Exposes:
 *   connected, connecting    state booleans
 *   status                   { connected, state, reason, authUrl }
 *   providerName             active provider id ("tailscale" / "netbird" / "warp" / "wireguard" / custom name)
 *   currentConfig            { connectCmd, disconnectCmd, interface, displayName }
 * Methods:
 *   connect(), disconnect(), toggle(), checkStatus()
 *
 * Status detection uses each provider's CLI (`tailscale status --json`,
 * `netbird status --json`, `warp-cli status`, `ip link show <iface>`)
 * and is automatically refreshed on NetworkManager events (anod's, else `nmcli monitor`).
 *
 * Adapted from caelestia/services/VPN.qml. Changes:
 *   - GlobalConfig.utilities.vpn.provider → Config.options.vpn.providers
 *   - Toaster.toast(...) calls dropped (caelestia-specific UI primitive
 *     not present in ano). State transitions log to console; UI surfaces
 *     can subscribe to status changes for their own toasts.
 *   - GlobalConfig.utilities.toasts.vpnChanged read replaced with
 *     Config.options.vpn.notifyOnChange flag (default true).
 *
 * Service is dormant when no provider in Config.options.vpn.providers
 * has enabled=true, OR when Config.options.vpn.enable is false.
 */
Singleton {
    id: root

    property bool connected: false
    property var status: ({
            connected: false,
            state: "disconnected",
            reason: "",
            authUrl: ""
        })

    // Desktop notification on connect/disconnect (vpn.notifyOnChange). Changes
    // before the first status check completes are the initial state, not news,
    // and so is picking another provider or none: nothing disconnected.
    property bool _statusKnown: false
    onConnectedChanged: {
        Qt.callLater(root.readActive)
        if (!root._statusKnown) return
        if (!(Config.options?.vpn?.notifyOnChange ?? true)) return
        const name = root.currentConfig?.displayName ?? root.providerName
        Quickshell.execDetached(["notify-send", "-a", "Ano Shell", "-i", root.connected ? "network-vpn" : "network-vpn-disconnected",
            root.connected ? `${name} connected` : `${name} disconnected`])
    }

    readonly property bool connecting: connectProc.running || disconnectProc.running
    readonly property bool serviceEnabled: Config.options?.vpn?.enable ?? true
    readonly property var providers: Config.options?.vpn?.providers ?? []
    // The one you picked ("" = automatic: the one that is connected, else the
    // only one installed), and the one in use.
    readonly property string picked: Array.from(providers).find(p => typeof p === "object" && p.enabled === true)?.name ?? ""
    property string found: ""
    readonly property bool enabled: serviceEnabled && (picked !== "" || found !== "")
    readonly property var providerInput: {
        const enabledProvider = providers.find(p => typeof p === "object" ? (p.enabled === true) : false);
        if (enabledProvider) return enabledProvider;
        if (root.found === "") return "wireguard";
        return Array.from(providers).find(p => typeof p === "object" && p.name === root.found) ?? { name: root.found };
    }
    readonly property bool isCustomProvider: typeof providerInput === "object"
    readonly property string providerName: isCustomProvider ? (providerInput.name || "custom") : String(providerInput)
    readonly property string interfaceName: (isCustomProvider ? (providerInput.interface || "") : "") || (providerName === "wireguard" ? "wg0" : "")
    readonly property var currentConfig: {
        const name = providerName;
        const iface = interfaceName;
        const defaults = getBuiltinDefaults(name, iface);

        if (isCustomProvider) {
            const custom = providerInput;
            return {
                connectCmd: custom.connectCmd || (root.takesOptions ? root._upCommand("") : defaults.connectCmd),
                disconnectCmd: custom.disconnectCmd || root._downCommand(defaults.disconnectCmd),
                interface: custom.interface || defaults.interface,
                displayName: custom.displayName || defaults.displayName
            };
        }

        return root.takesOptions ? Object.assign({}, defaults, { connectCmd: root._upCommand(""), disconnectCmd: root._downCommand(defaults.disconnectCmd) }) : defaults;
    }
    // Tailscale takes `down` from root and its operator only, like `up`.
    function _downCommand(cmd) { return root.providerName === "tailscale" && (root.upAdmin || root.adminNeeded) ? ["pkexec"].concat(cmd) : cmd }

    // ── Options for `up` (NetBird, Tailscale) ───────────────────────────
    readonly property bool takesOptions: ["netbird", "tailscale"].includes(root.providerName) && !(root.isCustomProvider && root.providerInput.connectCmd)
    readonly property var upArgs: Array.from(root.isCustomProvider ? (root.providerInput.args ?? []) : []).filter(a => typeof a === "string")
    // Always as administrator (you chose it), or only when the options need it.
    readonly property bool upAdmin: root.isCustomProvider && root.providerInput.admin === true
    function _needsAdmin(server) { return Options.needsAdmin(root.providerName, root.upArgs, root.activeOptions, root.activeOthers, { server: server, user: Quickshell.env("USER") ?? "" }) }
    readonly property bool adminNeeded: root.takesOptions && root._needsAdmin("")
    // As Settings shows them: boxes and fields for the known ones, a text field for the rest.
    readonly property var knownOptions: root.takesOptions ? (Options.KNOWN[root.providerName] ?? []) : []
    readonly property var upOptions: Options.split(root.upArgs, root.providerName)
    readonly property string upText: Options.join(root.upOptions.extra)
    // What the VPN uses now, read from the program itself (so a change made in a
    // terminal shows too); null until it has answered.
    property var _active: null
    readonly property var activeOptions: {
        const set = Object.assign({}, root._active?.set ?? {})
        // Not in NetBird's config dump: the name the network knows this computer by.
        const name = root.providerName === "netbird" ? String(root.status.netbird?.fqdn ?? "").split(".")[0] : ""
        if (root._active && name) set["--hostname"] = name
        return set
    }
    readonly property bool activeKnown: root._active !== null
    readonly property var activeOthers: root._active?.others ?? []
    readonly property var pendingOptions: Options.pending(root.providerName, root.upOptions.set, root.activeOptions)
    // A box or field: what you saved, else what is in use, else the default.
    function optionValue(item) { return root.upOptions.set[item.flag] ?? root.activeOptions[item.flag] ?? item.def ?? (item.ask ? "" : false) }
    function readActive() { if (root.takesOptions && !activeProc.running) activeProc.running = true }
    Process {
        id: activeProc
        property string of: ""
        command: root.providerName === "tailscale" ? ["tailscale", "debug", "prefs"] : ["netbird", "debug", "config"]
        onStarted: of = root.providerName
        stdout: StdioCollector { id: activeOut }
        onExited: code => {
            if (activeProc.of !== root.providerName) { root._active = null; Qt.callLater(root.readActive); return }
            const a = code === 0 ? Options.active(activeProc.of, activeOut.text) : null
            if (JSON.stringify(a) !== JSON.stringify(root._active)) root._active = a
        }
    }
    function _saveOptions(set, extra) {
        root.setProviderFields({ args: Options.build(root.providerName, Options.prune(root.providerName, set, root.activeOptions), extra) })
    }
    function setOption(flag, value) { root._saveOptions(Object.assign({}, root.upOptions.set, { [flag]: value }), root.upOptions.extra) }
    // Typed options: a whole pasted command replaces everything, options alone
    // replace the other typed ones and set the boxes they name.
    function setTyped(args, whole) {
        const o = Options.split(args, root.providerName)
        root._saveOptions(Object.assign({}, whole ? {} : root.upOptions.set, o.set), o.extra)
    }
    // A WireGuard tunnel: the name of its file in /etc/wireguard.
    function validTunnel(name) { return /^[A-Za-z0-9_][A-Za-z0-9_=+.-]{0,14}$/.test(name) }
    // NetBird's setup key is a secret: anod keeps it in a file only you can
    // read, and NetBird reads it from there. The shell only checks it's there.
    readonly property string setupKeyFile: `${Directories.secretsDir}/netbird-setup-key`
    property bool hasSetupKey: false
    Process {
        id: keyCheck
        running: root.providerName === "netbird"
        command: ["test", "-s", root.setupKeyFile]
        onExited: code => root.hasSetupKey = code === 0
    }
    function setSetupKey(value, cb) {
        Anod.call("secret.set", { name: "netbird-setup-key", value: value.trim() }, (r, e) => {
            keyCheck.running = true
            if (cb) cb(e ? (e.code === "unavailable" ? "anod isn't running: start it to save the key" : e.message) : "")
        })
    }
    function _upCommand(server) {
        return Options.upCommand(root.providerName, Options.complete(root.providerName, root.upArgs, root.activeOptions), { admin: root.upAdmin || root._needsAdmin(server), user: Quickshell.env("USER") ?? "",
            keyFile: root.providerName === "netbird" && root.hasSetupKey ? root.setupKeyFile : "", server: server })
    }
    function parseOptions(text) { return Options.parse(text, root.providerName) }
    // Changes fields (args, admin) of the provider in use.
    function setProviderFields(fields) {
        const name = root.providerName, list = Array.from(root.providers)
        if (!list.some(p => typeof p === "object" && p.name === name)) list.push({ name: name, enabled: false }) // found, never picked
        Config.setNestedValue("vpn.providers", list.map(p => typeof p === "object" && p.name === name ? Object.assign({}, p, fields) : p))
    }
    // Down and up again, so changed options take effect.
    function reconnect() {
        if (!root.connected || root.connecting || root.netbirdNetworksBusy || disconnectProc.running || connectProc.running) return
        root._afterDown = () => connectProc.exec(root.currentConfig.connectCmd)
        disconnectProc.exec(root.currentConfig.disconnectCmd)
    }
    property var _afterDown: null
    // Why the last connect failed ("" when it didn't).
    property string connectError: ""

    function getBuiltinDefaults(name, iface) {
        const builtins = {
            "wireguard": {
                connectCmd: ["pkexec", "wg-quick", "up", iface],
                disconnectCmd: ["pkexec", "wg-quick", "down", iface],
                interface: iface,
                displayName: iface
            },
            "warp": {
                connectCmd: ["warp-cli", "connect"],
                disconnectCmd: ["warp-cli", "disconnect"],
                interface: "CloudflareWARP",
                displayName: "Warp"
            },
            "netbird": {
                connectCmd: ["netbird", "up", "--no-browser"],
                disconnectCmd: ["netbird", "down"],
                interface: "wt0",
                displayName: "NetBird"
            },
            "tailscale": {
                connectCmd: ["tailscale", "up"],
                disconnectCmd: ["tailscale", "down"],
                interface: "tailscale0",
                displayName: "Tailscale"
            }
        };

        return builtins[name] || {
            connectCmd: [name, "up"],
            disconnectCmd: [name, "down"],
            interface: iface || name,
            displayName: name
        };
    }

    function connect(): void {
        if (status.state === "needs-auth" && status.authUrl) {
            root._openedAuthUrl = ""; // you asked again: open it again
            root.openAuthUrl();
            return;
        }
        if (root.enabled && !connected && !connecting && root.currentConfig && root.currentConfig.connectCmd) {
            connectProc.exec(root.currentConfig.connectCmd);
        }
    }

    function disconnect(): void {
        if (connected && !connecting && root.currentConfig && root.currentConfig.disconnectCmd) {
            disconnectProc.exec(root.currentConfig.disconnectCmd);
        }
    }

    function toggle(): void {
        connected ? disconnect() : connect();
    }

    function checkStatus(): void {
        if (root.enabled && !statusProc.running) {
            statusProc.asked = root.providerName;
            statusProc.running = true;
        }
    }

    function getStatusCommand(): var {
        switch (providerName) {
        case "tailscale":
            return ["tailscale", "status", "--json"];
        case "netbird":
            return ["netbird", "status", "--json"];
        case "warp":
            return ["warp-cli", "status"];
        case "wireguard":
            return ["ip", "link", "show"];
        default:
            return ["ip", "link", "show"];
        }
    }

    function parseTailscaleStatus(output: string): var {
        const status = { connected: false, state: "disconnected", reason: "", authUrl: "" };
        if (!output || output.trim().length === 0) return status;
        if (output.includes("Logged out") || output.includes("Stopped") || output.includes("not running") || output.includes("Tailscale is not running")) {
            status.state = "disconnected";
            return status;
        }
        try {
            const data = JSON.parse(output);
            const backendState = data.BackendState || "";
            if (backendState === "Running") {
                status.connected = true;
                status.state = "connected";
            } else if (backendState === "Starting") {
                status.state = "connecting";
            } else if (backendState === "NeedsLogin" || backendState === "NeedsMachineAuth") {
                status.state = "needs-auth";
                status.reason = backendState === "NeedsLogin" ? "Login required" : "Machine authorization required";
                status.authUrl = data.AuthURL || "";
            }
        } catch (e) {
            if (output.includes("error") || output.includes("Error") || output.includes("failed")) {
                status.state = "disconnected";
                status.reason = "Tailscale may not be running";
            } else {
                status.state = "disconnected";
            }
        }
        return status;
    }

    function parseNetBirdStatus(output: string): var {
        const status = { connected: false, state: "disconnected", reason: "", authUrl: "" };
        try {
            const data = JSON.parse(output);
            const host = u => { try { return String(u ?? "").replace(/^[a-z]+:\/\//, "").replace(/[:/].*$/, "") } catch (e) { return "" } };
            status.netbird = {
                daemon: data.daemonStatus ?? "",
                management: { url: data.management?.url ?? "", host: host(data.management?.url), connected: !!data.management?.connected, error: data.management?.error ?? "" },
                signal: { url: data.signal?.url ?? "", host: host(data.signal?.url), connected: !!data.signal?.connected, error: data.signal?.error ?? "" },
                ip: String(data.netbirdIp ?? "").replace(/\/\d+$/, ""),
                fqdn: data.fqdn ?? "",
                profile: data.profileName ?? "",
                peersConnected: data.peers?.connected ?? 0,
                peersTotal: data.peers?.total ?? 0,
                peers: data.peers?.details ?? []
            };
            const mgmtConnected = data.management?.connected;
            const signalConnected = data.signal?.connected;
            if (mgmtConnected && signalConnected) {
                status.connected = true;
                status.state = "connected";
            } else if (["NeedsLogin", "LoginFailed", "SessionExpired"].includes(data.daemonStatus)) {
                status.state = "needs-auth";
                status.reason = "Login required";
            } else if (data.management?.error) {
                const error = data.management.error;
                if (error.includes("auth") || error.includes("login")) {
                    status.state = "needs-auth";
                    status.reason = "Authentication required";
                } else {
                    status.reason = error;
                }
            }
        } catch (e) {
            status.state = "error";
            status.reason = "Failed to parse status";
        }
        return status;
    }

    function parseWarpStatus(output: string): var {
        const status = { connected: false, state: "disconnected", reason: "", authUrl: "" };
        if (output.includes("Connected")) {
            status.connected = true;
            status.state = "connected";
        } else if (output.includes("Connecting")) {
            status.state = "connecting";
        } else if (output.includes("Unable") || output.includes("Registration Missing") || output.includes("registration") || output.includes("register")) {
            status.state = "needs-auth";
            status.reason = "WARP registration required";
        } else if (!output.includes("Disconnected")) {
            status.state = "error";
            status.reason = "Unknown WARP status";
        }
        return status;
    }

    function parseWireGuardStatus(output: string): var {
        const status = { connected: false, state: "disconnected", reason: "", authUrl: "" };
        const iface = root.currentConfig?.interface || "";
        if (iface && output.includes(iface + ":")) {
            status.connected = true;
            status.state = "connected";
        }
        return status;
    }

    function parseStatusOutput(output: string): var {
        switch (providerName) {
        case "tailscale": return parseTailscaleStatus(output);
        case "netbird":   return parseNetBirdStatus(output);
        case "warp":      return parseWarpStatus(output);
        case "wireguard":
        default:          return parseWireGuardStatus(output);
        }
    }

    function extractAuthUrl(text: string): string {
        const urlMatch = text.match(/(https?:\/\/[^\s]+)/);
        return urlMatch ? urlMatch[1] : "";
    }

    function createAuthStatus(authUrl: string): var {
        return { connected: false, state: "needs-auth", reason: "Authentication required", authUrl: authUrl };
    }

    function updateStatus(newStatus: var): void {
        if (!root.enabled) return; // an answer that came after it was switched off
        const oldState = status.state;
        if (newStatus.state === "needs-auth" && !newStatus.authUrl && status.authUrl) {
            newStatus.authUrl = status.authUrl;
        }
        status = newStatus;
        root.connected = newStatus.connected;
        root._statusKnown = true;
        if (oldState !== newStatus.state) {
            console.log(lc, `VPN state ${oldState} -> ${newStatus.state}`,
                        newStatus.reason ? `(${newStatus.reason})` : "");
        }
    }

    onProviderNameChanged: { root._active = null; Qt.callLater(root.readActive); root._restart() }
    onEnabledChanged: root._restart()
    function _restart() {
        root._statusKnown = false;
        root._health = null;
        root._candidate = null;
        root.connectError = "";
        status = { connected: false, state: "disconnected", reason: "", authUrl: "" };
        root.connected = false;
        root.netbirdNetworks = [];
        root.refreshNetBirdNetworks();
        statusCheckTimer.start();
    }

    Component.onCompleted: {
        if (root.enabled) statusCheckTimer.start()
        root.refreshNetBirdNetworks()
    }

    EventWatch {
        id: nmWatch
        source: "nm"
        active: root.serviceEnabled
        onEvent: statusCheckTimer.restart()
    }
    Process {
        id: nmMonitor
        running: root.serviceEnabled && nmWatch.fallback
        command: ["setpriv", "--pdeathsig", "TERM", "--", "nmcli", "monitor"]
        stdout: SplitParser {
            onRead: statusCheckTimer.restart()
        }
    }

    Process {
        id: statusProc
        property string asked: ""
        // Asked about the provider before a switch: ask again.
        onExited: if (asked !== root.providerName) Qt.callLater(root.checkStatus)
        command: root.getStatusCommand()
        environment: ({ LANG: "C.UTF-8", LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                if (statusProc.asked !== root.providerName) return;
                const newStatus = root.parseStatusOutput(text);
                root.updateStatus(newStatus);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (statusProc.asked === root.providerName && text.trim().length > 0) {
                    if (text.includes("doesn't appear to be running") ||
                        text.includes("failed to connect to local tailscaled") ||
                        text.includes("daemon is not running") ||
                        (text.includes("not running") && (text.includes("netbird") || text.includes("warp")))) {
                        let cmd = "sudo systemctl start ";
                        switch (root.providerName) {
                        case "tailscale": cmd += "tailscaled"; break;
                        case "netbird":   cmd += "netbird"; break;
                        case "warp":      cmd += "warp-svc"; break;
                        default:          cmd += root.providerName + "d"; break;
                        }
                        root.updateStatus({
                            connected: false,
                            state: "disconnected",
                            reason: `Service not running (run: ${cmd})`,
                            authUrl: ""
                        });
                    }
                }
            }
        }
    }

    Process {
        id: connectProc
        onStarted: root.connectError = ""
        onExited: exitCode => {
            root.readActive()
            if (exitCode !== 0) {
                // 126/127 from pkexec: the password prompt was closed or refused.
                const why = connectProc.command[0] === "pkexec" && exitCode >= 126 ? "not authorised as administrator"
                    : connectErr.text.trim().split("\n").pop().slice(0, 200) || `exit code ${exitCode}`;
                root.connectError = why;
                if (Config.options?.vpn?.notifyOnChange ?? true)
                    Quickshell.execDetached(["notify-send", "-a", "Ano Shell", "-i", "network-vpn-disconnected", `${root.currentConfig?.displayName ?? root.providerName} didn't connect`, why]);
                statusCheckTimer.start();
                return;
            }
            if (root.providerName === "tailscale") {
                Qt.callLater(() => {
                    if (root.status.state !== "needs-auth") statusCheckTimer.start();
                });
            } else if (root.status.state !== "needs-auth") {
                statusCheckTimer.start();
            }
        }
        stdout: SplitParser {
            onRead: data => {
                const authUrl = root.extractAuthUrl(data);
                if (authUrl) { root.updateStatus(root.createAuthStatus(authUrl)); if (root.providerName === "netbird") root.openAuthUrl() }
            }
        }
        stderr: StdioCollector {
            id: connectErr
            onStreamFinished: {
                const error = text.trim();
                if (error.includes("Access denied") || error.includes("checkprefs access denied")) {
                    root.updateStatus({
                        connected: false,
                        state: "disconnected",
                        reason: "Permission denied. Run in terminal: sudo tailscale set --operator=$USER",
                        authUrl: ""
                    });
                    return;
                }
                if (error.includes("Unknown device type") || error.includes("Protocol not supported")) {
                    root.updateStatus({
                        connected: false,
                        state: "disconnected",
                        reason: "WireGuard module not loaded. Run: sudo modprobe wireguard",
                        authUrl: ""
                    });
                    return;
                }
                const authUrl = root.extractAuthUrl(error);
                if (authUrl) {
                    root.updateStatus(root.createAuthStatus(authUrl));
                } else if (error.includes("already exists")) {
                    root.connected = true;
                }
            }
        }
    }

    Process {
        id: disconnectProc
        onExited: exitCode => {
            const after = root._afterDown;
            root._afterDown = null;
            if (after && exitCode === 0) after(); else statusCheckTimer.start();
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const error = text.trim();
                if (error && !error.includes("[#]"))
                    console.warn(lc, "Disconnection error:", error);
            }
        }
    }

    Process {
        id: warpRegisterProc
        onExited: exitCode => {
            if (exitCode === 0) statusCheckTimer.start();
        }
    }

    Connections {
        target: root
        function onStatusChanged() {
            if (root.providerName === "warp" &&
                root.status.state === "needs-auth" &&
                (root.status.reason || "").includes("registration")) {
                warpRegisterProc.exec(["warp-cli", "registration", "new"]);
            }
        }
    }

    // ── NetBird polling: 30 s, 2 s while a panel shows it, backing off to
    // 5 min while the daemon is down; a health change is announced once.
    property int watchers: 0
    function watch(on) { root.watchers = Math.max(0, root.watchers + (on ? 1 : -1)); if (on) statusCheckTimer.restart() }
    property int _backoff: 0
    property var _health: null
    Timer {
        running: root.enabled && root.providerName === "netbird"
        repeat: true
        interval: root._backoff > 0 ? root._backoff : (root.watchers > 0 ? 2000 : 30000)
        onTriggered: root.checkStatus()
    }
    onStatusChanged: {
        if (root.providerName !== "netbird") return
        const nb = root.status.netbird
        // Only "service not running" backs off (auth prompts and parse misses don't).
        if (nb) root._backoff = 0
        else if ((root.status.reason ?? "").startsWith("Service not running")) root._backoff = Math.min(300000, Math.max(60000, root._backoff * 2))
        if (!nb) return
        // A change is announced only once it has held for 45 s: brief signal
        // flaps (a relay renegotiating) were a stream of notifications.
        const h = { management: nb.management.connected, signal: nb.signal.connected }
        const same = (a, b) => a && b && a.management === b.management && a.signal === b.signal
        if (!root._health) { root._health = h; return }
        if (same(h, root._health)) { root._candidate = null; return }
        if (!same(h, root._candidate)) { root._candidate = h; root._candidateSince = Date.now(); return }
        if (Date.now() - root._candidateSince < 45000) return
        if (Config.options?.vpn?.notifyOnChange ?? true) {
            const what = h.management !== root._health.management ? "Management" : "Signal"
            const now = what === "Management" ? nb.management : nb.signal
            Quickshell.execDetached(["notify-send", "-a", "NetBird", `${what} ${now.connected ? "connected" : "unreachable"}`,
                now.connected ? (now.host || now.url) : (now.error || now.url)])
        }
        root._health = h
        root._candidate = null
    }
    property var _candidate: null
    property real _candidateSince: 0

    // ── NetBird: the server and the SSO login ───────────────────────────
    // The server belongs to the NetBird profile, so it is read from NetBird and
    // changed there (the CLI and NetBird's own window see the same one); the
    // shell keeps no copy. Its admin URL option is gone from NetBird itself.
    readonly property string netbirdServer: root.status.netbird?.management?.url ?? ""
    function validServer(u) { return /^https?:\/\/[^\s\/]+[^\s]*$/.test(u ?? "") }
    function setNetBirdServer(url) {
        if (root.providerName !== "netbird" || root.netbirdNetworksBusy || root.connecting || !root.validServer(url) || url === root.netbirdServer) return false
        root._afterChain = ok => { if (ok) connectProc.exec(root._upCommand(url)) }
        root._runNetBird(root.connected ? [["netbird", "down"]] : [])
        return true
    }
    // Which provider the shell shows and controls ("" = automatic): the others stay
    // in vpn.providers, switched off.
    readonly property var labels: ({ netbird: "NetBird", tailscale: "Tailscale", wireguard: "WireGuard", warp: "WARP" })
    // What can be picked here: the VPN programs installed, and any you set up yourself.
    property var installed: []
    readonly property var choices: {
        const yours = Array.from(root.providers).filter(p => typeof p === "object" && p.name && (!root.labels[p.name] || p.enabled)).map(p => p.name)
        return root.installed.concat(yours.filter(n => !root.installed.includes(n)))
            .map(n => ({ value: n, label: root.labels[n] ?? Array.from(root.providers).find(p => p.name === n)?.displayName ?? n }))
    }
    // Programs installed, and which have their network interface up.
    Process {
        id: probe
        running: root.serviceEnabled
        command: ["sh", `${Directories.scriptPath}/vpn-probe.sh`, root._ifaceOf("netbird", "wt0"), root._ifaceOf("wireguard", "wg0")]
        stdout: StdioCollector {
            onStreamFinished: {
                const rows = text.split("\n").filter(x => x).map(l => l.split(" "))
                root.installed = rows.map(r => r[0])
                const up = rows.filter(r => r[1] === "up").map(r => r[0])
                root.found = Options.pickAuto(root.found, root.upNames, up, root.installed)
                root.upNames = up
            }
        }
    }
    function _ifaceOf(name, fallback) { return Array.from(root.providers).find(p => typeof p === "object" && p.name === name)?.interface || fallback }
    onPickedChanged: probe.running = true

    // ── Other VPNs connected at the same time ────────────────────────────
    // Another program's, or a NetworkManager connection: shown with a way to
    // disconnect. [{ id, label, name (a program) | uuid (NetworkManager) }]
    property var upNames: []
    readonly property var others: {
        if (!root.serviceEnabled) return []
        const mine = root.enabled ? root.providerName : ""
        const progs = root.upNames.filter(n => n !== mine).map(n => ({ id: n, label: root.labels[n] ?? n, name: n, uuid: "" }))
        // NetworkManager may list a program's own interface as a connection too.
        const own = [root._ifaceOf("netbird", "wt0"), "tailscale0", root._ifaceOf("wireguard", "wg0"), "CloudflareWARP"]
        return progs.concat(Network.vpnConnections.filter(c => c.active && !own.includes(c.name))
            .map(c => ({ id: c.uuid, label: c.name, name: "", uuid: c.uuid })))
    }
    // NetBird and Tailscale both take their addresses from 100.64.0.0/10.
    readonly property bool addressesClash: ["netbird", "tailscale"].every(n => root.upNames.includes(n))
    property string otherBusy: ""
    property string otherError: ""
    function disconnectOther(id) {
        const o = root.others.find(x => x.id === id)
        if (!o || root.otherBusy !== "") return
        if (o.uuid) { Network.setVpnActive(o.uuid, false); return }
        const own = Array.from(root.providers).find(p => typeof p === "object" && p.name === o.name)
        root.otherBusy = id
        root.otherError = ""
        otherProc.exec(own?.disconnectCmd || root.getBuiltinDefaults(o.name, root._ifaceOf(o.name, "wg0")).disconnectCmd)
    }
    Process {
        id: otherProc
        stderr: StdioCollector { id: otherErr }
        onExited: exitCode => {
            if (exitCode !== 0) root.otherError = otherErr.text.trim().split("\n").pop() || "Couldn't disconnect"
            root.otherBusy = ""
            statusCheckTimer.restart()
        }
    }
    function useProvider(name) {
        const list = Array.from(root.providers).filter(p => typeof p === "object").map(p => Object.assign({}, p, { enabled: p.name === name }))
        if (name && !list.some(p => p.name === name)) list.push({ name: name, enabled: true })
        Config.setNestedValue("vpn.providers", list)
    }
    // The login page (SSO) in your browser, once per URL.
    property string _openedAuthUrl: ""
    function openAuthUrl() {
        const u = root.status.authUrl ?? ""
        if (!/^https:\/\//.test(u) || u === root._openedAuthUrl) return
        root._openedAuthUrl = u
        DefaultApps.launch(["xdg-open", u])
    }

    // ── NetBird profiles (`netbird profile list|select`) ─────────────────
    property var netbirdProfiles: []      // [{ name, active }]
    function parseNetBirdProfiles(text) {
        const out = []
        for (const raw of text.split("\n")) {
            // "NAME  ACTIVE", then a name per line; the active one is marked * (✓ before 0.85).
            const m = raw.trim().match(/^(.+?)(?:\s+(✓|\*))?$/)
            if (m && !/^NAME(\s|$)/.test(m[1])) out.push({ name: m[1], active: !!m[2] })
        }
        return out
    }
    function refreshNetBirdProfiles() {
        if (root.providerName === "netbird" && !netbirdProfilesProc.running) netbirdProfilesProc.running = true
    }
    Process {
        id: netbirdProfilesProc
        command: ["netbird", "profile", "list"]
        stdout: StdioCollector { onStreamFinished: root.netbirdProfiles = root.parseNetBirdProfiles(text) }
    }
    // Switch profile; reconnects when connected (down, select, up).
    // The reconnect goes through connectProc (its login URL is seen and
    // opened) and without the server flags: each profile keeps its own server.
    // If the switch fails, the old profile reconnects.
    function selectNetBirdProfile(name) {
        if (root.netbirdNetworksBusy || !root.netbirdProfiles.some(p => p.name === name && !p.active)) return
        const was = root.connected
        const cmds = []
        if (was) cmds.push(["netbird", "down"])
        cmds.push(["netbird", "profile", "select", name])
        root._afterChain = ok => { if (was) connectProc.exec(["netbird", "up", "--no-browser"]) }
        root._runNetBird(cmds)
    }
    property var _afterChain: null

    // ── NetBird networks (`netbird networks list`): routes and exit nodes.
    // An exit node routes everything (0.0.0.0/0 or ::/0); only one is used
    // at a time, so choosing one deselects the others.
    property var netbirdNetworks: []      // [{ id, network, domains, selected, exit }]
    readonly property var netbirdExitNodes: root.netbirdNetworks.filter(n => n.exit)
    readonly property string netbirdExitNode: (root.netbirdExitNodes.find(n => n.selected) ?? {}).id ?? ""
    property bool netbirdNetworksBusy: false
    property string netbirdNetworksError: ""

    function parseNetBirdNetworks(text) {
        const out = []
        let cur = null
        for (const raw of text.split("\n")) {
            const l = raw.trim()
            let m
            if ((m = l.match(/^- ID:\s*(.+)$/))) { cur = { id: m[1].trim(), network: "", domains: "", selected: false, exit: false }; out.push(cur); continue }
            if (!cur) continue
            if ((m = l.match(/^Network:\s*(.*)$/))) cur.network = m[1].trim()
            else if ((m = l.match(/^Domains:\s*(.*)$/))) cur.domains = m[1].trim()
            else if ((m = l.match(/^Status:\s*(.*)$/))) cur.selected = m[1].trim() === "Selected"
        }
        for (const n of out) n.exit = /(^|[\s,])(0\.0\.0\.0\/0|::\/0)([\s,]|$)/.test(n.network)
        return out
    }
    // A refresh asked for while one runs (it may predate a change) runs again after it.
    property bool _refreshAgain: false
    function refreshNetBirdNetworks() {
        if (root.providerName !== "netbird") return
        if (netbirdNetworksProc.running || netbirdChain.running) { root._refreshAgain = true; return }
        root._refreshAgain = false
        netbirdNetworksProc.running = true
    }
    Process {
        id: netbirdNetworksProc
        command: ["netbird", "networks", "list"]
        onExited: if (root._refreshAgain) Qt.callLater(root.refreshNetBirdNetworks)
        stdout: StdioCollector {
            onStreamFinished: {
                root.netbirdNetworks = root.parseNetBirdNetworks(text)
                root.netbirdNetworksError = ""
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.netbirdNetworksError = text.trim().split("\n").pop() }
    }

    // Commands run one after another (argv only, ids from the list itself).
    property var _netbirdQueue: []
    function _runNetBird(cmds) {
        root._netbirdQueue = cmds
        root.netbirdNetworksBusy = true
        root.netbirdNetworksError = ""
        root._nextNetBird()
    }
    function _nextNetBird() {
        if (root._netbirdQueue.length === 0) {
            root.netbirdNetworksBusy = false
            const after = root._afterChain
            root._afterChain = null
            if (after) after(root.netbirdNetworksError === "")
            root.refreshNetBirdNetworks()
            root.refreshNetBirdProfiles()
            root.checkStatus()
            return
        }
        netbirdChain.command = root._netbirdQueue[0]
        root._netbirdQueue = root._netbirdQueue.slice(1)
        netbirdChain.running = true
    }
    Process {
        id: netbirdChain
        stderr: StdioCollector { id: chainErr }
        onExited: code => {
            if (code !== 0) {
                root.netbirdNetworksError = chainErr.text.trim().split("\n").pop() || `netbird exited with ${code}`
                root._netbirdQueue = []
            }
            root._nextNetBird()
        }
    }
    function _known(id) { return root.netbirdNetworks.some(n => n.id === id) }
    // A routed network on or off (exit nodes: setNetBirdExitNode).
    function setNetBirdNetwork(id, on) {
        if (!root._known(id) || root.netbirdNetworksBusy) return
        root._runNetBird([["netbird", "networks", on ? "select" : "deselect"].concat(on ? ["-a", id] : [id])])
    }
    // Route everything through one exit node ("" = none).
    function setNetBirdExitNode(id) {
        if ((id && !root._known(id)) || root.netbirdNetworksBusy) return
        const others = root.netbirdExitNodes.filter(n => n.selected && n.id !== id).map(n => n.id)
        const cmds = []
        if (others.length) cmds.push(["netbird", "networks", "deselect"].concat(others))
        if (id && id !== root.netbirdExitNode) cmds.push(["netbird", "networks", "select", "-a", id])
        if (cmds.length) root._runNetBird(cmds)
    }
    // Networks are listed while a panel shows them (and after each change).
    onWatchersChanged: if (root.watchers > 0) { root.refreshNetBirdNetworks(); root.refreshNetBirdProfiles() }
    Timer {
        running: root.enabled && root.providerName === "netbird" && root.watchers > 0
        interval: 15000
        repeat: true
        onTriggered: root.refreshNetBirdNetworks()
    }

    Timer {
        id: statusCheckTimer
        interval: 500
        onTriggered: {
            probe.running = true // another one may be up now
            root.checkStatus()
        }
    }

    LoggingCategory {
        id: lc
        name: "ano.services.vpn"
        defaultLogLevel: LoggingCategory.Info
    }
}

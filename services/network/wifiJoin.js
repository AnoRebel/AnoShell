.pragma library

// Joining a Wi-Fi network, as one state shared by every network list
// (services/Network.qml `join`; the orbit and WifiNetworkPicker read it).
// Pure; checked by scripts/dev/test-wifi-join.js.
//
// { ssid, phase, reason, tried }
//   phase "idle"     nothing going on
//         "joining"  nmcli is connecting (from the click until NetworkManager
//                    reports connected or failed: nmcli exits then)
//         "password" its password prompt is open (a secured network with no
//                    saved profile, or the saved/typed password was refused)
//         "failed"   the reason is shown inline until the next try (or a while)
//   reason  why the last try failed ("" when none)
//   tried   a password was typed for this try
// A new start or submit replaces whatever was going on (the caller stops
// the old connect).

function idle() { return { ssid: "", phase: "idle", reason: "", tried: false } }

// What nmcli's stderr (LANG=C) says went wrong.
function classify(stderr) {
    const s = String(stderr ?? "")
    if (/Secrets were required/i.test(s)) return { kind: "secrets", text: "" }
    if (/psk: property is invalid|key-mgmt: property is missing|wep-key.*invalid/i.test(s))
        return { kind: "badKey", text: "That password can't be right (WPA: 8 to 63 characters)" }
    if (/No network with SSID|could not be found/i.test(s)) return { kind: "gone", text: "Out of range" }
    if (/IP configuration could not be reserved|DHCP/i.test(s)) return { kind: "ip", text: "No address from the network (DHCP)" }
    if (/Timeout/i.test(s)) return { kind: "timeout", text: "Timed out" }
    if (/supplicant|association|authentication/i.test(s)) return { kind: "auth", text: "The access point refused the connection" }
    const line = s.split("\n").map(l => l.trim()).filter(l => l).pop() ?? ""
    const text = line.replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "").replace(/^\(\d+\)\s*/, "").replace(/\.$/, "")
    return { kind: "other", text: text || "Couldn't connect" }
}

function reduce(state, ev) {
    const st = state ?? idle()
    switch (ev.type) {
    case "start":
        // A secured network with no saved profile: ask before trying.
        if (ev.secure && !ev.known) return { ssid: ev.ssid, phase: "password", reason: "", tried: false }
        return { ssid: ev.ssid, phase: "joining", reason: "", tried: false }
    case "submit":
        return { ssid: ev.ssid, phase: "joining", reason: "", tried: true }
    case "cancel":
        return st.phase === "password" || st.phase === "failed" ? idle() : st
    case "clear": // failures fade
        return st.phase === "failed" ? idle() : st
    case "expire": // a stale state: a failure, an unanswered prompt, a join whose nmcli is gone
        return st.phase === "failed" || st.phase === "password" || (st.phase === "joining" && !ev.running) ? idle() : st
    case "gone": // the network left the list (for a while): nothing to show it on
        return st.ssid === ev.ssid ? idle() : st
    case "connected":
        return st.ssid === ev.ssid && st.phase !== "idle" ? idle() : st
    case "exited": {
        if (st.phase !== "joining") return st
        if (ev.code === 0) return idle()
        const c = classify(ev.stderr)
        if (c.kind === "secrets" || c.kind === "badKey") {
            if (!ev.secure) return { ssid: st.ssid, phase: "failed", reason: "Couldn't connect", tried: st.tried }
            return { ssid: st.ssid, phase: "password", reason: c.kind === "badKey" ? c.text : st.tried ? "Wrong password" : "", tried: st.tried }
        }
        return { ssid: st.ssid, phase: "failed", reason: c.text, tried: st.tried }
    }
    }
    return st
}

// The line a list shows under (or for) the network `ssid`; "" for none.
function status(state, ssid) {
    if (!state || state.ssid !== ssid) return ""
    if (state.phase === "joining") return "Connecting…"
    if (state.phase === "password") return state.reason ? state.reason + " · waiting for password…" : "Waiting for password…"
    if (state.phase === "failed") return state.reason
    return ""
}

// Check for services/network/wifiJoin.js (the Wi-Fi joining state every
// network list shows). Run: node scripts/dev/test-wifi-join.js
const fs = require('fs'), path = require('path')
const src = fs.readFileSync(path.join(__dirname, '../../services/network/wifiJoin.js'), 'utf8').replace('.pragma library', '')
const J = new Function(src + ';return {idle, classify, reduce, status};')()
const a = (c, m) => { if (!c) throw new Error(m) }
const SECRETS = 'Error: Connection activation failed: (7) Secrets were required, but not provided.'

// A saved or open network: joining, then connected when nmcli exits 0.
let s = J.reduce(J.idle(), { type: 'start', ssid: 'Home', secure: true, known: true })
a(s.phase === 'joining' && J.status(s, 'Home') === 'Connecting…', 'a known network joins at once')
a(J.status(s, 'Other') === '', 'other rows show nothing')
a(J.reduce(s, { type: 'exited', code: 0, stderr: '', secure: true }).phase === 'idle', 'exit 0: connected')
a(J.reduce(s, { type: 'connected', ssid: 'Home' }).phase === 'idle', 'NetworkManager says connected: done')
a(J.reduce(s, { type: 'connected', ssid: 'Cafe' }).phase === 'joining', 'another network connecting is not ours')
a(J.reduce(s, { type: 'cancel' }).phase === 'joining', 'a connect in flight is not cancelled')

// A secured network with no profile: the password prompt first, no nmcli.
s = J.reduce(J.idle(), { type: 'start', ssid: 'Cafe', secure: true, known: false })
a(s.phase === 'password' && J.status(s, 'Cafe') === 'Waiting for password…', 'unknown secured: password prompt')
a(J.reduce(s, { type: 'cancel' }).phase === 'idle', 'closing the prompt cancels')
s = J.reduce(s, { type: 'submit', ssid: 'Cafe' })
a(s.phase === 'joining' && s.tried, 'submitted: joining')
let w = J.reduce(s, { type: 'exited', code: 4, stderr: SECRETS, secure: true })
a(w.phase === 'password' && w.reason === 'Wrong password', 'refused typed password: ask again, saying why')
a(J.status(w, 'Cafe') === 'Wrong password · waiting for password…', 'status with the reason')
w = J.reduce(s, { type: 'exited', code: 2, stderr: 'Error: 802-11-wireless-security.psk: property is invalid.', secure: true })
a(w.phase === 'password' && /8 to 63/.test(w.reason), 'too short a password: ask again')
a(J.reduce(J.idle(), { type: 'submit', ssid: 'Cafe' }).phase === 'joining', 'submit works from idle (the prompt closed first)')

// A saved profile whose password changed: secrets → prompt, no "wrong" yet.
s = J.reduce(J.idle(), { type: 'start', ssid: 'Home', secure: true, known: true })
w = J.reduce(s, { type: 'exited', code: 4, stderr: SECRETS, secure: true })
a(w.phase === 'password' && w.reason === '', 'saved password refused: prompt')

// Failures with their reason; open networks never prompt.
s = J.reduce(J.idle(), { type: 'start', ssid: 'Open', secure: false, known: false })
a(s.phase === 'joining', 'open network joins')
a(J.reduce(s, { type: 'exited', code: 4, stderr: SECRETS, secure: false }).phase === 'failed', 'open network: no prompt')
const f = e => J.reduce(s, { type: 'exited', code: 10, stderr: e, secure: false })
a(f("Error: No network with SSID 'Open' found.").reason === 'Out of range', 'out of range')
a(f('Error: Connection activation failed: (5) IP configuration could not be reserved (no available address, timeout, etc.).').reason === 'No address from the network (DHCP)', 'dhcp')
a(f('Error: Timeout expired (90 seconds)').reason === 'Timed out', 'timeout')
a(f('Error: Connection activation failed: (53) Something new.').reason === 'Something new', 'unknown: nmcli\'s own words')
a(f('').reason === "Couldn't connect", 'nothing said')
const failed = f('Error: Timeout expired (90 seconds)')
a(J.status(failed, 'Open') === 'Timed out', 'failed status is the reason')
a(J.reduce(failed, { type: 'clear' }).phase === 'idle', 'a failure clears after a while')
a(J.reduce(failed, { type: 'start', ssid: 'Open', secure: false }).phase === 'joining', 'retry from failed')
a(J.reduce(J.reduce(J.idle(), { type: 'start', ssid: 'Cafe', secure: true, known: false }), { type: 'exited', code: 1, stderr: SECRETS, secure: true }).phase === 'password',
    'a stray exit while the prompt is open changes nothing')

// The prompt's submit: password → joining, and the prompt closing afterwards
// (Orbit clears its prompt after submitting) doesn't cancel the join.
s = J.reduce(J.idle(), { type: 'start', ssid: 'Cafe', secure: true, known: false })
s = J.reduce(s, { type: 'submit', ssid: 'Cafe' })
a(s.phase === 'joining' && J.reduce(s, { type: 'cancel' }) === s, 'submit then the prompt closing: still joining')

// Another network while one joins: the new one replaces it.
s = J.reduce(J.reduce(J.idle(), { type: 'start', ssid: 'A', secure: false }), { type: 'start', ssid: 'B', secure: false })
a(s.ssid === 'B' && s.phase === 'joining' && J.status(s, 'A') === '', "B replaces A's join")
s = J.reduce(J.reduce(J.idle(), { type: 'start', ssid: 'A', secure: false }), { type: 'submit', ssid: 'B' })
a(s.ssid === 'B' && s.tried, "a password for B while A joins: B's join")

// Stale states expire; a join whose nmcli still runs doesn't.
const pw = J.reduce(J.idle(), { type: 'start', ssid: 'Cafe', secure: true, known: false })
a(J.reduce(pw, { type: 'expire' }).phase === 'idle', 'an unanswered prompt expires')
const jn = J.reduce(J.idle(), { type: 'start', ssid: 'Home', secure: true, known: true })
a(J.reduce(jn, { type: 'expire', running: true }) === jn, 'a running join does not expire')
a(J.reduce(jn, { type: 'expire', running: false }).phase === 'idle', 'a join with no nmcli left expires')
a(J.reduce(J.idle(), { type: 'expire' }).phase === 'idle', 'idle stays idle')

// The network left the list.
a(J.reduce(pw, { type: 'gone', ssid: 'Cafe' }).phase === 'idle', 'its prompt goes with it')
a(J.reduce(jn, { type: 'gone', ssid: 'Home' }).phase === 'idle', 'a join goes with it')
a(J.reduce(jn, { type: 'gone', ssid: 'Other' }) === jn, 'another network leaving changes nothing')

console.log('wifi-join: ok')

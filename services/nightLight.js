.pragma library
// How warm the screen should be now, for hyprsunset (which has no schedule of its own that
// fades or knows the sun; wlsunset does its own). Test: node scripts/dev/test-night-light.js

function minutes(hhmm) { const p = hhmm.split(":"); return Number(p[0]) * 60 + Number(p[1]) }
function shift(hhmm, by) {
    const m = ((minutes(hhmm) + by) % 1440 + 1440) % 1440
    return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`
}
function mix(day, night, warmth) { return Math.round(day + (night - day) * Math.max(0, Math.min(1, warmth))) }

// 0 (day) to 1 (night) at minute `now`: fades in for `fade` minutes from `start`, and out so
// that it's day again at `end`, as wlsunset's -s/-S/-d do.
function warmthByTimes(now, start, end, fade) {
    const night = (end - start + 1440) % 1440
    const into = (now - start + 1440) % 1440
    if (into >= night) return 0
    const f = Math.min(fade, night / 2)
    return f <= 0 ? 1 : Math.min(1, into / f, (night - into) / f)
}

// The sun's height in degrees (within about half a degree: plenty for a fade).
function sunElevation(ms, lat, lon) {
    const rad = Math.PI / 180, d = ms / 86400000 + 2440587.5 - 2451545.0
    const g = (357.529 + 0.98560028 * d) * rad
    const l = (280.459 + 0.98564736 * d + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)) * rad
    const e = 23.439 * rad
    const dec = Math.asin(Math.sin(e) * Math.sin(l)), ra = Math.atan2(Math.cos(e) * Math.sin(l), Math.cos(l))
    const hour = (280.46061837 + 360.98564736629 * d + lon) * rad - ra
    return Math.asin(Math.sin(lat * rad) * Math.sin(dec) + Math.cos(lat * rad) * Math.cos(dec) * Math.cos(hour)) / rad
}
// Day above 3 degrees, night below -6 (civil twilight), as wlsunset does.
function warmthBySun(ms, lat, lon) { return Math.max(0, Math.min(1, (3 - sunElevation(ms, lat, lon)) / 9)) }

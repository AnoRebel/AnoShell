pragma Singleton
import QtQuick
import Quickshell

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/Clocks.qml), GPL-3.0.
// Calendar helpers for the desktop theme clocks.
Singleton {
    function dayOfYear(d) {
        return Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(d.getFullYear(), 0, 1)) / 86400000) + 1;
    }

    // ISO 8601 week number.
    function isoWeek(d) {
        const t = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        t.setDate(t.getDate() + 3 - (t.getDay() + 6) % 7);
        const week1 = new Date(t.getFullYear(), 0, 4);
        return 1 + Math.round(((t - week1) / 86400000 - 3 + (week1.getDay() + 6) % 7) / 7);
    }

    // How far through the year, 0..1.
    function yearFraction(d) {
        const start = new Date(d.getFullYear(), 0, 1);
        const end = new Date(d.getFullYear() + 1, 0, 1);
        return (d - start) / (end - start);
    }

    // 2026 -> "MMXXVI".
    function roman(n) {
        const table = [[1000, "M"], [900, "CM"], [500, "D"], [400, "CD"], [100, "C"], [90, "XC"], [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]];
        let out = "";
        let v = Math.max(0, Math.floor(n));
        for (let i = 0; i < table.length; i++) {
            while (v >= table[i][0]) {
                out += table[i][1];
                v -= table[i][0];
            }
        }
        return out;
    }

    // From his gothic/Gothic.qml (shared: the Rose Window and Portcullis locks).
    // Easter Sunday (Gregorian, the anonymous algorithm).
    function easter(y) {
        const a = y % 19, b = Math.floor(y / 100), c = y % 100;
        const d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25);
        const g = Math.floor((b - f + 1) / 3), h = (19 * a + b - d - g + 15) % 30;
        const i = Math.floor(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7;
        const m = Math.floor((a + 11 * h + 22 * l) / 451);
        const month = Math.floor((h + l - 7 * m + 114) / 31);
        const day = ((h + l - 7 * m + 114) % 31) + 1;
        return new Date(y, month - 1, day);
    }

    // First Sunday of Advent: the fourth Sunday before Christmas.
    function advent(y) {
        const xmas = new Date(y, 11, 25);
        return new Date(y, 11, 25 - (xmas.getDay() === 0 ? 7 : xmas.getDay()) - 21);
    }

    // The season of the church year.
    function season(now) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const y = d.getFullYear();
        const e = easter(y);
        const day = 86400000;
        const ash = new Date(e.getTime() - 46 * day);
        const palm = new Date(e.getTime() - 7 * day);
        const pentecost = new Date(e.getTime() + 49 * day);
        if (d >= advent(y) && d < new Date(y, 11, 25))
            return { en: "Advent", la: "Tempus Adventus" };
        if (d >= new Date(y, 11, 25) || d < new Date(y, 0, 6))
            return { en: "Christmastide", la: "Tempus Nativitatis" };
        if (d >= ash && d < palm)
            return { en: "Lent", la: "Tempus Quadragesimae" };
        if (d >= palm && d < e)
            return { en: "Holy Week", la: "Hebdomada Sancta" };
        if (d >= e && d <= pentecost)
            return { en: "Eastertide", la: "Tempus Paschale" };
        return { en: "Ordinary Time", la: "Tempus per annum" };
    }

    // 1 -> "1st", 22 -> "22nd".
    function ordinal(n) {
        const t = n % 100;
        return n + (t >= 11 && t <= 13 ? "th" : ["th", "st", "nd", "rd"][n % 10] ?? "th");
    }
}

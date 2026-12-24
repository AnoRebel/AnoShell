pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * FontService — enumerates installed font families via `fc-list` so the
 * Settings UI can offer real font pickers (and flag a configured font that
 * isn't installed).
 *
 * Exposes:
 *   families        sorted, de-duplicated list of installed family names
 *   ready           true once the first scan has completed
 *   isInstalled(n)  case-insensitive membership test
 */
Singleton {
    id: root

    property var families: []
    // Every name fontconfig answers to, aliases included ("JetBrainsMono NF"), lower-cased.
    property var _names: ({})
    property bool ready: false
    // Fixed-width families (mono and dual width), for the terminal font; listed
    // on first ask (wantMono), not at start.
    property var monoFamilies: []
    function wantMono() { if (!root.monoFamilies.length && !monoProc.running) monoProc.running = true }

    function isInstalled(name) {
        if (!name) return false;
        return root._names[String(name).trim().toLowerCase()] === true;
    }

    function refresh() {
        fcListProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: monoProc
        command: ["fc-list", "-f", "%{family[0]}\t%{spacing}\n", ":scalable=true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const set = new Set()
                for (const line of this.text.split("\n")) {
                    const [fam, sp] = line.split("\t")
                    // Icon and emoji fonts report fixed width too: not for text.
                    if (fam && Number(sp) >= 90 && !/symbol|material|emoji|icon/i.test(fam)) set.add(fam.trim())
                }
                root.monoFamilies = Array.from(set).sort((a, b) => a.localeCompare(b))
            }
        }
    }

    Process {
        id: fcListProc
        // `fc-list : family` prints one family-name spec per line; a spec can be
        // a comma-separated list of localized aliases. Take the first alias of
        // each line, dedupe, sort. Scalable only: bitmap families can't be
        // drawn at other sizes (and each logs a warning in the picker).
        command: ["fc-list", ":scalable=true", "family"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = {};
                const names = {};
                const lines = this.text.split("\n");
                for (const line of lines) {
                    const raw = line.trim();
                    if (raw.length === 0) continue;
                    for (const alias of raw.split(",")) names[alias.trim().toLowerCase()] = true;
                    const fam = raw.split(",")[0].trim();
                    if (fam.length === 0) continue;
                    const key = fam.toLowerCase();
                    if (seen[key]) continue;
                    seen[key] = fam;
                }
                root._names = names;
                // Sorted by the lower-case key: localeCompare over every font took a third of a second.
                root.families = Object.keys(seen).sort().map(k => seen[k]);
                root.ready = true;
            }
        }
    }
}

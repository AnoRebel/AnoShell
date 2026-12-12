pragma Singleton
import QtQuick
import Quickshell
import qs.services as S

// For the lock themes ported from dhrruvsharma's quickshell config (GPL-3.0): his
// Services.LockStats's fields over AnoShell's Game (anod keeps the progress; its levels and
// ranks are derived from his, anod/internal/game). `available` is false without anod: themes
// hide the player's stats then.
Singleton {
    id: root

    readonly property var _st: S.Game.profile?.state ?? null
    readonly property bool available: root._st !== null
    readonly property int xp: root._st?.xp ?? 0
    readonly property int level: root._st?.level ?? 1
    readonly property string rank: root._st?.rank ?? root.rankFor(root.level)
    readonly property int liveStreak: root._st?.streak ?? 0
    readonly property var achievements: root._st?.trophies ?? []
    readonly property var achievementDefs: S.Game.profile?.catalog ?? []
    // anod's records: unlocks on file, the best daily streak, the fastest password (keys/s).
    readonly property int unlocks: root._st?.unlocks ?? 0
    readonly property int bestStreak: root._st?.bestStreak ?? 0
    readonly property real bestKeysPerSec: root._st?.bestKps ?? 0
    // The trophies earned ({name, desc, icon}), most recent first.
    readonly property var unlockedDefs: root.achievements.slice().reverse().sort((a, b) => String(b.earnedAt ?? "").localeCompare(String(a.earnedAt ?? "")))

    // As anod's XPForLevel / LevelFor / RankFor.
    function xpForLevel(l) { return 50 * l * (l - 1) }
    function levelFor(x) {
        let l = Math.max(1, Math.floor((1 + Math.sqrt(1 + 0.08 * Math.max(0, x))) / 2))
        while (root.xpForLevel(l + 1) <= x) l++
        while (l > 1 && root.xpForLevel(l) > x) l--
        return l
    }
    readonly property var _ranks: [[1, "ROOKIE"], [3, "LOCKPICK"], [5, "KEYSMITH"], [8, "CODEBREAKER"],
        [12, "GATEKEEPER"], [16, "CIPHER KNIGHT"], [20, "VAULT WARDEN"], [25, "SHADOW OPERATIVE"],
        [30, "ARCHON"], [40, "ASCENDANT"], [50, "MYTHIC"]]
    function rankFor(l) {
        let name = root._ranks[0][1]
        for (const r of root._ranks) if (l >= r[0]) name = r[1]
        return name
    }
}

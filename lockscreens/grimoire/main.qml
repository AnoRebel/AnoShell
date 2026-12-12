import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Summoning" lock theme, ported from his
// quickshell config (modules/lock/themes/grimoire/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1500
        outroMs: 1150
        rewardBaseMs: 1600
        rewardLevelUpMs: 850
        rewardAchievementMs: 400
        ambient: true
        wantsReward: true
    }
    GrimoireSurface {
        anchors.fill: parent
        ctx: dh
    }
}

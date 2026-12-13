import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Samudra Manthan" lock theme, ported from his
// quickshell config (modules/lock/themes/devaloka/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1450
        outroMs: 1200
        rewardBaseMs: 1450
        rewardLevelUpMs: 850
        rewardAchievementMs: 400
        ambient: true
        wantsReward: true
    }
    DevalokaSurface {
        anchors.fill: parent
        ctx: dh
    }
}

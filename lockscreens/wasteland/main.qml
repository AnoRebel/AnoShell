import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Blast Door" lock theme, ported from his
// quickshell config (modules/lock/themes/wasteland/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1250
        outroMs: 1100
        rewardBaseMs: 1450
        rewardLevelUpMs: 850
        rewardAchievementMs: 400
        ambient: false
        wantsReward: true
    }
    WastelandSurface {
        anchors.fill: parent
        ctx: dh
    }
}

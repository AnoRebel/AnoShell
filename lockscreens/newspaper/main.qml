import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Extra! Extra!" lock theme, ported from his
// quickshell config (modules/lock/themes/newspaper/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1300
        outroMs: 1150
        rewardBaseMs: 1600
        rewardLevelUpMs: 800
        rewardAchievementMs: 400
        ambient: false
        wantsReward: true
    }
    NewspaperSurface {
        anchors.fill: parent
        ctx: dh
    }
}

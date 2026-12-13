import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Sealed Cave Abode" lock theme, ported from his
// quickshell config (modules/lock/themes/xianxia/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1700
        outroMs: 1150
        rewardBaseMs: 1400
        rewardLevelUpMs: 1000
        rewardAchievementMs: 450
        ambient: true
        wantsReward: true
    }
    XianxiaSurface {
        anchors.fill: parent
        ctx: dh
    }
}

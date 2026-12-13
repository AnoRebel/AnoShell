import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Still" lock theme, ported from his
// quickshell config (modules/lock/themes/zen/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 900
        outroMs: 520
        rewardBaseMs: 280
        rewardLevelUpMs: 0
        rewardAchievementMs: 0
        ambient: false
        wantsReward: false
    }
    ZenSurface {
        anchors.fill: parent
        ctx: dh
    }
}

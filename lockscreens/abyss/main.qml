import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Bathysphere" lock theme, ported from his
// quickshell config (modules/lock/themes/abyss/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1450
        outroMs: 1250
        rewardBaseMs: 1450
        rewardLevelUpMs: 850
        rewardAchievementMs: 400
        ambient: true
        wantsReward: true
    }
    AbyssSurface {
        anchors.fill: parent
        ctx: dh
    }
}

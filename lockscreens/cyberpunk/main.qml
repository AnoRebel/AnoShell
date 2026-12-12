import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Black ICE" lock theme, ported from his
// quickshell config (modules/lock/themes/cyberpunk/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1250
        outroMs: 950
        rewardBaseMs: 1350
        rewardLevelUpMs: 900
        rewardAchievementMs: 450
        ambient: true
        wantsReward: true
    }
    CyberpunkSurface {
        anchors.fill: parent
        ctx: dh
    }
}

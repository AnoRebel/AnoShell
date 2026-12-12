import QtQuick
import qs.modules.lock.dh

// A lock screen package (docs/lockscreens.md): dhrruvsharma's "Mainframe" lock theme, ported from his
// quickshell config (modules/lock/themes/terminal/, GPL-3.0). DhContext gives it the context his
// themes expect, over AnoShell's ctx: it only draws and calls ctx.submit().
Item {
    id: root
    property var ctx

    DhContext {
        id: dh
        ctx: root.ctx
        introMs: 1350
        outroMs: 1050
        rewardBaseMs: 1500
        rewardLevelUpMs: 500
        rewardAchievementMs: 350
        ambient: true
        wantsReward: true
    }
    TerminalSurface {
        anchors.fill: parent
        ctx: dh
    }
}

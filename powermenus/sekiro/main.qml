import QtQuick

// A power menu package (services/PowerMenus.qml): dhrruvsharma's "Sculptor's Idol" power menu, ported from
// his quickshell config (modules/power/SekiroPower.qml, GPL-3.0). PowerScene (modules/session/dh) gives it
// his menu over AnoShell's ctx: it only draws and calls ctx.choose(); the shell runs the actions.
Item {
    id: root
    property var ctx

    SekiroPower {
        ctx: root.ctx
    }
}

pragma Singleton
import QtQuick
import Quickshell
import qs.services as S

// For the lock themes ported from dhrruvsharma's quickshell config (GPL-3.0): his
// Services.Battery's fields over AnoShell's Battery. `available` is false without a
// battery (themes hide their battery read-out then).
Singleton {
    readonly property bool available: S.Battery.available
    readonly property real percentage: Math.round(S.Battery.percentage * 100) // 0..100, as his
    readonly property bool charging: S.Battery.isCharging
}

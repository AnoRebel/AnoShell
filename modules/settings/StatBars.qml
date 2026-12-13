import QtQuick
import QtQuick.Layouts

/** HP / MP / Stamina from anod's live stats; unknown values (-1) are hidden, HP says where it comes from. */
ColumnLayout {
    id: root
    property var live: null
    Layout.fillWidth: true
    spacing: 8

    StatMeter {
        label: root.live?.hpSource === "health" ? "HP (health)" : "HP (battery)"
        icon: "favorite"
        frac: (root.live?.hp ?? 0) / 100
        valueText: `${root.live?.hp ?? 0}%`
    }
    StatMeter {
        visible: (root.live?.mp ?? -1) >= 0
        label: "MP"; icon: "memory"
        frac: (root.live?.mp ?? 0) / 100
        valueText: `${root.live?.mp ?? 0}%`
    }
    StatMeter {
        visible: (root.live?.stamina ?? -1) >= 0
        label: "Stamina"; icon: "bolt"
        frac: (root.live?.stamina ?? 0) / 100
        valueText: `${root.live?.stamina ?? 0}%`
    }
}

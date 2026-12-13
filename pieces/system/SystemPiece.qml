import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Ported from dhrruvsharma's SysmonWidget (https://github.com/dhrruvsharma, GPL-3.0).


// Bundled piece: tiles for CPU, memory and battery (ResourceUsage, Battery),
// optional CPU temperature and disk use of / (also ResourceUsage).
// Sampling runs only while ctx.live. With a desktop theme's widget dressing
// (modules/pieces/PieceHost) the tiles are the theme's meter rows (his SysmonWidget):
// its wording, case and type, a bar in its style.
Item {
    id: root
    property var ctx
    property var settings: ({})
    property var dressing: null
    readonly property bool dressed: !!root.dressing && root.dressing.bar !== ""
    readonly property bool live: root.ctx?.live ?? false
    readonly property bool wantTemp: root.settings?.temperature ?? false
    readonly property bool wantDisk: root.settings?.disk ?? false

    // ResourceUsage polls only while leased.
    property bool _leased: false
    onLiveChanged: root._lease(root.live)
    Component.onCompleted: root._lease(root.live)
    Component.onDestruction: root._lease(false)
    function _lease(on) {
        if (on === root._leased) return
        root._leased = on
        if (on) ResourceUsage.acquire("desktopPiece"); else ResourceUsage.release("desktopPiece")
    }

    // Temperature and disk come from ResourceUsage (sampled while leased).
    readonly property real tempC: ResourceUsage.temperature
    readonly property real diskUsed: ResourceUsage.diskUsed
    readonly property real diskSize: ResourceUsage.diskSize

    readonly property var tiles: {
        const t = [
            { key: "cpu", icon: "memory", label: "CPU", value: ResourceUsage.cpuUsage, text: `${Math.round(ResourceUsage.cpuUsage * 100)}%` },
            { key: "ram", icon: "memory_alt", label: "Memory", value: ResourceUsage.memoryUsedPercentage, text: `${Math.round(ResourceUsage.memoryUsedPercentage * 100)}%` }
        ]
        if (Battery.available)
            t.push({ icon: Battery.isCharging ? "battery_charging_full" : "battery_full", label: "Battery", value: Battery.percentage, text: `${Math.round(Battery.percentage * 100)}%` })
        if (root.wantTemp)
            t.push({ key: "temp", icon: "device_thermostat", label: "CPU temp", value: isNaN(root.tempC) ? 0 : Math.min(1, root.tempC / 100), text: isNaN(root.tempC) ? "--" : `${Math.round(root.tempC)}°` })
        if (root.wantDisk)
            t.push({ key: "disk", icon: "hard_drive", label: "Disk", value: isNaN(root.diskSize) ? 0 : root.diskUsed / root.diskSize, text: isNaN(root.diskSize) ? "--" : `${Math.round(root.diskUsed / root.diskSize * 100)}%` })
        return t
    }

    // The theme's rows: name and value over a meter.
    ColumnLayout {
        anchors.fill: parent
        visible: root.dressed
        spacing: 8
        Repeater {
            model: root.dressed ? root.tiles : []
            ColumnLayout {
                id: row
                required property var modelData
                readonly property var d: root.dressing
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: {
                            const w = row.d.labels[row.modelData.key ?? ""] ?? row.modelData.label
                            return row.d.labelCase === "upper" ? w.toUpperCase() : row.d.labelCase === "lower" ? w.toLowerCase() : w
                        }
                        elide: Text.ElideRight
                        font.family: row.d.ui; font.pixelSize: 12; font.weight: row.d.weight
                        font.letterSpacing: Math.min(row.d.labelSpacing, 3)
                        color: Qt.rgba(Appearance.colors.colOnLayer1.r, Appearance.colors.colOnLayer1.g, Appearance.colors.colOnLayer1.b, 0.78)
                    }
                    Text { text: row.modelData.text; font.family: row.d.mono; font.pixelSize: 12; font.weight: Font.Medium; color: Appearance.colors.colOnLayer1 }
                }
                DressedBar {
                    Layout.fillWidth: true
                    kind: row.d.bar
                    value: row.modelData.value
                    accent: row.d.accent; accent2: row.d.accent2; mono: row.d.mono
                }
            }
        }
        Item { Layout.fillHeight: true }
    }

    GridLayout {
        anchors.fill: parent
        visible: !root.dressed
        // Never more columns than tiles, so the row spans the piece evenly.
        columns: Math.max(1, Math.min(root.tiles.length, Math.floor(root.width / 90)))
        rowSpacing: 8; columnSpacing: 8
        Repeater {
            model: root.tiles
            ColumnLayout {
                required property var modelData
                // Equal columns whatever the label width ("Memory" vs "CPU"),
                // content centred in its cell.
                Layout.fillWidth: true; Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                spacing: 4
                CircularProgress {
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: Math.min(64, Math.max(36, root.height / 2.2))
                    value: modelData.value
                    MaterialSymbol { anchors.centerIn: parent; text: modelData.icon; iconSize: 18; color: Appearance.colors.colOnLayer1 }
                }
                StyledText { Layout.alignment: Qt.AlignHCenter; text: modelData.text; font.pixelSize: Appearance.font.pixelSize.small }
                StyledText { Layout.alignment: Qt.AlignHCenter; text: modelData.label; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smallest }
            }
        }
    }
}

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
// its wording, case and type, a bar in its style: his four (CPU, memory, temperature, disk;
// "--" while one is unknown) and the uptime under them.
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
        if (Battery.available && !root.dressed)
            t.push({ icon: Battery.isCharging ? "battery_charging_full" : "battery_full", label: "Battery", value: Battery.percentage, text: `${Math.round(Battery.percentage * 100)}%` })
        if (root.wantTemp || root.dressed)
            t.push({ key: "temp", icon: "device_thermostat", label: "CPU temp", value: isNaN(root.tempC) ? 0 : Math.min(1, root.tempC / 100), text: isNaN(root.tempC) ? "--" : `${Math.round(root.tempC)}°` })
        if (root.wantDisk || root.dressed)
            t.push({ key: "disk", icon: "hard_drive", label: "Disk", value: isNaN(root.diskSize) ? 0 : root.diskUsed / root.diskSize, text: isNaN(root.diskSize) ? "--" : `${Math.round(root.diskUsed / root.diskSize * 100)}%` })
        return t
    }
    function _word(key, fallback) {
        const w = root.dressing?.labels?.[key] ?? fallback
        const c = root.dressing?.labelCase
        return c === "upper" ? w.toUpperCase() : c === "lower" ? w.toLowerCase() : w
    }
    readonly property string uptimeText: DateTime.uptime.replace(/, /g, " ")
    // What it shows (rig tests): [{ key, label, text }] per row, the uptime line last while dressed.
    function rows(): var {
        const r = root.tiles.map(x => ({ key: x.key ?? "", label: root.dressed ? root._word(x.key ?? "", x.label) : x.label, text: x.text }))
        if (root.dressed) r.push({ key: "uptime", label: root._word("uptime", "Up"), text: root.uptimeText })
        return r
    }

    // The theme's rows: name and value over a meter.
    ColumnLayout {
        anchors.fill: parent
        visible: root.dressed
        // Up to 8 px between rows, less when five rows (four meters and the uptime) must fit a
        // short piece: a row is its 12 px label line, 2 px, and the meter.
        readonly property real meterH: root.dressing?.bar === "ascii" ? 16 : root.dressing?.bar === "neon" ? 8 : 6
        spacing: Math.max(1, Math.min(8, (root.height - root.tiles.length * (18 + meterH) - 16) / Math.max(1, root.tiles.length)))
        Repeater {
            model: root.dressed ? root.tiles : []
            ColumnLayout {
                id: row
                required property var modelData
                readonly property var d: root.dressing
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: root._word(row.modelData.key ?? "", row.modelData.label)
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
        // His uptime line ("JACKED IN  0h 46m").
        Row {
            visible: root.dressed
            spacing: 10
            Text {
                text: root._word("uptime", "Up")
                font.family: root.dressing?.ui ?? ""; font.pixelSize: 11; font.weight: root.dressing?.weight ?? Font.Normal
                font.letterSpacing: Math.min(root.dressing?.labelSpacing ?? 0, 3)
                color: Qt.rgba(Appearance.colors.colOnLayer1.r, Appearance.colors.colOnLayer1.g, Appearance.colors.colOnLayer1.b, 0.6)
            }
            Text {
                text: root.uptimeText
                font.family: root.dressing?.mono ?? ""; font.pixelSize: 11
                color: Qt.rgba(Appearance.colors.colOnLayer1.r, Appearance.colors.colOnLayer1.g, Appearance.colors.colOnLayer1.b, 0.6)
            }
        }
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

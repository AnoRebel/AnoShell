import qs.modules.common
import QtQuick
import QtQuick.Layouts

/**
 * Single-select icon-row picker. Replaces the ad-hoc Repeater + GroupButton
 * patterns scattered through the Settings pages (hot corners, bar click
 * actions, AnoSpot drop-action mode, lyrics backend).
 *
 * Contract:
 *   - model: array of { value, label, icon, enabled? }
 *   - current: bound value; the parent owns the binding
 *   - chose(value): emitted on click of a non-selected, enabled option (any
 *     enabled option when `current` is a list: the caller toggles it)
 *   - compact: when true, icon-only (no label below); default false
 *
 * Visual: selected option uses fill: 1 icon + colSecondaryContainer
 * background. Hit target ≥32×32 (compact) or ≥48×48 (with label).
 */
Flow {
    id: root

    property var model: []
    property var current: null // a value, or a list of the selected values
    property bool compact: false
    property real itemSpacing: 6
    // Past this many options a single choice shows as a dropdown (the current option until clicked),
    // so a long list can't run off the card.
    property int dropdownAbove: 7
    readonly property bool asDropdown: !Array.isArray(root.current) && (root.model?.length ?? 0) > root.dropdownAbove
    property bool _open: false

    signal chose(var value)

    spacing: root.itemSpacing

    ColumnLayout {
        id: drop
        visible: root.asDropdown
        width: 260
        spacing: 2
        Repeater {
            model: root.asDropdown ? root.model : []
            delegate: Rectangle {
                id: opt
                required property var modelData
                readonly property bool selected: root.current === modelData.value
                readonly property bool hasCurrent: root.model.some(m => m.value === root.current)
                visible: root._open || !hasCurrent || selected
                Layout.fillWidth: true
                implicitHeight: 34
                radius: Appearance?.rounding.small ?? 8
                opacity: modelData.enabled === undefined || modelData.enabled ? 1 : 0.4
                color: opt.selected ? (Appearance?.colors.colSecondaryContainer ?? "#E8DEF8")
                     : optMA.containsMouse ? (Appearance?.colors.colLayer1Hover ?? "#3C3947") : "transparent"
                RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    spacing: 8
                    MaterialSymbol {
                        visible: text.length > 0
                        text: opt.modelData.icon ?? ""
                        iconSize: 18
                        fill: opt.selected ? 1 : 0
                        color: opt.selected ? (Appearance?.m3colors.m3onSecondaryContainer ?? "#1D192B") : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: opt.modelData.label ?? String(opt.modelData.value)
                        elide: Text.ElideRight
                        color: opt.selected ? (Appearance?.m3colors.m3onSecondaryContainer ?? "#1D192B") : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                    }
                    MaterialSymbol {
                        visible: opt.selected
                        text: root._open ? "expand_less" : "expand_more"
                        iconSize: 18
                        color: Appearance?.m3colors.m3onSecondaryContainer ?? "#1D192B"
                    }
                }
                MouseArea {
                    id: optMA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: opt.modelData.enabled === false ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: {
                        if (opt.modelData.enabled === false) return
                        if (!opt.selected) { root.chose(opt.modelData.value); root._open = false }
                        else root._open = !root._open
                    }
                }
            }
        }
    }

    Repeater {
        model: root.asDropdown ? [] : root.model

        delegate: Rectangle {
            id: cell
            required property var modelData

            readonly property bool itemEnabled: modelData.enabled === undefined || modelData.enabled
            readonly property bool selected: Array.isArray(root.current) ? root.current.includes(modelData.value) : root.current === modelData.value

            implicitWidth: root.compact ? 36 : Math.max(56, contentCol.implicitWidth + 16)
            implicitHeight: root.compact ? 36 : Math.max(48, contentCol.implicitHeight + 12)
            radius: Appearance?.rounding.small ?? 8

            color: cell.selected
                ? (Appearance?.colors.colSecondaryContainer ?? "#E8DEF8")
                : cellMA.containsMouse && cell.itemEnabled
                    ? (Appearance?.colors.colLayer1Hover ?? "#3C3947")
                    : "transparent"
            border.width: cell.selected ? 1 : 0
            border.color: Appearance?.colors.colPrimary ?? "#65558F"
            opacity: cell.itemEnabled ? 1.0 : 0.4

            Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(150) } }

            ColumnLayout {
                id: contentCol
                anchors.centerIn: parent
                spacing: root.compact ? 0 : 2

                MaterialSymbol {
                    visible: text.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    text: cell.modelData.icon ?? ""
                    iconSize: root.compact ? 18 : 20
                    fill: cell.selected ? 1 : 0
                    color: cell.selected
                        ? (Appearance?.m3colors.m3onSecondaryContainer ?? "#1D192B")
                        : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                }

                StyledText {
                    visible: !root.compact && (cell.modelData.label ?? "").length > 0
                    Layout.alignment: Qt.AlignHCenter
                    text: cell.modelData.label ?? ""
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 11
                    color: cell.selected
                        ? (Appearance?.m3colors.m3onSecondaryContainer ?? "#1D192B")
                        : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                }
            }

            MouseArea {
                id: cellMA
                anchors.fill: parent
                hoverEnabled: true
                enabled: cell.itemEnabled
                cursorShape: cell.itemEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (!cell.itemEnabled) return;
                    if (cell.selected && !Array.isArray(root.current)) return; // a list toggles
                    root.chose(cell.modelData.value);
                }
            }

            // Icon-only tooltip when compact
            Loader {
                active: root.compact && (cell.modelData.label ?? "").length > 0
                sourceComponent: StyledToolTip {
                    text: cell.modelData.label ?? ""
                    visible: cellMA.containsMouse
                }
            }
        }
    }
}

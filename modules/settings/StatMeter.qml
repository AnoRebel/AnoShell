import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/** One labelled 0..1 bar (HP, MP, Stamina) with its icon and value text. */
RowLayout {
    id: meter
    property string label
    property string icon
    property real frac: 0
    property string valueText: ""
    Layout.fillWidth: true
    spacing: 10
    MaterialSymbol { text: meter.icon; iconSize: 20; color: Appearance.colors.colPrimary }
    StyledText { text: meter.label; Layout.preferredWidth: 90 }
    StyledProgressBar { Layout.fillWidth: true; valueBarHeight: 8; value: meter.frac }
    StyledText { text: meter.valueText; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight }
}

import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** The night light's quick actions: when it's warm, how warm, and the set times. */
ColumnLayout {
    id: root
    signal closeRequested()
    spacing: 6

    component Caption: StyledText {
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }
    component Choice: GroupButton {
        id: choice
        Layout.fillWidth: true
        Layout.preferredWidth: 1 // equal columns
        implicitHeight: 32
        contentItem: Item { // GroupButton's own row spreads out when stretched
            implicitWidth: face.implicitWidth; implicitHeight: face.implicitHeight
            RowLayout {
                id: face
                anchors.centerIn: parent
                spacing: 4
                opacity: choice.toggled ? 1 : 0.65
                MaterialSymbol { visible: choice.iconName !== ""; text: choice.iconName; iconSize: choice.iconSize; fill: choice.iconFill }
                StyledText { text: choice.label; font.pixelSize: Appearance.font.pixelSize.small; font.weight: choice.toggled ? Font.Bold : Font.Normal }
            }
        }
    }
    component Warmth: RowLayout {
        id: warmth
        property string symbol: ""
        property string what: ""
        property string key: ""
        property int kelvin: 0
        property int lowest: 2500
        Layout.fillWidth: true
        spacing: 6
        MaterialSymbol { text: warmth.symbol; iconSize: 18; color: Appearance.colors.colSubtext }
        Caption { text: warmth.what; Layout.preferredWidth: 34 }
        StyledSlider {
            id: bar
            Layout.fillWidth: true
            configuration: StyledSlider.Configuration.XS
            handleHeight: 22
            stopIndicatorValues: []
            from: warmth.lowest; to: 6500; stepSize: 100
            tooltipContent: `${Math.round(value)}K`
            onMoved: Config.setNestedValue(warmth.key, Math.round(value))
            Binding { target: bar; property: "value"; when: !bar.pressed; value: warmth.kelvin; restoreMode: Binding.RestoreNone }
        }
        Caption { text: `${warmth.kelvin}K`; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight }
    }
    component Time: RowLayout {
        id: time
        property string what: ""
        property string key: ""
        property string at: ""
        function move(minutes) { Config.setNestedValue(time.key, NightLight.shifted(time.at, minutes)) }
        spacing: 0
        Caption { text: time.what; Layout.rightMargin: 2 }
        ToolbarButton { implicitWidth: 26; implicitHeight: 26; iconName: "remove"; iconSize: 16; toolTipText: "30 minutes earlier"; onClicked: time.move(-30) }
        StyledText { text: time.at; font.pixelSize: Appearance.font.pixelSize.small; font.family: Appearance.font.family.numbers }
        ToolbarButton { implicitWidth: 26; implicitHeight: 26; iconName: "add"; iconSize: 16; toolTipText: "30 minutes later"; onClicked: time.move(30) }
    }

    // When
    GridLayout {
        Layout.fillWidth: true
        columns: root.width < 300 ? 2 : 4
        columnSpacing: 4; rowSpacing: 4
        Repeater {
            model: [
                { mode: "off", label: "Off", icon: "wb_sunny" },
                { mode: "on", label: "On", icon: "nightlight" },
                { mode: "sun", label: "Sunset", icon: "wb_twilight" },
                { mode: "times", label: "Times", icon: "schedule" }
            ]
            Choice {
                required property var modelData
                iconName: modelData.icon
                label: modelData.label
                toggled: NightLight.mode === modelData.mode
                onClicked: NightLight.setMode(modelData.mode)
            }
        }
    }
    Caption {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        readonly property bool waiting: NightLight.mode === "sun" && !Location.valid
        color: waiting ? Appearance.colors.colWarning : Appearance.colors.colSubtext
        text: waiting ? `${Location.problem}: waiting for your location`
            : NightLight.mode === "off" ? "Normal colours"
            : NightLight.mode === "on" ? "Warm until you turn it off"
            : (NightLight.mode === "sun" ? "Warm from sunset to sunrise" : `Warm from ${NightLight.start} to ${NightLight.end}`)
                + (NightLight.target > 0 ? ` · now ${NightLight.target}K` : "")
    }
    Flow {
        Layout.fillWidth: true
        visible: NightLight.mode === "times"
        spacing: 12
        Time { what: "From"; key: "nightLight.start"; at: NightLight.start }
        Time { what: "Until"; key: "nightLight.end"; at: NightLight.end }
    }

    // How warm
    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: [{ label: "Soft", kelvin: 5000 }, { label: "Warm", kelvin: 4000 }, { label: "Candle", kelvin: 2700 }]
            Choice {
                required property var modelData
                label: modelData.label
                toggled: NightLight.nightTemp === modelData.kelvin
                onClicked: Config.setNestedValue("nightLight.nightTemp", modelData.kelvin)
            }
        }
        ToolbarButton {
            implicitWidth: 32; implicitHeight: 32
            iconName: "settings"; iconSize: 18
            toolTipText: "Night light settings"
            onClicked: { root.closeRequested(); GlobalStates.settingsReveal = "nightLight.schedule"; GlobalStates.settingsOpen = true }
        }
    }
    Warmth { symbol: "bedtime"; what: "Night"; key: "nightLight.nightTemp"; kelvin: NightLight.nightTemp }
    Warmth { visible: NightLight.scheduled; symbol: "light_mode"; what: "Day"; key: "nightLight.dayTemp"; kelvin: NightLight.dayTemp; lowest: 4000 }
}

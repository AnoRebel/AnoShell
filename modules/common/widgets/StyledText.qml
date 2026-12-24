import qs.modules.common
import QtQuick
import Quickshell

Text {
    id: root
    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter
    // One family per text (the main font): switching to the numbers font for
    // digit-only strings mixed two fonts in one row. Tabular figures keep
    // changing numbers (clock, percentages) from shifting.
    // With font levels set, the family of this window's kind (fontLevel on the
    // window); the window is only looked up then.
    property var defaultFont: Appearance.font.levelsActive ? Appearance.font.forLevel(root.QsWindow.window?.fontLevel) : Appearance.font.family.main

    font {
        hintingPreference: Font.PreferDefaultHinting
        family: defaultFont
        pixelSize: Appearance?.font.pixelSize.small ?? 15
        variableAxes: Appearance.font.variableAxes.main
        features: { "tnum": 1 }
    }
    color: Appearance?.m3colors.m3onBackground ?? "black"
    linkColor: Appearance?.m3colors.m3primary
}

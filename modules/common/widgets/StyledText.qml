import qs.modules.common
import QtQuick
import Quickshell

Text {
    id: root
    property bool animateChange: false
    property real animationDistanceX: 0
    property real animationDistanceY: 6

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

    component Anim: NumberAnimation {
        target: root
        duration: AnimationConfig.scaledDuration(300) / 2
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
    }

    Component.onCompleted: {
        textAnimationBehavior.originalX = root.x
        textAnimationBehavior.originalY = root.y
    }

    Behavior on text {
        id: textAnimationBehavior
        property real originalX: root.x
        property real originalY: root.y
        enabled: root.animateChange

        SequentialAnimation {
            alwaysRunToEnd: true
            ParallelAnimation {
                Anim { property: "x"; to: textAnimationBehavior.originalX - root.animationDistanceX; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
                Anim { property: "y"; to: textAnimationBehavior.originalY - root.animationDistanceY; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
                Anim { property: "opacity"; to: 0; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedAccel }
            }
            PropertyAction {}
            PropertyAction { target: root; property: "x"; value: textAnimationBehavior.originalX + root.animationDistanceX }
            PropertyAction { target: root; property: "y"; value: textAnimationBehavior.originalY + root.animationDistanceY }
            ParallelAnimation {
                Anim { property: "x"; to: textAnimationBehavior.originalX; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                Anim { property: "y"; to: textAnimationBehavior.originalY; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                Anim { property: "opacity"; to: 1; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
            }
        }
    }
}

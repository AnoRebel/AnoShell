import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls

/**
 * A button with Material Design ripple effect.
 */
Button {
    id: root
    property bool toggled
    property string buttonText
    property bool pointingHandCursor: true
    property real buttonRadius: Appearance?.rounding?.small ?? 4
    property real buttonRadiusPressed: buttonRadius
    property real buttonEffectiveRadius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    property int rippleDuration: 1200
    property bool rippleEnabled: true
    property var downAction
    property var releaseAction
    property var altAction
    property var middleClickAction

    // ColorUtils.transparentize(c, a) sets alpha to a. The defaults here are
    // explicit M3 state layers: colLayer1Hover's alpha is the content
    // transparency setting (0 unless automatic), which made hovers invisible.
    property color colBackground: "transparent"
    property color colBackgroundHover: ColorUtils.transparentize(Appearance?.colors.colOnLayer1 ?? "#1D1B20", 0.08)
    property color colBackgroundToggled: Appearance?.colors.colPrimary ?? "#65558F"
    property color colBackgroundToggledHover: Appearance?.colors.colPrimaryHover ?? "#77699C"
    property color colRipple: ColorUtils.transparentize(Appearance?.colors.colOnLayer1 ?? "#1D1B20", 0.12)
    property color colRippleToggled: Appearance?.colors.colPrimaryActive ?? "#D6CEE2"

    opacity: root.enabled ? 1 : 0.4
    // Disabled: no fill (the whole button is dimmed by opacity).
    property color buttonColor: !root.enabled ? "transparent" : root.toggled ?
        (root.hovered ? colBackgroundToggledHover : colBackgroundToggled) :
        (root.hovered ? colBackgroundHover : colBackground)
    property color rippleColor: root.toggled ? colRippleToggled : colRipple

    // The ripple (a gradient and its animations) is built on the first press:
    // most buttons in a panel are never pressed.
    function startRipple(x, y) {
        rippleLoader.active = true
        const r = rippleLoader.item
        const stateY = buttonBackground.y
        const dist = (ox, oy) => ox * ox + oy * oy
        const stateEndY = stateY + buttonBackground.height
        r.start(x, y - stateY, Math.sqrt(Math.max(dist(0, stateY), dist(0, stateEndY), dist(width, stateY), dist(width, stateEndY))))
    }
    function fadeRipple() { rippleLoader.item?.fade() }

    component RippleAnim: NumberAnimation {
        duration: rippleDuration
        easing.type: Appearance?.animation.elementMoveEnter.type
        easing.bezierCurve: Appearance?.animationCurves.standardDecel
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: root.pointingHandCursor && root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: (event) => {
            if (event.button === Qt.RightButton) { if (root.altAction) root.altAction(event); return }
            if (event.button === Qt.MiddleButton) { if (root.middleClickAction) root.middleClickAction(); return }
            root.down = true
            if (root.downAction) root.downAction()
            if (!root.rippleEnabled) return
            startRipple(event.x, event.y)
        }
        onReleased: (event) => {
            root.down = false
            if (event.button !== Qt.LeftButton) return
            if (root.releaseAction) root.releaseAction()
            Qt.callLater(root.click)
            if (!root.rippleEnabled) return
            root.fadeRipple()
        }
        onCanceled: { root.down = false; if (root.rippleEnabled) root.fadeRipple() }
    }

    background: Rectangle {
        id: buttonBackground
        radius: root.buttonEffectiveRadius
        implicitHeight: 30
        color: root.buttonColor
        Behavior on color { animation: Appearance?.animation.elementMoveFast.colorAnimation.createObject(this) }

        // The mask only clips the ripple: an offscreen layer per button, redrawn
        // on every hover colour change, cost frames in panels full of buttons.
        layer.enabled: !!rippleLoader.item && rippleLoader.item.visible && rippleLoader.item.opacity > 0
        layer.effect: OpacityMask {
            maskSource: Rectangle { width: buttonBackground.width; height: buttonBackground.height; radius: root.buttonEffectiveRadius }
        }

        Loader {
            id: rippleLoader
            active: false
            sourceComponent: Item {
                id: ripple
                width: ripple.implicitWidth; height: ripple.implicitHeight
                opacity: 0; visible: width > 0 && height > 0
                property real implicitWidth: 0; property real implicitHeight: 0
                Behavior on opacity { animation: Appearance?.animation.elementMoveFast.colorAnimation.createObject(this) }

                function start(x, y, radius) {
                    rippleAnim.x = x
                    rippleAnim.y = y
                    rippleAnim.radius = radius
                    rippleFadeAnim.complete()
                    rippleAnim.restart()
                }
                function fade() { rippleFadeAnim.restart() }

                RippleAnim { id: rippleFadeAnim; duration: root.rippleDuration * 2; target: ripple; property: "opacity"; to: 0 }
                SequentialAnimation {
                    id: rippleAnim
                    property real x; property real y; property real radius
                    PropertyAction { target: ripple; property: "x"; value: rippleAnim.x }
                    PropertyAction { target: ripple; property: "y"; value: rippleAnim.y }
                    PropertyAction { target: ripple; property: "opacity"; value: 1 }
                    ParallelAnimation {
                        RippleAnim { target: ripple; properties: "implicitWidth,implicitHeight"; from: 0; to: rippleAnim.radius * 2 }
                    }
                }

                RadialGradient {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.rippleColor }
                        GradientStop { position: 0.3; color: root.rippleColor }
                        GradientStop { position: 0.5; color: Qt.rgba(root.rippleColor.r, root.rippleColor.g, root.rippleColor.b, 0) }
                    }
                }
                transform: Translate { x: -ripple.width / 2; y: -ripple.height / 2 }
            }
        }
    }

    // On the primary fill (toggled, default colours) the label takes its
    // on-colour: the default text colour was near-white on a light primary.
    contentItem: StyledText {
        text: root.buttonText
        color: root.toggled && root.enabled && Qt.colorEqual(root.colBackgroundToggled, Appearance?.colors.colPrimary ?? "#65558F")
            ? (Appearance?.colors.colOnPrimary ?? "white") : (Appearance?.m3colors.m3onBackground ?? "black")
    }
}

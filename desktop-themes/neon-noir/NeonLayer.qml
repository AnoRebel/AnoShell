pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.lock.dh
import qs.services
import "../../lockscreens/cyberpunk"

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/NeonLayer.qml), GPL-3.0.
// Neon Noir desktop theme, over the wallpaper: a noir shade with neon
// spilling in from the sides, city haze and still rain (desktop_neon
// shader), a katakana neon sign at the left edge and your street cred bottom
// right. Static once drawn: the tubes stutter on as it switches on, then
// nothing moves (the rain is a fixed pattern, no shader time).
// AnoShell: the two neons are the layer contract's toned accents (tone "neon"); street cred
// is the contract's player (a one-shot game profile, never the live lease; left out without
// anod); the bar's room from the compositor's reserved area (0 where it can't tell); his
// Fragile Bombers is the package's copy (CC0), the kana a cut of Noto Sans JP (OFL).
Item {
    id: root

    property real boot: 1
    property real pxScale: 1
    property color accent: DesktopThemes.accent
    property color accent2: DesktopThemes.accent2
    property var player: null

    readonly property FontLoader _bombers: FontLoader { source: "fonts/FragileBombers.otf" }
    readonly property string ui: LockTheme.font("Fragile Bombers", Appearance.font.family.main, root._bombers)
    // The sign's and the clock's kana and kanji, cut from Noto Sans JP Black (the Black ICE
    // lock screen's cut lacks ネ, ン, 営 and 業).
    readonly property FontLoader _kana: FontLoader { source: "fonts/NotoSansJP-Black-subset.ttf" }
    readonly property string kana: LockTheme.font("Noto Sans CJK JP", Neon.kana, root._kana)
    readonly property color night: Qt.tint("#05060a", Neon.alpha(root.accent2, 0.05))

    // The room the bars take on each edge: [left, top, right, bottom].
    readonly property var _r: CompositorService.reservedOf(root.QsWindow.window?.screen?.name ?? "") ?? [0, 0, 0, 0]
    readonly property real clearLeft: root._r[0] ?? 0
    readonly property real clearRight: root._r[2] ?? 0
    readonly property real clearBottom: root._r[3] ?? 0

    // What it shows (rig tests).
    function report() { return { sign: kana.text, ui: root.ui, cred: cred.text } }

    // A neon tube doesn't fade in, it stutters on: `boot` through from..to
    // as a flicker ending lit.
    function stutter(p, from, to) {
        const x = (p - from) / (to - from);
        if (x <= 0)
            return 0;
        if (x >= 1)
            return 1;
        return [0.9, 0, 0.35, 1, 0, 0.7, 0.15, 1][Math.floor(x * 8)];
    }

    ShaderEffect {
        anchors.fill: parent
        opacity: root.boot

        property real itemWidth: width
        property real itemHeight: height
        property real shade: 0.85
        property real spill: 1
        property real haze: 1
        property real rain: 1
        property real lineScale: Math.min(2.5, 1 / root.pxScale)
        property color nightColor: root.night
        property color neonA: root.accent
        property color neonB: root.accent2

        fragmentShader: Qt.resolvedUrl("shaders/desktop_neon.frag.qsb")
    }

    // The sign: ネオン in a tube frame, 営業中 ("open") hanging under it.
    // Each tube glows its own colour: one Tube (a static layer) for the whole sign.
    Tube {
        id: sign

        x: 34 + root.clearLeft - pad
        y: Math.round(parent.height * 0.4) - pad
        width: 60 + 2 * pad
        height: kana.implicitHeight + 24 + 12 + open.implicitHeight + 2 * pad
        opacity: root.stutter(root.boot, 0.3, 0.85)
        // Less reach than one tube alone: 営業中 is small.
        gain: 1.8

        Rectangle {
            width: parent.width
            height: kana.implicitHeight + 24
            radius: 5
            color: Neon.alpha(root.night, 0.35)
            border.width: 2
            border.color: root.accent2
        }

        Text {
            id: kana
            anchors.horizontalCenter: parent.horizontalCenter
            y: 12
            text: "ネ\nオ\nン"
            horizontalAlignment: Text.AlignHCenter
            lineHeight: 1.05
            font.family: root.kana
            font.weight: Font.Black
            font.pixelSize: 34
            color: Qt.lighter(root.accent, 1.3)
        }

        Text {
            id: open
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: "営業中"
            font.family: root.kana
            font.weight: Font.Black
            font.pixelSize: 13
            font.letterSpacing: 1
            color: Qt.lighter(root.accent2, 1.2)
        }
    }

    // Street cred, bottom right (the game profile's level, rank and XP).
    Column {
        id: credBox
        visible: root.player !== null
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 38 + root.clearRight
        anchors.bottomMargin: 34 + root.clearBottom
        spacing: 5
        opacity: root.stutter(root.boot, 0.45, 1) * 0.92

        readonly property int xp: root.player?.xp ?? 0
        readonly property int level: root.player?.level ?? 1
        readonly property int floorXp: LockStats.xpForLevel(credBox.level)
        readonly property int ceilXp: LockStats.xpForLevel(credBox.level + 1)
        readonly property real progress: Math.max(0, Math.min(1, (credBox.xp - credBox.floorXp) / Math.max(1, credBox.ceilXp - credBox.floorXp)))

        Row {
            anchors.right: parent.right
            spacing: 10

            Text {
                anchors.baseline: userText.baseline
                text: "NETRUNNER"
                font.family: root.ui
                font.pixelSize: 15
                font.letterSpacing: 3
                color: root.accent2
            }

            Text {
                id: userText
                text: (root.player?.name || Quickshell.env("USER") || "runner").toUpperCase()
                font.family: LockTheme.font("Electroharmonix", root.ui)
                font.pixelSize: 17
                color: Neon.ink
            }
        }

        Text {
            id: cred
            anchors.right: parent.right
            text: "STREET CRED " + credBox.level + "  //  " + (root.player?.rank ?? "").toUpperCase()
            font.family: root.ui
            font.pixelSize: 16
            font.letterSpacing: 2
            color: root.accent
        }

        Row {
            anchors.right: parent.right
            spacing: 8

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Repeater {
                    model: 18

                    Rectangle {
                        required property int index
                        width: 7
                        height: 5
                        color: (index + 0.5) / 18 <= credBox.progress ? root.accent : Neon.alpha(Neon.ink, 0.15)
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: credBox.xp.toLocaleString(Qt.locale(), "f", 0) + " XP"
                font.family: Neon.mono
                font.pixelSize: 11
                font.letterSpacing: 1
                color: Neon.alpha(Neon.ink, 0.7)
            }
        }
    }
}

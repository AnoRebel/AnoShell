pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "appTrie.js" as AppTrie

// Ported from dhrruvsharma's quickshell config (modules/launcher/TrieNode.qml), GPL-3.0.
//
// One branch of the trie style's tree (LauncherTrie) and what's at its end:
// a fork (its knot), a bud (a branch not opened yet: its knot, how many
// it holds and the first few of them; a result group's bud shows its
// symbol), an app (its icon and name; the chosen one blooms, with what it
// is and its actions) or a result (its glyph or symbol and title; a sum's
// answer). The branch carries its letters just before its end, grows out
// of its parent when it comes, and withers and droops when the query rules
// it out.
Item {
    id: node

    required property var scene
    required property string nkey
    required property string kind
    required property string path
    required property string label
    required property int depth
    required property real nx
    required property real ny
    required property real px
    required property real py
    required property real wn
    required property bool lit
    required property bool sel
    required property string appId
    required property int count
    required property string icons
    required property string symbol
    required property bool graft
    required property bool gone

    readonly property var app: appId ? scene.trie.byId[appId] ?? null : null
    readonly property var result: nkey[0] === "R" ? scene.byKey[nkey]?.result ?? null : null
    readonly property bool isApp: kind === "leaf" && app !== null
    readonly property bool isResult: result !== null
    readonly property bool isBud: kind === "bud"
    readonly property string style: scene.branchStyle
    readonly property color ink: scene.light
    readonly property bool still: scene.still

    // Where it is, gliding as the tree is laid out again.
    property real ax: nx
    property real ay: ny
    property real apx: px
    property real apy: py
    Behavior on ax { MotionNumber { curve: "emphasizedDecel"; baseDuration: 280 } }
    Behavior on ay { MotionNumber { curve: "emphasizedDecel"; baseDuration: 280 } }
    Behavior on apx { MotionNumber { curve: "emphasizedDecel"; baseDuration: 280 } }
    Behavior on apy { MotionNumber { curve: "emphasizedDecel"; baseDuration: 280 } }

    // 0 → 1 as the branch grows out of its parent, then what's at its end opens.
    property real grow: still ? 1 : 0
    property real bloom: 0
    // Withering: 1 → 0 and a droop.
    property real life: gone ? 0 : 1
    readonly property real droop: still ? 0 : (1 - life) * 16
    Behavior on life { MotionNumber { curve: "emphasizedAccel"; baseDuration: 260 } }

    Component.onCompleted: growIn.start()
    SequentialAnimation {
        id: growIn
        PauseAnimation { duration: node.still ? 0 : AnimationConfig.scaledDuration(Math.min(4, node.depth - 1) * 55) }
        MotionNumber { target: node; property: "grow"; to: 1; curve: "emphasizedDecel"; baseDuration: 240 }
        MotionNumber { target: node; property: "bloom"; to: 1; curve: "emphasizedDecel"; baseDuration: 160 }
    }

    anchors.fill: parent
    // Fading out towards the top and bottom of the screen, where the rows
    // that don't fit run off.
    readonly property real edgeFade: Math.max(0, Math.min(1, (ay - 40) / 110, (scene.height - 70 - ay) / 110))
    opacity: life * (lit ? Math.max(0.35, edgeFade) : edgeFade)
    z: lit ? 2 : 1

    readonly property real stroke: (lit ? 1.4 : 1) * (1.1 + 3.4 * Math.sqrt(wn))
    readonly property color branchColor: lit ? scene.accent : graft ? ColorUtils.transparentize(ink, 0.35) : ColorUtils.transparentize(ink, 0.2 + 0.5 * Math.sqrt(wn))

    // ── The branch ───────────────────────────────────────────────────────────

    Item {
        id: edgeBox
        readonly property real pad: 8
        readonly property real x0: Math.min(node.apx, node.ax)
        readonly property real y0: Math.min(node.apy, node.ay + node.droop) - pad
        x: x0
        y: y0
        width: Math.max(0, node.ax - x0 + 2) * node.grow
        height: Math.abs(node.ay + node.droop - node.apy) + 2 * pad
        clip: true

        Shape {
            width: Math.max(1, node.ax - edgeBox.x0 + 2)
            height: parent.height
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: node.branchColor
                strokeWidth: node.stroke
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                strokeStyle: node.graft ? ShapePath.DashLine : ShapePath.SolidLine
                dashPattern: [3, 3]
                PathSvg { path: AppTrie.branch(node.style, node.apx - edgeBox.x0, node.apy - edgeBox.y0, node.ax - edgeBox.x0, node.ay + node.droop - edgeBox.y0) }
            }
        }
    }

    // The branch's letters just before its end; a group's name over its knot.
    Text {
        readonly property bool isGroup: node.nkey[0] === "B"
        readonly property real room: isGroup ? implicitWidth : Math.max(20, node.ax - node.apx - 16)
        visible: node.label.length > 0
        x: isGroup ? node.ax - implicitWidth / 2 : node.ax - 8 - Math.min(implicitWidth, room)
        y: node.ay + node.droop - height - (isGroup ? 10 : Math.max(2, node.stroke / 2 + 1))
        width: Math.min(implicitWidth, room)
        opacity: node.grow
        text: isGroup ? node.label : node.label.replace(/ /g, " · ")
        textFormat: Text.PlainText
        elide: Text.ElideLeft
        font.family: node.style === "circuit" ? node.scene.monoFont : node.scene.nameFont
        font.pixelSize: node.kind === "leaf" ? 14 : 18
        font.weight: node.lit ? Font.DemiBold : Font.Normal
        font.italic: node.style === "chart" && node.kind === "leaf"
        color: node.lit ? node.scene.accent : ColorUtils.transparentize(node.ink, node.kind === "leaf" ? 0.5 : 0.8)
    }

    // ── The knot at a fork or a bud ──────────────────────────────────────────

    Item {
        visible: node.kind !== "leaf"
        x: node.ax
        y: node.ay + node.droop
        opacity: node.grow
        scale: knotMouse.containsMouse ? 1.4 : 1
        Behavior on scale { MotionNumber { curve: "expressiveEffects"; baseDuration: 120 } }

        // a round knot, a pad on a board, a box in a family tree
        Rectangle {
            visible: node.style !== "constellation"
            readonly property real s: node.isBud ? 11 : 8
            x: -s / 2
            y: -s / 2
            width: s
            height: s
            rotation: node.style === "circuit" ? 45 : 0
            radius: node.style === "organic" ? s / 2 : 0
            color: node.isBud ? "transparent" : node.branchColor
            border.width: node.isBud ? 1.6 : 0
            border.color: node.lit ? node.scene.accent : ColorUtils.transparentize(node.ink, 0.75)
            antialiasing: true
        }
        // a star
        Text {
            visible: node.style === "constellation"
            anchors.centerIn: parent
            text: node.isBud ? "✧" : "✦"
            font.pixelSize: node.isBud ? 17 : 13
            color: node.lit ? node.scene.accent : ColorUtils.transparentize(node.ink, 0.85)
        }
        MouseArea {
            id: knotMouse
            x: -14
            y: -14
            width: 28
            height: 28
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: node.open()
        }
    }

    // A branch walks there; a group's bud opens.
    function open() {
        if (nkey[0] === "B")
            scene.openBud(nkey);
        else
            scene.setQuery(path);
    }

    // ── A bud: how many, and the first of them ───────────────────────────────

    Row {
        visible: node.isBud
        x: node.ax + 14
        y: node.ay + node.droop - height / 2
        spacing: 6
        opacity: node.bloom

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: node.count
            font.family: node.scene.bodyFont
            font.pixelSize: 13
            color: node.sel ? node.scene.accent : ColorUtils.transparentize(node.ink, 0.6)
        }
        MaterialSymbol {
            visible: node.symbol !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: node.symbol
            iconSize: 22
            color: node.sel ? node.scene.accent : ColorUtils.transparentize(node.ink, 0.7)
        }
        Repeater {
            model: node.isBud && node.icons !== "" ? node.icons.split("\n") : []
            Image {
                required property string modelData
                readonly property var a: node.scene.trie.byId[modelData]
                width: 24
                height: 24
                opacity: node.sel ? 1 : 0.7
                source: a ? FileUtils.themedIcon(a.icon || a.id) : ""
                sourceSize: Qt.size(40, 40)
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
        }
        Text {
            visible: node.count > 3 && node.icons !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: "…"
            font.pixelSize: 13
            color: ColorUtils.transparentize(node.ink, 0.5)
        }
    }

    // A bud is opened by a click anywhere on it.
    MouseArea {
        visible: node.isBud
        x: node.ax - 10
        y: node.ay + node.droop - 17
        width: 170
        height: 34
        cursorShape: Qt.PointingHandCursor
        onClicked: node.open()
    }
    // A ring round the chosen bud.
    Rectangle {
        visible: node.isBud && node.sel
        x: node.ax - 9
        y: node.ay + node.droop - 17
        width: 150
        height: 34
        radius: 17
        color: ColorUtils.transparentize(node.scene.accent, 0.12)
        border.width: 1
        border.color: ColorUtils.transparentize(node.scene.accent, 0.6)
        z: -1
    }

    // ── An app or a result ───────────────────────────────────────────────────

    Item {
        id: fruit
        visible: node.isApp || node.isResult
        x: node.ax + 8
        y: node.ay + node.droop - iconSize / 2
        width: 560
        height: column.height
        opacity: node.bloom

        property real iconSize: node.sel ? 48 : 30
        readonly property bool hovered: fruitMouse.containsMouse
        Behavior on iconSize { MotionNumber { curve: "emphasizedDecel"; baseDuration: 200 } }

        Item {
            id: iconBox
            width: fruit.iconSize
            height: fruit.iconSize
            scale: fruit.hovered ? 1.12 : 1
            Behavior on scale { MotionNumber { curve: "expressiveEffects"; baseDuration: 160 } }

            Image {
                id: icon
                anchors.fill: parent
                visible: node.isApp
                source: node.app ? FileUtils.themedIcon(node.app.icon || node.app.id) : ""
                sourceSize: Qt.size(96, 96)
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
            // An app whose icon the theme lacks.
            MaterialSymbol {
                anchors.centerIn: parent
                visible: node.isApp && (icon.status === Image.Error || icon.status === Image.Null)
                text: "apps"
                iconSize: Math.round(parent.width * 0.6)
                color: node.ink
            }
            // A glyph (emoji, kaomoji), drawn as itself.
            Text {
                anchors.centerIn: parent
                width: parent.width * 1.4
                visible: node.isResult && !!node.result.text
                text: node.result?.text ?? ""
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 10
                font.pixelSize: Math.round(parent.width * 0.72)
                color: node.ink
            }
            // Any other result: its symbol on a disc.
            Rectangle {
                anchors.fill: parent
                visible: node.isResult && !node.result.text
                radius: width / 2
                color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.92)
                border.width: 1
                border.color: ColorUtils.transparentize(node.scene.accent, 0.5)
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: node.symbol || "bolt"
                    iconSize: Math.round(parent.width * 0.5)
                    color: node.scene.accent
                }
            }
            // Runs in a terminal.
            Rectangle {
                visible: node.isApp && !!node.app.runInTerminal
                x: parent.width - width * 0.75
                y: parent.height - height * 0.75
                width: Math.round(parent.width * 0.42)
                height: width
                radius: width * 0.3
                color: Appearance.m3colors.m3surfaceContainerHighest
                border.width: 1
                border.color: node.scene.accent
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "terminal"
                    iconSize: Math.round(parent.width * 0.7)
                    color: node.scene.accent
                }
            }
        }

        Column {
            id: column
            x: iconBox.width + 12
            width: fruit.width - x
            spacing: 4

            Text {
                width: parent.width
                height: fruit.iconSize
                verticalAlignment: Text.AlignVCenter
                text: node.app ? node.app.name : node.result ? node.result.title : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: node.sel ? node.scene.nameFont : node.scene.bodyFont
                font.pixelSize: node.sel ? 27 : 17
                font.weight: node.sel ? Font.DemiBold : Font.Normal
                color: node.sel || fruit.hovered ? node.ink : ColorUtils.transparentize(node.ink, 0.78)
            }
            Text {
                visible: node.sel && text.length > 0
                width: parent.width
                text: node.app ? (node.app.comment || node.app.genericName || "") : node.result ? (node.result.subtitle ?? "") : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: node.scene.bodyFont
                font.pixelSize: 13
                color: ColorUtils.transparentize(node.ink, 0.62)
            }
            Flow {
                visible: node.sel && node.isApp && (node.scene.actions.length > 0 || !!node.app.runInTerminal)
                width: parent.width
                spacing: 6

                Text {
                    visible: node.isApp && !!node.app.runInTerminal
                    height: 24
                    verticalAlignment: Text.AlignVCenter
                    text: "in a terminal   "
                    font.family: node.scene.monoFont
                    font.pixelSize: 12
                    color: ColorUtils.transparentize(node.scene.accent, 0.9)
                }
                Repeater {
                    model: node.sel && node.isApp ? node.scene.actions : []
                    Rectangle {
                        id: chip
                        required property var modelData
                        required property int index
                        readonly property bool chosen: node.scene.actionIndex === index
                        width: chipText.implicitWidth + 18
                        height: 24
                        radius: 12
                        color: chosen ? ColorUtils.transparentize(node.scene.accent, 0.3) : ColorUtils.transparentize(node.ink, chipMouse.containsMouse ? 0.14 : 0.07)
                        border.width: 1
                        border.color: chosen ? node.scene.accent : ColorUtils.transparentize(node.ink, 0.18)
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: chip.modelData.name
                            textFormat: Text.PlainText
                            font.family: node.scene.bodyFont
                            font.pixelSize: 12
                            color: chip.chosen ? node.ink : ColorUtils.transparentize(node.ink, 0.8)
                        }
                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: chip.modelData.run()
                        }
                    }
                }
            }
        }

        // The icon and name open it; a right-click on an app opens its actions menu.
        MouseArea {
            id: fruitMouse
            objectName: node.isApp ? "app:" + node.appId : "" // for tests (`search pointOf`)
            width: iconBox.width + 12 + Math.min(column.width, 320)
            height: fruit.iconSize
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (node.isApp) {
                        const p = mapToItem(node.scene, mouse.x, mouse.y);
                        node.scene.stage.openActions(node.app, p.x, p.y);
                    }
                } else if (node.isApp) {
                    node.scene.launcher.launch(node.app);
                } else if (node.isResult) {
                    node.scene.launcher.run(node.result);
                }
            }
        }
    }
}

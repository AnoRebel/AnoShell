pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// Ported from dhrruvsharma's quickshell config (modules/launcher/CatalogueCard.qml), GPL-3.0.
//
// One index card in the catalogue (LauncherCatalogue): a ruled card on the
// theme's surface standing in the open drawer, the card at the front read
// in full, those behind showing their top line and their tabs (staggered,
// as a catalogue's are), those flipped past leaning forward out of the way.
// An app's card is typed as a library would: a call number (a Dewey class
// from its categories, the first letters of its name), the title, a
// summary, its form, subjects and shelf mark, a terminal for one that runs
// in one, "see also" for its actions, and how often it's been launched. A
// card the search found under another heading is a "see" card with its own
// coloured tab. A result's card carries its group, title and subtitle; a
// sum's shows the working.
Item {
    id: card

    required property LauncherCatalogue scene
    required property var modelData
    required property int index

    readonly property var app: modelData.app ?? null
    readonly property var result: modelData.result ?? null
    readonly property bool cross: scene.isCross(modelData)
    readonly property string title: app ? app.name : result.title
    // How far behind the front card it stands (negative: flipped past).
    readonly property real d: index - scene.position
    readonly property bool front: Math.abs(d) < 0.5
    readonly property real u: width / 620

    visible: d > -1.25 && d < scene.behind + 0.99
    x: scene.frontX
    y: scene.frontY - Math.max(0, d) * scene.rise
    width: scene.cardW
    height: scene.cardH
    z: 100 - d
    scale: 1 - Math.max(0, d) * 0.022
    transformOrigin: Item.Bottom
    opacity: d < 0 ? Math.max(0, 1 + d * 0.85) : Math.min(1, scene.behind + 0.99 - d)

    // Flipped past: leaning towards you about its foot (reduced motion: just fading).
    transform: Rotation {
        origin.x: card.width / 2
        origin.y: card.height
        axis { x: 1; y: 0; z: 0 }
        angle: card.d < 0 && !card.scene.still ? card.d * -78 : 0
    }

    readonly property color stock: scene.face
    readonly property color ink: scene.ink
    readonly property color rule: ColorUtils.transparentize(scene.accent, 0.16)
    readonly property real margin: Math.round(width * 0.17)
    readonly property real header: Math.round(46 * u)
    readonly property real lineH: Math.round(25 * u)

    // Drop shadow.
    Rectangle {
        x: 3
        y: 5
        width: parent.width
        height: parent.height
        radius: card.scene.r
        color: Qt.rgba(0, 0, 0, 0.35)
        visible: card.d < 2
    }

    // The tab, a third of the way along per card.
    Rectangle {
        readonly property real span: (card.width - 40) / 3
        x: 20 + (card.index % 3) * span
        y: -Math.round(20 * card.u)
        width: span - 12
        height: Math.round(26 * card.u)
        radius: card.scene.r
        color: card.cross ? ColorUtils.mix(card.scene.accent2, card.stock, 0.35) : card.stock
        border.width: 1
        border.color: ColorUtils.transparentize(card.ink, 0.15)
        StyledText {
            x: 8
            y: 2
            width: parent.width - 16
            text: card.cross ? "see · " + card.title : card.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Math.max(9, Math.round(11 * card.u))
            font.letterSpacing: 1
            font.capitalization: Font.AllUppercase
            color: ColorUtils.transparentize(card.ink, 0.7)
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: card.scene.r
        color: card.stock
        border.width: 1
        border.color: ColorUtils.transparentize(card.ink, 0.18)
    }

    Loader {
        anchors.fill: parent
        active: card.visible && card.d < 3.5
        sourceComponent: faceComponent
    }

    // Shade on the cards further back.
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: -Math.round(20 * card.u)
        radius: card.scene.r
        color: "black"
        opacity: Math.min(0.5, Math.max(0, card.d) * 0.075)
        visible: opacity > 0
    }

    // The front card opens; one behind is flipped to; a right-click on an
    // app opens its actions menu.
    MouseArea {
        anchors.fill: parent
        anchors.topMargin: -Math.round(20 * card.u)
        objectName: card.app ? "app:" + card.app.id : "" // for tests (`search pointOf`)
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                if (card.app) {
                    const p = mapToItem(card.scene, mouse.x, mouse.y);
                    card.scene.stage.openActions(card.app, p.x, p.y);
                }
            } else if (card.front) {
                card.scene.activate();
            } else {
                card.scene.flipTo(card.index);
            }
        }
    }

    // ── What's typed on it ───────────────────────────────────────────────────

    readonly property var dewey: [["WebBrowser", "004.678"], ["Email", "004.692"], ["InstantMessaging", "384.34"], ["Chat", "384.34"], ["TerminalEmulator", "005.437"], ["FileManager", "025.04"], ["TextEditor", "005.3"], ["IDE", "005.1"], ["Development", "005.1"], ["Photography", "770"], ["Graphics", "760"], ["Music", "780"], ["Audio", "781.4"], ["Video", "791.43"], ["AudioVideo", "791"], ["Game", "794.8"], ["Office", "651"], ["Math", "510"], ["Science", "500"], ["Education", "370"], ["Settings", "004.16"], ["System", "005.43"], ["Network", "004.6"], ["Utility", "640"]]
    readonly property string callNumber: {
        if (!app)
            return modelData.group.prefix.trim() || modelData.group.keyword || "—";
        const c = Array.from(app.categories ?? []);
        for (const row of dewey)
            if (c.includes(row[0]))
                return row[1];
        return "000";
    }
    readonly property string cutter: String(app ? app.name : modelData.group.id).replace(/[^A-Za-z0-9]/g, "").slice(0, 3).toUpperCase()
    // The summary, then [heading, text] lines.
    readonly property string summary: app ? (app.comment || app.genericName || "—")
        : modelData.group.id === "calculator" ? scene.q + "  " + result.title
        : (result.subtitle || "—")
    readonly property var lines: {
        const out = [];
        if (!app) {
            out.push(["from", modelData.group.label]);
            return out;
        }
        if (app.genericName)
            out.push(["form", app.genericName]);
        const subjects = Array.from(app.categories ?? []).filter(c => !["GTK", "Qt", "KDE", "GNOME", "X-", "Application"].some(x => c.startsWith(x))).slice(0, 3);
        if (subjects.length > 0)
            out.push(["subjects", subjects.join(" — ")]);
        out.push(["shelf", app.execString ?? ""]);
        if (app.runInTerminal)
            out.push(["room", "in a terminal"]);
        return out;
    }
    readonly property int times: app ? (scene.launcher.counts[app.id] ?? 0) : 0

    Component {
        id: faceComponent

        Item {
            // Rules: the red one under the heading, the margin, the blue lines.
            Rectangle {
                y: card.header
                width: parent.width
                height: 1.5
                color: ColorUtils.transparentize(card.scene.accent2, 0.7)
            }
            Rectangle {
                x: card.margin
                y: card.header
                width: 1
                height: parent.height - card.header
                color: ColorUtils.transparentize(card.scene.accent2, 0.3)
            }
            Repeater {
                model: Math.max(0, Math.floor((card.height - card.header - 18) / card.lineH))
                Rectangle {
                    required property int index
                    y: card.header + (index + 1) * card.lineH
                    width: card.width
                    height: 1
                    color: card.rule
                }
            }

            // Call number.
            StyledText {
                x: 10
                y: card.header + 6
                width: card.margin - 16
                text: card.callNumber + "\n" + card.cutter
                textFormat: Text.PlainText
                elide: Text.ElideRight
                lineHeightMode: Text.FixedHeight
                lineHeight: card.lineH
                font.family: card.scene.monoFont
                font.pixelSize: Math.round(13 * card.u)
                color: ColorUtils.transparentize(card.ink, 0.75)
            }

            // Title (behind, the tab says it).
            StyledText {
                x: card.margin + 10
                y: Math.round(8 * card.u)
                width: card.width - x - Math.round(96 * card.u)
                height: card.header - y - 4
                verticalAlignment: Text.AlignVCenter
                text: card.cross ? card.scene.q + "  —  see " + card.title : card.title
                textFormat: Text.PlainText
                opacity: 1 - Math.max(0, Math.min(1, card.d * 2))
                elide: Text.ElideRight
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 14
                font.family: card.scene.nameFont
                font.pixelSize: Math.round(25 * card.u)
                font.weight: Font.DemiBold
                color: card.ink
            }

            // The bookplate: the app's icon, or the result's glyph or symbol.
            Rectangle {
                x: card.width - width - Math.round(14 * card.u)
                y: Math.round(8 * card.u)
                width: Math.round(70 * card.u)
                height: width
                color: Qt.darker(card.stock, 1.04)
                border.width: 1
                border.color: ColorUtils.transparentize(card.ink, 0.25)
                rotation: 2
                Image {
                    id: icon
                    anchors.fill: parent
                    anchors.margins: 8
                    visible: !!card.app
                    source: card.app ? FileUtils.themedIcon(card.app.icon || card.app.id) : ""
                    sourceSize: Qt.size(128, 128)
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                }
                // An app whose icon the theme lacks; a result's symbol.
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: card.app ? (icon.status === Image.Error || icon.status === Image.Null) : !card.result.text
                    text: card.app ? "apps" : (card.result.icon || card.modelData.group.icon || "extension")
                    iconSize: Math.round(parent.width * 0.6)
                    color: card.ink
                }
                // A glyph (emoji, kaomoji), drawn as itself.
                Text {
                    anchors.centerIn: parent
                    visible: !card.app && !!card.result.text
                    text: card.result?.text ?? ""
                    textFormat: Text.PlainText
                    font.pixelSize: Math.round(parent.width * 0.55)
                    color: card.ink
                }
            }

            // The entry, typed line by line on the rules.
            Column {
                x: card.margin + 10
                y: card.header + 4
                width: card.width - x - Math.round(18 * card.u)

                StyledText {
                    width: parent.width
                    height: card.lineH * lineCount
                    text: card.summary
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: card.lineH
                    font.family: card.scene.monoFont
                    font.pixelSize: Math.round(13 * card.u)
                    color: card.ink
                }
                Repeater {
                    model: card.lines
                    Row {
                        id: line
                        required property var modelData
                        height: card.lineH
                        spacing: 10
                        StyledText {
                            width: Math.round(84 * card.u)
                            height: card.lineH
                            verticalAlignment: Text.AlignVCenter
                            text: line.modelData[0]
                            font.family: card.scene.monoFont
                            font.pixelSize: Math.round(12 * card.u)
                            font.capitalization: Font.SmallCaps
                            color: ColorUtils.transparentize(card.ink, 0.55)
                        }
                        StyledText {
                            width: card.width - card.margin - Math.round(140 * card.u)
                            height: card.lineH
                            verticalAlignment: Text.AlignVCenter
                            text: line.modelData[1]
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.family: card.scene.monoFont
                            font.pixelSize: Math.round(13 * card.u)
                            color: card.ink
                        }
                    }
                }
                // See also: the app's actions (⇧⇥ picks one on the front card).
                Row {
                    visible: seeAlso.count > 0
                    height: card.lineH
                    spacing: 10
                    StyledText {
                        width: Math.round(84 * card.u)
                        height: card.lineH
                        verticalAlignment: Text.AlignVCenter
                        text: "see also"
                        font.family: card.scene.monoFont
                        font.pixelSize: Math.round(12 * card.u)
                        font.capitalization: Font.SmallCaps
                        color: ColorUtils.transparentize(card.ink, 0.55)
                    }
                    Repeater {
                        id: seeAlso
                        model: card.app && card.d < 1.5 ? card.scene.launcher.appActions(card.app).slice(0, card.scene.launcher.viewActions) : []
                        StyledText {
                            id: action
                            required property var modelData
                            required property int index
                            readonly property bool chosen: card.front && card.scene.actionIndex === index
                            height: card.lineH
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.name + (index < seeAlso.count - 1 ? "  ·" : "")
                            textFormat: Text.PlainText
                            font.family: card.scene.monoFont
                            font.pixelSize: Math.round(13 * card.u)
                            font.underline: chosen || actionMouse.containsMouse
                            font.weight: chosen ? Font.Bold : Font.Normal
                            color: chosen ? card.scene.accent2 : card.ink
                            MouseArea {
                                id: actionMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: action.modelData.run()
                            }
                        }
                    }
                }
            }

            // The hole for the drawer's rod.
            Rectangle {
                x: (card.width - width) / 2
                y: card.height - Math.round(26 * card.u)
                width: Math.round(14 * card.u)
                height: width
                radius: width / 2
                color: Qt.darker(card.stock, 1.9)
            }

            // How often it's been launched, stamped.
            Rectangle {
                visible: !!card.app
                x: card.width - width - Math.round(18 * card.u)
                y: card.height - height - Math.round(16 * card.u)
                width: stampText.implicitWidth + 16
                height: stampText.implicitHeight + 8
                rotation: -4
                color: "transparent"
                radius: 3
                border.width: 1.5
                border.color: ColorUtils.transparentize(card.scene.accent2, card.times > 0 ? 0.75 : 0.35)
                StyledText {
                    id: stampText
                    anchors.centerIn: parent
                    text: card.times > 0 ? "launched " + card.times + "×" : "never launched"
                    font.pixelSize: Math.round(11 * card.u)
                    font.weight: Font.Bold
                    font.letterSpacing: 1.5
                    font.capitalization: Font.AllUppercase
                    color: ColorUtils.transparentize(card.scene.accent2, card.times > 0 ? 0.85 : 0.45)
                }
            }
        }
    }
}

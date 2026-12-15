pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.lock.dh
import qs.services
import "../../lockscreens/newspaper"

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/BroadsheetLayer.qml), GPL-3.0.
// Broadsheet desktop theme: the wallpaper printed in the morning paper, in
// four-colour halftone on newsprint with the fold across the middle
// (desktop_press shader), and bottom right a clipping with the paper's name
// and your byline (the game level as your job in the newsroom, XP as
// circulation). Static once drawn: the press runs as it switches on, dots
// growing out of blank paper.
// AnoShell: the wallpaper is the layer contract's `wallpaper` (this screen's path), loaded
// once, cropped to the screen's shape, at half its size; with none (a solid colour) or a video, plain newsprint. The
// byline is the contract's player (left out without anod); the bars' room from the
// compositor's reserved area. Press, Newsprint and NewsprintInk are the Extra! Extra! lock
// screen's (lockscreens/newspaper), its fonts too.
Item {
    id: root

    property real boot: 1
    property date now: new Date()
    property real pxScale: 1
    property string wallpaper: ""
    property var player: null

    readonly property string user: root.player?.name || Quickshell.env("USER") || "desktop"
    // A still to print: a video has none here (anod makes stills for the wallpaper, not for us).
    readonly property bool _still: root.wallpaper !== "" && !/\.(mp4|mkv|webm|mov|avi|m4v|ogv)$/i.test(root.wallpaper)
    readonly property bool printed: root._still && root._has
    // A print is ready; it stays while the next wallpaper loads (no blank paper in between).
    property bool _has: false
    on_StillChanged: if (!root._still) { root._has = false; root._printedFrom = "" }
    // What the plate holds (path @ size), and what the Image is loading: once the plate has its
    // copy the Image lets go of its picture and texture, and loads again only for a new key.
    readonly property string _key: root._still && root.width > 0 ? root.wallpaper + "@" + root.width + "x" + root.height : ""
    property string _printedFrom: ""
    property string _loading: ""
    readonly property size _half: Qt.size(Math.ceil(root.width / 2), Math.ceil(root.height / 2))

    // The room the bars take on each edge: [left, top, right, bottom].
    readonly property var _r: CompositorService.reservedOf(root.QsWindow.window?.screen?.name ?? "") ?? [0, 0, 0, 0]

    // What it shows (rig tests).
    function report() { return { printed: root.printed, imageLoaded: wall.status !== Image.Null, paper: masthead.text, byline: byline.text } }

    // The wallpaper as a screen shows it (cropped to the screen's shape, not stretched), at half
    // the screen's size: a halftone cell is 5 px or more, so the press can't tell. Never drawn
    // itself; `plate` keeps a still copy that the press reads, taken once each time it loads.
    Item {
        id: frame
        width: root.width
        height: root.height
        clip: true
        Image {
            id: wall
            anchors.fill: parent
            // FileUtils, not the Wallpapers service (which would load its folder model for this).
            source: root._key !== "" && root._printedFrom !== root._key ? FileUtils.fileUrl(root.wallpaper) : ""
            asynchronous: true
            // Not in the shared pixmap cache: the print holds the copy that matters.
            cache: false
            fillMode: Image.PreserveAspectCrop
            sourceSize: root._half
            onStatusChanged: {
                if (status === Image.Ready) {
                    root._loading = root._key
                    plate.scheduleUpdate()
                } else if (status === Image.Error) {
                    root._has = false
                }
            }
        }
    }
    // Shown (1 px, off screen) so it takes its copy before the press samples it.
    ShaderEffectSource {
        id: plate
        x: -1
        y: -1
        width: 1
        height: 1
        sourceItem: frame
        hideSource: true
        live: false
        textureSize: root._half
        onScheduledUpdateCompleted: {
            root._has = true
            root._printedFrom = root._loading
        }
    }
    // Blank paper for the press when there's nothing to print (white: no ink). Off screen.
    Rectangle {
        id: blank
        x: -1
        y: -1
        width: 1
        height: 1
        color: "white"
        layer.enabled: true
    }

    ShaderEffect {
        anchors.fill: parent
        opacity: LockTheme.seg(root.boot, 0, 0.35)

        property variant source: root.printed ? plate : blank
        property real itemWidth: width
        property real itemHeight: height
        property real press: root.printed ? LockTheme.seg(root.boot, 0.1, 1) : 0
        property real cell: Math.max(5, 3 / root.pxScale)
        property real fold: 1
        property color paperColor: Press.paper

        fragmentShader: LockTheme.shader("desktop_press")
    }

    // The byline, cut out of the paper and taped up, bottom right.
    Item {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 42 + (root._r[2] ?? 0)
        anchors.bottomMargin: 38 + (root._r[3] ?? 0)
        width: col.implicitWidth + 32
        height: col.implicitHeight + 24
        opacity: LockTheme.seg(root.boot, 0.55, 1)

        Newsprint {
            id: cutting
            anchors.fill: parent
            seed: 7.7
            age: 0.5
            tape: 1
            lift: 0.4
            liftCorner: 2
        }

        Column {
            id: col
            anchors.centerIn: parent
            spacing: 3

            Text {
                id: masthead
                anchors.horizontalCenter: parent.horizontalCenter
                text: Press.paperName(root.user)
                font.family: Press.masthead
                font.pixelSize: 22
                font.weight: Font.Black
                color: Press.ink
            }

            Rectangle {
                width: parent.width
                height: 2
                color: Press.ink
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Press.ink
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 2
                text: Press.volume(root.now) + "  ·  " + Press.number(root.now) + "  ·  " + Press.edition(root.now)
                font.family: Press.body
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.6
                color: Press.ink
            }

            Text {
                id: byline
                anchors.horizontalCenter: parent.horizontalCenter
                text: "By " + root.user + (root.player ? ", " + Press.career(root.player.level ?? 0) + "  —  circulation " + Press.count(root.player.xp ?? 0) : "")
                font.family: Press.body
                font.pixelSize: 12
                font.italic: true
                color: Press.inkSoft
            }
        }

        NewsprintInk {
            anchors.fill: parent
            sheet: cutting
        }
    }
}

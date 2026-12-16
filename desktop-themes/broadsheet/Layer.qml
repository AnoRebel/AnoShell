pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.lock.dh
import qs.services
import "../../lockscreens/newspaper"

// Ported from dhrruvsharma's quickshell config (modules/desktoptheme/BroadsheetLayer.qml), GPL-3.0.
// Broadsheet desktop theme: the wallpaper printed in the morning paper, in
// four-colour halftone on newsprint with the fold across the middle, and
// bottom right a clipping with the paper's name and your byline (the game
// level as your job in the newsroom, XP as circulation). Static once drawn.
// AnoShell: the print is made once per wallpaper and screen size by anod (theme.print, its port of
// the desktop_press shader, cached) and shown as a plain image, so neither the wallpaper's texture
// nor a full-screen shader stays resident. With no wallpaper (a solid colour), a video, or without
// anod: plain newsprint (the shader on blank paper). The wallpaper is the layer contract's
// `wallpaper` (this screen's path); the byline is the contract's player (left out without anod);
// the bars' room from the compositor's reserved area. Press, Newsprint and NewsprintInk are the
// Extra! Extra! lock screen's (lockscreens/newspaper), its fonts too.
Item {
    id: root

    property real boot: 1
    property date now: new Date()
    property real pxScale: 1
    property string wallpaper: ""
    property var player: null

    readonly property string user: root.player?.name || Quickshell.env("USER") || "desktop"
    // A still to print: a video has none here.
    readonly property bool _still: root.wallpaper !== "" && !/\.(mp4|mkv|webm|mov|avi|m4v|ogv)$/i.test(root.wallpaper)
    readonly property bool printed: root._still && root._has
    // A print is showing; it stays while the next one renders and loads (no blank paper in between).
    property bool _has: false
    readonly property real _dpr: Screen.devicePixelRatio || 1
    // What to ask anod for: path @ logical size @ scale.
    readonly property string _key: root._still && root.width > 0 && Anod.available
        ? root.wallpaper + "@" + root.width + "x" + root.height + "@" + root._dpr : ""
    property string _print: ""
    // anod couldn't print this one (or the file didn't load): plain newsprint instead.
    property bool _failed: false
    on_KeyChanged: root._ask()
    Component.onCompleted: root._ask()

    function _ask() {
        const key = root._key
        // Nothing to print, or no anod to print it: plain paper (not the last wallpaper's print).
        if (key === "") { root._has = false; root._print = ""; return }
        root._failed = false
        Anod.call("theme.print", { theme: "broadsheet", wallpaper: root.wallpaper, width: Math.ceil(root.width),
                                   height: Math.ceil(root.height), scale: root._dpr }, (res, err) => {
            if (!root || key !== root._key) return // the layer went, or a newer wallpaper or size asked meanwhile
            if (err || typeof res !== "string") {
                console.warn("Broadsheet: no print of " + root.wallpaper + ": " + (err?.message ?? res))
                root._has = false
                root._print = ""
                root._failed = true
                return
            }
            root._print = res
        })
    }

    // The room the bars take on each edge: [left, top, right, bottom].
    readonly property var _r: CompositorService.reservedOf(root.QsWindow.window?.screen?.name ?? "") ?? [0, 0, 0, 0]

    // What it shows (rig tests).
    function report() { return { printed: root.printed, print: root._print, shaderLoaded: paper.active, paper: masthead.text, byline: byline.text } }

    // The paper's tone while a print is on its way (and under it as it fades in).
    Rectangle {
        anchors.fill: parent
        visible: !paper.active
        color: Press.paper
        opacity: LockTheme.seg(root.boot, 0, 0.35)
    }
    // Plain newsprint when no print is coming: the press shader on blank paper (press 0, no
    // wallpaper texture). Not loaded at all while anod prints.
    Loader {
        id: paper
        anchors.fill: parent
        active: root._key === "" || root._failed
        opacity: LockTheme.seg(root.boot, 0, 0.35)
        sourceComponent: Item {
            // Blank paper for the press (white: no ink). Off screen.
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
                property variant source: blank
                property real itemWidth: width
                property real itemHeight: height
                property real press: 0
                property real cell: Math.max(5, 3 / root.pxScale)
                property real fold: 1
                property color paperColor: Press.paper
                fragmentShader: LockTheme.shader("desktop_press")
            }
        }
    }

    // anod's print. Kept while the next loads (retainWhileLoading); not in the shared pixmap cache.
    Image {
        id: printImage
        anchors.fill: parent
        source: root._print !== "" ? FileUtils.fileUrl(root._print) : ""
        asynchronous: true
        cache: false
        retainWhileLoading: true
        smooth: false
        sourceSize: Qt.size(Math.round(root.width * root._dpr), Math.round(root.height * root._dpr))
        visible: root.printed
        opacity: LockTheme.seg(root.boot, 0.1, 1)
        onStatusChanged: {
            if (status === Image.Ready) root._has = root._still
            else if (status === Image.Error) { root._has = false; root._failed = true }
        }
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

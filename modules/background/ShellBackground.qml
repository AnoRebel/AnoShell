pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtMultimedia
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.services

/**
 * Shell-drawn wallpaper (background.engine: shell; experimental until it
 * matches awww — design D8). One background-layer window per screen showing
 * the wallpaper anod applied (it skips awww in this mode), with shader
 * transitions (fade / wipe / grow), stills, GIFs and video.
 *
 * Video: one MediaPlayer feeds one output (spike 8.6), so only the focused
 * screen decodes (background.video.allScreens: false); the others show a still
 * of it. Decoding — and GIF animation — pause while the screen is covered by a
 * maximised or fullscreen window.
 *
 * The active desktop theme's layer (DesktopThemes.layerUrl) is drawn here
 * too, on every screen: a clear, click-through window on the Bottom layer, so
 * it is above any Background-layer wallpaper (awww, swaybg, this one) and
 * under windows whatever was mapped first. The shell's other Bottom-layer
 * surfaces (pieces, the pet, desktop pins) re-map after it each time it maps
 * (DesktopThemes.restack), staying above it. A layer takes boot (0..1,
 * its switch-on, then still), now (the minute), pxScale, still, accent,
 * accent2, player (from a one-shot game.profile: { name, level, rank,
 * xp }, null without anod) and wallpaper (this screen's wallpaper path, ""
 * for none), and must sit idle once drawn.
 * The contract and the boot (1.1 s, OutCubic) follow dhrruvsharma's
 * modules/desktoptheme/ThemeLayer.qml (GPL-3.0).
 */
Scope {
    id: root

    readonly property bool shellEngine: (Config.options?.background?.engine ?? "awww") === "shell"
    readonly property var bg: Config.options?.background ?? ({})
    readonly property string resize: bg.resize ?? "fit"
    readonly property bool allScreens: bg.video?.allScreens ?? false
    readonly property string transitionType: (bg.transition?.enable ?? true) ? (bg.transition?.type ?? "fade") : "none"
    readonly property int transitionMs: bg.transition?.duration ?? 800

    // Per-screen images from anod's announcements ("*" = every screen).
    property var images: ({ "*": bg.wallpaperPath ?? "" })
    Connections {
        target: Anod
        function onEvent(name, data) {
            if (name !== "wallpaper_changed" || !data?.wallpaper) return
            const m = Object.assign({}, root.images)
            const outs = data.outputs ?? []
            if (outs.length === 0) { for (const k in m) delete m[k]; m["*"] = data.wallpaper }
            else for (const o of outs) m[o] = data.wallpaper
            root.images = m
            root._seeded = true
        }
        // At login: each screen's last image from anod's record, not
        // wallpaperPath (the last one set, on any screen) on all of them.
        function onAvailableChanged() { root._seed() }
    }
    property bool _seeded: false
    function _seed() {
        if (Anod.available && !root._seeded) Anod.call("wallpaper.status", null, (res, err) => {
            const outs = res?.state?.outputs
            if (err || root._seeded || !outs || Object.keys(outs).length === 0) return
            root.images = Object.assign({}, outs)
            root._seeded = true
        })
    }
    Component.onCompleted: root._seed()
    // Set without anod. With anod its per-screen announcements decide (a
    // pick for one screen must not switch the others).
    Connections {
        target: Config.options?.background ?? null
        function onWallpaperPathChanged() {
            if (!Anod.available && !Object.values(root.images).includes(root.bg.wallpaperPath))
                root.images = Object.assign({}, root.images, { "*": root.bg.wallpaperPath })
        }
    }
    function imageFor(name) { return root.images[name] ?? root.images["*"] ?? "" }

    function isVideo(p) { return /\.(mp4|mkv|webm|mov|avi|m4v|ogv)$/i.test(p) }
    function isAnimated(p) { return /\.gif$/i.test(p) }
    // settings.softenWallpaper: 0 → 1 while the Settings overlay is open.
    property real soften: GlobalStates.settingsOpen && (Config.options?.settings?.softenWallpaper ?? true) ? 1 : 0
    Behavior on soften { NumberAnimation { duration: AnimationConfig.scaledDuration(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.standard } }

    readonly property int fillMode: ({ crop: Image.PreserveAspectCrop, fit: Image.PreserveAspectFit, stretch: Image.Stretch, no: Image.Pad })[root.resize] ?? Image.PreserveAspectFit

    Variants {
        model: root.shellEngine ? Quickshell.screens : []
        PanelWindow {
            id: win
            // Settings softens only the wallpaper of the screen it opened on.
            readonly property bool _softens: GlobalStates.settingsScreenName === "" || win.screen?.name === GlobalStates.settingsScreenName
            required property var modelData
            screen: modelData
            color: "black"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "quickshell:background"
            anchors { top: true; bottom: true; left: true; right: true }
            // Click-through: the infinite desktop's drag surface (also on this
            // layer) must get the desktop's clicks whichever was mapped last.
            mask: Region {}

            readonly property string path: root.imageFor(modelData.name)
            readonly property bool covered: CompositorService.isCovered(modelData.name)
            readonly property bool decodes: root.allScreens || CompositorService.focusedMonitorName === "" || CompositorService.focusedMonitorName === modelData.name

            // Two slots, A and B. The front one is shown; a new path loads
            // into the back one, which the transition masks in, and then the
            // two swap roles (nothing reloads, so no black frame or video
            // restart).
            property bool aFront: true
            property string aPath: ""
            property string bPath: ""
            readonly property string frontPath: aFront ? aPath : bPath
            readonly property string backPath: aFront ? bPath : aPath
            readonly property Item back: aFront ? slotB : slotA
            property real progress: 1
            onPathChanged: {
                if (!path || path === frontPath) return
                // Mid-transition: land the one in flight first, so the slot
                // being shown isn't reloaded under the shader (flash/black).
                if (trans.running) { trans.stop(); win.finish() }
                if (path === frontPath) return
                if (aFront) bPath = path; else aPath = path
            }
            // The back slot becomes the front; the old front unloads. A second
            // call (finished after stop) finds no back path and does nothing.
            function finish() {
                if (!win.backPath) return
                win.aFront = !win.aFront
                if (win.aFront) win.bPath = ""; else win.aPath = ""
                win.progress = 1
            }
            Component.onCompleted: aPath = path
            function backReady() { if (win.backPath && win.back.ready) trans.restart() }

            NumberAnimation {
                id: trans
                target: win; property: "progress"; from: 0; to: 1
                duration: root.transitionType === "none" ? 1 : root.transitionMs
                // Paint eases each blob itself: a linear clock spreads them over
                // the whole duration (the standard curve is 80% done at a third).
                easing.type: root.transitionType === "paint" ? Easing.Linear : Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.standard
                onFinished: win.finish()
            }

            Item {
                id: wall
                anchors.fill: parent
                Media {
                    id: slotA
                    anchors.fill: parent
                    path: win.aPath
                    playing: !win.covered && win.decodes
                    onReadyChanged: if (!win.aFront) win.backReady()
                }
                Media {
                    id: slotB
                    anchors.fill: parent
                    path: win.bPath
                    playing: !win.covered && win.decodes
                    onReadyChanged: if (win.aFront) win.backReady()
                }
                // The back slot is drawn only through the transition shader.
                ShaderEffectSource {
                    id: nextTex
                    sourceItem: win.back
                    hideSource: true
                    live: true
                    visible: false
                }
                ShaderEffect {
                    anchors.fill: parent
                    visible: win.backPath !== "" && win.back.ready
                    fragmentShader: Qt.resolvedUrl(Quickshell.shellPath("shaders/qsb/bg_transition.frag.qsb"))
                    property var source: nextTex
                    property real progress: win.progress
                    property real mode: ({ wipe: 1, right: 1, left: 1, top: 1, bottom: 1, slideRight: 1, grow: 2, center: 2, outer: 2, zoom: 2, paint: 3 })[root.transitionType] ?? 0
                    property real aspect: width / Math.max(1, height)
                }
            }

            // Soften under Settings: the wallpaper blurred at quarter size and
            // scaled back up, plus a light dim. Exists only while soften > 0.
            Loader {
                active: root.soften > 0 && !GameMode.stopBlur && win._softens
                sourceComponent: Item {
                    width: win.width / 4; height: win.height / 4
                    transformOrigin: Item.TopLeft
                    scale: 4
                    opacity: root.soften
                    ShaderEffectSource {
                        id: smallWall
                        anchors.fill: parent
                        sourceItem: wall
                        textureSize: Qt.size(width, height)
                        live: true
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: smallWall
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blur: 1
                        blurMax: 16
                    }
                }
            }
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: win._softens ? 0.18 * root.soften : 0
                visible: opacity > 0
            }
        }
    }

    // The theme layer's windows, one per screen while there is a layer.
    Variants {
        id: layerWindows
        model: DesktopThemes.layerUrl !== "" ? Quickshell.screens : []
        PanelWindow {
            id: lwin
            required property var modelData
            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "quickshell:desktopTheme"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }
            // Click-through but for the theme clock it hosts (Keep this clock).
            mask: Region { item: lwin.clockHere ? layerClock.clock : noInput }
            Item { id: noInput }
            ThemeLayer { id: host; anchors.fill: parent; wallpaper: root.imageFor(lwin.modelData.name) }
            // The theme clock with pieces off, here rather than in a window of its own, where the
            // compositor reports the bars' room (its free area); else the clock windows below.
            readonly property var reserved: CompositorService.reservedOf(lwin.modelData.name)
            readonly property bool clockHere: root.autoClockOn && lwin.reserved !== null
            AutoClockArea {
                id: layerClock
                visible: lwin.clockHere
                x: lwin.reserved?.[0] ?? 0
                y: lwin.reserved?.[1] ?? 0
                width: parent.width - x - (lwin.reserved?.[2] ?? 0)
                height: parent.height - y - (lwin.reserved?.[3] ?? 0)
                screenName: lwin.modelData.name
            }
            function layerStatus() {
                return { screen: lwin.modelData.name, loaded: !!host.themeItem, source: String(host.themeItem ? DesktopThemes.layerUrl : ""),
                         boot: host.boot, frames: host.frames, busy: host.busy(), player: host.player, wallpaper: host.wallpaper,
                         accent: String(host.themeItem?.accent ?? ""),
                         // What the layer says it shows, if it says (its report()).
                         info: typeof host.themeItem?.report === "function" ? host.themeItem.report() : null }
            }
        }
    }

    // The theme clock while pieces are off (Pieces.autoClock; with pieces on the pieces
    // layer shows it).
    readonly property bool autoClockOn: DesktopThemes.clock !== null && !(Config.options?.pieces?.enable ?? false) && !GameMode.hidePieces
    // A window of its own (the free area the bars leave, input only on the clock) on screens
    // whose theme layer can't host it: no layer, or a compositor that doesn't report the bars' room.
    Variants {
        id: clockWins
        model: root.autoClockOn ? Quickshell.screens.filter(s => DesktopThemes.layerUrl === "" || CompositorService.reservedOf(s.name) === null) : []
        PanelWindow {
            id: cwin
            required property var modelData
            screen: modelData
            visible: !DesktopThemes.restack
            color: "transparent"
            exclusionMode: ExclusionMode.Normal
            exclusiveZone: 0
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "quickshell:themeClock"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }
            mask: Region { item: area.clock }
            AutoClockArea { id: area; anchors.fill: parent; screenName: cwin.modelData.name }
        }
    }

    // The theme clock on the pieces' grid of a free area (this item): at its spot (Pieces.autoClock).
    component AutoClockArea: Item {
        id: area
        property string screenName
        readonly property Item clock: autoClock
        readonly property int cell: Math.max(32, Config.options?.pieces?.cell ?? 96)
        readonly property int step: area.cell + Math.max(0, Config.options?.pieces?.gap ?? 12)
        readonly property var grid: Pieces.gridSize(area.width, area.height)
        onGridChanged: if (area.visible) Pieces.setGrid(area.screenName, area.grid.cols, area.grid.rows)
        onVisibleChanged: if (area.visible) Pieces.setGrid(area.screenName, area.grid.cols, area.grid.rows)
        Component.onCompleted: if (area.visible) Pieces.setGrid(area.screenName, area.grid.cols, area.grid.rows)
        readonly property var spot: Pieces.autoClock(area.screenName, area.grid.cols, area.grid.rows) ?? ({ x: 0, y: 0, w: 1, h: 1 })
        readonly property real originX: Math.round((area.width - (area.grid.cols * area.step - (area.step - area.cell))) / 2)
        readonly property real originY: Math.round((area.height - Pieces.pagerHeight - (area.grid.rows * area.step - (area.step - area.cell))) / 2)

        ThemeAutoClock {
            id: autoClock
            visible: area.visible
            x: area.originX + area.spot.x * area.step
            y: area.originY + area.spot.y * area.step
            width: area.spot.w * area.step - (area.step - area.cell)
            height: area.spot.h * area.step - (area.step - area.cell)
            screenName: area.screenName
            cols: area.grid.cols
            rows: area.grid.rows
            live: area.visible && !GlobalStates.screenLocked && !CompositorService.isCovered(area.screenName)
        }
    }

    // One screen's theme layer: loads the theme's Layer.qml, plays its boot
    // once, then leaves it still (only the minute it may show changes).
    component ThemeLayer: Item {
        id: host
        property real boot: 0
        // This screen's wallpaper path ("" for none: a solid colour), read-only for the layer.
        property string wallpaper: ""
        readonly property Item themeItem: layerLoader.item
        readonly property var player: {
            const p = Game.profile
            return p ? { name: p.user?.name ?? "", level: p.state?.level ?? 0, rank: p.state?.rank ?? "", xp: p.state?.xp ?? 0 } : null
        }
        SystemClock { id: minute; precision: SystemClock.Minutes }
        NumberAnimation {
            id: bootAnim
            target: host; property: "boot"; from: 0; to: 1
            duration: AnimationConfig.scaledDuration(1100)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
        Loader {
            id: layerLoader
            anchors.fill: parent
            source: DesktopThemes.layerUrl
            onLoaded: {
                const bind = { boot: () => host.boot, now: () => minute.date, pxScale: () => 1, still: () => false,
                               accent: () => DesktopThemes.accent, accent2: () => DesktopThemes.accent2, player: () => host.player,
                               wallpaper: () => host.wallpaper }
                for (const k in bind) if (item.hasOwnProperty(k)) item[k] = Qt.binding(bind[k])
                bootAnim.restart()
            }
        }
        // The game profile, one-shot (fetched when the first layer appears, again when anod
        // connects and after game events); never the live lease.
        Component.onCompleted: Game.wantProfile(true)
        Component.onDestruction: Game.wantProfile(false)
        // Frames this window drew (desktopLayer status: an idle layer draws none). Its first
        // frame is on screen: the other Bottom-layer surfaces re-map above it.
        property int frames: 0
        Connections {
            target: host.Window.window
            function onFrameSwapped() { if (++host.frames === 1) DesktopThemes.restackBottom() }
        }
        // What's still running under the layer (animations, timers), by type.
        function busy() {
            const out = bootAnim.running ? ["boot"] : []
            const walk = o => {
                // An object's children list; not a FileView's data(), a function.
                const kids = o?.data
                if (!kids || typeof kids !== "object") return
                for (const c of kids) {
                    if (c.running === true) out.push(String(c).split("(")[0])
                    walk(c)
                }
            }
            walk(host.themeItem)
            return out
        }
    }

    IpcHandler {
        target: "desktopLayer"
        // Per screen: { screen, loaded, boot, frames, busy[], player } (rig tests).
        function status(): string { return JSON.stringify(layerWindows.instances.map(w => w.layerStatus())) }
    }

    // One wallpaper: a still, a GIF or a video (a still of it when this screen
    // doesn't decode).
    component Media: Item {
        id: media
        property string path: ""
        property bool playing: true
        readonly property bool video: root.isVideo(path)
        // Ready to be shown — or settled without a picture (a missing file, or
        // no still for a video), so a transition never waits forever.
        readonly property bool ready: videoLoader.active ? (videoLoader.item?.ready ?? false) : (imageLoader.item?.settled ?? false)

        Loader {
            id: imageLoader
            anchors.fill: parent
            active: media.path !== "" && (!media.video || !media.playing)
            sourceComponent: root.isAnimated(media.path) ? gif : still
        }
        Component {
            id: still
            Image {
                // A video's still comes from anod (palette.get → still).
                property string _still: ""
                property bool _noStill: false
                readonly property bool settled: status === Image.Ready || status === Image.Error || _noStill
                source: media.video ? Wallpapers.fileUrl(_still) : Wallpapers.fileUrl(media.path)
                fillMode: root.fillMode
                asynchronous: true
                cache: false
                sourceSize: Qt.size(media.width, media.height)
                // Refetched when the slot's video changes (the item is reused).
                readonly property string _for: media.video ? media.path : ""
                on_ForChanged: _fetch()
                Component.onCompleted: _fetch()
                function _fetch() {
                    _still = ""; _noStill = false
                    if (!_for) return
                    const want = _for
                    Anod.call("palette.get", { path: want }, (res) => {
                        if (want !== _for) return
                        if (res?.still) _still = res.still; else _noStill = true
                    })
                }
            }
        }
        Component {
            id: gif
            AnimatedImage {
                readonly property bool settled: status === Image.Ready || status === Image.Error
                source: Wallpapers.fileUrl(media.path)
                fillMode: root.fillMode
                playing: media.playing
                asynchronous: true
                cache: false
            }
        }
        Loader {
            id: videoLoader
            anchors.fill: parent
            active: media.path !== "" && media.video && media.playing
            sourceComponent: Item {
                property bool ready: player.mediaStatus === MediaPlayer.BufferedMedia || player.mediaStatus === MediaPlayer.LoadedMedia
                MediaPlayer {
                    id: player
                    source: Wallpapers.fileUrl(media.path)
                    loops: MediaPlayer.Infinite
                    videoOutput: vout
                    Component.onCompleted: play()
                }
                VideoOutput {
                    id: vout
                    anchors.fill: parent
                    fillMode: root.fillMode === Image.PreserveAspectCrop ? VideoOutput.PreserveAspectCrop : root.fillMode === Image.Stretch ? VideoOutput.Stretch : VideoOutput.PreserveAspectFit
                }
            }
        }
    }
}

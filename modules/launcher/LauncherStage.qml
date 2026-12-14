pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

// Ported from dhrruvsharma's quickshell config (modules/launcher/LauncherStage.qml
// and LauncherWindow.qml), GPL-3.0.
//
// What the wheel, trie and catalogue styles stand on: a full-screen overlay
// over the darkened desktop with an unseen search field (each view shows
// what's typed its own way), the style switch at the top right, the keys at
// the bottom left, the app actions menu, and a Loader for the open style's
// view. It opens while the launcher is (GlobalStates.searchOpen) and the
// style isn't the list; the window exists only then and while it plays out
// (a LazyLoader), so a closed launcher costs nothing.
//
// A view gets `launcher` (the Launcher core) and `stage` (this: close(),
// openActions(app, x, y)); it may give `hints`, `key(event)` → true when it
// took the key (after Esc and Ctrl+Tab, which are the stage's), and
// comeIn()/goOut(), played as the stage opens and closes.
Scope {
    id: root

    required property string styleId

    // A view per style; a style without one shows the stage empty (and says so once).
    readonly property var views: ({ wheel: "LauncherWheel.qml", trie: "LauncherTrie.qml", catalogue: "LauncherCatalogue.qml" })

    readonly property bool wanted: GlobalStates.searchOpen && root.styleId !== "list"
    // The bar and the pill step aside while the stage is up (GlobalStates.shellVeiled).
    Binding { target: GlobalStates; property: "launcherStageOpen"; value: root.wanted }
    // The window exists: open, or playing out.
    property bool live: false
    // The style the view is for; kept while closing, so the view plays out as it was.
    property string viewStyle: ""
    function _sync(): void {
        // Not root.wanted: from onStyleIdChanged that binding may not have caught up yet.
        if (GlobalStates.searchOpen && root.styleId !== "list") {
            const back = dropTimer.running   // reopened while playing out
            dropTimer.stop()
            releaseTimer.stop()
            root.released = false
            root.viewStyle = root.styleId
            if (!root.live) root.live = true
            else if (back) root.window?.comeIn()
        } else if (root.live) {
            root.window?.goOut()
            dropTimer.restart()
            releaseTimer.restart()
        }
    }
    onWantedChanged: _sync()
    onStyleIdChanged: _sync()
    // Dropped once the view has played out (one timer, so no animation can leave it behind).
    Timer { id: dropTimer; interval: AnimationConfig.scaledDuration(300) + 60; onTriggered: if (!root.wanted) root.live = false }

    // The keyboard, handed between this window and the list's (Search.qml) without a gap:
    // the stage has it from its first frame until it has played out (`released`, 60 ms
    // before the window goes); the list keeps it while the stage doesn't hold it. Where the
    // two overlap the compositor gives it to the newer one; keys in between land in the
    // outgoing window, whose field still writes the query.
    property bool released: false
    onLiveChanged: if (live) released = false
    Timer { id: releaseTimer; interval: AnimationConfig.scaledDuration(300); onTriggered: if (!root.wanted) root.released = true }
    // From a real frame only: the 250 ms startAnyway fallback starts the scene, not the keyboard
    // handover (the list keeps the keys until the stage is really on screen).
    readonly property bool holdsKeys: root.live && !!root.window && root.window.framed && !root.released

    readonly property var window: loader.item
    // For `search status`: whether the window exists, which view is loaded,
    // the kinds on the wheel's rim, the item at its pointer and the face drawn, and the
    // trie's state (path walked, group branch, branch kinds, ruled out, chosen row), and the
    // catalogue's (the open drawer, the drawers, the front card's title).
    function status(): var {
        const v = root.window?.view ?? null
        return { window: !!root.window && root.window.visible, view: v ? root.viewStyle : "", rim: v?.rimKinds ?? [], pointer: v?.pointerInfo ?? null, face: v?.faceShown ?? null, trie: v?.trieInfo ?? null, catalogue: v?.catalogueInfo ?? null }
    }

    // The actions menu (right-click on an app; `search actions` for tests).
    function openActions(app, x: real, y: real): void { root.window?.openActions(app, x, y) }
    function menuEntries(): var { return root.window?.menuEntries() ?? [] }
    function menuBox(): var { return root.window?.menuBox() ?? null }

    property var _told: ({})

    LazyLoader {
        id: loader
        active: root.live

        PanelWindow {
            id: win
            readonly property var view: viewLoader.item
            // 0 → 1 as the stage comes in (and back as it goes).
            property real shown: 0
            // Text over the darkened desktop: light whatever the scheme.
            readonly property color light: Appearance.m3colors.darkmode ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3inverseOnSurface

            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            // Kept while the launcher is open, also while handing over to the list (Ctrl+Tab)
            // and playing out (see holdsKeys), so nothing typed meanwhile falls through to
            // the window underneath.
            WlrLayershell.keyboardFocus: GlobalStates.searchOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }

            function comeIn(): void { goOutAnim.stop(); comeInAnim.restart(); win.view?.comeIn?.() }
            function goOut(): void { comeInAnim.stop(); goOutAnim.restart(); menu.close(); win.view?.goOut?.() }
            function close(): void { GlobalStates.searchOpen = false }
            function openActions(app, x: real, y: real): void { menu.app = app; menu.open(x, y) }
            function menuEntries(): var { return menu.visible ? menu.entries.map(e => e.name) : [] }
            function menuBox(): var { return menu.box() }

            // The scene comes in from the window's first frame: started at once, a
            // slow first frame (a new full-screen surface) would swallow the
            // opening. 250 ms in case that frame never comes.
            property bool waiting: true
            // The window has shown a frame (holdsKeys).
            property bool framed: false
            function start(): void { if (!win.waiting) return; win.waiting = false; startAnyway.stop(); if (root.wanted) win.comeIn() }
            Connections { target: field.Window.window; enabled: !win.framed; function onFrameSwapped() { win.framed = true; win.start() } }
            Timer { id: startAnyway; interval: 250; running: true; onTriggered: win.start() }
            Component.onCompleted: field.forceActiveFocus()
            MotionNumber { id: comeInAnim; target: win; property: "shown"; to: 1; curve: "emphasizedDecel"; baseDuration: 300 }
            MotionNumber { id: goOutAnim; target: win; property: "shown"; to: 0; curve: "emphasizedAccel"; baseDuration: 260 }

            function key(event): void {
                if (event.key === Qt.Key_Tab && (event.modifiers & Qt.ControlModifier)) {
                    Launcher.cycleStyle()
                } else if (event.key === Qt.Key_Escape) {
                    // One press is one step: a held (or, on a stalled frame, client-repeated) Esc
                    // must not clear and then close.
                    if (event.isAutoRepeat) { event.accepted = true; return }
                    // Clears first only while this is the style shown: handing over to the list,
                    // Esc closes at once, as the list's own does.
                    if (menu.visible) menu.close()
                    else if (root.wanted && Launcher.query.length > 0) Launcher.query = ""
                    else win.close()
                } else if (menu.key(event)) {
                    // The actions menu took it (↑↓, Enter): nothing reaches the view under it.
                } else {
                    // Keys that act on the results search what's typed, at once.
                    if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Up, Qt.Key_Down, Qt.Key_PageUp, Qt.Key_PageDown, Qt.Key_Tab, Qt.Key_Backtab].includes(event.key))
                        Launcher.settle()
                    // Handing over to the list: letters still reach the query (the field), but
                    // the outgoing view acts on nothing.
                    if (!root.wanted || !win.view?.key?.(event)) return
                }
                event.accepted = true
            }

            // Darkened desktop.
            Rectangle {
                anchors.fill: parent
                color: Appearance.m3colors.m3scrim
                opacity: 0.62 * win.shown
            }

            // A click on nothing closes (a view over it handles its own).
            MouseArea { anchors.fill: parent; onClicked: win.close() }

            // The unseen field: focused in the first frame, kept in step with Launcher.query.
            TextInput {
                id: field
                width: 1
                height: 1
                opacity: 0
                focus: true
                text: Launcher.query
                onTextChanged: if (Launcher.query !== text) Launcher.query = text
                Keys.onPressed: event => win.key(event)
            }
            Connections {
                target: Launcher
                function onQueryChanged() { if (field.text !== Launcher.query) field.text = Launcher.query }
            }

            Loader {
                id: viewLoader
                anchors.fill: parent
                readonly property string file: root.views[root.viewStyle] ?? ""
                onFileChanged: load()
                Component.onCompleted: load()
                function load(): void {
                    if (file === "") {
                        source = ""
                        if (root.viewStyle !== "" && !root._told[root.viewStyle]) {
                            root._told[root.viewStyle] = true
                            console.log(`[launcher] no view for style "${root.viewStyle}" yet; the stage stays empty`)
                        }
                        return
                    }
                    setSource(Qt.resolvedUrl(file), { launcher: Launcher, stage: win })
                }
                // A view switched to while open comes in at once; the first waits for the window.
                onLoaded: if (!win.waiting) item.comeIn?.()
            }

            StyleSwitch {
                anchors.right: parent.right
                anchors.rightMargin: 36
                y: 28 - (1 - win.shown) * 16
                opacity: win.shown
                current: root.styleId
                accent: Appearance.colors.colPrimary
                light: win.light
                onPicked: id => Launcher.setStyle(id)
            }

            // The keys: at the left, or where the view says (the wheel's rim runs down the left edge).
            // Back at 40 when the view's place leaves too little room for them.
            StyledText {
                readonly property real want: win.view?.hintsX ?? 40
                x: parent.width - want - 40 >= implicitWidth ? want : 40
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 26
                width: parent.width - x - 40
                opacity: win.shown
                text: (win.view?.hints ?? "esc  close") + "    ctrl ⇥  style"
                elide: Text.ElideRight
                font.pixelSize: 12
                font.letterSpacing: 2
                font.capitalization: Font.AllUppercase
                color: ColorUtils.transparentize(win.light, 0.45)
            }

            AppActionsMenu { id: menu }
        }
    }
}

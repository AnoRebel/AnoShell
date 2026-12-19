import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Qt5Compat.GraphicalEffects
import QtQuick.Shapes
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."

/**
 * Session/Power screen: lock, logout, sleep, reboot and shutdown on a ring
 * around your avatar. Logout, reboot and shutdown need a second press: the
 * first arms the action and a ring counts down (4 s); Esc or the countdown
 * disarms. Keys: ←/→ or Tab move, Enter/Space press, Esc disarms, then closes.
 *
 * With a power menu package selected (session.powerMenu, services/PowerMenus.qml)
 * the package draws instead (PowerMenuHost), and the ring is its fallback. The
 * press there is the confirmation: logout/reboot/shutdown/hibernate play a
 * ceremony (riteMs) that Esc or a click turns back before it ends; lock and
 * sleep act after a short beat. This file owns the ceremony's timer, so a
 * package that throws or stops drawing can't run, hold or skip an action.
 *
 * ANOSHELL_POWER_DRYRUN=1 (tests): run() logs "[power] run <key>" and runs nothing.
 */
Scope {
    id: root

    // Tell anod (its logout/reboot/shutdown hook) first: PowerMenus.endSession, shared with the
    // lock screens' power buttons.
    readonly property bool dryRun: PowerMenus.dryRun
    Component.onCompleted: if (root.dryRun) console.log("[power] dry run: actions are logged, not run")
    function endSession(event, action) { PowerMenus.endSession(event, action) }

    // The actions, in ring order. confirm: needs a second press (session.confirm*).
    readonly property var actions: [
        { key: "lock", icon: "lock", label: "Lock", accent: Appearance.colors.colInfo, confirm: false },
        { key: "logout", icon: "logout", label: "Logout", accent: Appearance.colors.colWarning, confirm: Config.options?.session?.confirmLogout ?? true },
        { key: "sleep", icon: "dark_mode", label: "Sleep", accent: Appearance.colors.colTertiary, confirm: false },
        { key: "hibernate", icon: "downloading", label: "Hibernate", accent: Appearance.colors.colSecondary, confirm: true },
        { key: "reboot", icon: "restart_alt", label: "Reboot", accent: Appearance.colors.colSuccess, confirm: true },
        { key: "shutdown", icon: "power_settings_new", label: "Shutdown", accent: Appearance.colors.colError, confirm: Config.options?.session?.confirmShutdown ?? true }
    ]
    property int selected: 0
    property string armed: ""          // the action waiting for its second press
    property real armLeft: 0           // 1 → 0 over the countdown
    property real _armedAt: 0          // a confirm needs a deliberate second press
    // The confirm window is a timeout, not motion: it keeps its length with
    // animations off or slowed (scaled, it closed at once and nothing that
    // needs confirming could run).
    readonly property int armWindow: 4000
    NumberAnimation { id: armCountdown; target: root; property: "armLeft"; from: 1; to: 0; duration: root.armWindow; onFinished: root.armed = "" }
    onArmedChanged: if (armed === "") { armCountdown.stop(); root.armLeft = 0 }
    Connections {
        target: GlobalStates
        function onSessionOpenChanged() {
            root.armed = ""
            if (GlobalStates.sessionOpen) root.selected = 0
            root._packageOpen(GlobalStates.sessionOpen)
        }
    }

    function press(i) {
        const a = root.actions[i]
        if (!a) return
        root.selected = i
        if (a.confirm && root.armed !== a.key) { root.armed = a.key; root._armedAt = Date.now(); armCountdown.restart(); return }
        // A double-click or a bounced key isn't a second press.
        if (a.confirm && Date.now() - root._armedAt < 400) return
        root.armed = ""
        root.run(a.key)
    }
    function run(key) {
        GlobalStates.sessionOpen = false
        if (root.dryRun) { console.log(`[power] run ${key}`); return }
        switch (key) {
        case "lock": Quickshell.execDetached(["loginctl", "lock-session"]); break
        case "sleep": Quickshell.execDetached(["systemctl", "suspend"]); break
        case "hibernate": Quickshell.execDetached(["systemctl", "hibernate"]); break
        case "logout":
            // Compositor exit where supported, else end the login session.
            root.endSession("logging_out", () => {
                if (!CompositorService.exit())
                    Quickshell.execDetached(["loginctl", "terminate-session", Quickshell.env("XDG_SESSION_ID") || ""])
            })
            break
        case "reboot": root.endSession("rebooting", () => Quickshell.execDetached(["systemctl", "reboot"])); break
        case "shutdown": root.endSession("shutting_down", () => Quickshell.execDetached(["systemctl", "poweroff"])); break
        }
    }

    // ── Power menu packages (PowerMenuHost draws one per screen) ──
    // Picked as the menu opens: a package edited meanwhile isn't swapped in mid-ceremony, and a
    // fallback lasts until the menu closes.
    property var entry: null
    // Bound from the start so the registry has compile-checked the packages before the first open;
    // with the built-in ring selected, the registry isn't created at all.
    // Same resolution as PowerMenus.selected (keep them in step), without creating PowerMenus.
    readonly property var _selectedMenu: (DesktopThemes.override("session.powerMenu") ?? Config.options?.session?.powerMenu ?? "default") !== "default" ? PowerMenus.current : null
    on_SelectedMenuChanged: if (root._selectedMenu && root.canHibernate === "" && !hibernateQuery.running) {
        // Tests (dry run only): ANOSHELL_POWER_HIBERNATE=yes|no stands in for logind's answer, so a
        // package's five- and six-slot layouts can both be checked on any machine.
        const forced = root.dryRun ? Quickshell.env("ANOSHELL_POWER_HIBERNATE") : ""
        if (forced === "yes" || forced === "no") root.canHibernate = forced
        else hibernateQuery.running = true
    }
    property bool fallback: false
    readonly property bool usePackage: !!root.entry && !root.fallback
    // From an open until its windows are gone after the outro: the package stays loaded that long.
    property bool _live: false
    property bool packageReady: false
    // logind's CanHibernate, asked once: packages offer hibernate only on "yes".
    property string canHibernate: ""
    Process {
        id: hibernateQuery
        command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanHibernate"]
        stdout: StdioCollector { onStreamFinished: root.canHibernate = /"yes"/.test(text) ? "yes" : "no" }
    }
    readonly property var pkgActions: root.actions
        .filter(a => a.key !== "hibernate" || root.canHibernate === "yes")
        .map(a => ({ key: a.key, icon: a.icon, label: a.label, ceremony: a.key !== "lock" && a.key !== "sleep" }))
    property int current: 0
    property string chosen: ""         // the action whose ceremony (or beat) plays
    property real rite: 0
    property int riteMs: 1800          // what the package asked for, 1000–2500 (PowerMenuHost clamps)
    property real intro: 0
    property bool _returning: false    // a cancelled ceremony running back
    property real _lastPress: 0
    // A key or a press reached the menu since it opened (PowerMenuHost sets it): until then a
    // package's own choose() is ignored, so it can't start an action by itself.
    property bool _userInput: false
    // Turned back by Esc or a click until it ends; with confirmation off it just runs.
    readonly property bool cancellable: {
        const a = root.actions.find(x => x.key === root.chosen)
        return !!a && a.confirm && !root._returning && root.pkgActions.find(x => x.key === root.chosen)?.ceremony === true
    }
    property bool _holdingGame: false

    function _packageOpen(open) {
        riteAnim.stop(); unriteAnim.stop()
        if (root.chosen !== "" && !root._returning) console.log(`[power] cancelled ${root.chosen} at ${Math.round(root.rite * 100)}% (closed)`)
        root.chosen = ""; root.rite = 0; root._returning = false
        if (open) {
            // Reset first: _live loads the package (synchronously), which may be ready at once.
            // Reopened while still fading out, the package loads afresh.
            introAnim.stop()
            root._live = false
            root.fallback = false
            root.packageReady = false
            root._userInput = false
            root.current = 0
            root.intro = 0
            root.entry = root._selectedMenu
            root._live = true
        } else {
            introAnim.stop()
            introAnim.to = 0
            introAnim.duration = AnimationConfig.scaledDuration(340) * root.intro
            introAnim.restart()
        }
        const hold = open && root.usePackage
        if (hold !== root._holdingGame) { root._holdingGame = hold; Game.hold(hold) }
    }
    onPackageReadyChanged: if (root.packageReady && GlobalStates.sessionOpen) {
        introAnim.stop()
        introAnim.to = 1
        introAnim.duration = AnimationConfig.scaledDuration(650)
        introAnim.restart()
    }
    function fallBack(why) {
        if (root.fallback || !root.entry) return
        console.warn(`[power] fallback: ${root.entry.id}: ${why}; using the built-in ring`)
        riteAnim.stop(); unriteAnim.stop()
        root.chosen = ""; root.rite = 0; root._returning = false
        root.fallback = true
        if (root._holdingGame) { root._holdingGame = false; Game.hold(false) }
    }
    function pick(i) {
        if (root.packageReady && root.chosen === "" && i >= 0 && i < root.pkgActions.length) root.current = i
    }
    function choose(key) {
        // Not ready yet, nothing is drawn (neither the package nor the ring): nothing to press.
        if (!GlobalStates.sessionOpen || !root.usePackage || !root.packageReady) return
        // A double-click or a bounced key isn't a second press.
        const now = Date.now()
        if (now - root._lastPress < 400) return
        root._lastPress = now
        if (root.chosen !== "" && !root._returning) { root.cancel(); return } // a press during the ceremony turns it back
        const i = root.pkgActions.findIndex(a => a.key === key)
        if (i < 0) return
        const a = root.pkgActions[i]
        unriteAnim.stop()
        root._returning = false
        root.current = i
        root.rite = 0
        root.chosen = key
        // A timeout, not motion: not scaled by the animation speed.
        riteAnim.duration = a.ceremony ? root.riteMs : 240
        console.log(`[power] ${a.ceremony ? "ceremony" : "beat"} ${key} ${riteAnim.duration} ms`)
        riteAnim.restart()
    }
    // ctx.choose(): a package's, honoured only after your own input.
    function packageChoose(key) {
        if (!root._userInput) { console.log(`[power] ignored ${key}: the package chose before any key or click`); return }
        root.choose(key)
    }
    function clickCancel() {
        if (Date.now() - root._lastPress < 400) return // the click that chose isn't also a cancel
        root.cancel()
    }
    function cancel() {
        if (root.chosen === "" || !root.cancellable) return
        riteAnim.stop()
        console.log(`[power] cancelled ${root.chosen} at ${Math.round(root.rite * 100)}%`)
        root._returning = true
        unriteAnim.duration = Math.max(1, 360 * root.rite)
        unriteAnim.restart()
    }
    // Esc: turns a ceremony back, else closes. One that can't be turned back runs in a moment.
    function escapePressed() {
        if (!root.usePackage) { if (root.armed) root.armed = ""; else GlobalStates.sessionOpen = false; return }
        if (root.chosen !== "" && !root._returning) { root.cancel(); return }
        GlobalStates.sessionOpen = false
    }
    function close() {
        if (root.chosen !== "" && !root._returning) return
        GlobalStates.sessionOpen = false
    }
    NumberAnimation {
        id: riteAnim
        target: root; property: "rite"; to: 1
        onFinished: { const k = root.chosen; root.chosen = ""; root.run(k) }
    }
    NumberAnimation {
        id: unriteAnim
        target: root; property: "rite"; to: 0
        onFinished: { root.chosen = ""; root._returning = false }
    }
    NumberAnimation { id: introAnim; target: root; property: "intro"; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: sessionWindow
            required property var modelData
            screen: modelData

            // Mapped until the card's exit animation ends (closing used to unmap at once).

            // ...and a second past that if it froze the desktop, so the grab goes first (CaptureLinger).
            CaptureLinger { id: grabLinger; want: root._live && root.usePackage && GlobalStates.sessionOpen }
            visible: GlobalStates.sessionOpen || sessionCard.opacity > 0.01 || root.intro > 0.001 || grabLinger.alive
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:session"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: GlobalStates.sessionOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }
            // Fading out: no input (a click there could still run an action).
            mask: GlobalStates.sessionOpen ? null : noInput
            Region { id: noInput; item: null }

            // Esc disarms (or turns a package's ceremony back) first, then closes.
            // autoRepeat off: holding Esc must not close (or disarm then close) in one go.
            Shortcut { sequence: "Escape"; autoRepeat: false; onActivated: root.escapePressed() }

            // A package's ctx.world: the desktop, frozen as the menu opens, under the dim (so the
            // grab is taken before the dim shows).
            readonly property bool packageHere: root._live && root.usePackage && sessionWindow.visible
            onVisibleChanged: if (!visible) root._live = false
            property var worldShot: null
            onPackageHereChanged: worldShot = null
            Loader {
                id: worldGrabLoader
                anchors.fill: parent
                active: sessionWindow.packageHere && GlobalStates.sessionOpen
                sourceComponent: ScreencopyView {
                    captureSource: sessionWindow.modelData
                    live: false
                    onHasContentChanged: if (hasContent && sessionWindow.packageHere) grabSoon.restart()
                }
            }
            Timer {
                id: grabSoon
                interval: 32
                onTriggered: { const g = worldGrabLoader.item; if (g) g.grabToImage(r => { if (sessionWindow.packageHere) sessionWindow.worldShot = r }, g.sourceSize) }
            }

            // Dim backdrop
            Rectangle {
                anchors.fill: parent
                color: "#000000"
                opacity: GlobalStates.sessionOpen ? 0.7 : 0
                Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(300) } }
                MouseArea { anchors.fill: parent; onClicked: root.close() }
            }

            // The ring: avatar in the middle, actions around it.
            FocusScope {
                id: sessionCard
                anchors.centerIn: parent
                width: 460; height: 460
                visible: !root.usePackage
                focus: GlobalStates.sessionOpen && !root.usePackage
                opacity: GlobalStates.sessionOpen ? 1 : 0
                Behavior on opacity { id: opacityMotion; NumberAnimation { duration: AnimationConfig.scaledDuration(opacityMotion.targetValue > 0.5 ? 250 : 180); easing.type: Easing.BezierSpline; easing.bezierCurve: (opacityMotion.targetValue > 0.5 ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.emphasizedAccel) } }

                Keys.onPressed: event => {
                    if (event.isAutoRepeat) { event.accepted = true; return } // holding a key never confirms
                    const n = root.actions.length
                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) { root.selected = (root.selected + 1) % n; event.accepted = true }
                    else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) { root.selected = (root.selected + n - 1) % n; event.accepted = true }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { root.press(root.selected); event.accepted = true }
                    // 1…n: that action, as if pressed (still twice for the ones that confirm)
                    else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + n) { root.press(event.key - Qt.Key_1); event.accepted = true }
                }

                // Avatar, name, uptime
                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    scale: GlobalStates.sessionOpen ? 1 : 0.8
                    Behavior on scale { id: scaleMotion; MotionSpring { token: scaleMotion.targetValue > 0.9 ? "liquid" : "settle" } }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 96; height: 96; radius: 48
                        color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
                        border.width: 2; border.color: Appearance?.colors.colPrimary ?? "#65558F"
                        Image {
                            id: avatarImg
                            anchors.centerIn: parent
                            width: 88; height: 88
                            source: `file://${Directories.userAvatarPath}`
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: status === Image.Ready
                            layer.enabled: visible
                            layer.effect: OpacityMask { maskSource: Rectangle { width: 88; height: 88; radius: 44 } }
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: avatarImg.status !== Image.Ready
                            text: "person"; iconSize: 44
                            color: Appearance?.colors.colPrimary ?? "#65558F"
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Quickshell.env("USER") || "user"
                        font.pixelSize: Appearance?.font.pixelSize.huger ?? 24
                        font.weight: Font.Bold
                        font.capitalization: Font.Capitalize
                        color: "white"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: `Up ${DateTime.uptime}`
                        font.pixelSize: Appearance?.font.pixelSize.small ?? 14
                        color: "white"; opacity: 0.5
                    }
                }

                Repeater {
                    model: root.actions
                    delegate: SessionButton {
                        required property var modelData
                        required property int index
                        action: modelData
                        order: index
                        // On a circle, starting at the top; flies out from the avatar.
                        readonly property real angle: -Math.PI / 2 + index * 2 * Math.PI / root.actions.length
                        property real reach: GlobalStates.sessionOpen ? 172 : 0
                        Behavior on reach { id: reachMotion; SequentialAnimation {
                            PauseAnimation { duration: reachMotion.targetValue > 0 ? AnimationConfig.scaledDuration(35 * index) : 0 }
                            MotionSpring { token: reachMotion.targetValue > 0 ? "liquid" : "settle" }
                        } }
                        x: sessionCard.width / 2 + Math.cos(angle) * reach - width / 2
                        y: sessionCard.height / 2 + Math.sin(angle) * reach - height / 2
                        selectedHere: root.selected === index
                        armedHere: root.armed === modelData.key
                        onClicked: root.press(index)
                        onHovered: root.selected = index
                    }
                }
            }

            PowerMenuHost {
                anchors.fill: parent
                menu: root
                url: sessionWindow.packageHere ? root.entry.url : ""
                // Tests (dry run only): ANOSHELL_POWER_WORLD=<image> stands in for the grab, which a
                // headless rig can't make (no render device), so packages' shots show a desktop.
                world: sessionWindow.worldShot?.url?.toString() || (root.dryRun ? Quickshell.env("ANOSHELL_POWER_WORLD") ?? "" : "")
                focus: GlobalStates.sessionOpen && root.usePackage
            }

            // Hint
            StyledText {
                visible: !root.usePackage
                anchors { horizontalCenter: parent.horizontalCenter; top: sessionCard.bottom; topMargin: 4 }
                opacity: sessionCard.opacity * 0.6
                text: root.armed !== ""
                    ? `Press ${root.actions.find(a => a.key === root.armed)?.label ?? ""} again to confirm · Esc cancels`
                    : "←/→ or 1–6 choose · Enter · Esc closes"
                font.pixelSize: Appearance?.font.pixelSize.small ?? 13
                color: "white"
            }
        }
    }

    // One action: a circle with its icon; armed, an accent ring counts down.
    component SessionButton: Item {
        id: btn
        property var action: ({})
        property int order: 0
        property bool selectedHere: false
        property bool armedHere: false
        signal clicked()
        signal hovered()
        readonly property color accent: action.accent ?? Appearance.colors.colPrimary
        width: 84; height: 96
        opacity: GlobalStates.sessionOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(200) } }

        Item {
            id: circle
            anchors.horizontalCenter: parent.horizontalCenter
            width: 68; height: 68
            scale: btnMA.pressed ? 0.9 : (btn.selectedHere || btn.armedHere ? 1.08 : 1)
            Behavior on scale { MotionSpring { token: "snappy" } }

            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: Qt.rgba(btn.accent.r, btn.accent.g, btn.accent.b, btn.armedHere ? 0.35 : btn.selectedHere ? 0.22 : 0.1)
                border.width: btn.selectedHere ? 2 : 1
                border.color: Qt.rgba(btn.accent.r, btn.accent.g, btn.accent.b, btn.selectedHere ? 0.9 : 0.4)
                Behavior on color { CAnim {} }
            }
            // Countdown ring (GPU path, not a repainted Canvas)
            Shape {
                anchors.fill: parent
                visible: btn.armedHere
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: btn.accent
                    strokeWidth: 4
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: circle.width / 2; centerY: circle.height / 2
                        radiusX: circle.width / 2 - 3; radiusY: circle.height / 2 - 3
                        startAngle: -90
                        sweepAngle: 360 * root.armLeft
                    }
                }
            }
            MaterialSymbol {
                anchors.centerIn: parent
                text: btn.action.icon ?? ""; iconSize: 30
                fill: btn.armedHere ? 1 : 0
                color: btn.armedHere ? btn.accent : "white"
                Behavior on color { CAnim {} }
            }
            MouseArea {
                id: btnMA
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: btn.hovered()
                onClicked: btn.clicked()
            }
        }
        StyledText {
            anchors { horizontalCenter: parent.horizontalCenter; top: circle.bottom; topMargin: 6 }
            text: btn.armedHere ? "Again" : (btn.action.label ?? "")
            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
            font.weight: Font.DemiBold
            color: btn.armedHere ? btn.accent : "white"
            Behavior on color { CAnim {} }
        }
    }

    IpcHandler {
        target: "session"
        function toggle(): void { GlobalStates.sessionOpen = !GlobalStates.sessionOpen }
        function open(): void { GlobalStates.sessionOpen = true }
        function close(): void { GlobalStates.sessionOpen = false }
        // A choose(), as a key would (the menu must be open on a ready package).
        // Tests only (ANOSHELL_POWER_DRYRUN=1): nothing else can start an action over IPC.
        function choose(key: string): void { if (root.dryRun) root.choose(key) }
        function status(): string {
            return JSON.stringify({ open: GlobalStates.sessionOpen, menu: root.entry?.id ?? "default", fallback: root.fallback,
                ring: GlobalStates.sessionOpen && !root.usePackage, ready: root.packageReady, chosen: root.chosen,
                current: root.current, actions: root.pkgActions.map(a => a.key),
                rite: Math.round(root.rite * 100) / 100, dryRun: root.dryRun,
                veil: Math.round(GlobalStates.shellVeil * 100) / 100 })
        }
    }
}

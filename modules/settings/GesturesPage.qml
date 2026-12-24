import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."

/**
 * Gestures — touchpad gestures for the running compositor (anod `gestures.*`,
 * docs/gestures.md): yours, and the ones its config already sets. A gesture set
 * here takes the place of the config's; removing it gives that one back.
 */
ColumnLayout {
    id: root
    spacing: 16

    property var info: ({})
    property string message: ""
    property string conflict: ""
    // The gesture being edited: { old, fingers, direction, choice, text } or null.
    property var editing: null

    readonly property var mine: root.info.gestures ?? []
    readonly property var config: root.info.config ?? []
    readonly property string compName: ({ hyprland: "Hyprland", sway: "sway", mango: "mango", umbriel: "Umbriel" })[root.info.compositor] ?? "your compositor"
    readonly property var dirs: ({
        left: { label: "Left", icon: "swipe_left" }, right: { label: "Right", icon: "swipe_right" },
        up: { label: "Up", icon: "swipe_up" }, down: { label: "Down", icon: "swipe_down" },
        horizontal: { label: "Left or right", icon: "swap_horiz" }, vertical: { label: "Up or down", icon: "swap_vert" },
        any: { label: "Any way", icon: "open_with" }, in: { label: "Pinch in", icon: "pinch_zoom_in" }, out: { label: "Pinch out", icon: "pinch_zoom_out" },
        pinch: { label: "Pinch", icon: "pinch" }
    })
    function words(g) {
        const pinch = ["in", "out", "pinch"].includes(g.direction)
        return `${g.fingers} fingers ${pinch ? "" : "swipe "}${(root.dirs[g.direction]?.label ?? g.direction).toLowerCase()}`
    }

    // An action's choice id: its place in the list anod gave.
    function choiceOf(g) {
        const a = root.info.actions ?? []
        const same = (x, y) => JSON.stringify(x ?? []) === JSON.stringify(y ?? [])
        return a.findIndex(x => x.action === g.action && (x.arg || same(x.args, g.args)))
    }
    readonly property var chosen: (root.info.actions ?? [])[root.editing?.choice ?? -1] ?? null
    // Actions that follow the fingers need their own directions.
    readonly property var editDirs: (root.info.directions ?? []).filter(d => !root.chosen?.dirs || root.chosen.dirs.includes(d))

    function reload() {
        if (!Anod.available) return
        Anod.call("gestures.list", {}, (r, e) => {
            if (e) { root.message = e.message; return }
            root.info = r
        })
    }
    Component.onCompleted: reload()
    Connections {
        target: Anod
        function onAvailableChanged() { root.reload() }
    }

    property string justSaved: "" // "fingers direction": its row lights up for a moment
    Timer { id: savedTimer; interval: 1600; onTriggered: root.justSaved = "" }

    function patch(o) { root.editing = Object.assign({}, root.editing, o); root.conflict = "" }
    function edit(g, own) {
        root.message = ""; root.conflict = ""
        const known = g ? root.choiceOf(g) : -1
        const dir = g?.direction === "pinch" ? "in" : (g?.direction ?? "left")
        root.editing = {
            old: own ? { fingers: g.fingers, direction: g.direction } : null,
            fingers: g?.fingers ?? 3, direction: dir, choice: known, text: own && g.action === "exec" ? (g.args?.[0] ?? "") : ""
        }
    }
    function choose(i) {
        const a = root.info.actions[i]
        const d = root.editing.direction
        root.patch({ choice: i, direction: a.dirs && !a.dirs.includes(d) ? a.dirs[0] : d })
    }
    function save(replace) {
        const e = root.editing, a = root.chosen
        if (!e || !a) return
        const args = a.arg ? [e.text.trim()] : (a.args ?? [])
        Anod.call("gestures.set", { gesture: { fingers: e.fingers, direction: e.direction, action: a.action, args: args }, old: e.old, replace: replace }, (r, err) => {
            if (err?.code === "conflict") { root.conflict = err.message; return }
            if (err) { root.message = err.message; return }
            root.justSaved = `${e.fingers} ${e.direction}`; savedTimer.restart()
            root.editing = null; root.message = ""; root.conflict = ""
            root.reload()
        })
    }
    function remove(g) {
        Anod.call("gestures.remove", { fingers: g.fingers, direction: g.direction }, (r, e) => {
            root.message = e ? e.message : ""
            root.reload()
        })
    }

    SettingsPageHeader {
        title: "Gestures"
        subtitle: "What touchpad swipes and pinches do: workspaces, windows, AnoShell's panels or your own commands"
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: !Anod.available
        level: "warning"
        text: "Gestures are kept by anod, which isn't running. Run `anos doctor`."
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.info.supported === false
        text: "This compositor doesn't let AnoShell set touchpad gestures."
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.info.supported === true && !root.info.included
        text: `Your ${root.compName} config doesn't load AnoShell's gestures, so what you set here isn't used there yet. Use the bundled config, or load its file: see docs/gestures.md.`
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.message !== ""
        level: "error"
        text: root.message
    }

    component GestureRow: RowLayout {
        id: row
        property var gesture
        property string action: ""
        property string note: ""
        default property alias buttons: tail.data
        Layout.fillWidth: true
        spacing: 10
        readonly property bool saved: root.justSaved === `${gesture.fingers} ${gesture.direction}`
        HoverHandler { id: over }
        MaterialSymbol {
            id: sym
            text: root.dirs[row.gesture.direction]?.icon ?? "swipe"; iconSize: 20; color: Appearance.colors.colPrimary
            readonly property string d: row.gesture.direction
            readonly property real dx: ({ left: -1, right: 1, horizontal: 1, any: 1 })[d] ?? 0
            readonly property real dy: ({ up: -1, down: 1, vertical: 1 })[d] ?? 0
            readonly property real zoom: ({ in: -0.3, pinch: -0.3, out: 0.3 })[d] ?? 0
            property real t: 0
            transform: Translate { x: sym.dx * sym.t * 5; y: sym.dy * sym.t * 5 }
            scale: 1 + zoom * t
            SequentialAnimation {
                running: over.hovered && AnimationConfig.continuous
                loops: Animation.Infinite
                onRunningChanged: if (!running) sym.t = 0
                NumberAnimation { target: sym; property: "t"; from: 0; to: 1; duration: AnimationConfig.scaledDuration(350); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasized }
                NumberAnimation { target: sym; property: "t"; to: 0; duration: AnimationConfig.scaledDuration(350); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasized }
                PauseAnimation { duration: AnimationConfig.scaledDuration(250) }
            }
        }
        StyledText {
            Layout.preferredWidth: 210
            text: root.words(row.gesture)
            elide: Text.ElideRight
            color: row.saved ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
            Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(400) } }
        }
        StyledText { Layout.fillWidth: true; text: row.action; elide: Text.ElideRight }
        StyledText {
            visible: row.note !== ""
            text: row.note
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
        Row { id: tail; spacing: 2 }
    }
    component IconButton: RippleButton {
        id: ib
        property string symbol: ""
        implicitWidth: 32; implicitHeight: 32
        contentItem: MaterialSymbol { text: ib.symbol; iconSize: 18; horizontalAlignment: Text.AlignHCenter }
    }

    SettingsCard {
        icon: "swipe"
        title: "Your gestures"
        subtitle: "Set here, used on every compositor that can do them"
        collapsible: false
        visible: root.info.supported === true

        StyledText {
            Layout.fillWidth: true
            visible: root.mine.length === 0 && !root.editing
            wrapMode: Text.Wrap
            color: Appearance.colors.colSubtext
            text: "None yet. Add one, or change one of those below."
        }
        Repeater {
            model: root.mine
            delegate: GestureRow {
                id: mineRow
                required property var modelData
                gesture: modelData
                action: modelData.label
                note: modelData.here ? "" : `not available on ${root.compName}`
                opacity: modelData.here ? 1 : 0.55
                IconButton { symbol: "edit"; onClicked: root.edit(mineRow.modelData, true) }
                IconButton { symbol: "delete"; onClicked: root.remove(mineRow.modelData) }
            }
        }
        RippleButton {
            visible: !root.editing
            buttonText: "Add a gesture"
            onClicked: root.edit(null, false)
        }

        Rectangle {
            Layout.fillWidth: true
            property real open: root.editing ? 1 : 0
            Behavior on open { NumberAnimation { duration: AnimationConfig.scaledDuration(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel } }
            visible: open > 0
            opacity: open
            clip: open < 1
            implicitHeight: (editor.implicitHeight + 24) * open
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer2
            ColumnLayout {
                id: editor
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8

                GestureDemo {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4
                    fingers: root.editing?.fingers ?? 3
                    direction: root.editing?.direction ?? "left"
                    action: root.chosen?.action ?? ""
                    args: root.chosen?.args ?? []
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.editing ? `${root.words(root.editing)} → ${root.chosen?.label ?? "choose what it does"}` : ""
                    color: Appearance.colors.colSubtext
                }

                StyledText { text: "Fingers"; color: Appearance.colors.colSubtext }
                ChoiceRow {
                    Layout.fillWidth: true
                    model: (root.info.fingers ?? []).map(n => ({ value: n, label: String(n), icon: "" }))
                    current: root.editing?.fingers ?? 3
                    onChose: v => root.patch({ fingers: v })
                }
                StyledText { text: "Movement"; color: Appearance.colors.colSubtext }
                ChoiceRow {
                    Layout.fillWidth: true
                    dropdownAbove: 9
                    model: root.editDirs.map(d => ({ value: d, label: root.dirs[d].label, icon: root.dirs[d].icon }))
                    current: root.editing?.direction ?? "left"
                    onChose: v => root.patch({ direction: v })
                }
                StyledText { text: "Does"; color: Appearance.colors.colSubtext }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: root.info.actions ?? []
                        delegate: RippleButton {
                            required property var modelData
                            required property int index
                            toggled: root.editing?.choice === index
                            buttonText: modelData.label
                            onClicked: root.choose(index)
                        }
                    }
                }
                ConfigTextInput {
                    Layout.fillWidth: true
                    visible: !!root.chosen?.arg
                    placeholderText: "The command to run, e.g. kitty"
                    text: root.editing?.text ?? ""
                    onTextChanged: if (root.editing && root.editing.text !== text) root.patch({ text: text })
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.conflict !== ""
                    wrapMode: Text.Wrap
                    color: Appearance.m3colors.m3error
                    text: `This movement is ${root.conflict}. Replace it?`
                }
                RowLayout {
                    spacing: 8
                    RippleButton {
                        enabled: !!root.chosen && (!root.chosen.arg || (root.editing?.text ?? "").trim() !== "")
                        buttonText: root.conflict !== "" ? "Replace" : "Save"
                        onClicked: root.save(root.conflict !== "")
                    }
                    RippleButton { buttonText: "Cancel"; onClicked: { root.editing = null; root.conflict = ""; root.message = "" } }
                }
            }
        }
    }

    SettingsCard {
        icon: "settings_suggest"
        title: "Already set in your compositor"
        subtitle: "From its config or its own defaults. Change one to set it here instead"
        collapsible: false
        visible: root.info.supported === true && root.config.length > 0
        Repeater {
            model: root.config
            delegate: GestureRow {
                id: confRow
                required property var modelData
                gesture: modelData
                action: modelData.text
                note: modelData.file || "default"
                IconButton { symbol: "edit"; onClicked: root.edit(confRow.modelData, false) }
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."
import "displayModes.js" as DisplayModes

/**
 * Displays — arrangement (drag), mode, scale, rotation, VRR and on/off per
 * monitor, profiles, and the cursor; through anod (`display.*`, `cursor.*`)
 * on Hyprland, niri, sway, Umbriel and mango (monitor rules + reload); labwc
 * gets a note (wlr-randr, kanshi). Risky changes ask "Keep these display settings?"
 * and go back on their own after 15 s (DisplayConfirm).
 */
ColumnLayout {
    id: root
    spacing: 16

    property var outputs: []      // as anod reports them
    property var edited: []       // the working copy
    property var profiles: []
    property int selected: 0
    property string message: ""
    property string adjusted: ""  // a scale the compositor changed on Apply
    onSelectedChanged: scaleInput.text = ""
    property string profileName: ""
    property bool included: true   // the compositor config includes anod's managed file
    readonly property var sel: root.edited[root.selected] ?? null
    readonly property var modeList: root.sel ? DisplayModes.list(root.sel.modes, root.sel) : []
    readonly property var scalePresets: [1, 1.25, 1.5, 1.75, 2]
    // The typed scale (empty: none): ok, scale, and a note when the compositor would change it.
    readonly property var scaleCheck: scaleInput.text.trim() === "" || !root.sel
        ? ({ ok: false, scale: 0, note: "" })
        : DisplayModes.checkScale(scaleInput.text, root.sel.width, root.sel.height, CompositorService.compositor)
    property var requested: null   // what Apply asked for, to say when the compositor changed a scale
    readonly property bool dirty: JSON.stringify(root.edited) !== JSON.stringify(root.outputs)

    property bool loading: false
    readonly property bool labwc: CompositorService.compositor === "labwc"
    function reload() {
        if (!Anod.available || root.labwc) return
        root.loading = true
        Anod.call("display.get", {}, (r, e) => {
            root.loading = false
            if (e) { root.message = e.message; return }
            root.outputs = r.outputs ?? []
            if (root.requested) {
                const moved = root.requested.filter(q => q.enabled).map(q => [q, root.outputs.find(o => o.name === q.name)])
                    .filter(([q, o]) => o && Math.abs(o.scale - q.scale) > 0.001)
                    .map(([q, o]) => `${o.name}: asked for ${+(+q.scale).toFixed(4)}×, the compositor uses ${+(+o.scale).toFixed(4)}×`)
                root.requested = null
                root.adjusted = moved.join("; ")
            }
            root.edited = JSON.parse(JSON.stringify(root.outputs))
            root.profiles = r.profiles ?? []
            root.included = r.included ?? true
            root.selected = Math.min(root.selected, Math.max(0, root.edited.length - 1))
        })
    }
    Component.onCompleted: reload()
    Connections {
        target: Anod
        function onAvailableChanged() { root.reload() }
        function onEvent(name, data) { if (name.startsWith("display_")) root.reload() }
    }

    function set(field, value) {
        const e = JSON.parse(JSON.stringify(root.edited))
        e[root.selected][field] = value
        root.edited = e
    }
    function setMode(m) {
        const r = m.match(/^(\d+)x(\d+)@([\d.]+)/)
        if (!r) return
        const e = JSON.parse(JSON.stringify(root.edited))
        Object.assign(e[root.selected], { width: +r[1], height: +r[2], refresh: +r[3] })
        root.edited = e
    }
    function logicalW(o) { return Math.round((o.transform % 2 ? o.height : o.width) / (o.scale || 1)) }
    function logicalH(o) { return Math.round((o.transform % 2 ? o.width : o.height) / (o.scale || 1)) }

    // A monitor whose size on the desktop changed (scale, mode, rotation)
    // pushes or pulls the ones that sat flush against its right or bottom edge
    // by the same amount, so a scale change leaves no gap and no overlap.
    function repack(outs) {
        const res = outs.map(o => Object.assign({}, o))
        for (const o of res) {
            const c = root.outputs.find(x => x.name === o.name)
            if (!c || !c.enabled || !o.enabled) continue
            const dw = root.logicalW(o) - root.logicalW(c), dh = root.logicalH(o) - root.logicalH(c)
            if (!dw && !dh) continue
            const right = c.x + root.logicalW(c), bottom = c.y + root.logicalH(c)
            for (const n of res) {
                if (n === o) continue
                const nc = root.outputs.find(x => x.name === n.name)
                if (!nc || n.x !== nc.x || n.y !== nc.y) continue // moved by hand: left where it was put
                if (dw && Math.abs(nc.x - right) <= 1) n.x += dw
                if (dh && Math.abs(nc.y - bottom) <= 1) n.y += dh
            }
        }
        return res
    }

    function apply(outs) {
        outs = root.repack(outs)
        // Positions start at 0,0 (dragging can leave them anywhere).
        const on = outs.filter(o => o.enabled)
        const minX = Math.min(...on.map(o => o.x)), minY = Math.min(...on.map(o => o.y))
        const norm = outs.map(o => Object.assign({}, o, { x: o.x - (isFinite(minX) ? minX : 0), y: o.y - (isFinite(minY) ? minY : 0) }))
        Anod.call("display.apply", { outputs: norm }, (r, e) => {
            root.message = e ? e.message : ""
            root.requested = e ? null : norm
            root.adjusted = ""
            root.reload()
        })
    }

    SettingsPageHeader {
        title: "Displays"
        subtitle: "Arrangement, mode, scale, rotation, VRR, profiles, the cursor and icons"
        configRoots: ["cursor", "icons"]
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: !Anod.available
        level: "warning"
        text: "Displays are set through anod, which isn't running. Run `anos doctor`."
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: Anod.available && !root.included
        text: CompositorService.compositor === "mango"
            ? "Your mango config doesn't load AnoShell's monitor rules, so changes here don't apply. Add `source_optional=~/.config/mango/ano-managed-outputs.conf` to ~/.config/mango/config.conf, before your custom.conf (the bundled config has it)."
            : "Changes apply now, but your compositor config doesn't load AnoShell's managed file yet, so they reset when the compositor restarts. `anos keybinds migrate` adds the include line (with a backup; --revert undoes it)."
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.labwc
        text: "labwc has no display settings of its own, so they can't be changed here. Use `wlr-randr`: a line like `wlr-randr --output eDP-1 --scale 1.25` in ~/.config/anoshell/compositors/labwc/custom-autostart sets it at login. Or `kanshi`, for profiles that switch when you plug a monitor in."
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.message !== ""
        level: "error"
        text: root.message
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: root.adjusted !== ""
        text: root.adjusted
    }
    NoticeBox {
        Layout.fillWidth: true
        visible: Anod.available && !root.labwc && root.edited.length === 0 && root.message === ""
        iconName: root.loading ? "progress_activity" : "info"
        text: root.loading ? "Reading your monitors…" : "anod reported no monitors."
    }

    SettingsCard {
        icon: "desktop_windows"
        title: "Arrangement"
        subtitle: "Drag a monitor to move it; click one to change it"
        visible: root.edited.length > 0
        collapsible: false

        // The monitors to scale; snapped to the others' edges on release.
        Item {
            id: canvas
            Layout.fillWidth: true
            Layout.preferredHeight: 220
            readonly property var on: root.edited.map((o, i) => ({ o: o, i: i })).filter(x => x.o.enabled)
            readonly property real minX: Math.min(0, ...on.map(x => x.o.x))
            readonly property real minY: Math.min(0, ...on.map(x => x.o.y))
            readonly property real spanW: Math.max(1, ...on.map(x => x.o.x + root.logicalW(x.o))) - minX
            readonly property real spanH: Math.max(1, ...on.map(x => x.o.y + root.logicalH(x.o))) - minY
            readonly property real k: Math.min((width - 40) / (spanW * 1.6), (height - 20) / (spanH * 1.3))

            Repeater {
                model: canvas.on
                delegate: Rectangle {
                    id: mon
                    required property var modelData
                    readonly property var o: modelData.o
                    x: 20 + (o.x - canvas.minX) * canvas.k
                    y: 10 + (o.y - canvas.minY) * canvas.k
                    width: root.logicalW(o) * canvas.k
                    height: root.logicalH(o) * canvas.k
                    radius: Appearance.rounding.small
                    color: root.selected === modelData.i ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                    border.width: 2
                    border.color: root.selected === modelData.i ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border
                    StyledText {
                        anchors.centerIn: parent
                        text: mon.o.name
                        font.weight: Font.DemiBold
                        color: root.selected === mon.modelData.i ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                    }
                    MouseArea {
                        anchors.fill: parent
                        drag.target: canvas.on.length > 1 ? mon : null
                        cursorShape: Qt.PointingHandCursor
                        onPressed: root.selected = mon.modelData.i
                        onReleased: {
                            if (canvas.on.length < 2) return
                            let nx = Math.round((mon.x - 20) / canvas.k + canvas.minX)
                            let ny = Math.round((mon.y - 10) / canvas.k + canvas.minY)
                            // Snap to the nearest edge of another monitor (within 15% of it).
                            const w = root.logicalW(mon.o), h = root.logicalH(mon.o)
                            for (const x of canvas.on) {
                                if (x.i === mon.modelData.i) continue
                                const ow = root.logicalW(x.o), oh = root.logicalH(x.o), t = Math.max(ow, oh) * 0.15
                                for (const c of [x.o.x - w, x.o.x + ow, x.o.x]) if (Math.abs(nx - c) < t) nx = c
                                for (const c of [x.o.y - h, x.o.y + oh, x.o.y]) if (Math.abs(ny - c) < t) ny = c
                            }
                            const e = JSON.parse(JSON.stringify(root.edited))
                            e[mon.modelData.i].x = nx
                            e[mon.modelData.i].y = ny
                            root.edited = e
                        }
                    }
                }
            }
        }

        // ── The selected monitor ──────────────────────────────────
        StyledText {
            visible: root.sel !== null
            // make/model are left out of anod's JSON when empty (virtual and nested outputs)
            text: root.sel ? [root.sel.name, [root.sel.make, root.sel.model].filter(s => s).join(" ")].filter(s => s).join(" · ") : ""
            font.weight: Font.DemiBold
        }
        ConfigSwitch {
            visible: root.sel !== null && root.edited.length > 1
            label: "On"
            checked: root.sel?.enabled ?? true
            onCheckedChanged: if (root.sel && checked !== root.sel.enabled) root.set("enabled", checked)
        }
        ConfigRow {
            visible: root.sel !== null && root.modeList.length > 0
            label: "Mode"
            sublabel: "Resolution and refresh rate"
            // A dropdown (as AudioDevicePicker): the current mode until clicked.
            ColumnLayout {
                id: modePick
                property bool open: false
                readonly property bool hasCurrent: root.modeList.some(m => m.selected)
                Layout.preferredWidth: 260
                spacing: 2
                Repeater {
                    model: root.modeList
                    delegate: Rectangle {
                        id: modeRow
                        required property var modelData
                        visible: modePick.open || !modePick.hasCurrent || modelData.selected
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Appearance.rounding.small
                        color: modelData.selected ? Appearance.colors.colSecondaryContainer
                             : modeMA.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                text: modeRow.modelData.label
                                elide: Text.ElideRight
                                color: modeRow.modelData.selected ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer1
                            }
                            MaterialSymbol {
                                visible: modeRow.modelData.selected
                                text: root.modeList.length > 1 ? (modePick.open ? "expand_less" : "expand_more") : "check"
                                iconSize: 18
                                color: Appearance.m3colors.m3onSecondaryContainer
                            }
                        }
                        MouseArea {
                            id: modeMA
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!modeRow.modelData.selected) root.setMode(modeRow.modelData.mode)
                                modePick.open = modeRow.modelData.selected && !modePick.open
                            }
                        }
                    }
                }
            }
        }
        ConfigRow {
            visible: root.sel !== null
            label: "Scale"
            sublabel: root.scaleCheck.note
            ColumnLayout {
                spacing: 4
                ChoiceRow {
                    compact: false
                    model: root.scalePresets.map(v => ({ value: v, label: `${v}×` }))
                    current: root.sel?.scale ?? 1
                    onChose: value => { scaleInput.text = ""; root.set("scale", value) }
                }
                ConfigTextInput {
                    id: scaleInput
                    Layout.preferredWidth: 200
                    placeholderText: root.sel && !root.scalePresets.includes(root.sel.scale) ? `Custom: ${+(+root.sel.scale).toFixed(4)}` : "Custom, e.g. 1.333"
                    validator: t => { const c = DisplayModes.checkScale(t, 1, 1, ""); return c.ok ? "" : c.note }
                    onTextChanged: if (root.scaleCheck.ok && root.sel && Math.abs(root.scaleCheck.scale - root.sel.scale) > 1e-9) root.set("scale", root.scaleCheck.scale)
                }
            }
        }
        ConfigRow {
            visible: root.sel !== null
            label: "Rotation"
            ChoiceRow {
                compact: false
                model: [{ value: 0, label: "None" }, { value: 1, label: "90°" }, { value: 2, label: "180°" }, { value: 3, label: "270°" }]
                current: (root.sel?.transform ?? 0) % 4
                onChose: value => root.set("transform", value)
            }
        }
        ConfigSwitch {
            visible: root.sel !== null
            label: "Variable refresh rate"
            sublabel: "Adaptive sync, where the monitor supports it"
            checked: root.sel?.vrr ?? false
            onCheckedChanged: if (root.sel && checked !== root.sel.vrr) root.set("vrr", checked)
        }
        RowLayout {
            spacing: 8
            RippleButton {
                enabled: root.dirty
                toggled: root.dirty
                buttonText: "Apply"
                onClicked: root.apply(root.edited)
            }
            RippleButton {
                enabled: root.dirty
                buttonText: "Undo changes"
                onClicked: root.edited = JSON.parse(JSON.stringify(root.outputs))
            }
        }
    }

    SettingsCard {
        icon: "bookmarks"
        title: "Profiles"
        subtitle: "Saved arrangements; the one saved for the monitors you plug in applies by itself"
        visible: Anod.available

        Repeater {
            model: root.profiles
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 8
                StyledText { text: modelData.name; font.weight: Font.DemiBold }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    color: Appearance.colors.colSubtext
                    text: (modelData.outputs ?? []).map(o => o.enabled ? `${o.name} ${o.width}×${o.height} ${o.scale}×` : `${o.name} off`).join(" · ")
                }
                RippleButton { buttonText: "Apply"; onClicked: root.apply(modelData.outputs) }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ConfigTextInput {
                Layout.fillWidth: true
                placeholderText: "Name for the current arrangement (e.g. Desk)"
                text: root.profileName
                onTextChanged: root.profileName = text
            }
            RippleButton {
                enabled: root.profileName.trim() !== ""
                buttonText: "Save"
                onClicked: Anod.call("display.saveProfile", { name: root.profileName.trim() }, (r, e) => {
                    root.message = e ? e.message : ""
                    root.profileName = ""
                    root.reload()
                })
            }
        }
    }

    CursorCard {}
    IconsCard {}
}

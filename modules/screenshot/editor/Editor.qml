// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ported from dhrruvsharma's quickshell (modules/screenshot/EditorView.qml and
// ScreenshotEditor.qml). Copyright (C) 2026 dhrruvsharma. Modifications for
// AnoShell: AnoShell's surfaces, buttons and fonts; Save renders into a temp
// file beside the shot and renames it over (the original is never half
// written); a shot deleted underneath is said, not re-created; Delete uses the
// trash and asks when there's none; `state()` for tests.
// Licensed under the GNU General Public License, version 3 or later. See LICENSE.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// The screenshot editor (Screenshot.session), over the whole focused screen
// with the keyboard: the shot (Sheet) between two bars. Above, where it's
// saved: the folder and the name, to change, and Delete, Copy and Save.
// Below, the tools, the colour, size and fill of what's drawn next (or of the
// mark picked), and undo; over them, what the tool does.
//
// Save writes the marks and the crop into the file under the name typed (the
// old name goes); with nothing drawn a new name only renames it. A temp shot
// (the card's) is saved into screenshot.saveDir. Copy puts the shot, as it is
// now, on the clipboard. Closing with changes unsaved asks first.
//
// Keys: V select, P pen, H highlighter, L line, A arrow, R box, O ellipse,
// T text, N numbers, B pixelate, C crop; F fill, 1 2 3 size; Ctrl+Z undo,
// Ctrl+Shift+Z or Ctrl+Y redo; Delete removes the mark picked; F2 goes to
// the name; Ctrl+C copies; Enter or Ctrl+S saves (with the crop tool, Enter
// applies the crop); Esc steps back out, and closes.
PanelWindow {
    id: win

    screen: Quickshell.screens.find(s => s.name === Screenshot.session?.screen) ?? Quickshell.screens[0]
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell:screenshotEditor"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    color: "transparent"

    Item {
        id: root
        anchors.fill: parent

        readonly property var session: Screenshot.session
        readonly property string file: session ? session.file : ""
        readonly property string dir: session ? session.dir : ""
        readonly property bool draft: session ? session.draft : false
        // Saved as what Qt can write; anything else (or no extension) as .png.
        readonly property string ext: [".png", ".jpg", ".jpeg", ".bmp", ".webp"].includes(Screenshot.extOf(file).toLowerCase()) ? Screenshot.extOf(file) : ".png"
        readonly property string firstStem: Screenshot.stemOf(file)
        readonly property string stem: Screenshot.cleanStem(nameField.text, ext)
        // Something to save: marks, a crop or a new name.
        readonly property bool dirty: sheet.edited || (stem !== "" && stem !== firstStem)

        property bool busy: false
        // "" or what's asked over everything: "close" (save first?) or
        // "forever" (no trash: delete for good?). Delete asks once on its button.
        property string ask: ""
        property bool askDelete: false
        property string note: ""
        property bool noteBad: false
        // The tool the crop goes back to.
        property string lastTool: "arrow"
        property real shown: 0
        // Reduced motion: it fades, without sliding or growing.
        readonly property real travel: AnimationConfig.reducedMotion ? 0 : 1

        readonly property var tools: [
            { id: "select", glyph: "arrow_selector_tool", tip: "Select and move", key: "V" },
            { id: "pen", glyph: "stylus", tip: "Pen", key: "P" },
            { id: "marker", glyph: "ink_highlighter", tip: "Highlighter", key: "H" },
            { id: "line", glyph: "pen_size_2", tip: "Line", key: "L" },
            { id: "arrow", glyph: "arrow_outward", tip: "Arrow", key: "A" },
            { id: "rect", glyph: "rectangle", tip: "Box", key: "R" },
            { id: "ellipse", glyph: "circle", tip: "Ellipse", key: "O" },
            { id: "text", glyph: "title", tip: "Text", key: "T" },
            { id: "counter", glyph: "counter_1", tip: "Numbered steps", key: "N" },
            { id: "pixelate", glyph: "blur_on", tip: "Pixelate", key: "B" },
            { id: "crop", glyph: "crop", tip: "Crop", key: "C" }
        ]
        readonly property var toolKeys: ({
                [Qt.Key_V]: "select",
                [Qt.Key_P]: "pen",
                [Qt.Key_H]: "marker",
                [Qt.Key_L]: "line",
                [Qt.Key_A]: "arrow",
                [Qt.Key_R]: "rect",
                [Qt.Key_O]: "ellipse",
                [Qt.Key_T]: "text",
                [Qt.Key_N]: "counter",
                [Qt.Key_B]: "pixelate",
                [Qt.Key_C]: "crop"
            })
        readonly property var hints: ({
                select: "Click a mark to pick it, drag to move it · Delete removes it · double-click text to change it",
                pen: "Drag to draw · Shift keeps it straight",
                marker: "Drag over what matters · Shift keeps it straight",
                line: "Drag a line · Shift turns it in steps of 15°",
                arrow: "Drag from the tail to the point · Shift turns it in steps of 15°",
                rect: "Drag a box · Shift makes it square · F fills it",
                ellipse: "Drag an ellipse · Shift makes it round · F fills it",
                text: "Click to write · Enter finishes, Shift+Enter starts a new line · F puts it on a label",
                counter: "Click for 1, 2, 3… in order",
                pixelate: "Drag over what should stay private",
                crop: "Drag to crop · pull its edges · Enter applies, Esc leaves it as it was"
            })
        readonly property var swatches: ["#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#0a84ff", "#bf5af2", "#ffffff", "#111111"]

        focus: true

        onDirtyChanged: Screenshot.unsaved = dirty
        Component.onCompleted: {
            Screenshot.editorView = root;
            load();
            shown = 1;
        }
        Component.onDestruction: {
            if (Screenshot.editorView === root)
                Screenshot.editorView = null;
            Screenshot.unsaved = false;
        }

        // Another shot opened while this one's clean.
        Connections {
            target: Screenshot

            function onSessionChanged() {
                root.load();
            }
        }

        Behavior on shown {
            NumberAnimation {
                duration: AnimationConfig.scaledDuration(240)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
        }

        function load() {
            const s = Screenshot.session;
            if (!s)
                return;
            // A new shot while this one was closing: it stays open for it.
            closeTimer.stop();
            doneTimer.stop();
            shown = 1;
            sheet.reset("file://" + s.file.split("/").map(encodeURIComponent).join("/"));
            nameField.text = Screenshot.stemOf(s.file);
            note = "";
            ask = "";
            askDelete = false;
            busy = false;
            const t = Screenshot.tool;
            sheet.setTool(t === "crop" ? "arrow" : t);
            sheet.ink = Screenshot.ink;
            sheet.size = Screenshot.size;
            sheet.fill = Screenshot.fill;
            root.forceActiveFocus();
        }

        function say(text, bad) {
            note = text;
            noteBad = !!bad;
            noteTimer.restart();
        }

        // What a test reads (`screenshot editorState`): the state, and where
        // the image and each button are on screen.
        function state() {
            const o = sheet.frameItem.mapToItem(null, 0, 0);
            const b = {};
            const put = (id, it) => {
                if (!it || !it.visible || it.width <= 0)
                    return;
                const p = it.mapToItem(null, it.width / 2, it.height / 2);
                b[id] = [p.x, p.y];
            };
            for (let i = 0; i < toolRepeater.count; i++)
                put(tools[i].id, toolRepeater.itemAt(i));
            for (const [id, it] of [["fill", fillButton], ["undo", undoButton], ["redo", redoButton], ["apply", applyButton], ["wholeShot", wholeButton], ["cancelCrop", cancelCropButton], ["save", saveButton], ["copy", copyButton], ["delete", deleteButton], ["close", closeButton], ["discard", discardButton], ["keep", keepButton], ["askSave", askSaveButton], ["deleteForever", foreverButton]])
                put(id, it);
            const c = sheet.doc.crop;
            return {
                open: true,
                shown: shown,
                file: file,
                dir: dir,
                draft: draft,
                ready: sheet.ready,
                tool: sheet.tool,
                cropping: sheet.cropping,
                fill: sheet.fill,
                size: sheet.size,
                ink: String(sheet.ink),
                marks: sheet.doc.marks,
                crop: c ? { x: c.x, y: c.y, width: c.width, height: c.height } : null,
                image: [sheet.imageWidth, sheet.imageHeight],
                canUndo: sheet.canUndo,
                canRedo: sheet.canRedo,
                edited: sheet.edited,
                dirty: dirty,
                typing: sheet.typing !== null,
                asking: ask === "close",
                askForever: ask === "forever",
                askDelete: askDelete,
                note: note,
                noteBad: noteBad,
                busy: busy,
                map: { x: o.x, y: o.y, scale: sheet.fit, vx: sheet.view.x, vy: sheet.view.y },
                buttons: b
            };
        }

        // ── Tools and style ──────────────────────────────────────────────

        function pickTool(t) {
            if (t === "crop" && sheet.tool !== "crop")
                lastTool = sheet.tool;
            sheet.setTool(t);
            if (t !== "crop")
                Screenshot.tool = t;
            root.forceActiveFocus();
        }

        // The crop as it was, and back to the tool before it.
        function cancelCrop() {
            sheet.cropDraft = sheet.doc.crop ?? sheet.full;
            pickTool(lastTool);
        }

        // For what's drawn next, and the mark picked.
        function setColor(c) {
            sheet.ink = c;
            Screenshot.ink = c;
            restyle();
        }

        function setSize(i) {
            sheet.size = i;
            Screenshot.size = i;
            restyle();
        }

        function setFill(on) {
            sheet.fill = on;
            Screenshot.fill = on;
            restyle();
        }

        function restyle() {
            const m = sheet.selectedMark;
            if (!m || sheet.tool !== "select")
                return;
            const c = Object.assign({}, m, {
                size: sheet.sizeFor(m.kind)
            });
            if (m.kind !== "pixelate")
                c.color = String(sheet.ink);
            if (m.kind === "rect" || m.kind === "ellipse" || m.kind === "text")
                c.fill = sheet.fill;
            if (c.color !== m.color || c.size !== m.size || c.fill !== m.fill)
                sheet.replace(m.id, c);
        }

        // Esc: out of the crop, then the mark picked, then the editor.
        function back() {
            if (sheet.cropping)
                cancelCrop();
            else if (sheet.selectedId >= 0)
                sheet.selectedId = -1;
            else
                requestClose();
        }

        // ── Saving ───────────────────────────────────────────────────────

        function requestClose() {
            if (busy)
                return;
            if (dirty && sheet.ready)
                ask = "close";
            else
                close();
        }

        function close() {
            ask = "";
            shown = 0;
            closeTimer.restart();
        }

        function fail(text) {
            busy = false;
            say(text, true);
        }

        function save() {
            if (busy || !sheet.ready)
                return;
            ask = "";
            sheet.finishTyping();
            if (sheet.cropping)
                pickTool(lastTool);
            const stem = root.stem, from = root.file, dir = root.dir, ext = root.ext;
            if (!stem) {
                say("It needs a name", true);
                nameField.forceActiveFocus();
                return;
            }
            const to = dir + "/" + stem + ext;
            const moving = to !== from;
            if (!moving && !sheet.edited) {
                close();
                return;
            }
            busy = true;
            const write = () => {
                if (!sheet.edited) {
                    Screenshot.moveTo(from, dir, stem, ext, code => {
                        if (code !== 0)
                            fail(code === 3 ? `There's already a ${stem}${ext}` : "Couldn't rename it");
                        else
                            saved();
                    });
                    return;
                }
                // Rendered whole into a hidden file beside it, then renamed
                // over it: the original is replaced by a finished file or
                // not at all.
                const tmp = `${dir}/.${stem}.anoshell-edit-${Date.now()}${ext}`;
                Screenshot.makeDir(dir, made => {
                    if (!made) {
                        fail(`Couldn't save it: no folder ${Screenshot.pretty(dir)}`);
                        return;
                    }
                    sheet.render(tmp, ok => {
                        if (!ok) {
                            Screenshot.removeFile(tmp);
                            fail("Couldn't save it (can the folder be written to?)");
                            return;
                        }
                        Screenshot.replaceWith(tmp, to, done => {
                            if (!done) {
                                Screenshot.removeFile(tmp);
                                fail("Couldn't save it");
                                return;
                            }
                            if (moving)
                                Screenshot.removeFile(from);
                            saved();
                        });
                    });
                });
            };
            // Gone underneath (deleted or moved by something else): said, and
            // nothing written in its place.
            Screenshot.fileExists(from, here => {
                if (!here) {
                    fail(`${Screenshot.nameOf(from)} was deleted or moved while it was open; nothing was saved`);
                    return;
                }
                if (!moving) {
                    write();
                    return;
                }
                Screenshot.fileExists(to, taken => {
                    if (!taken) {
                        write();
                        return;
                    }
                    fail(`There's already a ${stem}${ext}`);
                    nameField.forceActiveFocus();
                });
            });
        }

        function saved() {
            say("Saved", false);
            doneTimer.restart();
        }

        function copy() {
            if (busy || !sheet.ready)
                return;
            sheet.finishTyping();
            if (sheet.cropping)
                pickTool(lastTool);
            if (!sheet.edited) {
                busy = true;
                Screenshot.fileExists(root.file, here => {
                    busy = false;
                    if (!here) {
                        say(`${Screenshot.nameOf(root.file)} was deleted or moved while it was open`, true);
                        return;
                    }
                    Screenshot.copyFile(root.file, false);
                    say("Copied", false);
                });
                return;
            }
            busy = true;
            const out = Screenshot.dir + "/.clipboard.png";
            Screenshot.makeDir(Screenshot.dir, () => {
                sheet.render(out, ok => {
                    busy = false;
                    if (!ok) {
                        say("Couldn't copy it", true);
                        return;
                    }
                    Screenshot.copyFile(out, true);
                    say("Copied", false);
                });
            });
        }

        // To the trash, on the second click; with no trash, asked again.
        function remove() {
            if (busy)
                return;
            if (!askDelete) {
                askDelete = true;
                deleteTimer.restart();
                return;
            }
            askDelete = false;
            busy = true;
            Screenshot.trash(root.file, code => {
                busy = false;
                if (code === 4)
                    ask = "forever";
                else if (code !== 0)
                    say("Couldn't delete it", true);
                else
                    close();
            });
        }

        function removeForever() {
            ask = "";
            Screenshot.removeFile(root.file);
            close();
        }

        Timer {
            id: noteTimer
            interval: 2600
            onTriggered: root.note = ""
        }

        Timer {
            id: deleteTimer
            interval: 3000
            onTriggered: root.askDelete = false
        }

        // "Saved" shows for a moment before it closes.
        Timer {
            id: doneTimer
            interval: 450
            onTriggered: {
                root.busy = false;
                root.close();
            }
        }

        Timer {
            id: closeTimer
            interval: AnimationConfig.scaledDuration(260)
            onTriggered: Screenshot.closeEditor()
        }

        // ── Keys ─────────────────────────────────────────────────────────

        // Keys typed into the name or a text mark come here too, unless they
        // were theirs.
        Keys.onPressed: event => {
            const k = event.key;
            const ctrl = event.modifiers & Qt.ControlModifier;
            const shift = event.modifiers & Qt.ShiftModifier;
            if (ask) {
                if (k === Qt.Key_Escape)
                    ask = "";
                else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ask === "close")
                    save();
                event.accepted = true;
                return;
            }
            if (ctrl && k === Qt.Key_S) {
                save();
            } else if (nameField.activeFocus) {
                if (k !== Qt.Key_Escape)
                    return;
                root.forceActiveFocus();
            } else if (sheet.typing) {
                return;
            } else if (ctrl && k === Qt.Key_Z) {
                if (shift)
                    sheet.redo();
                else
                    sheet.undo();
            } else if (ctrl && k === Qt.Key_Y) {
                sheet.redo();
            } else if (ctrl && k === Qt.Key_C) {
                copy();
            } else if (k === Qt.Key_Delete || k === Qt.Key_Backspace) {
                sheet.removeSelected();
            } else if (k === Qt.Key_Escape) {
                back();
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                if (sheet.cropping)
                    pickTool(lastTool);
                else
                    save();
            } else if (k === Qt.Key_F2) {
                nameField.forceActiveFocus();
                nameField.selectAll();
            } else if (!ctrl && toolKeys[k] !== undefined) {
                pickTool(toolKeys[k]);
            } else if (!ctrl && k === Qt.Key_F) {
                setFill(!sheet.fill);
            } else if (!ctrl && k >= Qt.Key_1 && k <= Qt.Key_3) {
                setSize(k - Qt.Key_1);
            } else {
                return;
            }
            event.accepted = true;
        }

        // ── What's shown ─────────────────────────────────────────────────

        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colScrim
            opacity: 0.68 * root.shown

            // Clicks here go nowhere.
            MouseArea {
                anchors.fill: parent
                onPressed: root.forceActiveFocus()
            }
        }

        Sheet {
            id: sheet

            x: 24
            y: topBar.y + topBar.height + 14
            width: parent.width - 48
            height: toolBar.y - 34 - y
            opacity: root.shown
            scale: 1 - 0.03 * root.travel * (1 - root.shown)

            onTouched: root.forceActiveFocus()
            onTyped: root.forceActiveFocus()
        }

        StyledText {
            anchors.centerIn: sheet
            visible: !sheet.ready
            text: sheet.failed ? "Couldn't open " + Screenshot.pretty(root.file) : "Opening…"
            font.pixelSize: Appearance.font.pixelSize.normal
            color: "white"
            opacity: 0.8
        }

        // ── Above: the file ──────────────────────────────────────────────

        SurfaceMaterial {
            id: topBar

            surface: "screenshot"
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainer
            anchors.horizontalCenter: parent.horizontalCenter
            y: 16 - (1 - root.shown) * 24 * root.travel
            width: Math.min(parent.width - 32, topRow.implicitWidth + 32)
            height: 40 + 24
            opacity: root.shown

            RowLayout {
                id: topRow

                anchors.centerIn: parent
                height: 40
                spacing: 10

                MaterialSymbol {
                    text: "screenshot_region"
                    fill: 1
                    iconSize: 22
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    Layout.maximumWidth: 300
                    elide: Text.ElideLeft
                    text: Screenshot.pretty(root.dir) + "/"
                    color: Appearance.colors.colSubtext
                }

                // The name, without its extension.
                Rectangle {
                    Layout.preferredWidth: 340
                    Layout.preferredHeight: 34
                    radius: Appearance.rounding.small
                    color: nameField.activeFocus ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                    border.width: 1
                    border.color: root.noteBad && root.note ? Appearance.colors.colError : nameField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.IBeamCursor
                        onPressed: nameField.forceActiveFocus()
                    }

                    StyledTextInput {
                        id: nameField

                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: extLabel.left
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        onTextEdited: if (root.noteBad)
                            root.note = ""
                        onAccepted: root.save()
                    }

                    StyledText {
                        id: extLabel
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.ext
                        color: Appearance.colors.colSubtext
                    }
                }

                // How big it'll be saved.
                StyledText {
                    visible: sheet.ready
                    text: {
                        const r = sheet.doc.crop ?? sheet.full;
                        return Math.round(r.width) + " × " + Math.round(r.height);
                    }
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                Rectangle {
                    implicitWidth: 1
                    implicitHeight: 22
                    color: Appearance.colors.colOutlineVariant
                }

                RippleButtonWithIcon {
                    id: deleteButton
                    iconName: "delete"
                    buttonText: root.askDelete ? "Delete it?" : "Delete"
                    toggled: root.askDelete
                    onClicked: root.remove()
                }

                RippleButtonWithIcon {
                    id: copyButton
                    iconName: "content_copy"
                    buttonText: "Copy"
                    onClicked: root.copy()
                }

                RippleButtonWithIcon {
                    id: saveButton
                    Layout.minimumWidth: 92
                    iconName: root.note === "Saved" ? "check" : "save"
                    buttonText: root.busy ? "Saving…" : "Save"
                    toggled: true
                    enabled: sheet.ready && !root.busy
                    onClicked: root.save()
                }

                ToolButton {
                    id: closeButton
                    glyph: "close"
                    tip: "Close"
                    key: "Esc"
                    onClicked: root.requestClose()
                }
            }
        }

        // What's just happened: saved, copied, a name that's taken.
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: topBar.y + topBar.height + 10
            width: noteText.implicitWidth + 28
            height: 30
            radius: 15
            color: root.noteBad ? Appearance.colors.colError : Appearance.colors.colPrimary
            opacity: root.note ? 1 : 0
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation {
                    duration: AnimationConfig.scaledDuration(160)
                }
            }

            StyledText {
                id: noteText
                anchors.centerIn: parent
                text: root.note
                font.weight: Font.Medium
                color: root.noteBad ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
            }
        }

        // ── Below: the tools ─────────────────────────────────────────────

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            y: toolBar.y - height - 9
            width: Math.min(implicitWidth, parent.width - 48)
            elide: Text.ElideRight
            text: root.hints[sheet.tool] ?? ""
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: "white"
            opacity: 0.72 * root.shown
        }

        SurfaceMaterial {
            id: toolBar

            surface: "screenshot"
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainer
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height - 16 + (1 - root.shown) * 24 * root.travel
            width: Math.min(parent.width - 32, toolRow.implicitWidth + 32)
            height: 40 + 24
            opacity: root.shown

            Row {
                id: toolRow

                anchors.centerIn: parent
                height: 36
                spacing: 3

                Repeater {
                    id: toolRepeater
                    model: root.tools

                    ToolButton {
                        required property var modelData
                        glyph: modelData.glyph
                        tip: modelData.tip
                        key: modelData.key
                        active: sheet.tool === modelData.id
                        onClicked: root.pickTool(modelData.id)
                    }
                }

                Item {
                    width: 13
                    height: 36

                    Rectangle {
                        anchors.centerIn: parent
                        width: 1
                        height: 22
                        color: Appearance.colors.colOutlineVariant
                    }
                }

                // The colour, size and fill; while cropping, the crop's buttons.
                Row {
                    visible: !sheet.cropping
                    spacing: 3

                    ToolButton {
                        id: fillButton
                        glyph: "format_color_fill"
                        tip: "Fill boxes and ellipses, put text on a label"
                        key: "F"
                        active: sheet.fill
                        onClicked: root.setFill(!sheet.fill)
                    }

                    Repeater {
                        model: root.swatches

                        MouseArea {
                            id: swatch

                            required property string modelData
                            readonly property bool chosen: Qt.colorEqual(sheet.ink, modelData)

                            width: 28
                            height: 36
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setColor(modelData)

                            Rectangle {
                                anchors.centerIn: parent
                                visible: swatch.chosen
                                width: 28
                                height: 28
                                radius: 14
                                color: "transparent"
                                border.width: 2
                                border.color: Appearance.colors.colPrimary
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: swatch.chosen || swatch.containsMouse ? 20 : 18
                                height: width
                                radius: width / 2
                                color: swatch.modelData
                                border.width: 1
                                border.color: Qt.alpha(Appearance.colors.colOnLayer1, 0.3)
                            }
                        }
                    }

                    Item {
                        width: 9
                        height: 36
                    }

                    Repeater {
                        model: 3

                        MouseArea {
                            id: sizeButton

                            required property int index
                            readonly property bool chosen: sheet.size === index

                            width: 30
                            height: 36
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setSize(index)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 2
                                radius: Appearance.rounding.small
                                color: sizeButton.chosen ? Qt.alpha(Appearance.colors.colPrimary, 0.2) : sizeButton.containsMouse ? Appearance.colors.colLayer2Hover : "transparent"
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: [5, 9, 14][sizeButton.index]
                                height: width
                                radius: width / 2
                                color: sizeButton.chosen ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }

                Row {
                    visible: sheet.cropping
                    spacing: 6

                    RippleButtonWithIcon {
                        id: applyButton
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "check"
                        buttonText: "Apply"
                        toggled: true
                        onClicked: root.pickTool(root.lastTool)
                    }

                    RippleButtonWithIcon {
                        id: wholeButton
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "fit_screen"
                        buttonText: "Whole shot"
                        onClicked: sheet.cropDraft = sheet.full
                    }

                    RippleButtonWithIcon {
                        id: cancelCropButton
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "close"
                        buttonText: "Cancel"
                        onClicked: root.cancelCrop()
                    }
                }

                Item {
                    width: 13
                    height: 36

                    Rectangle {
                        anchors.centerIn: parent
                        width: 1
                        height: 22
                        color: Appearance.colors.colOutlineVariant
                    }
                }

                ToolButton {
                    id: undoButton
                    glyph: "undo"
                    tip: "Undo"
                    key: "Ctrl+Z"
                    enabled: sheet.canUndo
                    onClicked: sheet.undo()
                }

                ToolButton {
                    id: redoButton
                    glyph: "redo"
                    tip: "Redo"
                    key: "Ctrl+Shift+Z"
                    enabled: sheet.canRedo
                    onClicked: sheet.redo()
                }
            }
        }

        // ── Asked over everything: save first? delete for good? ──────────

        Item {
            anchors.fill: parent
            visible: root.ask !== ""

            Rectangle {
                anchors.fill: parent
                color: "#66000000"

                MouseArea {
                    anchors.fill: parent
                }
            }

            SurfaceMaterial {
                surface: "screenshot"
                radius: Appearance.rounding.normal
                color: Appearance.m3colors.m3surfaceContainer
                anchors.centerIn: parent
                width: 460
                height: askColumn.implicitHeight + 40

                ColumnLayout {
                    id: askColumn

                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 12

                    StyledText {
                        Layout.fillWidth: true
                        text: root.ask === "forever" ? "Delete it for good?" : "Save it first?"
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.larger
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: root.ask === "forever" ? "It couldn't go to the trash (gio or trash-cli), so deleting it can't be taken back."
                            : sheet.edited ? "What's drawn on it hasn't been saved yet." : "It hasn't been renamed to " + root.stem + root.ext + " yet."
                        color: Appearance.colors.colSubtext
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: 8
                        visible: root.ask === "close"

                        RippleButtonWithIcon {
                            id: discardButton
                            buttonText: "Discard"
                            iconName: "delete_sweep"
                            onClicked: root.close()
                        }

                        RippleButtonWithIcon {
                            id: keepButton
                            buttonText: "Keep editing"
                            onClicked: root.ask = ""
                        }

                        RippleButtonWithIcon {
                            id: askSaveButton
                            buttonText: "Save"
                            iconName: "save"
                            toggled: true
                            onClicked: root.save()
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: 8
                        visible: root.ask === "forever"

                        RippleButtonWithIcon {
                            buttonText: "Cancel"
                            onClicked: root.ask = ""
                        }

                        RippleButtonWithIcon {
                            id: foreverButton
                            buttonText: "Delete for good"
                            iconName: "delete_forever"
                            toggled: true
                            colBackgroundToggled: Appearance.colors.colError
                            colBackgroundToggledHover: Appearance.colors.colErrorHover
                            onClicked: root.removeForever()
                        }
                    }
                }
            }
        }
    }
}

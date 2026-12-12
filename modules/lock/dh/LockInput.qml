import QtQuick

// Ported from dhrruvsharma's quickshell config (modules/lock/LockInput.qml), GPL-3.0.
// Keyboard and click plumbing shared by every lock theme: an invisible
// TextInput mirrored into ctx.buffer (it keeps IME, compose and every keyboard
// layout working), plus a surface-wide MouseArea that re-focuses it. Declare it
// first in a theme so the theme's own controls stack above the catch-all
// MouseArea.
//
// Esc is left to the theme (`escapePressed`): close a menu, else clear the
// input. On an empty passcode Esc goes on to the shell (a preview ends), and
// Ctrl+Shift+Escape always does (the shell's switch to its built-in lock screen).
Item {
    id: li

    required property DhContext ctx
    // False for still thumbnails: never takes focus or clicks.
    property bool active: true

    signal escapePressed
    signal backgroundPressed

    function focusInput() {
        if (active)
            input.forceActiveFocus();
    }

    anchors.fill: parent

    Component.onCompleted: focusInput()

    MouseArea {
        anchors.fill: parent
        enabled: li.active
        hoverEnabled: li.active
        onPositionChanged: li.ctx.poke()
        onPressed: {
            li.ctx.poke();
            li.ctx.skip();
            li.backgroundPressed();
            li.focusInput();
        }
    }

    TextInput {
        id: input

        width: 1
        height: 1
        opacity: 0
        focus: li.active
        enabled: li.active
        echoMode: TextInput.Password
        passwordMaskDelay: 0
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhHiddenText
        readOnly: li.ctx.inputLocked
        selectByMouse: false

        onTextChanged: li.ctx.setBuffer(text)
        onAccepted: li.ctx.submit()
        onActiveFocusChanged: li.ctx.focused = activeFocus

        Keys.onPressed: event => {
            const c = li.ctx;
            c.poke();
            // A key held through resume must not type or submit (faillock).
            if (event.isAutoRepeat && event.key !== Qt.Key_Backspace) {
                event.accepted = true;
                return;
            }
            if (c.phase === "granted" || c.phase === "exiting") {
                c.skip();
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape) {
                const passOn = (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier);
                if (passOn || c.buffer.length === 0) {
                    event.accepted = false;
                } else {
                    li.escapePressed();
                    event.accepted = true;
                }
            }
        }

        Connections {
            target: li.ctx

            function onBufferChanged() {
                if (input.text !== li.ctx.buffer)
                    input.text = li.ctx.buffer;
            }
        }
    }
}

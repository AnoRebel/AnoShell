pragma Singleton
import QtQuick
import Quickshell
import qs.modules.lock.dh

// Ported from dhrruvsharma's quickshell config (modules/lock/LockTheme.qml's type), GPL-3.0.
// The Pause Menu's type: Orbitron for the display (the package's own copy, fonts/, its licence
// beside it; unmodified, as its Reserved Font Name asks) and JetBrains Mono for the HUD's text
// (shared, modules/lock/dh/fonts/; his "JetBrainsMono Nerd Font", whose icons come from Material
// Symbols here). LockTheme.font() prefers them. Qt keeps a loaded font for the rest of the session.
Singleton {
    readonly property FontLoader _display: FontLoader { source: "fonts/Orbitron.ttf" }
    readonly property JetBrainsMono _jetbrains: JetBrainsMono {}

    readonly property string display: LockTheme.font("Orbitron", LockTheme.display, _display)
    readonly property string mono: LockTheme.font("JetBrains Mono", LockTheme.mono, _jetbrains.regular)
}

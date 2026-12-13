pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.lock.dh

// Ported from dhrruvsharma's quickshell config (modules/lock/themes/observatory/Sky.qml's type),
// GPL-3.0. The almanac itself is shared (modules/lock/dh/Sky.qml); this is the Astrolabe's type:
// IM FELL English for the display, its small caps, EB Garamond for the book text, Marcellus SC
// engraved on the instrument, and the planets' and signs' symbols.
// The package's own copies (fonts/, licences beside them; the symbols are shared in dh/fonts/);
// LockTheme.font() prefers them. Qt keeps a loaded font for the rest of the session.
Singleton {
    readonly property FontLoader _display: FontLoader { source: "fonts/IMFellEnglish-Regular.ttf" }
    readonly property FontLoader _displayItalic: FontLoader { source: "fonts/IMFellEnglish-Italic.ttf" }
    readonly property FontLoader _caps: FontLoader { source: "fonts/IMFellEnglishSC-Regular.ttf" }
    readonly property FontLoader _book: FontLoader { source: "fonts/EBGaramond-Regular.ttf" }
    readonly property FontLoader _bookItalic: FontLoader { source: "fonts/EBGaramond-Italic.ttf" }
    readonly property FontLoader _engraved: FontLoader { source: "fonts/MarcellusSC-Regular.ttf" }
    readonly property AnoShellSymbols _symbols: AnoShellSymbols {}

    readonly property string display: LockTheme.font("IM FELL English", Appearance.font.family.reading, _display)
    readonly property string caps: LockTheme.font("IM FELL English SC", Appearance.font.family.reading, _caps)
    readonly property string book: LockTheme.font("EB Garamond", Appearance.font.family.reading, _book)
    readonly property string engraved: LockTheme.font("Marcellus SC", Appearance.font.family.title, _engraved)
    readonly property string symbols: LockTheme.font("AnoShell Symbols", Appearance.font.family.main, _symbols.regular)
}

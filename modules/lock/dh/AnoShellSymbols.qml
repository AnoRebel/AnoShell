import QtQuick

// AnoShell: the planets' and the zodiac's signs for dhrruvsharma's lock themes (GPL-3.0) that
// draw them (Summoning, Astrolabe). Noto Sans Symbols (OFL 1.1, no Reserved Font Name) instanced at
// 400 and cut to ☽☿♀♂♃♄ and ♈-♓, with ☉ from Noto Sans Symbols 2 merged in (fonts/OFL-NotoSans
// Symbols*.txt). Renamed "AnoShell Symbols", as the OFL asks of a modified font and so it never
// shares a family name with a system Noto Sans Symbols. Load it with the package:
//   readonly property AnoShellSymbols symbolFont: AnoShellSymbols {}
//   readonly property string symbols: LockTheme.font("AnoShell Symbols", Appearance.font.family.main, symbolFont.regular)
QtObject {
    readonly property FontLoader regular: FontLoader { source: "fonts/AnoShellSymbols-Regular.ttf" }
}

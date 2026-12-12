import QtQuick

// AnoShell: JetBrains Mono (OFL 1.1, fonts/OFL-JetBrainsMono.txt), the mono face of
// dhrruvsharma's lock themes (GPL-3.0) that name it (Neon City, Pause Menu): his "JetBrainsMono
// Nerd Font" without the icons, which come from Material Symbols. Instanced at 400 and 700 and cut
// to Latin. A package that wants it makes one of these, so it loads only with that package:
//   readonly property JetBrainsMono jetbrains: JetBrainsMono {}
//   readonly property string mono: LockTheme.font("JetBrains Mono", LockTheme.mono, jetbrains.regular)
QtObject {
    readonly property FontLoader regular: FontLoader { source: "fonts/JetBrainsMono-Regular.ttf" }
    readonly property FontLoader bold: FontLoader { source: "fonts/JetBrainsMono-Bold.ttf" }
}

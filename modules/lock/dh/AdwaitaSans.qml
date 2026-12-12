import QtQuick

// AnoShell: the Adwaita Sans that dhrruvsharma's zen and cosmos lock screens (GPL-3.0) use, from
// GNOME's adwaita-fonts (OFL 1.1, fonts/OFL-AdwaitaSans.txt), cut to Latin and the four weights
// they draw. A package that wants it makes one of these, so it loads only with that package:
//   readonly property AdwaitaSans adwaita: AdwaitaSans {}
//   readonly property string sans: LockTheme.font("Adwaita Sans", "sans-serif", adwaita.regular)
QtObject {
    readonly property FontLoader regular: FontLoader { source: "fonts/AdwaitaSans-Regular.ttf" }
    readonly property FontLoader extraLight: FontLoader { source: "fonts/AdwaitaSans-ExtraLight.ttf" }
    readonly property FontLoader light: FontLoader { source: "fonts/AdwaitaSans-Light.ttf" }
    readonly property FontLoader medium: FontLoader { source: "fonts/AdwaitaSans-Medium.ttf" }
}

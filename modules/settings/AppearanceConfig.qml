import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import "."

/**
 * Appearance settings — elaborate with color preview, bezel visualization,
 * animation controls, and wallpaper rotation config.
 */
ColumnLayout {
    id: appearanceRoot
    spacing: 16

    SettingsPageHeader {
        title: "Appearance"
        subtitle: "Look, theme and colours, bezel, animations, wallpaper rotation"
        configRoots: ["appearance", "background", "animations", "settings.softenWallpaper", "settings.style", "terminal", "niri", "desktopTheme"]
    }

    // Track the originally-selected theme so hover-preview can revert
    // when the cursor leaves a card without the user clicking. Captured
    // once on entry into the picker, restored on cancel/exit.
    readonly property string committedSource: Config.options?.appearance?.theme?.source ?? "materialYou"
    readonly property string committedStatic: Config.options?.appearance?.theme?.name ?? ""
    readonly property bool materialYou: committedSource === "materialYou"
    // Apps (GTK, Qt, terminals) take the wallpaper's or a static theme's colours; the fixed brand palette leaves them alone.
    readonly property bool appColorsFollow: !materialYou || (Config.options?.appearance?.theme?.colorMode ?? "") !== "fixed"
    // Colour picks (Wallpapers.pickColors): remembered per wallpaper, see appearance.colors.
    readonly property var _colors: Config.options?.appearance?.colors
    readonly property bool _separateDefaults: (_colors?.perWallpaper ?? true) && !(_colors?.pickSetsDefault ?? true)
    readonly property var modeChoices: [{ value: "dark", label: "Dark", icon: "dark_mode" }, { value: "light", label: "Light", icon: "light_mode" }]
    readonly property var schemeChoices: [
        { value: "tonal-spot", label: "Tonal spot", icon: "palette" }, { value: "vibrant", label: "Vibrant", icon: "flare" },
        { value: "expressive", label: "Expressive", icon: "brush" }, { value: "content", label: "Content", icon: "image" },
        { value: "fidelity", label: "Fidelity", icon: "photo_filter" }, { value: "fruit-salad", label: "Fruit salad", icon: "nutrition" },
        { value: "rainbow", label: "Rainbow", icon: "looks" }, { value: "neutral", label: "Neutral", icon: "tonality" },
        { value: "monochrome", label: "Monochrome", icon: "contrast" }]
    // Which wallpaper colour seeds the palette (matugen --prefer).
    readonly property var preferChoices: [
        { value: "saturation", label: "Vivid", icon: "water_drop" }, { value: "less-saturation", label: "Muted", icon: "blur_on" },
        { value: "darkness", label: "Darkest", icon: "dark_mode" }, { value: "lightness", label: "Lightest", icon: "light_mode" },
        { value: "value", label: "Brightest", icon: "brightness_high" }]

    // True while the user is hovering a non-selected theme card. Pinned
    // by mouse-enter, cleared on click (commits) or mouse-leave (reverts).
    property bool previewing: false
    property string previewingName: ""

    // Preview a theme without writing to the user delta. Sets
    // Appearance.previewTokens; both theme loaders defer to it for the
    // duration of the hover.
    function _previewTheme(name: string): void {
        const tokens = ThemeRegistry.themeContents ? ThemeRegistry.themeContents[name] : null
        if (!tokens) return
        Appearance.previewTokens = tokens
        previewing = true
        previewingName = name
    }

    // Clear the preview overlay. The active source (Material You or the
    // committed static theme) re-renders on the next tick.
    function _revertPreview(): void {
        if (!previewing) return
        Appearance.previewTokens = null
        previewing = false
        previewingName = ""
    }

    // Commit the previewed theme to the user delta. Clears previewTokens
    // synchronously *before* the disk write so there's no stale-overlay
    // tick.
    function _commitTheme(name: string): void {
        Appearance.previewTokens = null
        previewing = false
        previewingName = ""
        Config.setNestedValue("appearance.theme.source", "static")
        Config.setNestedValue("appearance.theme.name", name)
    }

    function _commitMaterialYou(): void {
        Appearance.previewTokens = null
        previewing = false
        previewingName = ""
        Config.setNestedValue("appearance.theme.source", "materialYou")
    }

    // ═══ Wallpaper engine ═══
    SettingsCard {
        icon: "wallpaper"
        title: "Wallpaper engine"
        subtitle: "Who draws the wallpaper; anod applies it either way (colours, hooks)"
        configKeys: ["background.engine", "background.video", "background.resize", "settings.softenWallpaper"]

        ConfigRow {
            label: "Engine"
            configKey: "background.engine"
            sublabel: (Config.options?.background?.engine ?? "awww") === "shell"
                ? "Experimental: transitions, GIFs and video drawn by the shell; video pauses under maximised windows"
                : "awww draws it (stills and GIFs)"
            ChoiceRow {
                model: [{ value: "awww", label: "awww", icon: "image" }, { value: "shell", label: "Shell (beta)", icon: "movie" }]
                current: Config.options?.background?.engine ?? "awww"
                onChose: value => Config.setNestedValue("background.engine", value)
            }
        }
        ConfigRow {
            label: "Fit"
            configKey: "background.resize"
            ChoiceRow {
                model: [{ value: "fit", label: "Fit", icon: "fit_screen" }, { value: "crop", label: "Fill", icon: "crop" }, { value: "stretch", label: "Stretch", icon: "open_in_full" }, { value: "no", label: "Center", icon: "filter_center_focus" }]
                current: Config.options?.background?.resize ?? "fit"
                onChose: value => { Config.setNestedValue("background.resize", value); Wallpapers.reshow(value) }
            }
        }
        ConfigSwitch {
            label: "Play video wallpapers on every screen"
            configKey: "background.video.allScreens"
            sublabel: "Off: only the screen you're using decodes it; the others show a still (much lighter)"
            enabled: (Config.options?.background?.engine ?? "awww") === "shell"
            checked: Config.options?.background?.video?.allScreens ?? false
            onCheckedChanged: Config.setNestedValue("background.video.allScreens", checked)
        }
        ConfigSwitch {
            label: "Soften the wallpaper under Settings"
            configKey: "settings.softenWallpaper"
            sublabel: "While Settings is open the wallpaper blurs a little (Shell engine) or dims (awww); windows, bar and pieces stay sharp"
            checked: Config.options?.settings?.softenWallpaper ?? true
            onCheckedChanged: Config.setNestedValue("settings.softenWallpaper", checked)
        }
    }

    // ═══ Desktop theme ═══
    SettingsCard {
        id: desktopThemeCard
        icon: "dashboard_customize"
        title: "Desktop theme"
        subtitle: "A whole-desktop look over your settings: HUD, Mainframe (terminal look), Neon Noir (cyberpunk neon), Broadsheet (newspaper look)"
        configKeys: ["desktopTheme"]

        readonly property var theme: DesktopThemes.current
        readonly property string effectLevel: Config.options?.desktopTheme?.screenEffect ?? "subtle"

        ConfigRow {
            label: "Theme"
            configKey: "desktopTheme.id"
            sublabel: "Windows, bar, desktop, clock, screen, lock screen and power menu change together. Your own settings are never overwritten: off brings back exactly what you had"
            ChoiceRow {
                model: [{ value: "", label: "None", icon: "block" }].concat(DesktopThemes.registry.list.map(e => ({ value: e.id, label: e.name, icon: e.manifest.icon || "wallpaper" })))
                current: DesktopThemes.selected
                onChose: value => Config.setNestedValue("desktopTheme.id", value)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !!desktopThemeCard.theme
            spacing: 12
            Image {
                Layout.preferredWidth: 160
                Layout.preferredHeight: 100
                source: DesktopThemes.packageDir && /^[A-Za-z0-9_.-]+$/.test(desktopThemeCard.theme?.preview ?? "") ? `file://${DesktopThemes.packageDir}/${desktopThemeCard.theme.preview}` : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 320
                asynchronous: true
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                opacity: 0.75
                text: `${desktopThemeCard.theme?.tagline ?? ""}. Your Look is paused while it's on and comes back unchanged. A setting it covers shows "Set by ${desktopThemeCard.theme?.name ?? ""}": a change still saves, and shows once the theme or that part is off.`
            }
        }
        StyledText {
            Layout.fillWidth: true
            visible: DesktopThemes.selected !== "" && DesktopThemes.active === ""
            wrapMode: Text.Wrap
            color: Appearance.m3colors.m3error
            text: `"${DesktopThemes.selected}" can't be used (${(DesktopThemes.registry.entries[DesktopThemes.selected] ? DesktopThemes.registry.errorsOf(DesktopThemes.selected) : ["no package of that id"]).join("; ")}), so no theme is on.`
        }

        Repeater {
            model: DesktopThemes.partList
            ConfigSwitch {
                required property var modelData
                readonly property string note: DesktopThemes.availability(modelData.id)
                visible: !!desktopThemeCard.theme
                label: modelData.name
                configKey: `desktopTheme.parts.${modelData.id}`
                sublabel: note || modelData.what
                enabled: !note.startsWith("not available")
                checked: Config.options?.desktopTheme?.parts?.[modelData.id] ?? true
                onCheckedChanged: Config.setNestedValue(`desktopTheme.parts.${modelData.id}`, checked)
            }
        }
        ConfigRow {
            visible: !!desktopThemeCard.theme?.screenEffect && DesktopThemes.availability("effect") === ""
            label: "Screen effect strength"
            configKey: "desktopTheme.screenEffect"
            sublabel: "The theme's grade over the whole screen. " + (desktopThemeCard.effectLevel === "off" ? "Off: your screen filter stays." : (desktopThemeCard.theme?.screenEffect?.[desktopThemeCard.effectLevel] ?? ""))
            ChoiceRow {
                model: [{ value: "subtle", label: "Subtle", icon: "blur_on" }, { value: "strong", label: "Strong", icon: "blur_circular" }, { value: "off", label: "Off", icon: "block" }]
                current: desktopThemeCard.effectLevel
                onChose: value => Config.setNestedValue("desktopTheme.screenEffect", value)
            }
        }
    }

    // ═══ Theme Source ═══
    // ═══ Look ═══
    SettingsCard {
        id: lookCard
        icon: "palette"
        title: "Look"
        subtitle: "The shell's visual identity: shape, material, texture, type and motion"
        configKeys: ["appearance.look", "appearance.familyLooks", "appearance.lookTextures", "appearance.glass", "appearance.border"]

        readonly property string chosen: Config.options?.appearance?.look ?? ""
        readonly property string familyDefault: Looks.familyDefaults[Looks.family] ?? "liquid"
        // Each look drawn in the shell's colours, or in a dark or a light
        // palette whatever mode the shell is in.
        property string scenePalette: "current"

        RowLayout {
            Layout.fillWidth: true
            StyledText { text: "Preview in"; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.7 }
            Item { Layout.fillWidth: true }
            Repeater {
                model: [{ v: "current", l: "Current" }, { v: "dark", l: "Dark" }, { v: "light", l: "Light" }]
                GroupButton {
                    required property var modelData
                    label: modelData.l
                    toggled: lookCard.scenePalette === modelData.v
                    onClicked: lookCard.scenePalette = modelData.v
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            // "Auto": the current panel family's default look.
            RippleButton {
                Layout.fillWidth: true; Layout.columnSpan: 2
                implicitHeight: 40
                buttonRadius: Appearance.rounding.small
                toggled: lookCard.chosen === ""
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                onClicked: Config.setNestedValue("appearance.look", "")
                contentItem: RowLayout {
                    spacing: 8
                    MaterialSymbol { Layout.leftMargin: 12; text: "auto_mode"; iconSize: 18 }
                    StyledText {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: `Auto — ${Looks.entries[lookCard.familyDefault]?.name ?? lookCard.familyDefault} (the ${Looks.family} layout's default)`
                    }
                }
            }

            Repeater {
                model: Looks.list
                SurfaceMaterial {
                    id: tile
                    required property var modelData
                    readonly property bool valid: modelData.errors.length === 0
                    readonly property bool active: Looks.activeId === modelData.id
                    surface: "settings"
                    Layout.fillWidth: true
                    implicitHeight: tileCol.implicitHeight + 24
                    radius: Math.round(14 * ((Looks.entries[modelData.id]?.look?.shape?.radiusScale) ?? 1))
                    color: active ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                    border.width: active ? 2 : 1
                    border.color: active ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                    opacity: valid ? 1 : 0.75

                    ColumnLayout {
                        id: tileCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 4
                        RowLayout {
                            spacing: 6
                            StyledText {
                                text: tile.modelData.name
                                font.pixelSize: Appearance.font.pixelSize.normal; font.weight: Font.DemiBold
                            }
                            StyledText {
                                visible: tile.modelData.source === "user"
                                text: "yours"; font.pixelSize: Appearance.font.pixelSize.smallest; opacity: 0.6
                            }
                            Item { Layout.fillWidth: true }
                            MaterialSymbol { visible: tile.active; text: "check_circle"; iconSize: 18; color: Appearance.colors.colPrimary }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: tile.valid
                            text: Looks.entries[tile.modelData.id]?.description ?? ""
                            wrapMode: Text.WordWrap; font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.7
                        }
                        MiniScene {
                            Layout.fillWidth: true
                            Layout.topMargin: 4
                            visible: tile.valid
                            look: Looks.entries[tile.modelData.id]?.look ?? ({})
                            tokens: lookCard.scenePalette === "dark" ? (ThemeRegistry.themeContents["ano-dark"] ?? ({}))
                                : lookCard.scenePalette === "light" ? (ThemeRegistry.themeContents["ano-light"] ?? ({})) : ({})
                        }
                        // Error badge: an invalid look is listed but can't be applied.
                        Rectangle {
                            visible: !tile.valid
                            Layout.fillWidth: true
                            implicitHeight: errText.implicitHeight + 10
                            radius: 6
                            color: Appearance.colors.colErrorContainer
                            StyledText {
                                id: errText
                                anchors { fill: parent; margins: 5 }
                                wrapMode: Text.WordWrap; font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnErrorContainer
                                text: "Can't apply: " + tile.modelData.errors.join("; ")
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: tile.valid
                        cursorShape: tile.valid ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                        onClicked: Config.setNestedValue("appearance.look", tile.modelData.id)
                    }
                }
            }
        }

        ConfigSwitch {
            label: "Glass"
            configKey: "appearance.glass.enable"
            sublabel: "Panels become tinted glass over the blur, with refraction and an edge light (any look). The tint thickens over bright wallpaper so text stays readable."
            checked: Config.options?.appearance?.glass?.enable ?? false
            onCheckedChanged: Config.setNestedValue("appearance.glass.enable", checked)
        }
        ConfigSlider {
            label: "Glass tint"
            configKey: "appearance.glass.tint"
            enabled: Glass.enabled
            from: 0.2; to: 0.95; stepSize: 0.05
            value: Config.options?.appearance?.glass?.tint ?? 0.55
            onValueChanged: Config.setNestedValue("appearance.glass.tint", Math.round(value * 100) / 100)
            valueText: `${Math.round(value * 100)}%`
        }
        ConfigSlider {
            label: "Edge light"
            configKey: "appearance.glass.edgeLight"
            enabled: Glass.enabled
            from: 0; to: 1; stepSize: 0.05
            value: Config.options?.appearance?.glass?.edgeLight ?? 0.6
            onValueChanged: Config.setNestedValue("appearance.glass.edgeLight", Math.round(value * 100) / 100)
            valueText: `${Math.round(value * 100)}%`
        }
        ConfigSlider {
            label: "Refraction"
            configKey: "appearance.glass.refraction"
            sublabel: Glass.refractionReason
            enabled: Glass.enabled && !Glass.refractionReason
            from: 0; to: 1; stepSize: 0.05
            value: Config.options?.appearance?.glass?.refraction ?? 0.5
            onValueChanged: Config.setNestedValue("appearance.glass.refraction", Math.round(value * 100) / 100)
            valueText: Glass.refractionReason ? "off" : `${Math.round(value * 100)}%`
        }

        ConfigSwitch {
            label: "Patterns on surfaces"
            configKey: "appearance.lookTextures"
            sublabel: "The look's pattern (caustics, paper grain, grid, clay light) on panels, pieces, the dock and the frame. Off: plain colour everywhere."
            checked: Config.options?.appearance?.lookTextures ?? true
            onCheckedChanged: Config.setNestedValue("appearance.lookTextures", checked)
        }

        ConfigSwitch {
            label: "Outlines"
            configKey: "appearance.border.enable"
            sublabel: "A thin border around the bar, dock, pill, sidebars and every panel; in connected mode one outline runs around the whole frame."
            checked: Config.options?.appearance?.border?.enable ?? true
            onCheckedChanged: Config.setNestedValue("appearance.border.enable", checked)
        }

        ConfigSlider {
            label: "Outline width"
            configKey: "appearance.border.width"
            sublabel: "Looks with a thicker stroke of their own keep it."
            enabled: Config.options?.appearance?.border?.enable ?? true
            from: 0.5; to: 4; stepSize: 0.5
            value: Config.options?.appearance?.border?.width ?? 1
            onValueChanged: Config.setNestedValue("appearance.border.width", Math.round(value * 2) / 2)
            valueText: `${value}px`
        }
    }

    // ═══ Corners ═══
    SettingsCard {
        id: cornersCard
        readonly property bool on: Config.options?.appearance?.radius?.enable ?? true
        icon: "rounded_corner"
        title: "Corners"
        subtitle: "How round everything is: one size for all, then per place"
        configKeys: ["appearance.radius"]

        ConfigSwitch {
            label: "Rounded corners"
            sublabel: "Off: square corners everywhere (pills and switches stay round)"
            configKey: "appearance.radius.enable"
            checked: cornersCard.on
            onCheckedChanged: Config.setNestedValue("appearance.radius.enable", checked)
        }
        ConfigSlider {
            label: "Roundness"
            sublabel: "Every corner, on top of the look's own shape"
            configKey: "appearance.radius.scale"
            enabled: cornersCard.on
            from: 0.25; to: 2; stepSize: 0.05
            value: Config.options?.appearance?.radius?.scale ?? 1
            onValueChanged: Config.setNestedValue("appearance.radius.scale", Math.round(value * 20) / 20)
            valueText: `${Math.round(value * 100)}%`
        }
        StyledText {
            Layout.topMargin: 8
            text: "By place (far left: follow the setting above)"
            font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.DemiBold
        }
        ConfigSlider {
            label: "Panels"
            sublabel: "Sidebars, Settings, search and the other panels"
            configKey: "appearance.radius.levels.panels"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.panels ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.panels", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
        ConfigSlider {
            label: "Popups and menus"
            sublabel: "Bar popups, tray menus, OSDs and notifications"
            configKey: "appearance.radius.levels.popups"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.popups ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.popups", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
        ConfigSlider {
            label: "Desktop pieces"
            sublabel: "Cards on the desktop"
            configKey: "appearance.radius.levels.widgets"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.widgets ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.widgets", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
        ConfigSlider {
            label: "Bar"
            sublabel: "The bar's own corners"
            configKey: "appearance.radius.levels.bar"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.bar ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.bar", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
        ConfigSlider {
            label: "Dock"
            sublabel: "The dock's background"
            configKey: "appearance.radius.levels.dock"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.dock ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.dock", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
        ConfigSlider {
            label: "App windows"
            sublabel: "Your compositor's window rounding (Hyprland, niri, mango)"
            configKey: "appearance.radius.levels.windows"
            enabled: cornersCard.on
            from: -1; to: 40; stepSize: 1
            value: Config.options?.appearance?.radius?.levels?.windows ?? -1
            onValueChanged: Config.setNestedValue("appearance.radius.levels.windows", Math.round(value))
            valueText: value < 0 ? "Auto" : `${Math.round(value)}px`
        }
    }

    // ═══ Theme Source ═══
    SettingsCard {
        id: themeFilterHost
        property string themeFilter: "all"
        icon: "auto_awesome"
        title: "Theme source"
        subtitle: "Dynamic Material You (wallpaper-derived) or pick a static theme"
        configKeys: ["appearance.theme", "appearance.colors.darkMode"]

        ConfigRow {
            label: "Source"
            configKey: "appearance.theme.source"
            sublabel: appearanceRoot.committedSource === "materialYou"
                ? "Dynamic — palette derived from the active wallpaper"
                : `Static — ${appearanceRoot.committedStatic || "(none selected)"}`

            RowLayout {
                spacing: 4
                Repeater {
                    model: ["materialYou", "static"]
                    RippleButton {
                        required property string modelData
                        implicitHeight: 28
                        buttonRadius: 8
                        toggled: appearanceRoot.committedSource === modelData
                        colBackgroundToggled: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"
                        contentItem: StyledText {
                            text: modelData === "materialYou" ? "Material You" : "Static"
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                        }
                        onClicked: {
                            if (modelData === "materialYou") appearanceRoot._commitMaterialYou()
                            else if (appearanceRoot.committedStatic.length > 0)
                                appearanceRoot._commitTheme(appearanceRoot.committedStatic)
                            else
                                Config.setNestedValue("appearance.theme.source", "static")
                        }
                    }
                }
            }
        }

        ConfigRow {
            label: "Colour mode"
            configKey: "appearance.theme.colorMode"
            visible: appearanceRoot.committedSource === "materialYou"
            sublabel: ({ dynamicAccent: "Wallpaper palette, with the AnoShell violet/teal accent for brand moments",
                         dynamic: "Wallpaper palette everywhere, accent included",
                         fixed: "The AnoShell palette; wallpaper changes leave colours (and app colours) alone" })[Config.options?.appearance?.theme?.colorMode ?? "dynamicAccent"] ?? ""
            ChoiceRow {
                model: [{ value: "dynamicAccent", label: "Wallpaper + accent", icon: "auto_awesome" }, { value: "dynamic", label: "Wallpaper", icon: "wallpaper" }, { value: "fixed", label: "Fixed", icon: "lock" }]
                current: Config.options?.appearance?.theme?.colorMode ?? "dynamicAccent"
                onChose: value => Config.setNestedValue("appearance.theme.colorMode", value)
            }
        }

        ConfigRow {
            label: "Shell mode"
            configKey: "appearance.colors.darkMode"
            sublabel: appearanceRoot.materialYou ? "Dark or light shell; the wallpaper palette is regenerated in the new mode" : "Dark or light variant of the theme"
            ChoiceRow {
                model: appearanceRoot.modeChoices
                current: appearanceRoot.materialYou ? Wallpapers.scheme.mode : ((appearanceRoot._colors?.darkMode ?? true) ? "dark" : "light")
                onChose: value => Wallpapers.pickColors({ mode: value })
            }
        }

        ConfigRow {
            label: "Apps"
            configKey: "appearance.theme.appColorScheme"
            sublabel: "Light or dark for your apps (GTK, and Qt apps via the portal), independent of the shell"
            ChoiceRow {
                model: [{ value: "follow", label: "Follow shell", icon: "sync" }, { value: "light", label: "Light", icon: "light_mode" }, { value: "dark", label: "Dark", icon: "dark_mode" }]
                current: Config.options?.appearance?.theme?.appColorScheme ?? "follow"
                onChose: value => Config.setNestedValue("appearance.theme.appColorScheme", value)
            }
        }
        ConfigSwitch {
            label: "Colour GTK apps"
            configKey: "appearance.theme.gtk"
            visible: appearanceRoot.appColorsFollow
            sublabel: "GTK 3 and 4 (libadwaita) apps opened from now on use the palette; your own gtk.css rules are kept"
            checked: Config.options?.appearance?.theme?.gtk ?? true
            onCheckedChanged: if (checked !== (Config.options?.appearance?.theme?.gtk ?? true)) {
                Config.setNestedValue("appearance.theme.gtk", checked)
                Wallpapers.refreshGtk()
            }
        }
        ConfigRow {
            label: "Qt apps"
            configKey: "appearance.theme.qt"
            visible: appearanceRoot.appColorsFollow
            sublabel: (Config.options?.appearance?.theme?.qt ?? "palette") === "palette"
                ? "Breeze (or Fusion) on the palette: open apps change colour with the wallpaper (needs qt6ct)"
                : (Config.options?.appearance?.theme?.qt ?? "palette") === "kvantum"
                ? "Kvantum's shapes, palette colours for text and backgrounds: apps get them when they next start (needs qt6ct and Kvantum)"
                : "Qt apps are left alone"
            ChoiceRow {
                model: [{ value: "palette", label: "Live palette", icon: "sync" },
                        { value: "kvantum", label: "Kvantum", icon: "palette" },
                        { value: "off", label: "Off", icon: "block" }]
                current: Config.options?.appearance?.theme?.qt ?? "palette"
                onChose: value => { Config.setNestedValue("appearance.theme.qt", value); qtSoon.restart() }
            }
            // after the config is on disk: the script reads it from there
            Timer { id: qtSoon; interval: 1000; onTriggered: StaticThemeLoader.refreshApps() }
        }
        Repeater {
            model: [{ key: "kitty", label: "Colour kitty", sub: "Running windows change too" },
                    { key: "ghostty", label: "Colour Ghostty", sub: "Running windows reload their config" },
                    { key: "foot", label: "Colour foot", sub: "New windows; a foot server keeps its colours until it restarts" },
                    { key: "alacritty", label: "Colour Alacritty", sub: "Running windows change too, but colours or an import list of your own in alacritty.toml win" }]
            delegate: ConfigSwitch {
                required property var modelData
                label: modelData.label
                configKey: `appearance.theme.terminals.${modelData.key}`
                visible: appearanceRoot.appColorsFollow
                sublabel: `${modelData.sub}. Adds one marked include line to its config; off takes it out again`
                checked: Config.options?.appearance?.theme?.terminals?.[modelData.key] ?? true
                onCheckedChanged: if (checked !== (Config.options?.appearance?.theme?.terminals?.[modelData.key] ?? true)) {
                    Config.setNestedValue(`appearance.theme.terminals.${modelData.key}`, checked)
                    qtSoon.restart()
                }
            }
        }

        // ─── Theme grid (visible only when source = static or while previewing) ───
        // Dark / light / all: a filter over the grid (not saved).
        ButtonGroup {
            visible: appearanceRoot.committedSource === "static" || appearanceRoot.previewing
            buttons: [
                GroupButton { label: "All"; toggled: themeFilterHost.themeFilter === "all"; onClicked: themeFilterHost.themeFilter = "all" },
                GroupButton { label: "Dark"; toggled: themeFilterHost.themeFilter === "dark"; onClicked: themeFilterHost.themeFilter = "dark" },
                GroupButton { label: "Light"; toggled: themeFilterHost.themeFilter === "light"; onClicked: themeFilterHost.themeFilter = "light" }
            ]
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: visible ? grid.implicitHeight + 16 : 0
            visible: appearanceRoot.committedSource === "static" || appearanceRoot.previewing

            // Two-column grid of theme cards. Hover previews; click commits.
            GridLayout {
                id: grid
                anchors.fill: parent
                anchors.topMargin: 8
                columns: 2
                columnSpacing: 8
                rowSpacing: 8

                Repeater {
                    model: themeFilterHost.themeFilter === "all" ? ThemeRegistry.themes
                        : ThemeRegistry.themes.filter(t => t.darkmode === (themeFilterHost.themeFilter === "dark"))

                    Rectangle {
                        required property var modelData
                        readonly property string themeName: modelData.name
                        readonly property bool isCommitted:
                            appearanceRoot.committedSource === "static"
                            && appearanceRoot.committedStatic === themeName
                        readonly property bool isPreviewing:
                            appearanceRoot.previewing
                            && appearanceRoot.previewingName === themeName

                        Layout.fillWidth: true
                        Layout.preferredHeight: cellCol.implicitHeight + 16
                        radius: Appearance?.rounding.small ?? 8
                        color: themeMa.containsMouse
                            ? (Appearance?.colors.colLayer2 ?? "#3a3845")
                            : (Appearance?.colors.colLayer1 ?? "#2b2930")
                        border.width: (isCommitted || isPreviewing) ? 2 : 1
                        border.color: isCommitted
                            ? (Appearance?.colors.colPrimary ?? "#a6e3a1")
                            : isPreviewing
                                ? (Appearance?.colors.colSecondary ?? "#cba6f7")
                                : (Appearance?.colors.colOutlineVariant ?? "#44444466")
                        Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(120) } }
                        Behavior on border.color { ColorAnimation { duration: AnimationConfig.scaledDuration(120) } }

                        ColumnLayout {
                            id: cellCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            // Header: name + dark/light + source badge
                            RowLayout {
                                spacing: 6
                                StyledText {
                                    text: modelData.displayName
                                    font.pixelSize: Appearance.font.pixelSize.smallie
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: modelData.source === "user"
                                    radius: 4
                                    color: Appearance?.colors.colTertiaryContainer ?? "#5a4a3a"
                                    implicitWidth: userBadge.implicitWidth + 8
                                    implicitHeight: userBadge.implicitHeight + 4
                                    StyledText {
                                        id: userBadge
                                        anchors.centerIn: parent
                                        text: "user"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                    }
                                }
                                MaterialSymbol {
                                    text: modelData.darkmode ? "dark_mode" : "light_mode"
                                    iconSize: 14
                                    color: modelData.darkmode
                                        ? Qt.rgba(1, 1, 1, 0.55)
                                        : Qt.rgba(1, 0.85, 0.4, 0.85)
                                }
                            }

                            // The theme drawn in its own colours, in the current look.
                            MiniScene {
                                Layout.fillWidth: true
                                tokens: ThemeRegistry.themeContents[modelData.name] ?? ({ primary: modelData.primary,
                                    background: modelData.surface, surface_container: modelData.surfaceContainer,
                                    outline_variant: modelData.outline })
                                look: Looks.current
                            }

                            // Description
                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.description
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                opacity: 0.6
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: themeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                if (!parent.isCommitted) appearanceRoot._previewTheme(parent.themeName)
                            }
                            onExited: {
                                if (appearanceRoot.previewing
                                    && appearanceRoot.previewingName === parent.themeName)
                                    appearanceRoot._revertPreview()
                            }
                            onClicked: appearanceRoot._commitTheme(parent.themeName)
                        }
                    }
                }
            }
        }

        NoticeBox {
            visible: appearanceRoot.committedSource === "static" && ThemeRegistry.count === 0
            text: "No themes found. Bundled themes live in assets/themes/. Drop additional .json files into ~/.config/anoshell/themes/ to add your own."
            iconName: "info"
        }

        NoticeBox {
            visible: appearanceRoot.previewing
            text: `Previewing "${appearanceRoot.previewingName}". Click a card to apply, or move the cursor away to revert.`
            iconName: "preview"
        }
    }

    // ═══ niri blur (anod's managed file) ═══
    SettingsCard {
        visible: CompositorService.compositor === "niri"
        icon: "blur_on"
        title: "niri blur"
        subtitle: "How translucent windows, popups and the shell's surfaces blur on niri"
        configKeys: ["niri"]
        ConfigSwitch {
            label: "Xray"
            configKey: "niri.xray"
            sublabel: "On: they show only the blurred wallpaper (cheapest). Off: they blur what is really behind them, other windows and desktop pieces, at some GPU cost. Through anod's managed file (include ano-managed.kdl); niri reloads it at once"
            checked: Config.options?.niri?.xray ?? true
            onCheckedChanged: if (checked !== (Config.options?.niri?.xray ?? true)) Config.setNestedValue("niri.xray", checked)
        }
    }

    // ═══ Terminal look ═══
    SettingsCard {
        id: termCard
        icon: "terminal"
        title: "Terminal look"
        subtitle: "Background, blur, padding and cursor for kitty, foot, Ghostty and Alacritty, and a prompt in the palette's colours"
        configKeys: ["terminal"]
        readonly property var tc: Config.options?.terminal ?? ({})
        readonly property bool on: tc.enable ?? false

        ConfigSwitch {
            label: "Manage terminal looks"
            configKey: "terminal.enable"
            sublabel: "Adds one marked include to each terminal's config (backed up once); off takes it out again"
            checked: termCard.on
            onCheckedChanged: if (checked !== termCard.on) Config.setNestedValue("terminal.enable", checked)
        }
        Repeater {
            model: [{ key: "kitty", label: "kitty", sub: "Running windows change too" },
                    { key: "ghostty", label: "Ghostty", sub: "Running windows reload their config" },
                    { key: "alacritty", label: "Alacritty", sub: "Running windows reload it; your own alacritty.toml values win over these" },
                    { key: "foot", label: "foot", sub: "New windows" }]
            delegate: ConfigSwitch {
                required property var modelData
                visible: termCard.on
                label: modelData.label
                configKey: `terminal.apps.${modelData.key}`
                sublabel: modelData.sub
                checked: termCard.tc.apps?.[modelData.key] ?? true
                onCheckedChanged: if (checked !== (termCard.tc.apps?.[modelData.key] ?? true)) Config.setNestedValue(`terminal.apps.${modelData.key}`, checked)
            }
        }
        ConfigRow {
            label: "Background"
            configKey: "terminal.background"
            visible: termCard.on
            ChoiceRow {
                model: [{ value: "solid", label: "Solid", icon: "square" }, { value: "translucent", label: "Translucent", icon: "opacity" },
                        { value: "clear", label: "Clear", icon: "check_box_outline_blank" }]
                current: termCard.tc.background ?? "translucent"
                onChose: value => Config.setNestedValue("terminal.background", value)
            }
        }
        ConfigSlider {
            label: "Opacity"
            configKey: "terminal.opacity"
            visible: termCard.on && (termCard.tc.background ?? "translucent") === "translucent"
            from: 0.3; to: 1; stepSize: 0.05
            value: termCard.tc.opacity ?? 0.85
            onValueChanged: Config.setNestedValue("terminal.opacity", Math.round(value * 100) / 100)
            valueText: `${Math.round(value * 100)}%`
        }
        ConfigSwitch {
            label: "Blur behind"
            configKey: "terminal.blur"
            visible: termCard.on && (termCard.tc.background ?? "translucent") !== "solid"
            enabled: CompositorService.supports.windowBlur ?? false
            sublabel: !(CompositorService.supports.windowBlur ?? false) ? "This compositor can't blur windows"
                : CompositorService.compositor === "hyprland" ? "Hyprland blurs translucent windows while its own blur is on; turning this off needs anod's managed file in your config and applies after Hyprland reloads it"
                : "Through anod's managed file (niri 26.04 or newer; include ano-managed.kdl)"
            checked: termCard.tc.blur ?? true
            onCheckedChanged: if (checked !== (termCard.tc.blur ?? true)) Config.setNestedValue("terminal.blur", checked)
        }
        ConfigSlider {
            label: "Padding"
            configKey: "terminal.padding"
            visible: termCard.on
            from: 0; to: 32; stepSize: 1
            value: termCard.tc.padding ?? 12
            onValueChanged: Config.setNestedValue("terminal.padding", Math.round(value))
            valueText: `${Math.round(value)} px`
        }
        FontPickerRow {
            label: "Font"
            configKey: "terminal.font.family"
            visible: termCard.on
            mono: true; allowEmpty: true
            placeholder: "The terminal's own"
            sublabel: "Fixed-width fonts only; empty keeps each terminal's own (the shell's UI font is separate)"
            value: termCard.tc.font?.family ?? ""
            onChosen: family => Config.setNestedValue("terminal.font.family", family)
        }
        ConfigSlider {
            label: "Font size"
            configKey: "terminal.font.size"
            visible: termCard.on
            from: 5; to: 32; stepSize: 0.5
            value: (termCard.tc.font?.size ?? 0) || 5
            onValueChanged: {
                const v = value < 6 ? 0 : Math.round(value * 2) / 2
                if (v !== (termCard.tc.font?.size ?? 0)) Config.setNestedValue("terminal.font.size", v)
            }
            valueText: value < 6 ? "Own" : `${Math.round(value * 2) / 2} pt`
        }
        ConfigRow {
            label: "Cursor"
            configKey: "terminal.cursor"
            visible: termCard.on
            ChoiceRow {
                model: [{ value: "block", label: "Block", icon: "rectangle" }, { value: "beam", label: "Beam", icon: "text_select_start" },
                        { value: "underline", label: "Underline", icon: "format_underlined" }]
                current: termCard.tc.cursor ?? "beam"
                onChose: value => Config.setNestedValue("terminal.cursor", value)
            }
        }
        ConfigRow {
            label: "Prompt"
            configKey: "terminal.prompt"
            sublabel: "Prompt style in the palette's colours: " + ((termCard.tc.prompt ?? "own") === "own" ? "your own prompt is left alone"
                : `one marked line in ${(termCard.tc.shells ?? []).length ? termCard.tc.shells.join(", ") : "your login shell"}'s rc file; new sessions get it (Starship draws it when installed)`)
            ChoiceRow {
                model: [{ value: "own", label: "Your own", icon: "person" }, { value: "segments", label: "Segments", icon: "view_week" },
                        { value: "minimal", label: "Minimal", icon: "chevron_right" }]
                current: termCard.tc.prompt ?? "own"
                onChose: value => Config.setNestedValue("terminal.prompt", value)
            }
        }
        ConfigRow {
            label: "Prompt shells"
            configKey: "terminal.shells"
            visible: (termCard.tc.prompt ?? "own") !== "own"
            sublabel: "None picked: your login shell"
            ChoiceRow {
                model: [{ value: "zsh", label: "zsh", icon: "terminal" }, { value: "bash", label: "bash", icon: "terminal" }, { value: "fish", label: "fish", icon: "terminal" }]
                current: Array.from(termCard.tc.shells ?? [])
                onChose: value => {
                    const cur = Array.from(termCard.tc.shells ?? [])
                    Config.setNestedValue("terminal.shells", cur.includes(value) ? cur.filter(s => s !== value) : cur.concat([value]))
                }
            }
        }
    }

    // ═══ Theme studio ═══
    ThemeStudioCard { schemeChoices: appearanceRoot.schemeChoices }

    // ═══ Wallpaper colours ═══
    // One bordered box per option, so each reads as its own section.
    component OptionGroup: Rectangle {
        default property alias content: groupCol.data
        Layout.fillWidth: true
        implicitHeight: groupCol.implicitHeight + 24
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer2
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        ColumnLayout {
            id: groupCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10
        }
    }
    SettingsCard {
        icon: "colorize"
        title: "Wallpaper colours"
        subtitle: "How the palette is made from the wallpaper; picks can be remembered per wallpaper"
        configKeys: ["appearance.colors"]
        visible: appearanceRoot.materialYou

        OptionGroup {
            ConfigRow {
                label: "Colours from"
                configKey: "appearance.colors.from"
                sublabel: ({ last: "The wallpaper you set last, on any monitor",
                             monitor: "One monitor's wallpaper; the others don't change the colours",
                             focused: "The focused monitor's wallpaper; colours change as focus moves (app themes are redone each time)" })[appearanceRoot._colors?.from ?? "last"] ?? ""
            }
            ChoiceRow {
                Layout.fillWidth: true
                model: [{ value: "last", label: "Last set", icon: "history" }, { value: "monitor", label: "One monitor", icon: "monitor" },
                        { value: "focused", label: "Focused monitor", icon: "center_focus_strong" }]
                current: appearanceRoot._colors?.from ?? "last"
                onChose: value => {
                    if (value === "monitor" && !(appearanceRoot._colors?.monitor ?? ""))
                        Config.setNestedValue("appearance.colors.monitor", Quickshell.screens[0]?.name ?? "")
                    Config.setNestedValue("appearance.colors.from", value)
                }
            }
            ChoiceRow {
                Layout.fillWidth: true
                visible: (appearanceRoot._colors?.from ?? "last") === "monitor"
                model: Quickshell.screens.map(sc => ({ value: sc.name, label: sc.name, icon: "desktop_windows" }))
                current: appearanceRoot._colors?.monitor || (Quickshell.screens[0]?.name ?? "")
                onChose: value => Config.setNestedValue("appearance.colors.monitor", value)
            }
        }
        OptionGroup {
            ConfigRow {
                label: "Scheme"
                configKey: "appearance.colors.schemeType"
                sublabel: "How the wallpaper's colour is turned into a palette (Material You variant)"
            }
            ChoiceRow {
                Layout.fillWidth: true
                model: appearanceRoot.schemeChoices
                current: Wallpapers.scheme.schemeType
                onChose: value => Wallpapers.pickColors({ schemeType: value })
            }
        }
        OptionGroup {
            ConfigRow {
                label: "Source colour"
                configKey: "appearance.colors.prefer"
                sublabel: "Which of the wallpaper's colours the palette starts from"
            }
            ChoiceRow {
                Layout.fillWidth: true
                model: appearanceRoot.preferChoices
                current: Wallpapers.scheme.prefer
                onChose: value => Wallpapers.pickColors({ prefer: value })
            }
        }
        OptionGroup {
            ConfigSwitch {
                label: "Remember per wallpaper"
                configKey: "appearance.colors.perWallpaper"
                sublabel: "Mode, scheme and source colour picked for a wallpaper come back with it"
                checked: appearanceRoot._colors?.perWallpaper ?? true
                onCheckedChanged: Config.setNestedValue("appearance.colors.perWallpaper", checked)
            }
            ConfigRow {
                label: "This wallpaper"
                visible: appearanceRoot._colors?.perWallpaper ?? true
                sublabel: (Wallpapers.scheme.image ? Wallpapers.scheme.image.split("/").pop() + " · " : "")
                    + (Wallpapers.scheme.custom ? "uses its own picks" : "uses the defaults")
                RippleButton {
                    implicitHeight: 32
                    buttonRadius: 8
                    enabled: Wallpapers.scheme.custom
                    opacity: enabled ? 1 : 0.4
                    colBackground: Appearance.colors.colSecondaryContainer
                    contentItem: StyledText {
                        text: "Reset to defaults"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                    }
                    onClicked: Wallpapers.resetColors()
                }
            }
            ConfigSwitch {
                label: "Picks set the default"
                configKey: "appearance.colors.pickSetsDefault"
                visible: appearanceRoot._colors?.perWallpaper ?? true
                sublabel: "Wallpapers without their own picks follow your last one"
                checked: appearanceRoot._colors?.pickSetsDefault ?? true
                onCheckedChanged: Config.setNestedValue("appearance.colors.pickSetsDefault", checked)
            }
        }
        // Defaults on their own (picks no longer change them).
        OptionGroup {
            visible: appearanceRoot._separateDefaults
            ConfigRow {
                label: "Defaults for other wallpapers"
                sublabel: "Used by wallpapers without picks of their own"
            }
            ConfigRow {
                label: "Mode"
                configKey: "appearance.colors.darkMode"
                ChoiceRow {
                    model: appearanceRoot.modeChoices
                    current: (appearanceRoot._colors?.darkMode ?? true) ? "dark" : "light"
                    onChose: value => Wallpapers.setDefaultColors({ mode: value })
                }
            }
            ConfigRow { label: "Scheme"; configKey: "appearance.colors.schemeType" }
            ChoiceRow {
                Layout.fillWidth: true
                model: appearanceRoot.schemeChoices
                current: appearanceRoot._colors?.schemeType ?? "tonal-spot"
                onChose: value => Wallpapers.setDefaultColors({ schemeType: value })
            }
            ConfigRow { label: "Source colour"; configKey: "appearance.colors.prefer" }
            ChoiceRow {
                Layout.fillWidth: true
                model: appearanceRoot.preferChoices
                current: appearanceRoot._colors?.prefer ?? "saturation"
                onChose: value => Wallpapers.setDefaultColors({ prefer: value })
            }
        }
    }

    // ═══ Theme Colors ═══
    SettingsCard {
        icon: "palette"
        title: "Theme Colors"
        subtitle: "Live color swatches from the active palette"
        configKeys: ["appearance.colors"]
        collapsible: true
        expanded: false

        // Live color swatch grid
        GridLayout {
            Layout.fillWidth: true
            columns: 6; columnSpacing: 6; rowSpacing: 6

            Repeater {
                model: [
                    { name: "Primary", color: Appearance?.colors.colPrimary ?? "#65558F" },
                    { name: "On Primary", color: Appearance?.m3colors.m3onPrimary ?? "white" },
                    { name: "Secondary", color: Appearance?.colors.colSecondaryContainer ?? "#E8DEF8" },
                    { name: "Background", color: Appearance?.m3colors.m3background ?? "#1C1B1F" },
                    { name: "Surface", color: Appearance?.colors.colLayer0 ?? "#1C1B1F" },
                    { name: "Error", color: Appearance?.m3colors.m3error ?? "#BA1A1A" },
                    { name: "Layer 1", color: Appearance?.colors.colLayer1 ?? "#E5E1EC" },
                    { name: "Layer 2", color: Appearance?.colors.colLayer2 ?? "#2B2930" },
                    { name: "On Surface", color: Appearance?.m3colors.m3onBackground ?? "#E6E1E5" },
                    { name: "Outline", color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5" },
                    { name: "Tooltip", color: Appearance?.colors.colTooltip ?? "#3C4043" },
                    { name: "Shadow", color: Appearance?.colors.colShadow ?? "#000000" },
                ]

                ColumnLayout {
                    required property var modelData
                    spacing: 2

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 6
                        color: modelData.color
                        border.width: 1
                        border.color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton   // hover only (its tooltip)
                            StyledToolTip { text: `${modelData.name}\n${modelData.color}` }
                        }
                    }
                    StyledText {
                        text: modelData.name
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        opacity: 0.4
                        Layout.alignment: Qt.AlignHCenter
                        elide: Text.ElideRight
                        Layout.maximumWidth: parent.width
                    }
                }
            }
        }

        NoticeBox {
            text: "Colors are auto-generated from your wallpaper using Material You. To override, edit the theme JSON or add custom colors in config.json."
            iconName: "auto_awesome"
        }
    }

    // ═══ Fonts ═══
    SettingsCard {
        icon: "font_download"
        title: "Fonts"
        subtitle: "Font families used across the shell — pick from installed fonts"
        configKeys: ["appearance.fonts"]
        expanded: false

        FontPickerRow {
            label: "Main font"
            configKey: "appearance.fonts.main"
            sublabel: "Primary UI text"
            value: Config.options?.appearance?.fonts?.main ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.main", v)
        }
        FontPickerRow {
            label: "Title font"
            sublabel: "Headings and large labels"
            value: Config.options?.appearance?.fonts?.title ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.title", v)
        }
        FontPickerRow {
            label: "Numbers font"
            sublabel: "Clock, percentages, counters"
            value: Config.options?.appearance?.fonts?.numbers ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.numbers", v)
        }
        FontPickerRow {
            label: "Monospace font"
            sublabel: "Code, mono readouts (network speed, etc.)"
            value: Config.options?.appearance?.fonts?.monospace ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.monospace", v)
        }
        FontPickerRow {
            label: "Reading font"
            sublabel: "Long-form text (AI chat, notes)"
            value: Config.options?.appearance?.fonts?.reading ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.reading", v)
        }
        FontPickerRow {
            label: "Expressive font"
            sublabel: "Stylized headings and accents"
            value: Config.options?.appearance?.fonts?.expressive ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.expressive", v)
        }

        ConfigSlider {
            label: "Text size"
            sublabel: "Every text in the shell"
            configKey: "appearance.fonts.scale"
            from: 0.8; to: 1.4; stepSize: 0.05
            value: Config.options?.appearance?.fonts?.scale ?? 1
            onValueChanged: Config.setNestedValue("appearance.fonts.scale", Math.round(value * 20) / 20)
            valueText: `${Math.round(value * 100)}%`
        }
        StyledText {
            Layout.topMargin: 8
            text: "By place"
            font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.DemiBold
        }
        FontPickerRow {
            label: "Bar font"
            sublabel: "Empty: the main font"
            allowEmpty: true; placeholder: "Main font"
            configKey: "appearance.fonts.levels.bar"
            value: Config.options?.appearance?.fonts?.levels?.bar ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.levels.bar", v)
        }
        FontPickerRow {
            label: "Panels font"
            sublabel: "Empty: the main font"
            allowEmpty: true; placeholder: "Main font"
            configKey: "appearance.fonts.levels.panels"
            value: Config.options?.appearance?.fonts?.levels?.panels ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.levels.panels", v)
        }
        FontPickerRow {
            label: "Popups and menus font"
            sublabel: "Empty: the main font"
            allowEmpty: true; placeholder: "Main font"
            configKey: "appearance.fonts.levels.popups"
            value: Config.options?.appearance?.fonts?.levels?.popups ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.levels.popups", v)
        }
        FontPickerRow {
            label: "Desktop pieces font"
            sublabel: "Empty: the main font"
            allowEmpty: true; placeholder: "Main font"
            configKey: "appearance.fonts.levels.widgets"
            value: Config.options?.appearance?.fonts?.levels?.widgets ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.levels.widgets", v)
        }
        FontPickerRow {
            label: "Dock font"
            sublabel: "Empty: the main font"
            allowEmpty: true; placeholder: "Main font"
            configKey: "appearance.fonts.levels.dock"
            value: Config.options?.appearance?.fonts?.levels?.dock ?? ""
            onChosen: v => Config.setNestedValue("appearance.fonts.levels.dock", v)
        }

        NoticeBox {
            visible: !FontService.ready
            text: "Scanning installed fonts…"
            iconName: "hourglass_empty"
        }
    }

    // ═══ Extra Background Tint ═══
    SettingsCard {
        icon: "tonality"
        title: "Background Tint"
        subtitle: "Apply extra color tinting to layer backgrounds"
        configKeys: ["appearance.extraBackgroundTint"]

        ConfigSwitch {
            label: "Extra background tint"
            configKey: "appearance.extraBackgroundTint"
            sublabel: "Adds a subtle color overlay to surfaces for a warmer feel"
            checked: Config.options?.appearance?.extraBackgroundTint ?? false
            onCheckedChanged: Config.setNestedValue("appearance.extraBackgroundTint", checked)
        }
    }

    // ═══ Global Margin (Bezel) ═══
    SettingsCard {
        icon: "fullscreen"
        title: "Global Margin (Bezel)"
        subtitle: "Floating mode: gap between shell elements and the screen edge"
        configKeys: ["appearance.bezel"]

        // Visual bezel preview
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 100

            Rectangle {
                anchors.centerIn: parent
                width: 180; height: 80
                radius: 4
                color: "transparent"
                border.width: 1; border.color: Appearance?.colors.colOutlineVariant ?? "#C4C7C5"

                // Inner content area (shows effect of bezel)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Config.options?.appearance?.bezel ?? 0
                    radius: Appearance?.rounding.normal ?? 12
                    color: Appearance?.colors.colLayer1 ?? "#E5E1EC"
                    opacity: 0.6

                    StyledText {
                        anchors.centerIn: parent
                        text: `${Config.options?.appearance?.bezel ?? 0}px gap`
                        font.pixelSize: Appearance.font.pixelSize.smaller; opacity: 0.6
                    }
                }
            }
        }

        ConfigSlider {
            label: "Bezel size"
            configKey: "appearance.bezel"
            sublabel: "Insets floating bars, sidebars, and overlay panels from the screen edge. Ignored in Connected shell mode, which uses Frame thickness instead."
            from: 0; to: 24; stepSize: 1
            value: Config.options?.appearance?.bezel ?? 0
            onValueChanged: Config.setNestedValue("appearance.bezel", Math.round(value))
            valueText: `${Math.round(value)}px`
        }
    }

    // ═══ Shell Mode ═══
    SettingsCard {
        id: shellModeCard
        icon: "rounded_corner"
        title: "Shell Mode"
        subtitle: "Floating widgets, or a unified surface with rounded screen corners"
        configKeys: ["appearance.connectedCorners"]

        readonly property bool connected: Config.options?.appearance?.connectedCorners?.enable ?? false

        ChoiceRow {
            Layout.fillWidth: true
            compact: false
            itemSpacing: 4
            model: [
                { value: "floating", label: "Floating", icon: "widgets" },
                { value: "connected", label: "Connected", icon: "rounded_corner" }
            ]
            current: shellModeCard.connected ? "connected" : "floating"
            onChose: value => {
                const connected = (value === "connected")
                Config.setNestedValue("appearance.connectedCorners.enable", connected)
                // Bar keeps its own background in BOTH modes — AnoScreen only
                // adds the rounded screen corners (it's stacked above the bar, so
                // it must NOT draw the bar background or it would occlude the
                // content). So showBackground stays true.
                Config.setNestedValue("bar.showBackground", true)
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: 4
            wrapMode: Text.WordWrap
            opacity: 0.7
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: shellModeCard.connected
                ? "Connected: bar + panels share one full-screen surface with rounded screen corners (noctalia-style)."
                : "Floating: independent bar and widget windows with gaps between them (classic)."
        }

        ConfigSlider {
            label: "Corner radius"
            configKey: "appearance.connectedCorners.radius"
            sublabel: "Size of the rounded screen corners / bar edge curve"
            from: 4; to: 40; stepSize: 1
            enabled: shellModeCard.connected
            value: Config.options?.appearance?.connectedCorners?.radius ?? 18
            onValueChanged: Config.setNestedValue("appearance.connectedCorners.radius", Math.round(value))
            valueText: `${Math.round(value)}px`
        }

        ConfigSlider {
            label: "Frame thickness"
            configKey: "appearance.connectedCorners.thickness"
            sublabel: "Connected mode's counterpart to Bezel: width of the painted frame band at each screen edge. 0 shows only the rounded corners; raise it for a wider frame (lower it if the band overlaps window borders)."
            from: 0; to: 24; stepSize: 1
            enabled: shellModeCard.connected
            value: Config.options?.appearance?.connectedCorners?.thickness ?? 7
            onValueChanged: Config.setNestedValue("appearance.connectedCorners.thickness", Math.round(value))
            valueText: `${Math.round(value)}px`
        }

        ConfigSwitch {
            label: "Windows sit flush against the frame"
            configKey: "appearance.connectedCorners.manageGaps"
            sublabel: (CompositorService.supports?.outerGaps ?? false)
                ? "Drops the compositor's outer gap while connected, so windows meet the frame with no second inset (inner gaps between windows are kept)."
                : `Not available on ${CompositorService.compositor}: set its outer gaps to 0 in its own config`
            enabled: shellModeCard.connected && (CompositorService.supports?.outerGaps ?? false)
            checked: Config.options?.appearance?.connectedCorners?.manageGaps ?? true
            onCheckedChanged: Config.setNestedValue("appearance.connectedCorners.manageGaps", checked)
        }

        ConfigSlider {
            label: "Frame opacity"
            configKey: "appearance.connectedCorners.opacity"
            sublabel: "Below 100% the frame becomes translucent. Turn on Frame blur too, or you'll see straight through it."
            from: 20; to: 100; stepSize: 1
            enabled: shellModeCard.connected
            value: (Config.options?.appearance?.connectedCorners?.opacity ?? 1.0) * 100
            onValueChanged: Config.setNestedValue("appearance.connectedCorners.opacity", Math.round(value) / 100)
            valueText: `${Math.round(value)}%`
        }

        ConfigSwitch {
            label: "Frame blur"
            configKey: "appearance.connectedCorners.blur"
            sublabel: "Blurs the desktop behind a translucent frame (frosted glass). No visible effect at 100% opacity."
            enabled: shellModeCard.connected
            checked: Config.options?.appearance?.connectedCorners?.blur ?? false
            onCheckedChanged: Config.setNestedValue("appearance.connectedCorners.blur", checked)
        }

        ConfigSwitch {
            label: "Jelly"
            configKey: "appearance.connectedCorners.jelly"
            sublabel: "Panels give at their free edge as they slide out of the frame, then spring back. Off with reduced motion, performance mode or the battery saver."
            enabled: shellModeCard.connected
            checked: Config.options?.appearance?.connectedCorners?.jelly ?? false
            onCheckedChanged: Config.setNestedValue("appearance.connectedCorners.jelly", checked)
        }

        ConfigSlider {
            label: "Jelly amount"
            configKey: "appearance.connectedCorners.jellyAmount"
            sublabel: "How far the edge gives"
            visible: Config.options?.appearance?.connectedCorners?.jelly ?? false
            enabled: shellModeCard.connected
            from: 0.25; to: 3; stepSize: 0.25
            value: Config.options?.appearance?.connectedCorners?.jellyAmount ?? 1.0
            onValueChanged: Config.setNestedValue("appearance.connectedCorners.jellyAmount", value)
            valueText: `${value.toFixed(2)}×`
        }

        NoticeBox {
            visible: shellModeCard.connected
            iconName: "info"
            text: "Connected mode is best with a top or bottom bar. Vertical bars aren't concave yet."
        }
    }

    // ═══ Shadows (Material 3 elevation) ═══
    SettingsCard {
        id: shadowsCard
        icon: "layers"
        title: "Shadows"
        subtitle: "Material 3 elevation shadows behind shell surfaces"
        configKeys: ["appearance.shadows"]

        readonly property bool shadowsOn: Config.options?.appearance?.shadows?.enable ?? false

        ConfigSwitch {
            label: "Enable elevation shadows"
            configKey: "appearance.shadows.enable"
            sublabel: "Drawn with a GPU signed-distance-field shader (cheap; no blur passes)"
            checked: shadowsCard.shadowsOn
            onCheckedChanged: Config.setNestedValue("appearance.shadows.enable", checked)
        }

        ConfigSlider {
            label: "Intensity"
            configKey: "appearance.shadows.intensity"
            sublabel: "Scales the shadow's blur radius"
            from: 0.25; to: 2.0; stepSize: 0.05
            enabled: shadowsCard.shadowsOn
            value: Config.options?.appearance?.shadows?.intensity ?? 1.0
            onValueChanged: Config.setNestedValue("appearance.shadows.intensity", value)
            valueText: `${value.toFixed(2)}×`
        }

        ConfigSlider {
            label: "Opacity"
            configKey: "appearance.shadows.opacity"
            sublabel: "Scales how dark the shadow is"
            from: 0.1; to: 2.0; stepSize: 0.05
            enabled: shadowsCard.shadowsOn
            value: Config.options?.appearance?.shadows?.opacity ?? 1.0
            onValueChanged: Config.setNestedValue("appearance.shadows.opacity", value)
            valueText: `${value.toFixed(2)}×`
        }
    }

    // ═══ Settings style ═══
    SettingsCard {
        icon: "menu_book"
        title: "Settings style"
        subtitle: "How Settings opens: its pages, or the Style Book"
        configKeys: ["settings.style"]

        ConfigRow {
            label: "Settings style"
            configKey: "settings.style"
            sublabel: "Pages: this window. Book: the Style Book, a book of chapters dressed by your desktop theme (←/→ turn, 1–9 chapters, Ctrl+K finds a setting)"
            ChoiceRow {
                model: [{ value: "pages", label: "Pages", icon: "view_sidebar" }, { value: "book", label: "Book", icon: "menu_book" }]
                current: Config.options?.settings?.style ?? "pages"
                onChose: value => Config.setNestedValue("settings.style", value)
            }
        }
    }

    // ═══ Animations ═══
    SettingsCard {
        icon: "animation"
        title: "Animations"
        subtitle: "On/off, speed, reduced motion and battery saving"
        configKeys: ["animations"]

        ConfigSwitch {
            label: "Enable animations"
            configKey: "animations.enable"
            sublabel: "Disable for better performance on low-end hardware"
            checked: Config.options?.animations?.enable ?? true
            onCheckedChanged: Config.setNestedValue("animations.enable", checked)
        }

        ConfigSlider {
            label: "Animation speed multiplier"
            configKey: "animations.speed"
            sublabel: "1.0 = normal, 0.5 = faster, 2.0 = slower"
            from: 0.2; to: 3; stepSize: 0.1
            value: Config.options?.animations?.speed ?? 1
            onValueChanged: Config.setNestedValue("animations.speed", value)
            valueText: `${value.toFixed(1)}x`
        }

        ConfigSwitch {
            label: "Reduce motion"
            configKey: "animations.reducedMotion"
            sublabel: "Stop looping and ambient motion (spinning art, pulses, visualizers); opening and closing still animate"
            enabled: Config.options?.animations?.enable ?? true
            checked: Config.options?.animations?.reducedMotion ?? false
            onCheckedChanged: Config.setNestedValue("animations.reducedMotion", checked)
        }

        ConfigSwitch {
            label: "Save battery"
            configKey: "animations.batterySaver"
            sublabel: "Stop looping and ambient motion while running on battery"
            enabled: Config.options?.animations?.enable ?? true
            checked: Config.options?.animations?.batterySaver ?? false
            onCheckedChanged: Config.setNestedValue("animations.batterySaver", checked)
        }
    }

    // ═══ Wallpaper Rotation ═══
    SettingsCard {
        icon: "image"
        title: "Wallpaper Rotation"
        subtitle: "Automatically cycle through wallpapers from a directory"
        configKeys: ["background.randomize", "background.wallpaperPath"]

        ConfigSwitch {
            label: "Enable random wallpaper rotation"
            configKey: "background.randomize.enable"
            sublabel: "Periodically change wallpaper from a directory"
            checked: Config.options?.background?.randomize?.enable ?? false
            onCheckedChanged: Config.setNestedValue("background.randomize.enable", checked)
        }

        ConfigRow {
            label: "Rotation folder"
            configKey: "background.randomize.directory"
            sublabel: "Empty: the wallpaper folder (Wallpaper Picker card). Supports ~"
            ConfigTextInput {
                placeholderText: "Same as the wallpaper folder"
                text: Config.options?.background?.randomize?.directory ?? ""
                onEditingFinished: Config.setNestedValue("background.randomize.directory", text.trim())
                Layout.fillWidth: true
            }
        }

        ConfigSlider {
            label: "Rotation interval"
            configKey: "background.randomize.interval"
            sublabel: "Time between wallpaper changes"
            from: 30; to: 7200; stepSize: 30
            value: Config.options?.background?.randomize?.interval ?? 300
            onValueChanged: Config.setNestedValue("background.randomize.interval", Math.round(value))
            valueText: {
                const v = Math.round(value)
                if (v >= 3600) return `${(v / 3600).toFixed(1)}h`
                if (v >= 60) return `${Math.round(v / 60)}min`
                return `${v}s`
            }
        }
    }

    // ═══ Wallpaper Picker (the card deck) ═══
    SettingsCard {
        id: pickerCard
        icon: "style"
        title: "Wallpaper Picker"
        subtitle: "Its view (deck, fan, carousel), folder, live preview and the Wallhaven key"
        configKeys: ["background.wallpaperDir", "background.picker", "background.wallhaven", "background.favourites"]

        property string keyStatus: ""

        ConfigRow {
            label: "Wallpaper folder"
            configKey: "background.wallpaperDir"
            sublabel: "The picker deals from it, Wallhaven saves into it, rotation uses it. Empty: your Pictures folder's Wallpapers. Supports ~"
            ConfigTextInput {
                Layout.preferredWidth: 260
                placeholderText: Directories.wallpaperDir.replace(FileUtils.trimFileProtocol(Directories.home), "~")
                text: Config.options?.background?.wallpaperDir ?? ""
                onEditingFinished: Config.setNestedValue("background.wallpaperDir", text.trim())
            }
        }

        ConfigSwitch {
            label: "Live preview"
            configKey: "background.picker.livePreview"
            sublabel: "Videos and animated images play in the picker's preview (V in the picker)"
            checked: Config.options?.background?.picker?.livePreview ?? true
            onCheckedChanged: Config.setNestedValue("background.picker.livePreview", checked)
        }

        ConfigRow {
            label: "Picker view"
            configKey: "background.picker.view"
            sublabel: "How the picker lays out the wallpapers (L in the picker cycles them)"
            ChoiceRow {
                model: [{ value: "deck", label: "Deck", icon: "style" }, { value: "fan", label: "Fan", icon: "pie_chart" }, { value: "carousel", label: "Carousel", icon: "view_carousel" }]
                current: Config.options?.background?.picker?.view ?? "deck"
                onChose: value => Config.setNestedValue("background.picker.view", value)
            }
        }

        ConfigRow {
            label: "Wallhaven API key"
            sublabel: pickerCard.keyStatus !== "" ? pickerCard.keyStatus
                : Wallhaven.hasKey ? "Saved in ~/.local/share/anoshell/secrets/wallhaven (0600). Paste a new one to replace it, or save an empty field to remove it."
                : "Optional (wallhaven.cc → Settings → Account): unlocks NSFW results. Stored by anod in ~/.local/share/anoshell/secrets/wallhaven, never in config.json."
            ConfigTextInput {
                id: wallhavenKeyInput
                Layout.preferredWidth: 260
                echoMode: TextInput.Password
                placeholderText: Wallhaven.hasKey ? "•••••• (saved)" : "Paste key"
                iconAction: "save"
                function save() {
                    pickerCard.keyStatus = "Saving…"
                    const value = text
                    Wallhaven.setApiKey(value, err => {
                        pickerCard.keyStatus = err !== "" ? err : value.trim() === "" ? "Key removed" : "Key saved"
                        if (err === "") wallhavenKeyInput.text = ""
                    })
                }
                onIconClicked: save()
            }
        }
    }

    // ═══ Wallpaper Transitions ═══
    SettingsCard {
        icon: "swap_horiz"
        title: "Wallpaper Transitions"
        subtitle: "Animation when switching between wallpapers (from inir backdrop)"
        configKeys: ["background.transition"]

        ConfigSwitch {
            label: "Enable wallpaper transitions"
            configKey: "background.transition.enable"
            sublabel: "Smooth crossfade or slide when changing wallpapers"
            checked: Config.options?.background?.transition?.enable ?? true
            onCheckedChanged: Config.setNestedValue("background.transition.enable", checked)
        }

        ConfigRow {
            label: "Transition type"
            configKey: "background.transition.type"
            sublabel: "Visual style of the wallpaper change"
            ButtonGroup {
                buttons: [
                    GroupButton { label: "Crossfade"; toggled: (Config.options?.background?.transition?.type ?? "crossfade") === "crossfade"; onClicked: Config.setNestedValue("background.transition.type", "crossfade") },
                    GroupButton { label: "Slide"; toggled: (Config.options?.background?.transition?.type ?? "crossfade") === "slideRight"; onClicked: Config.setNestedValue("background.transition.type", "slideRight") },
                    GroupButton { label: "Zoom"; toggled: (Config.options?.background?.transition?.type ?? "crossfade") === "zoom"; onClicked: Config.setNestedValue("background.transition.type", "zoom") },
                    GroupButton { label: "Paint"; toggled: (Config.options?.background?.transition?.type ?? "crossfade") === "paint"; onClicked: Config.setNestedValue("background.transition.type", "paint") },
                    GroupButton { label: "None"; toggled: (Config.options?.background?.transition?.type ?? "crossfade") === "none"; onClicked: Config.setNestedValue("background.transition.type", "none") }
                ]
            }
        }

        ConfigSlider {
            label: "Transition duration"
            configKey: "background.transition.duration"
            sublabel: "How long the crossfade/slide animation takes"
            from: 200; to: 2000; stepSize: 100
            value: Config.options?.background?.transition?.duration ?? 800
            onValueChanged: Config.setNestedValue("background.transition.duration", Math.round(value))
            valueText: Format.formatDuration(value)
        }

        ConfigRow {
            label: "Slide direction"
            configKey: "background.transition.direction"
            sublabel: "Only applies to slide transition type"
            ButtonGroup {
                buttons: [
                    GroupButton { label: "→"; toggled: (Config.options?.background?.transition?.direction ?? "right") === "right"; onClicked: Config.setNestedValue("background.transition.direction", "right") },
                    GroupButton { label: "←"; toggled: (Config.options?.background?.transition?.direction ?? "right") === "left"; onClicked: Config.setNestedValue("background.transition.direction", "left") },
                    GroupButton { label: "↓"; toggled: (Config.options?.background?.transition?.direction ?? "right") === "down"; onClicked: Config.setNestedValue("background.transition.direction", "down") },
                    GroupButton { label: "↑"; toggled: (Config.options?.background?.transition?.direction ?? "right") === "up"; onClicked: Config.setNestedValue("background.transition.direction", "up") }
                ]
            }
        }
    }
}

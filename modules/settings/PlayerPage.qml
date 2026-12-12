import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import "."

/**
 * Player: the lock-screen game's card (avatar, level, rank, XP, streak), live
 * HP/MP/Stamina/lives, equipment and trophies, from Game.profile. Changing the
 * picture works without anod.
 */
ColumnLayout {
    id: root
    spacing: 16

    readonly property var p: Game.profile
    readonly property var st: p?.state ?? null
    readonly property var live: p?.live ?? null
    property string _avatarError: ""
    function _reloadAvatar() { avatarImg.source = ""; avatarImg.source = `file://${Directories.userAvatarPath}` }
    Connections { target: Directories; function onUserAvatarPathChanged() { root._reloadAvatar() } }

    // The lease: live stats are pushed only while this page is on screen.
    property bool _leased: false
    function _lease(on) {
        if (on === root._leased) return
        root._leased = on
        Game.hold(on)
        console.log(`[player] lease ${on ? "on" : "off"}`)
    }
    onVisibleChanged: root._lease(visible)
    Component.onCompleted: { root._lease(visible); root._reloadAvatar() }
    Component.onDestruction: root._lease(false)

    // Every trophy, mirroring anod/internal/game/trophies.go (the profile lists only earned ones).
    // hidden: shows "???" until earned.
    readonly property var catalog: [
        { id: "player_one", name: "Player One", desc: "Unlock for the first time", icon: "sports_esports" },
        { id: "night_owl", name: "Night Owl", desc: "Unlock between midnight and 5 AM", icon: "nightlight" },
        { id: "early_bird", name: "Early Bird", desc: "Unlock between 5 and 7 AM", icon: "wb_twilight" },
        { id: "weekend", name: "Weekend Warrior", desc: "Unlock on a Saturday or Sunday", icon: "weekend" },
        { id: "blink", name: "Changed My Mind", desc: "Unlock within 10 seconds of locking", icon: "timer" },
        { id: "well_rested", name: "Well Rested", desc: "Come back after 2+ hours away", icon: "bedtime" },
        { id: "speed_demon", name: "Speed Demon", desc: "Type your passcode at 8+ keys per second", icon: "bolt" },
        { id: "clutch", name: "Clutch", desc: "Unlock with a single life left", icon: "favorite" },
        { id: "perfectionist", name: "Perfectionist", desc: "10 flawless unlocks in a row", icon: "verified" },
        { id: "on_fire", name: "On Fire", desc: "Reach a 7-day streak", icon: "local_fire_department" },
        { id: "unstoppable", name: "Unstoppable", desc: "Reach a 30-day streak", icon: "all_inclusive" },
        { id: "centurion", name: "Centurion", desc: "Unlock 100 times", icon: "military_tech" },
        { id: "gatekeeper", name: "Gatekeeper", desc: "Unlock 1,000 times", icon: "shield" },
        { id: "double_digits", name: "Double Digits", desc: "Reach level 10", icon: "stars" },
        { id: "veteran", name: "Veteran", desc: "Reach level 25", icon: "workspace_premium" },
        { id: "legend", name: "Legend", desc: "Reach level 50", icon: "diamond" },
        { id: "uptime_week", name: "Long Haul", desc: "Stay up for a whole week", icon: "schedule" },
        { id: "hundred_hours", name: "Hundred Hours", desc: "100 hours of active use", icon: "hourglass_top" },
        { id: "full_update", name: "Fully Patched", desc: "Install a full system update", icon: "system_update" },
        { id: "focus_50", name: "In The Zone", desc: "Complete 50 focus sessions", icon: "center_focus_strong" },
        { id: "inbox_zero", name: "Inbox Zero", desc: "Clear every notification", icon: "inbox" },
        { id: "pi", name: "Pi O'Clock", desc: "Unlock at 3:14", icon: "pi", hidden: true },
        { id: "respawn", name: "Respawn", desc: "Come back after a reboot", icon: "restart_alt", hidden: true },
    ]
    function _earned(id) { return (root.st?.trophies ?? []).some(t => t.id === id) }
    readonly property int earnedCount: catalog.filter(t => root._earned(t.id)).length

    SettingsPageHeader {
        title: "Player"
        subtitle: "Your level, live stats, equipment and trophies from the lock screen game"
        configRoots: ["user"]
    }

    // ═══ Card ═══
    SettingsCard {
        icon: "sports_esports"
        title: "Profile"
        subtitle: "Level, XP, rank, streak, avatar and profile picture"
        configKeys: ["user.avatarPath"]
        collapsible: false

        StyledText {
            visible: !root.p
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.colors.colSubtext
            text: "Stats need anod (the AnoShell daemon), which isn't running. You can still change your picture."
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 20

            Item {
                Layout.preferredWidth: 96
                Layout.preferredHeight: 96
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 3
                    border.color: Appearance.colors.colPrimary
                }
                Rectangle {
                    id: avatarMask
                    anchors.centerIn: parent
                    width: 86; height: 86
                    radius: width / 2
                    visible: false
                }
                Image {
                    id: avatarImg
                    anchors.fill: avatarMask
                    // Set by root._reloadAvatar (cache is off; re-setting reloads the same file).
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    sourceSize: Qt.size(192, 192)
                    visible: false
                }
                OpacityMask {
                    anchors.fill: avatarMask
                    source: avatarImg
                    maskSource: avatarMask
                    visible: avatarImg.status === Image.Ready
                }
                Rectangle {
                    anchors.fill: avatarMask
                    radius: width / 2
                    color: Appearance.colors.colLayer2
                    visible: avatarImg.status !== Image.Ready
                    MaterialSymbol { anchors.centerIn: parent; text: "person"; iconSize: 42; color: Appearance.colors.colPrimary }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.st !== null

                StyledText {
                    text: `${root.p?.user?.realName || root.p?.user?.name || "Player"}${root.live?.class ? ` · ${root.live.class}` : ""}`
                    color: Appearance.colors.colSubtext
                }
                RowLayout {
                    spacing: 10
                    StyledText {
                        text: `Level ${root.st?.level ?? 0}`
                        font.pixelSize: Appearance.font.pixelSize.huge
                        font.weight: Font.Bold
                    }
                    StyledText {
                        text: root.st?.rank ?? ""
                        color: Appearance.colors.colPrimary
                        font.weight: Font.DemiBold
                    }
                    Item { Layout.fillWidth: true }
                    RowLayout {
                        spacing: 4
                        visible: (root.st?.streak ?? 0) > 0
                        MaterialSymbol { text: "local_fire_department"; iconSize: 20; color: Appearance.colors.colPrimary }
                        StyledText { text: `${root.st?.streak ?? 0} day streak` }
                    }
                }
                StyledProgressBar {
                    Layout.fillWidth: true
                    valueBarHeight: 8
                    value: (root.st?.nextLevelXP ?? 0) > 0 ? Math.min(1, (root.st?.xp ?? 0) / root.st.nextLevelXP) : 0
                }
                StyledText {
                    text: `${root.st?.xp ?? 0} / ${root.st?.nextLevelXP ?? 0} XP to the next level`
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
            Item { Layout.fillWidth: true; visible: root.st === null }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            RippleButton { buttonText: "Change picture"; onClicked: avatarDialog.open() }
            StyledText {
                visible: root._avatarError !== ""
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: Appearance.colors.colError
                text: root._avatarError
            }
        }
    }

    // ═══ Live stats ═══
    SettingsCard {
        icon: "monitor_heart"
        title: "Live stats"
        subtitle: "Updated every couple of seconds while this page is open"
        configKeys: []
        collapsible: false
        visible: root.live !== null

        component Meter: RowLayout {
            id: meter
            property string label
            property string icon
            property real frac: 0
            property string valueText: ""
            Layout.fillWidth: true
            spacing: 10
            MaterialSymbol { text: meter.icon; iconSize: 20; color: Appearance.colors.colPrimary }
            StyledText { text: meter.label; Layout.preferredWidth: 90 }
            StyledProgressBar { Layout.fillWidth: true; valueBarHeight: 8; value: meter.frac }
            StyledText { text: meter.valueText; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight }
        }

        Meter {
            label: root.live?.hpSource === "health" ? "HP (health)" : "HP (battery)"
            icon: "favorite"
            frac: (root.live?.hp ?? 0) / 100
            valueText: `${root.live?.hp ?? 0}%`
        }
        Meter {
            visible: (root.live?.mp ?? -1) >= 0
            label: "MP"; icon: "memory"
            frac: (root.live?.mp ?? 0) / 100
            valueText: `${root.live?.mp ?? 0}%`
        }
        Meter {
            visible: (root.live?.stamina ?? -1) >= 0
            label: "Stamina"; icon: "bolt"
            frac: (root.live?.stamina ?? 0) / 100
            valueText: `${root.live?.stamina ?? 0}%`
        }
        RowLayout {
            visible: (root.live?.maxLives ?? 0) > 0
            spacing: 10
            MaterialSymbol { text: "shield"; iconSize: 20; color: Appearance.colors.colPrimary }
            StyledText { text: "Lives"; Layout.preferredWidth: 90 }
            Repeater {
                model: root.live?.maxLives ?? 0
                delegate: MaterialSymbol {
                    required property int index
                    text: "favorite"
                    iconSize: 20
                    fill: index < (root.live?.lives ?? 0) ? 1 : 0
                    color: index < (root.live?.lives ?? 0) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
            }
        }
    }

    // ═══ Equipment ═══
    SettingsCard {
        icon: "construction"
        title: "Equipment"
        subtitle: "What the machine is running, as gear"
        configKeys: []
        collapsible: false
        visible: (root.live?.equipment ?? []).length > 0

        Repeater {
            model: root.live?.equipment ?? []
            delegate: RowLayout {
                id: eq
                required property var modelData
                Layout.fillWidth: true
                spacing: 12
                StyledText {
                    text: eq.modelData.slot
                    Layout.preferredWidth: 90
                    color: Appearance.colors.colSubtext
                    font.capitalization: Font.Capitalize
                }
                StyledText { text: eq.modelData.name; font.weight: Font.DemiBold }
                StyledText {
                    text: eq.modelData.detail
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
        }
    }

    // ═══ Trophies ═══
    SettingsCard {
        icon: "emoji_events"
        title: "Trophies"
        subtitle: "Earned ones light up; the rest show how to get them"
        configKeys: []
        collapsible: false

        StyledText {
            visible: root.st !== null
            text: `${root.earnedCount} of ${root.catalog.length} earned`
            color: Appearance.colors.colSubtext
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 10
            rowSpacing: 10
            Repeater {
                model: root.catalog
                delegate: Rectangle {
                    id: tro
                    required property var modelData
                    readonly property bool earned: root._earned(modelData.id)
                    readonly property bool secret: !!modelData.hidden && !earned
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: troRow.implicitHeight + 20
                    radius: Appearance.rounding.normal
                    color: earned ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                    opacity: earned ? 1 : 0.55
                    RowLayout {
                        id: troRow
                        anchors { fill: parent; margins: 10 }
                        spacing: 10
                        MaterialSymbol {
                            text: tro.secret ? "help" : tro.modelData.icon
                            iconSize: 26
                            color: tro.earned ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                text: tro.secret ? "???" : tro.modelData.name
                                font.weight: Font.DemiBold
                                color: tro.earned ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                visible: !tro.secret
                                Layout.fillWidth: true
                                text: tro.modelData.desc
                                wrapMode: Text.WordWrap
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: tro.earned ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }

    // ═══ Change picture ═══
    // Back up ~/.face, copy the pick over it (argv, no shell), drop the config override so ~/.face shows.
    FileDialog {
        id: avatarDialog
        title: "Choose a profile picture"
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp)"]
        onAccepted: {
            root._avatarError = ""
            avatarCopy.src = FileUtils.trimFileProtocol(String(selectedFile))
            avatarBackup.running = true
        }
    }
    Process {
        id: avatarBackup
        // No ~/.face yet is fine: the backup just doesn't happen.
        command: ["cp", "--", Directories.userAvatarPathFace, `${Directories.userAvatarPathFace}.bak`]
        onExited: avatarCopy.running = true
    }
    Process {
        id: avatarCopy
        property string src: ""
        command: ["cp", "--", src, Directories.userAvatarPathFace]
        stderr: StdioCollector { id: avatarCopyErr }
        onExited: (code) => {
            if (code !== 0) {
                root._avatarError = `Couldn't copy the picture: ${avatarCopyErr.text.trim() || `cp exited ${code}`}`
                return
            }
            if ((Config.options?.user?.avatarPath ?? "").trim() !== "") Config.setNestedValue("user.avatarPath", "")
            root._reloadAvatar()
            Game.refresh()
        }
    }
}

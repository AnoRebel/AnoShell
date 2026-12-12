import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** Avatar + name + level, rank, (streak) + XP bar to the next level, from Game.profile. Shared by Home and Player. */
RowLayout {
    id: root
    property bool showStreak: true
    property int avatarSize: 96
    readonly property var p: Game.profile
    readonly property var st: p?.state ?? null
    readonly property var live: p?.live ?? null
    Layout.fillWidth: true
    spacing: 20

    // Cache is off; re-setting the source reloads the same file.
    function reloadAvatar() { avatarImg.source = ""; avatarImg.source = `file://${Directories.userAvatarPath}` }
    Connections { target: Directories; function onUserAvatarPathChanged() { root.reloadAvatar() } }
    Component.onCompleted: root.reloadAvatar()

    Item {
        Layout.preferredWidth: root.avatarSize
        Layout.preferredHeight: root.avatarSize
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
            width: root.avatarSize - 10; height: width
            radius: width / 2
            visible: false
        }
        Image {
            id: avatarImg
            anchors.fill: avatarMask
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
            MaterialSymbol { anchors.centerIn: parent; text: "person"; iconSize: root.avatarSize * 0.44; color: Appearance.colors.colPrimary }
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
                visible: root.showStreak && (root.st?.streak ?? 0) > 0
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

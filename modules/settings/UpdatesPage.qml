import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."
import "changelog.js" as Changelog

/**
 * Settings → Updates: AnoShell's update channel and daily check, the update
 * on offer (UpdateOfferCard) and every version's changelog, searchable.
 * The work is anod's (updates.*, anod/internal/updates); `anos update` is
 * the same from a terminal.
 */
ColumnLayout {
    id: root
    spacing: 16

    signal pageRequested(int index)

    Component.onCompleted: { ShellUpdates.refresh(); ShellUpdates.loadChangelog() }

    SettingsPageHeader {
        title: "Updates"
        subtitle: "Keep AnoShell current without a terminal, and see what changed in each version"
        configRoots: ["updates.channel", "updates.autoCheck"]
    }

    SettingsCard {
        icon: "update"
        title: "AnoShell updates"
        subtitle: "Where updates come from and when to look for them"
        configKeys: ["updates.channel", "updates.autoCheck"]
        collapsible: false

        StyledText {
            visible: !Anod.available
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "Needs AnoShell's daemon (anod); `anos update` does the same from a terminal."
            color: Appearance.colors.colSubtext
        }
        ConfigRow {
            label: "Update channel"
            configKey: "updates.channel"
            sublabel: "Stable: the newest release. Dev: the dev branch, with changes before they're released. Until you pick one, it follows your checkout's branch. Switching only changes what is offered; nothing moves until you press Update"
            ChoiceRow {
                model: [{ value: "stable", label: "Stable", icon: "verified" }, { value: "dev", label: "Dev", icon: "science" }]
                current: ShellUpdates.channel
                onChose: value => Config.setNestedValue("updates.channel", value)
            }
        }
        ConfigSwitch {
            label: "Check once a day"
            configKey: "updates.autoCheck"
            sublabel: "anod looks at the channel daily (git fetch, no account needed) and notifies once per new version"
            checked: Config.options?.updates?.autoCheck ?? true
            onCheckedChanged: Config.setNestedValue("updates.autoCheck", checked)
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: ShellUpdates.status?.error ? Appearance.colors.colError : Appearance.colors.colSubtext
                text: {
                    const s = ShellUpdates.status
                    if (ShellUpdates.checking) return "Checking…"
                    if (!s) return ""
                    const when = s.checked ? `last checked ${Qt.formatDateTime(new Date(s.checked * 1000), "ddd d MMM hh:mm")}` : "not checked yet"
                    if (s.error) return `${s.error} (${when})`
                    if (s.available) return `${s.switch ? "A switch" : "An update"} is waiting (${when})`
                    return `AnoShell ${s.installed} is up to date on ${s.channel === "dev" ? "Dev" : "Stable"} (${when})`
                }
            }
            RippleButton {
                buttonText: ShellUpdates.checking ? "Checking…" : "Check now"
                enabled: Anod.available && !ShellUpdates.checking && !ShellUpdates.applying
                onClicked: ShellUpdates.check()
            }
        }
    }

    UpdateOfferCard {}

    // ── Every version ─────────────────────────────────────────────────────
    SettingsCard {
        id: changes
        icon: "history"
        title: "Changelog"
        subtitle: "What changed in each version, newest first"
        configKeys: []

        property string query: ""
        readonly property var shown: ShellUpdates.changelog.filter(s => Changelog.matches(s, changes.query))

        ConfigTextInput {
            Layout.fillWidth: true
            placeholderText: "Search the changelog"
            onTextChanged: changes.query = text
        }
        StyledText {
            visible: changes.query.length > 0 || ShellUpdates.changelog.length === 0
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: ShellUpdates.changelog.length === 0 ? (Anod.available ? "No CHANGELOG.md in this checkout." : "Needs anod.")
                : `${changes.shown.length} version(s) match`
        }
        Repeater {
            model: changes.shown
            ColumnLayout {
                id: entry
                required property var modelData
                required property int index
                // Newest open; every match open while searching.
                property bool open: changes.query.length > 0 || entry.index === 0
                Layout.fillWidth: true
                spacing: 4

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    onClicked: entry.open = !entry.open
                    contentItem: RowLayout {
                        spacing: 8
                        MaterialSymbol { text: entry.open ? "expand_less" : "expand_more"; iconSize: 20 }
                        StyledText {
                            text: entry.modelData.version === "Unreleased" ? "Unreleased" : `AnoShell ${entry.modelData.version}`
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            text: entry.modelData.date ?? ""
                            color: Appearance.colors.colSubtext
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            readonly property int n: Changelog.hits(entry.modelData, changes.query)
                            visible: n > 0
                            text: `${n} hit(s)`
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                    }
                }
                StyledText {
                    visible: entry.open
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    wrapMode: Text.Wrap
                    textFormat: Text.RichText
                    text: entry.open ? Changelog.toHtml(entry.modelData.body, changes.query, Appearance.colors.colSecondaryContainer) : ""
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
            }
        }
    }
}

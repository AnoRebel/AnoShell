import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."
import "changelog.js" as Changelog

// An AnoShell update waiting on the channel (ShellUpdates.status), what
// changed since this version, Update, and afterwards what the update still
// needs (Settings → Updates and Home). Hidden when there's nothing to say.
SettingsCard {
    id: card
    icon: "system_update"
    title: card.res ? (card.res.upToDate ? "Up to date" : `Updated to AnoShell ${card.res.version}`)
        : card.st?.rebuild && !card.st?.behind && !card.st?.switch ? "Finish the last update"
        : card.st?.switch ? `Switch to the ${card.st.channel === "dev" ? "Dev" : "Stable"} channel`
        : `AnoShell ${card.st?.latest || "update"} is available`
    subtitle: card.res ? `${card.res.from} → ${card.res.to}`
        : card.st ? `Installed ${card.st.installed || "?"} · ${card.st.target}` + (card.st.behind ? ` · ${card.st.behind} new commit(s)` : "") : ""
    configKeys: []
    collapsible: false
    visible: ShellUpdates.available || !!ShellUpdates.result

    // On Home: the changelog folds to its newest section, with a link to the page.
    property bool compact: false
    signal openUpdates()

    readonly property var st: ShellUpdates.status
    readonly property var res: ShellUpdates.result?.result ?? null
    property bool consent: false
    readonly property var sections: card.st?.changelog ?? []

    // ── Before: what changed ──────────────────────────────────────────────
    NoticeBox {
        visible: !card.res && !!card.st?.dirty
        level: "warning"
        text: "The checkout has uncommitted changes, so it isn't updated from here. Commit or stash them, or run `anos setup update --force` in a terminal (it stashes them)."
    }
    NoticeBox {
        visible: !card.res && !!card.st?.diverged
        level: "warning"
        text: `This checkout has ${card.st?.ahead ?? 0} commit(s) of its own and ${card.st?.target ?? "the channel"} has ${card.st?.behind ?? 0} new one(s), so it can't fast-forward. Rebase or merge by hand, or run \`anos setup update --force\` in a terminal (it keeps your commits on a backup branch).`
    }
    NoticeBox {
        visible: !card.res && !!card.st?.rebuild
        level: "warning"
        text: "The last update's rebuild of anod didn't finish. Update tries it again."
    }
    NoticeBox {
        visible: !card.res && !!card.st?.needsConsent
        level: "warning"
        text: `This checkout has ${card.st?.ahead ?? 0} commit(s) that ${card.st?.target ?? "the channel"} doesn't. Switching keeps them on a backup branch (ano-backup/<time>) and moves the checkout to the ${card.st?.channel ?? ""} channel.`
    }
    ConfigSwitch {
        visible: !card.res && !!card.st?.needsConsent
        label: "Keep my commits on a backup branch and switch"
        checked: card.consent
        onCheckedChanged: card.consent = checked
    }
    Repeater {
        model: card.res ? [] : (card.compact ? card.sections.slice(0, 1) : card.sections)
        ColumnLayout {
            id: sec
            required property var modelData
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                text: `${sec.modelData.version}` + (sec.modelData.date ? `  ·  ${sec.modelData.date}` : "")
                font.weight: Font.DemiBold
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.RichText
                text: Changelog.toHtml(sec.modelData.body, "", "")
                onLinkActivated: link => Qt.openUrlExternally(link)
            }
        }
    }
    StyledText {
        visible: !card.res && card.sections.length === 0 && (card.st?.commits ?? []).length > 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.RichText
        text: "<ul>" + (card.st?.commits ?? []).slice(0, card.compact ? 5 : 50).map(c => `<li>${c.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</li>`).join("")
            + ((card.st?.commits ?? []).length > (card.compact ? 5 : 50) ? "<li>…</li>" : "") + "</ul>"
    }
    StyledText {
        visible: !card.res && (card.st?.actions ?? []).length > 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Appearance.colors.colSubtext
        font.pixelSize: Appearance.font.pixelSize.smaller
        text: "Afterwards: " + (card.st?.actions ?? []).map(a => ({
            reload: "the shell reloads", compositor: `${a.compositor} reloads its config`,
            restart: "a restart (a few seconds without the bar)", logout: "logging out and back in" })[a.kind]).join(", ")
    }

    // ── After: what's left ────────────────────────────────────────────────
    Repeater {
        model: card.res?.actions ?? []
        RowLayout {
            id: act
            required property var modelData
            Layout.fillWidth: true
            spacing: 10
            MaterialSymbol {
                text: ({ reload: "check_circle", compositor: "refresh", restart: "restart_alt", logout: "logout" })[act.modelData.kind] ?? "info"
                iconSize: 20
                color: act.modelData.kind === "logout" ? Appearance.colors.colWarning : Appearance.colors.colPrimary
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: act.modelData.kind === "reload" ? "Updated — reloaded"
                    : act.modelData.kind === "compositor" ? (ShellUpdates.result?.compositorReloaded && act.modelData.compositor === CompositorService.compositor
                        ? ShellUpdates.result.compositorReloaded : `The bundled ${act.modelData.compositor} config changed (applies when you use ${act.modelData.compositor})`)
                    : act.modelData.kind === "restart" ? "anod was rebuilt: restart AnoShell to run it (the bar and pill are gone for a few seconds)"
                    : "Log out and back in to finish: " + act.modelData.why
            }
            RippleButton {
                visible: act.modelData.kind === "restart"
                toggled: true
                buttonText: "Restart now"
                onClicked: ShellUpdates.restart()
            }
        }
    }
    StyledText {
        visible: !!card.res?.backup
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: `Your local commits are on the branch ${card.res?.backup ?? ""}.`
    }

    StyledText {
        visible: ShellUpdates.error.length > 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Appearance.colors.colError
        text: ShellUpdates.error
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        RippleButton {
            visible: !card.res
            toggled: true
            enabled: Anod.available && !ShellUpdates.applying && !card.st?.dirty && !card.st?.diverged && (!card.st?.needsConsent || card.consent)
            buttonText: ShellUpdates.applying ? "Updating…" : card.st?.switch ? "Switch" : (card.st?.rebuild && !card.st?.behind) ? "Rebuild" : "Update"
            onClicked: ShellUpdates.apply(card.consent)
        }
        RippleButton {
            visible: !!card.res
            buttonText: "Dismiss"
            onClicked: ShellUpdates.dismiss()
        }
        RippleButton {
            visible: card.compact
            buttonText: "Details"
            onClicked: card.openUpdates()
        }
        Item { Layout.fillWidth: true }
    }
}

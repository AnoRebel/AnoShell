import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * Stats for the current chat (header toggle, ai.showStats): the last turn
 * (model, thinking level, tokens in/out/cached, tokens per second, time to
 * first token, context used of the model's limit, cost) and the chat's sums
 * since its tab opened. Anything the provider didn't report shows "—".
 */
Rectangle {
    id: root
    property var chat: null
    readonly property var s: chat?.stats ?? null
    readonly property var t: chat?.totals ?? null
    implicitHeight: grid.implicitHeight + 12
    radius: Appearance?.rounding.small ?? 8
    color: Appearance?.colors.colLayer1 ?? "#2B2930"

    function n(v) { return v === null || v === undefined ? "—" : Number(v).toLocaleString(Qt.locale(), "f", 0) }
    function cost(v) { return v === null || v === undefined ? "—" : "$" + Number(v).toFixed(Number(v) < 0.01 ? 5 : 3) }
    readonly property var rows: [
        ["Model", s?.model ?? chat?.meta?.model ?? "—"],
        ["Thinking", s?.thinking ?? "—"],
        ["In / out", `${n(s?.inTokens)} / ${n(s?.outTokens)}`],
        ["Cached", n(s?.cachedTokens)],
        ["Speed", s?.tps === null || s?.tps === undefined ? "—" : `${Number(s.tps).toFixed(1)} tok/s`],
        ["First token", s?.ttftMs === null || s?.ttftMs === undefined ? "—" : `${n(s.ttftMs)} ms`],
        ["Context", s?.context === null || s?.context === undefined ? "—" : `${n(s.context)} of ${n(s?.contextLimit)}`],
        ["Cost", cost(s?.cost)],
        ["Chat in/out", t?.turns ? `${n(t.inTokens)} / ${n(t.outTokens)} (${t.turns} ${t.turns === 1 ? "turn" : "turns"})` : "—"],
        ["Chat cost", t?.turns ? cost(t.cost) : "—"]
    ]

    GridLayout {
        id: grid
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 10; rightMargin: 10 }
        columns: 4      // two label/value pairs a row
        columnSpacing: 8
        rowSpacing: 1
        Repeater {
            model: root.rows.length * 2
            StyledText {
                required property int index
                readonly property bool isLabel: index % 2 === 0
                Layout.fillWidth: !isLabel
                Layout.preferredWidth: isLabel ? implicitWidth : 10   // values share what's left
                elide: Text.ElideMiddle
                horizontalAlignment: isLabel ? Text.AlignLeft : Text.AlignRight
                font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                font.family: isLabel ? (Appearance?.font.family.main ?? "sans") : (Appearance?.font.family.numbers ?? "monospace")
                color: isLabel ? (Appearance?.colors.colSubtext ?? "#999") : (Appearance?.colors.colOnLayer1 ?? "#E6E1E5")
                text: root.rows[Math.floor(index / 2)][isLabel ? 0 : 1]
            }
        }
    }
}

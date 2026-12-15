import QtQuick

/**
 * One message of an anod AI chat (anod's Message, live: deltas append to
 * content/thinking in place, so a streaming reply doesn't rebuild the list).
 */
QtObject {
    property string mid
    property string role        // user | assistant | interface | tool
    property string content
    property string thinking
    property string model
    property string state       // "" | streaming | stopped | error
    property string error
    property string kind        // role tool: tool | plan
    property var data: null     // role tool: the engine's payload
    property real time: 0
    property bool local: false  // shown by the sidebar only (a note, a slash command's answer)
}

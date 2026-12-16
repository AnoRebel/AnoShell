import QtQuick

/**
 * One open chat (a tab): anod's ChatMeta, its messages (rows: a ListModel of
 * { mid }, objects in byId), pending approvals and stats.
 */
QtObject {
    id: chat
    property var meta: ({})                 // ChatMeta: id, title, engine, mode, model, folder, protection, updated, state
    readonly property string cid: meta.id ?? ""
    readonly property string state: meta.state ?? "idle"
    readonly property bool busy: state === "working" || state === "waiting"
    property bool loaded: false
    property bool _loading: false
    property var _queue: []                  // events that came while ai.open was on its way
    property real seq: 0                     // anod's event seq the ai.open snapshot holds (events <= it are in it)
    property string loadError: ""
    property string _note: ""                // a note shown once the history has loaded
    property var byId: ({})
    property ListModel rows: ListModel {}
    property int count: 0                    // rows.count, as a notifying property
    property var approvals: []               // [{ id, options, detail }]
    property var stats: null                 // the latest turn's stats (anod's Stats; null when none)
    property var totals: ({ inTokens: null, outTokens: null, cachedTokens: null, cost: null, turns: 0 })
}

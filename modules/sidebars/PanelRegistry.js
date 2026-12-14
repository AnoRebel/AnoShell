.pragma library
// The sidebar panels: id -> what to load and how tall it may be. `url` is relative to this
// folder; `gate` is a config path (or "player") that must be on for the panel to load (it is
// still shown as a placeholder in edit mode); `fill` panels share the column's leftover space;
// `minH`/`maxH` bound the height set with a panel's bottom handle (no handle when not resizable).
// Names and icons come from panelModel.js.

var DEFS = {
    ai:            { title: "AI chat", url: "../sidebarLeft/AiChat.qml", fill: true, minH: 240, maxH: 2000 },
    translator:    { title: "Translator", url: "../sidebarLeft/Translator.qml", fill: true, minH: 200, maxH: 2000 },
    notifications: { title: "Notifications", url: "../sidebarRight/NotificationCenter.qml", minH: 120, maxH: 800 },
    media:         { title: "Media", url: "../sidebarRight/CompactMediaPlayer.qml", gate: "player", minH: 80, maxH: 400 },
    systemButtons: { title: "System buttons", url: "SystemButtonsPanel.qml", resizable: false },
    quickSliders:  { title: "Sliders", url: "../sidebarRight/QuickSliders.qml", resizable: false },
    quickToggles:  { title: "Quick toggles", url: "../sidebarRight/QuickToggles.qml", minH: 60, maxH: 600 },
    networkDetail: { title: "Network", url: "../sidebarRight/NetworkDetailPanel.qml", minH: 80, maxH: 700 },
    calendar:      { title: "Calendar", url: "CalendarPanel.qml", minH: 160, maxH: 420 },
    systemInfo:    { title: "System info", url: "../sidebarRight/SystemInfoPanel.qml", minH: 80, maxH: 480 },
    screenTime:    { title: "Screen time", url: "../sidebarRight/ScreenTimeCard.qml", gate: "screenTime.enable", minH: 80, maxH: 600 },
    pomodoro:      { title: "Pomodoro", url: "../sidebarRight/PomodoroCard.qml", gate: "pomodoro.enable", resizable: false },
    todo:          { title: "To-do", url: "../sidebarRight/TodoCard.qml", gate: "todo.enable", minH: 120, maxH: 800 },
    notepad:       { title: "Notepad", url: "../sidebarRight/NotepadCard.qml", gate: "notepad.enable", minH: 120, maxH: 800 }
}

// What a panel is called in edit mode and Settings (tab names come from panelModel.js).
function title(id) { var d = DEFS[id]; return d ? d.title : String(id) }
function def(id) { return DEFS[id] || null }
function resizable(id) { var d = DEFS[id]; return !!d && d.resizable !== false }
// { id: { min, max } } for panelModel.clampSizes.
function limits() {
    var out = {}
    Object.keys(DEFS).forEach(function (id) { if (resizable(id)) out[id] = { min: DEFS[id].minH, max: DEFS[id].maxH } })
    return out
}
// compact < 380 <= regular <= 520 < wide
function widthClass(w) { return w < 380 ? "compact" : w > 520 ? "wide" : "regular" }
function clampWidth(w) { var n = Number(w); return Math.max(320, Math.min(640, isFinite(n) && n > 0 ? n : 460)) }

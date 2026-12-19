import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * A simple month calendar grid view.
 *
 * Optional event indicators: set `showEventDots: true` to render up to
 * 3 colored dots per day, sourced from CalendarSync.getSourceColorsForDate.
 * The grid stays purely visual — actual event interaction lives in the
 * surrounding panel via the dateClicked signal.
 */
Item {
    id: root
    property date displayDate: new Date()
    property date selectedDate: new Date()
    property int firstDayOfWeek: 1 // Monday
    property bool showEventDots: true

    signal dateClicked(date clickedDate)

    // Merge all three calendar feeds — external ICS (CalendarSync), user events
    // (CalendarEvents), and public holidays (Holidays) — into one list/colour set
    // per day, so the dots and the day-detail popup show everything at once. Bumps
    // on each feed's `changed()` signal via the _feedRev tick so bindings refresh.
    property int _feedRev: 0
    Connections { target: CalendarSync; function onEventsUpdated() { root._feedRev++ } }
    Connections { target: CalendarEvents; function onChanged() { root._feedRev++ } }
    Connections { target: Holidays; function onChanged() { root._feedRev++ } }

    function eventsForDate(date) {
        void root._feedRev
        const ics = (CalendarSync.getEventsForDate(date) || [])
        const usr = (CalendarEvents.getEventsForDate(date) || []).map(e => ({
            title: e.title, description: e.description,
            startDate: e.dateTime, allDay: false,
            sourceId: "events", sourceColor: (CalendarEvents.eventColor?.toString?.() ?? "#65558F"),
            isUserEvent: true, id: e.id, category: e.category, priority: e.priority,
            recurrence: e.recurrence, reminderMinutes: e.reminderMinutes
        }))
        const hol = (Holidays.getEventsForDate(date) || [])
        return hol.concat(usr).concat(ics)   // holidays first, then user, then ICS
    }

    function colorsForDate(date) {
        void root._feedRev
        const colors = []
        const seen = new Set()
        for (const e of root.eventsForDate(date)) {
            const c = e.sourceColor
            if (c && !seen.has(c)) { seen.add(c); colors.push(c) }
        }
        return colors
    }

    implicitWidth: 280
    implicitHeight: column.implicitHeight

    // Warm the holiday data for whichever year is on screen.
    onDisplayDateChanged: Holidays.ensureYear(displayDate.getFullYear())
    Component.onCompleted: Holidays.ensureYear(displayDate.getFullYear())

    function prevMonth() {
        displayDate = new Date(displayDate.getFullYear(), displayDate.getMonth() - 1, 1)
    }
    function nextMonth() {
        displayDate = new Date(displayDate.getFullYear(), displayDate.getMonth() + 1, 1)
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        spacing: 4

        // Header: month/year + nav
        RowLayout {
            Layout.fillWidth: true
            ToolbarButton { iconName: "chevron_left"; onClicked: root.prevMonth() }
            StyledText {
                text: Qt.locale().toString(root.displayDate, "MMMM yyyy")
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }
            ToolbarButton { iconName: "chevron_right"; onClicked: root.nextMonth() }
        }

        // Day headers
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: 7
                StyledText {
                    required property int index
                    text: Qt.locale().dayName((index + root.firstDayOfWeek) % 7, Locale.NarrowFormat)
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                    opacity: 0.5
                    Layout.fillWidth: true
                }
            }
        }

        // Day grid
        Grid {
            id: dayGrid
            columns: 7
            Layout.fillWidth: true
            spacing: 2

            property int year: root.displayDate.getFullYear()
            property int month: root.displayDate.getMonth()
            property int daysInMonth: new Date(year, month + 1, 0).getDate()
            property int startDay: {
                const d = new Date(year, month, 1).getDay()
                return (d - root.firstDayOfWeek + 7) % 7
            }

            Repeater {
                model: dayGrid.startDay + dayGrid.daysInMonth
                Item {
                    required property int index
                    width: (dayGrid.width - 12) / 7
                    height: 32
                    // The first `startDay` cells are blank padding that pushes day 1
                    // into its correct weekday column. They must still OCCUPY their
                    // grid cells: a QML Grid skips invisible children entirely, so
                    // `visible: false` here collapsed the padding and shifted every
                    // date left by startDay columns (July 17 2026 showed under W
                    // instead of F). Stay visible-but-blank instead.
                    readonly property bool isPad: index < dayGrid.startDay
                    opacity: isPad ? 0 : 1
                    enabled: !isPad

                    property int dayNum: index - dayGrid.startDay + 1
                    property date thisDate: new Date(dayGrid.year, dayGrid.month, dayNum)
                    property bool isToday: {
                        const now = new Date()
                        return dayNum === now.getDate() && dayGrid.month === now.getMonth() && dayGrid.year === now.getFullYear()
                    }
                    readonly property var dayEvents: isPad ? [] : root.eventsForDate(thisDate)
                    readonly property bool isHoliday: dayEvents.some(e => e.isHoliday)
                    property bool isSelected: dayNum === root.selectedDate.getDate() && dayGrid.month === root.selectedDate.getMonth() && dayGrid.year === root.selectedDate.getFullYear()

                    Rectangle {
                        id: dayCell
                        anchors.centerIn: parent
                        width: 28; height: 28
                        radius: 14
                        color: isSelected ? Appearance?.colors.colPrimary ?? "#65558F"
                            : isToday ? Appearance?.colors.colSecondaryContainer ?? "#E8DEF8"
                            : isHoliday ? ColorUtils.transparentize(Holidays.holidayColor, 0.22)
                            : "transparent"

                        StyledText {
                            anchors.centerIn: parent
                            text: parent.parent.dayNum
                            color: isSelected ? Appearance?.m3colors.m3onPrimary ?? "white"
                                : isHoliday && !isToday ? Holidays.holidayColor
                                : Appearance?.m3colors.m3onBackground ?? "black"
                            font.weight: isToday || isHoliday ? Font.Bold : Font.Normal
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 13
                        }

                        // Event indicators — up to 3 colored dots beneath the
                        // day number when CalendarSync has events on this date.
                        Row {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 2
                            spacing: 2
                            visible: root.showEventDots
                            Repeater {
                                model: root.showEventDots
                                    ? [...new Set(parent.parent.parent.dayEvents.map(e => e.sourceColor).filter(c => c))].slice(0, 3)
                                    : []
                                Rectangle {
                                    required property string modelData
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: modelData
                                    border.width: dayCell.color === Qt.color(modelData) ? 1 : 0
                                    border.color: Appearance?.colors.colOnLayer0 ?? "white"
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.selectedDate = parent.parent.thisDate
                                root.dateClicked(parent.parent.thisDate)
                            }
                        }
                    }
                }
            }
        }

        // The picked day's holidays and events, so clicking a marked day shows what's on it.
        ColumnLayout {
            id: dayDetails
            readonly property var items: root.showEventDots ? root.eventsForDate(root.selectedDate) : []
            visible: items.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 4
            StyledText {
                text: Qt.locale().toString(root.selectedDate, "dddd d MMMM")
                font.weight: Font.DemiBold
                font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                color: Appearance?.colors.colSubtext ?? "#CAC4D0"
            }
            Repeater {
                model: dayDetails.items
                RowLayout {
                    id: ev
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 5
                        width: 8; height: 8; radius: 4
                        color: ev.modelData.sourceColor || (Appearance?.colors.colPrimary ?? "#65558F")
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: ev.modelData.title || "Untitled"
                            wrapMode: Text.Wrap
                            color: Appearance?.colors.colOnLayer1 ?? "#E6E1E5"
                        }
                        StyledText {
                            Layout.fillWidth: true
                            readonly property var start: ev.modelData.startDate ? new Date(ev.modelData.startDate) : null
                            text: (ev.modelData.isHoliday ? "Public holiday" : ev.modelData.allDay || !start || isNaN(start) ? "All day"
                                    : Qt.locale().toString(start, Qt.locale().timeFormat(Locale.ShortFormat)))
                                + (ev.modelData.description ? " · " + ev.modelData.description : "")
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            font.pixelSize: Appearance?.font.pixelSize.smaller ?? 12
                            color: Appearance?.colors.colSubtext ?? "#CAC4D0"
                        }
                    }
                }
            }
        }
    }
}

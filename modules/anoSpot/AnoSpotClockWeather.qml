import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "."

RowLayout {
    spacing: 6
    ServiceLease { service: Weather; name: "anoSpotWeather"; active: parent?.visible ?? true }

    StyledText {
        // A left click on the time opens the calendar (AnoSpot._itemTargetAt).
        readonly property string pillTarget: "calendar"
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        text: AnoSpotState.clockWeather.time
        font.pixelSize: Appearance.font.pixelSize.smaller
        font.weight: Font.Medium
        color: Appearance?.colors?.colOnLayer0 ?? "#cdd6f4"
    }

    StyledText {
        visible: text.length > 0
        // A left click on the temperature opens the weather panel (AnoSpot._itemTargetAt).
        readonly property string pillTarget: "weatherPanel"
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        text: {
            const t = AnoSpotState.clockWeather.weatherTemp;
            return t ? `· ${t}` : "";
        }
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance?.colors?.colOnLayer0Subtle ?? "#a6adc8"
    }
}

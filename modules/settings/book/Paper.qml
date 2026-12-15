import QtQuick

// One page's stock: the binding's paper with the gutter's shadow on the
// binding side (`spineSide` 0 for a left-hand page, 1 for a right-hand one).
// A plain fill and one gradient (his is a noise shader; the shell keeps it flat).
// After dhrruvsharma's Paper.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Rectangle {
    id: paper

    property real spineSide: 0

    color: BookStyle.paper

    Rectangle {
        width: 46
        height: parent.height
        x: paper.spineSide === 0 ? parent.width - width : 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: paper.spineSide === 0 ? "transparent" : Qt.alpha("#000000", BookStyle.lightPaper ? 0.12 : 0.3) }
            GradientStop { position: 1; color: paper.spineSide === 0 ? Qt.alpha("#000000", BookStyle.lightPaper ? 0.12 : 0.3) : "transparent" }
        }
    }
}

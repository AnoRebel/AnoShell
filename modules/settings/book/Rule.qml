import QtQuick

// A rule across a page, drawn the binding's way: single, double, thick (over a
// thin one) or dashed. After dhrruvsharma's Rule.qml (https://github.com/dhrruvsharma/shell, GPL-3.0).
Item {
    id: rule
    readonly property string kind: BookStyle.b.rule
    implicitHeight: rule.kind === "single" ? 1 : rule.kind === "dashed" ? 1 : 4
    height: implicitHeight

    Rectangle { visible: rule.kind !== "dashed"; width: parent.width; height: rule.kind === "thick" ? 2 : 1; color: BookStyle.line }
    Rectangle { visible: rule.kind === "double" || rule.kind === "thick"; y: 3; width: parent.width; height: 1; color: BookStyle.line }
    Row {
        visible: rule.kind === "dashed"
        spacing: 4
        Repeater {
            model: rule.kind === "dashed" ? Math.floor(rule.width / 10) : 0
            Rectangle { width: 6; height: 1; color: BookStyle.line }
        }
    }
}

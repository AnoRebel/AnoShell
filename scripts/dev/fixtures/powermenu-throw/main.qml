import QtQuick

// Fixture for scripts/dev/test-powermenu.sh: throws before it's ready, so the shell opens the ring.
Item {
    property var ctx
    Component.onCompleted: {
        throw new Error("powertest: thrown on purpose")
    }
}

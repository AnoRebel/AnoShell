import QtQuick

// Test fixture (scripts/dev/test-launcher.sh): fixed results while "tr " is typed.
QtObject {
    property bool active: false
    property string query: ""
    readonly property var results: active ? [
        { icon: "science", title: `Test result one: ${query}`, run: () => {} },
        { icon: "science", title: "Test result two", run: () => {} }
    ] : []
}

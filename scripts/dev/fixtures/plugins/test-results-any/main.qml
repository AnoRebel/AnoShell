import QtQuick

// Test fixture (scripts/dev/test-launcher.sh): a fixed result for any query (no prefix).
QtObject {
    property bool active: false
    property string query: ""
    readonly property var results: active ? [{ icon: "science", title: `Any result: ${query}`, run: () => {} }] : []
}

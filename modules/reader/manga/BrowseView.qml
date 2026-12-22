import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs.modules.reader.components
import qs.modules.common.widgets as W

Item {
    id: browseView

    // ── Exposed API ──────────────────────────────────────────────────────────
    readonly property string fontDisplay: Appearance.font.family.title
    readonly property string fontBody:    Appearance.font.family.main

    // Emitted when the user taps a manga card
    signal mangaSelected(string mangaId)

    property string currentTagId: ""

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ── Header ──────────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            height: 60
            color: Appearance.colors.colLayer1
            z: 2

            Divider {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                opacity: 0.5
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 18; rightMargin: 12 }
                spacing: 10

                // Wordmark
                Row {
                    spacing: 0
                    visible: !searchBar.visible
                    Layout.fillWidth: true

                    StyledText {
                        text: "M"
                        font.family: browseView.fontDisplay
                        font.pixelSize: 24
                        font.letterSpacing: 1
                        color: Appearance.m3colors.m3primary
                    }
                    StyledText {
                        text: "anga"
                        font.family: browseView.fontDisplay
                        font.pixelSize: 24
                        font.letterSpacing: 1
                        opacity: 0.85
                    }
                }

                // Search bar
                Rectangle {
                    id: searchBar
                    Layout.fillWidth: true
                    height: 38
                    radius: 19
                    color: Appearance.colors.colLayer2
                    visible: false
                    border.color: searchField.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outlineVariant
                    border.width: searchField.activeFocus ? 1.5 : 1
                    Behavior on border.width { NumberAnimation { duration: AnimationConfig.scaledDuration(120) } }

                    TextInput {
                        id: searchField
                        anchors {
                            verticalCenter: parent.verticalCenter
                            left: parent.left; right: clearBtn.left
                            leftMargin: 16; rightMargin: 6
                        }
                        color: Appearance.m3colors.m3onSurface
                        font.family: browseView.fontBody
                        font.pixelSize: 13
                        clip: true
                        onTextChanged: searchDebounce.restart()
                        Keys.onEscapePressed: {
                            searchBar.visible = false
                            text = ""
                            ReaderManga.fetchByOrigin(browseView.currentTagId, true)
                        }
                    }

                    StyledText {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 16 }
                        text: "Search titles…"
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.family: browseView.fontBody
                        font.pixelSize: 13
                        visible: searchField.text.length === 0
                        opacity: 0.6
                    }

                    // Clear button
                    Item {
                        id: clearBtn
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 10 }
                        width: 22; height: 22
                        visible: searchField.text.length > 0
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(100) } }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 18; height: 18; radius: 9
                            color: Appearance.colors.colLayer4
                        }
                        StyledText {
                            anchors.centerIn: parent
                            text: "✕"
                            color: Appearance.m3colors.m3onSurfaceVariant
                            font.pixelSize: 9
                            font.bold: true
                        }
                        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: searchField.text = "" }
                    }
                }

                Timer {
                    id: searchDebounce
                    interval: 350
                    onTriggered: {
                        if (searchField.text.trim().length > 0)
                            ReaderManga.searchManga(searchField.text.trim(), true)
                        else
                            ReaderManga.fetchByOrigin(browseView.currentTagId, true)
                    }
                }

                // Search toggle button
                Item {
                    width: 40; height: 40

                    Rectangle {
                        anchors.centerIn: parent
                        width: 34; height: 34; radius: 17
                        color: searchBar.visible ? Appearance.m3colors.m3primaryContainer : "transparent"
                        Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(180) } }
                    }
                    StyledText {
                        anchors.centerIn: parent
                        text: "⌕"
                        font.pixelSize: 19
                        color: searchBar.visible ? Appearance.m3colors.m3onPrimaryContainer : Appearance.m3colors.m3onSurfaceVariant
                        Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(180) } }
                    }
                    MouseArea {
                        cursorShape: Qt.PointingHandCursor
                        anchors.fill: parent
                        onClicked: {
                            searchBar.visible = !searchBar.visible
                            if (searchBar.visible) {
                                searchField.forceActiveFocus()
                            } else {
                                searchField.text = ""
                                ReaderManga.fetchByOrigin(browseView.currentTagId, true)
                            }
                        }
                    }
                }
            }
        }

        // ── Tag filter chips ─────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            height: 48
            color: Appearance.colors.colLayer1
            clip: true

            Divider {
                anchors { top: parent.top; left: parent.left; right: parent.right }
                opacity: 0.25
            }

            ListView {
                ReaderWheel {}
                id: tagList
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                orientation: ListView.Horizontal
                spacing: 7
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                model: ListModel {
                    ListElement { label: "Hot";     tagId: ""       }
                    ListElement { label: "Latest";  tagId: "latest" }
                    ListElement { label: "Manga";   tagId: "ja"     }
                    ListElement { label: "Manhwa";  tagId: "ko"     }
                    ListElement { label: "Manhua";  tagId: "zh"     }
                }

                delegate: Item {
                    width: chip.implicitWidth + 28
                    height: tagList.height

                    Rectangle {
                        id: chip
                        anchors.centerIn: parent
                        implicitWidth: chipLabel.implicitWidth + 28
                        height: 30
                        radius: 15
                        color: browseView.currentTagId === tagId
                            ? Appearance.m3colors.m3primary
                            : Appearance.colors.colLayer2
                        border.color: browseView.currentTagId === tagId
                            ? Appearance.m3colors.m3primary
                            : Appearance.m3colors.m3outlineVariant
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(180) } }

                        StyledText {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: label
                            font.family: browseView.fontBody
                            font.pixelSize: 12
                            font.letterSpacing: 0.6
                            color: browseView.currentTagId === tagId
                                ? Appearance.m3colors.m3onPrimary
                                : Appearance.m3colors.m3onSurfaceVariant
                            Behavior on color { ColorAnimation { duration: AnimationConfig.scaledDuration(180) } }
                        }
                    }

                    MouseArea {
                        cursorShape: Qt.PointingHandCursor
                        anchors.fill: parent
                        onClicked: {
                            browseView.currentTagId = tagId
                            searchField.text = ""
                            searchBar.visible = false
                            ReaderManga.fetchByOrigin(tagId, true)
                        }
                    }
                }
            }

            Divider {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                opacity: 0.3
            }
        }

        // ── Main content area ────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Loading state: ghost cards where the first page will land
            SkeletonGrid {
                anchors.fill: parent
                z: 10
                active: ReaderManga.isFetchingManga && ReaderManga.mangaList.length === 0
                cellWidth: (width - 30) / 4
                ratio: 1.58
            }

            // More pages on the way
            LoadingBar {
                anchors { top: parent.top; left: parent.left; right: parent.right }
                z: 11
                active: ReaderManga.isFetchingManga && ReaderManga.mangaList.length > 0
            }

            // Nothing came back (and no error)
            W.EmptyState {
                anchors.centerIn: parent
                width: Math.min(parent.width - 40, 320)
                z: 9
                visible: !ReaderManga.isFetchingManga && ReaderManga.mangaError.length === 0 && ReaderManga.mangaList.length === 0
                icon: "search_off"
                title: ReaderManga.currentSearchText.length > 0 ? `No manga found for "${ReaderManga.currentSearchText}"` : "Nothing to show here"
                hint: ReaderManga.currentSearchText.length > 0 ? "Try fewer or different words" : "Try another tab, or search"
            }

            // Error state
            Rectangle {
                anchors.fill: parent
                color: Appearance.colors.colLayer0Base
                visible: ReaderManga.mangaError.length > 0 && !ReaderManga.isFetchingManga
                z: 9

                Column {
                    anchors.centerIn: parent
                    spacing: 10
                    StyledText {
                        text: "⚠"
                        font.pixelSize: 32
                        color: Appearance.m3colors.m3error
                        anchors.horizontalCenter: parent.horizontalCenter
                        opacity: 0.8
                    }
                    StyledText {
                        text: ReaderManga.mangaError
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: 12
                        font.family: browseView.fontBody
                        wrapMode: Text.Wrap
                        width: 260
                        horizontalAlignment: Text.AlignHCenter
                        lineHeight: 1.4
                    }
                    W.RippleButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        buttonText: "Retry"
                        onClicked: ReaderManga.currentSearchText.length > 0 ? ReaderManga.searchManga(ReaderManga.currentSearchText, true) : ReaderManga.fetchByOrigin(browseView.currentTagId, true)
                    }
                }
            }

            // ── Manga grid ───────────────────────────────────────────────────
            GridView {
                ReaderWheel {}
                id: mangaGrid
                anchors.fill: parent
                anchors.margins: 10
                cellWidth: (width - 10) / 4
                cellHeight: cellWidth * 1.58
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                // A ScriptModel diffs each new array against the last, so appending a
                // page inserts rows instead of resetting the view (and its scroll).
                model: ScriptModel { values: ReaderManga.mangaList }

                ScrollBar.vertical: StyledScrollBar {
                }

                onContentYChanged: {
                    if (contentY + height > contentHeight - cellHeight * 2)
                        ReaderManga.fetchNextMangaPage()
                }

                delegate: Item {
                    width: mangaGrid.cellWidth
                    height: mangaGrid.cellHeight

                    ClickableRect {
                        id: card
                        anchors { fill: parent; margins: 5 }
                        radius: 12
                        color: Appearance.colors.colLayer2
                        clip: true

                        CoverPlaceholder {
                            anchors.fill: coverImg
                            status: coverImg.status
                        }

                        // Cover image
                        Image {
                            id: coverImg
                            anchors { top: parent.top; left: parent.left; right: parent.right }
                            height: parent.height - titleBar.height
                            source: modelData.thumbUrl || ""
                            sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(300) } }

                            // Type badge
                            Rectangle {
                                visible: modelData.type && modelData.type.length > 0
                                anchors { top: parent.top; right: parent.right; topMargin: 8; rightMargin: 8 }
                                height: 20
                                radius: 10
                                width: typeText.implicitWidth + 14
                                color: Qt.rgba(0, 0, 0, 0.7)

                                StyledText {
                                    id: typeText
                                    anchors.centerIn: parent
                                    text: (modelData.type || "").toUpperCase()
                                    font.family: browseView.fontBody
                                    font.pixelSize: 8
                                    font.letterSpacing: 1
                                    font.bold: true
                                    color: Appearance.m3colors.m3primaryFixedDim
                                }
                            }

                            // Gradient vignette at bottom of cover
                            Rectangle {
                                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                                height: 56
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Appearance.colors.colLayer2 }
                                }
                            }
                        }

                        // Title bar
                        Rectangle {
                            id: titleBar
                            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                            height: titleText.implicitHeight + 18
                            color: Appearance.colors.colLayer2
                            radius: 12

                            StyledText {
                                id: titleText
                                anchors {
                                    left: parent.left; right: parent.right
                                    verticalCenter: parent.verticalCenter
                                    leftMargin: 10; rightMargin: 10
                                }
                                text: modelData.title || ""
                                font.family: browseView.fontBody
                                font.pixelSize: 11
                                font.letterSpacing: 0.2
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.3
                            }
                        }

                        // Hover + press overlay
                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: Appearance.m3colors.m3primary
                            opacity: card.pressed
                                ? 0.16
                                : (card.hovered ? 0.07 : 0)
                            Behavior on opacity { NumberAnimation { duration: AnimationConfig.scaledDuration(130) } }
                        }

                        // Scale effect on hover
                        transform: Scale {
                            origin.x: card.width / 2
                            origin.y: card.height / 2
                            xScale: card.pressed ? 0.97 : 1.0
                            yScale: card.pressed ? 0.97 : 1.0
                            Behavior on xScale { NumberAnimation { duration: AnimationConfig.scaledDuration(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel } }
                            Behavior on yScale { NumberAnimation { duration: AnimationConfig.scaledDuration(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel } }
                        }

                        onClicked: {
                                ReaderManga.fetchMangaDetail(modelData.id)
                                browseView.mangaSelected(modelData.id)
                            }
                    }
                }
            }
        }
    }
}

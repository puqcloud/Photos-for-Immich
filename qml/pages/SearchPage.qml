import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Page {
    id: searchPage

    header: Item {
        width: searchPage.width
        height: 0
        visible: false
    }

    property var searchResults: []
    property bool isSearching: false
    property string currentQuery: ""
    // Set to true when this page is pushed on the stack (not a main tab),
    // so a back button is shown in the search bar
    property bool showBack: false

    // Top Search Bar (Immich Style)
    Rectangle {
        id: searchBar
        anchors.top: parent.top
        width: parent.width
        height: units.gu(8)
        color: Theme.background
        z: 10

        Rectangle {
            width: parent.width - units.gu(4)
            height: units.gu(5.5)
            radius: units.gu(2.75)
            color: "#F0F2F5"
            anchors.centerIn: parent

            Row {
                anchors {
                    fill: parent
                    leftMargin: units.gu(2)
                    rightMargin: units.gu(2)
                }
                spacing: units.gu(1.5)

                Icon {
                    name: "back"
                    width: units.gu(2.4)
                    height: units.gu(2.4)
                    color: Theme.textDark
                    visible: searchPage.showBack
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -units.gu(1)
                        onClicked: pageStack.pop()
                    }
                }

                Icon {
                    name: "find"
                    width: units.gu(2.4)
                    height: units.gu(2.4)
                    color: Theme.primary
                    visible: !searchPage.showBack
                    anchors.verticalCenter: parent.verticalCenter
                }

                TextInput {
                    id: searchInput
                    width: parent.width - units.gu(9) - (searchPage.showBack ? units.gu(3) : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: units.gu(2)
                    color: Theme.textDark
                    clip: true
                    onAccepted: performSearch(text.trim())
                    onTextChanged: searchDebounce.restart()

                    Text {
                        text: i18n.tr("Search your photos")
                        visible: !searchInput.text && !searchInput.inputMethodComposing
                        color: Theme.textMuted
                        font.pixelSize: units.gu(2)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Icon {
                    name: searchInput.text.length > 0 ? "clear" : "find"
                    width: units.gu(2.4)
                    height: units.gu(2.4)
                    color: Theme.primary
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (searchInput.text.length > 0) {
                                searchInput.text = "";
                                searchPage.searchResults = [];
                                searchPage.currentQuery = "";
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: 400
        onTriggered: {
            var q = searchInput.text.trim();
            if (q.length >= 2) performSearch(q);
        }
    }

    // Results + Empty states
    Item {
        id: resultsArea
        anchors.top: searchBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        PhotoTimelineView {
            anchors.fill: parent
            photos: searchPage.searchResults
            showFilterPill: false
            visible: searchPage.searchResults.length > 0
        }

        ActivityIndicator {
            anchors.centerIn: parent
            running: searchPage.isSearching
            visible: running
        }

        // Empty state
        Flickable {
            anchors.fill: parent
            visible: searchPage.searchResults.length === 0 && !searchPage.isSearching && !searchPage.currentQuery
            contentHeight: defaultCol.height + units.gu(4)
            clip: true

            Column {
                id: defaultCol
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: units.gu(2)
                spacing: units.gu(3)

                // Illustration
                Icon {
                    name: "camera-app"
                    width: units.gu(12)
                    height: units.gu(12)
                    color: Theme.primary
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("Search for your photos and videos")
                    font.pixelSize: units.gu(1.8)
                    font.weight: Font.DemiBold
                    color: Theme.textDark
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                // Options Card
                Rectangle {
                    width: parent.width - units.gu(4)
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: optionsCol.height
                    radius: units.gu(2)
                    color: "#F6F6F9"

                    Column {
                        id: optionsCol
                        width: parent.width

                        Repeater {
                            model: [
                                { text: i18n.tr("Recently taken"), icon: "history", action: "recent" },
                                { text: i18n.tr("Recently added"), icon: "import", action: "added" },
                                { text: i18n.tr("Videos"), icon: "media-playback-start", action: "video" },
                                { text: i18n.tr("Favorites"), icon: "like", action: "favorites" }
                            ]

                            Item {
                                width: parent.width
                                height: units.gu(7)

                                Rectangle {
                                    anchors.fill: parent
                                    color: optMouse.pressed ? "#EBEBEF" : "transparent"
                                    radius: index === 0 ? units.gu(2) : (index === 3 ? units.gu(2) : 0)

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: units.gu(2.5)
                                        anchors.rightMargin: units.gu(2.5)
                                        spacing: units.gu(2)

                                        Icon {
                                            name: modelData.icon
                                            width: units.gu(2.4)
                                            height: units.gu(2.4)
                                            color: Theme.textDark
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        Label {
                                            text: modelData.text
                                            font.pixelSize: units.gu(1.8)
                                            font.weight: Font.DemiBold
                                            color: Theme.textDark
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }

                                    MouseArea {
                                        id: optMouse
                                        anchors.fill: parent
                                        onClicked: {
                                            if (modelData.action === "favorites") {
                                                pageStack.push(Qt.resolvedUrl("FavoritesPage.qml"));
                                            } else {
                                                loadQuickOption(modelData.action);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            visible: searchPage.searchResults.length === 0 && !searchPage.isSearching && searchPage.currentQuery.length > 0
            spacing: units.gu(1)
            width: parent.width - units.gu(6)

            Icon {
                name: "image-missing"
                width: units.gu(6)
                height: units.gu(6)
                color: "#D0D4DC"
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Label {
                text: i18n.tr("No items found for \"%1\"").arg(searchPage.currentQuery)
                font.pixelSize: units.gu(1.8)
                color: Theme.textMuted
                anchors.horizontalCenter: parent.horizontalCenter
                horizontalAlignment: Text.AlignHCenter
                width: parent.width
                wrapMode: Text.Wrap
                maximumLineCount: 3
            }
        }
    }

    function performSearch(query) {
        if (!query || query.length === 0) return;
        searchPage.currentQuery = query;
        searchPage.isSearching = true;
        searchPage.searchResults = [];

        Api.searchItems(mainView.serverUrl, mainView.sid, mainView.synotoken, query, 0, 500, function(err, data) {
            searchPage.isSearching = false;
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Search Error"), err.message);
                }
            } else if (data && data.list) {
                searchPage.searchResults = data.list;
            }
        });
    }

    function loadQuickOption(action) {
        if (!mainView.sid) return;
        searchPage.isSearching = true;
        searchPage.currentQuery = "";
        Api.getPhotos(mainView.serverUrl, mainView.sid, mainView.synotoken, 1, 1000, function(err, data) {
            searchPage.isSearching = false;
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Error"), err.message);
                }
                return;
            }
            var list = (data && data.list) ? data.list : [];
            if (action === "recent") {
                list.sort(function(a, b) { return (b.time || 0) - (a.time || 0); });
            } else if (action === "added") {
                list.sort(function(a, b) { return (b.indexed_time || 0) - (a.indexed_time || 0); });
            } else if (action === "video") {
                list = list.filter(function(p) { return p.type === "video"; });
            }
            searchPage.searchResults = list;
        });
    }

    function focusSearch() {
        searchInput.forceActiveFocus();
    }
}

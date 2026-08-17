import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Item {
    id: albumsTab
    anchors.fill: parent

    property var albums: []
    property var displayedAlbums: []
    property int columnCount: 2
    property real itemSpacing: units.gu(1)
    property string currentSearchQuery: ""
    property string activeFilter: "all" // all, shared, my

    Connections {
        target: mainView
        onItemDeleted: loadAlbums()
        onAlbumDeleted: {
            var updated = albumsTab.albums.slice();
            for (var i = 0; i < updated.length; i++) {
                if (updated[i].id === albumId) {
                    updated.splice(i, 1);
                    albumsTab.albums = updated;
                    applyFilters();
                    break;
                }
            }
        }
        onAlbumUpdated: loadAlbums()
        onMemoryCacheCleared: loadAlbums()
    }

    Component.onCompleted: {
        loadAlbums();
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            isMainHeader: true
            showAdd: true
            showProfile: true
            onAddClicked: createAlbumSheet.open()
            onProfileClicked: pageStack.push(Qt.resolvedUrl("MorePage.qml"))
        }

        // Search albums bar
        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: Theme.background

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
                        name: "find"
                        width: units.gu(2.2)
                        height: units.gu(2.2)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TextInput {
                        id: searchInput
                        width: parent.width - units.gu(6)
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: units.gu(2)
                        color: Theme.textDark
                        clip: true
                        onTextChanged: {
                            albumsTab.currentSearchQuery = text.trim();
                            applyFilters();
                        }

                        Text {
                            text: i18n.tr("Search albums")
                            visible: !searchInput.text && !searchInput.inputMethodComposing
                            color: Theme.textMuted
                            font.pixelSize: units.gu(2)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        // Filter chips (All, Shared with me, My albums)
        Item {
            width: parent.width
            height: units.gu(6)
            
            Flickable {
                anchors.fill: parent
                contentWidth: chipRow.width + units.gu(4)
                clip: true

                Row {
                    id: chipRow
                    anchors.left: parent.left
                    anchors.leftMargin: units.gu(2)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(1)

                    Repeater {
                        model: [
                            { text: i18n.tr("All"), id: "all" },
                            { text: i18n.tr("My albums"), id: "my" }
                        ]

                        Rectangle {
                            height: units.gu(4.2)
                            width: chipLabel.width + units.gu(3)
                            radius: units.gu(2.1)
                            color: albumsTab.activeFilter === modelData.id ? Theme.primary : "transparent"
                            border.color: albumsTab.activeFilter === modelData.id ? "transparent" : "#E0E0E0"
                            border.width: units.dp(1)

                            Label {
                                id: chipLabel
                                text: modelData.text
                                font.pixelSize: units.gu(1.6)
                                font.weight: Font.Normal
                                color: albumsTab.activeFilter === modelData.id ? "white" : Theme.textDark
                                anchors.centerIn: parent
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    albumsTab.activeFilter = modelData.id;
                                    applyFilters();
                                }
                            }
                        }
                    }
                }
            }
        }
        
        // Sort label
        Item {
            width: parent.width
            height: units.gu(5)
            
            Row {
                anchors.left: parent.left
                anchors.leftMargin: units.gu(2)
                anchors.verticalCenter: parent.verticalCenter
                spacing: units.gu(1)
                
                Icon {
                    name: "up" // upward arrow for sort
                    width: units.gu(1.8)
                    height: units.gu(1.8)
                    color: Theme.textDark
                    anchors.verticalCenter: parent.verticalCenter
                    rotation: 180
                }
                
                Label {
                    text: i18n.tr("Most recent photo")
                    font.pixelSize: units.gu(1.8)
                    font.weight: Font.DemiBold
                    color: Theme.textDark
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            
            Icon {
                name: "folder" // layout grid icon
                width: units.gu(2.6)
                height: units.gu(2.6)
                color: Theme.textDark
                anchors.right: parent.right
                anchors.rightMargin: units.gu(2)
                anchors.verticalCenter: parent.verticalCenter
                
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        mainView.showToast(i18n.tr("View layout toggle not implemented yet"), false, false);
                    }
                }
            }
        }

        // Albums Grid or Empty state
        Item {
            width: parent.width
            height: parent.height - units.gu(25)
            
            Flickable {
                anchors.fill: parent
                contentHeight: albumFlow.height + units.gu(4)
                clip: true
                visible: albumsTab.displayedAlbums.length > 0

                Flow {
                    id: albumFlow
                    width: parent.width - units.gu(4)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: albumsTab.itemSpacing

                    Repeater {
                        model: albumsTab.displayedAlbums

                        AlbumCard {
                            width: (albumFlow.width - albumsTab.itemSpacing * (albumsTab.columnCount - 1)) / albumsTab.columnCount
                            title: modelData.name || ""
                            itemCount: modelData.item_count || 0
                            dateText: {
                                if (modelData.create_time) {
                                    var d = new Date(modelData.create_time * 1000);
                                    var months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
                                    return months[d.getMonth()] + " " + d.getDate() + ", " + d.getFullYear();
                                }
                                return "";
                            }
                            albumData: modelData
                            coverUrl: {
                                if (modelData.cover && modelData.cover.additional && modelData.cover.additional.thumbnail) {
                                    return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken,
                                                                  modelData.cover.id, modelData.cover.additional.thumbnail.cache_key, "m");
                                }
                                return "";
                            }
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("AlbumDetailPage.qml"), { albumData: modelData });
                            }
                        }
                    }
                }
            }
            
            // Empty State
            Column {
                anchors.centerIn: parent
                visible: albumsTab.displayedAlbums.length === 0 && !mainView.loading
                spacing: units.gu(2)
                
                Label {
                    text: i18n.tr("No albums found matching your search")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textDark
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }

    // Create Album Bottom Sheet
    BottomSheet {
        id: createAlbumSheet
        contentHeight: units.gu(20)

        Column {
            anchors.fill: parent
            anchors.topMargin: units.gu(1)
            spacing: 0

            Rectangle {
                width: parent.width
                height: units.gu(6)
                color: createSelMouse.pressed ? "#F0F0F2" : "transparent"
                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(2)
                    spacing: units.gu(2)
                    Icon {
                        name: "image-x-generic"
                        width: units.gu(3); height: units.gu(3)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        text: i18n.tr("Create album")
                        font.pixelSize: units.gu(1.9)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: createSelMouse
                    anchors.fill: parent
                    onClicked: {
                        createAlbumSheet.close();
                        mainView.showInputDialog(
                            i18n.tr("New Album"),
                            i18n.tr("Enter album name to create"),
                            i18n.tr("Create"),
                            i18n.tr("Cancel"),
                            function(text) {
                                if (!text) return;
                                mainView.showLoading(i18n.tr("Creating album..."));
                                Api.createAlbum(mainView.serverUrl, mainView.sid, mainView.synotoken, text, [], function(err) {
                                    mainView.hideLoading();
                                    if (err) {
                                        mainView.showToast(i18n.tr("Failed to create album"), true, false);
                                    } else {
                                        mainView.showToast(i18n.tr("Album created"), false, true);
                                        loadAlbums();
                                    }
                                });
                            }
                        );
                    }
                }
            }

            Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

            Rectangle {
                width: parent.width
                height: units.gu(5)
                color: canMouse.pressed ? "#F0F0F2" : "transparent"
                Label {
                    text: i18n.tr("Cancel")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textMuted
                    anchors.centerIn: parent
                }
                MouseArea {
                    id: canMouse
                    anchors.fill: parent
                    onClicked: createAlbumSheet.close()
                }
            }
        }
    }

    function loadAlbums() {
        if (!mainView.sid) return;
        mainView.showLoading(i18n.tr("Loading albums..."));
        Api.getAlbums(mainView.serverUrl, mainView.sid, mainView.synotoken, 0, 100, function(err, data) {
            mainView.hideLoading();
            if (!err && data && data.list) {
                albumsTab.albums = data.list;
                applyFilters();
            }
        });
    }

    function applyFilters() {
        var filtered = albumsTab.albums;
        
        // Search filter
        if (albumsTab.currentSearchQuery.length > 0) {
            var q = albumsTab.currentSearchQuery.toLowerCase();
            filtered = filtered.filter(function(album) {
                return album.name && album.name.toLowerCase().indexOf(q) !== -1;
            });
        }
        
        // Chip filter
        if (albumsTab.activeFilter === "my") {
            // All albums returned by the API are the user's own albums
        }
        
        albumsTab.displayedAlbums = filtered;
    }
}

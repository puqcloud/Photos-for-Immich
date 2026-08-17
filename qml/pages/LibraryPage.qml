import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Item {
    id: libraryTab
    anchors.fill: parent

    property var peopleList: []
    property var placesList: []
    property int deviceCount: (typeof backupManager !== "undefined") ? backupManager.localFiles.length : 0

    Component.onCompleted: {
        loadData();
    }

    function loadData() {
        if (!mainView.sid) return;
        Api.getPeople(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            if (!err && data) {
                libraryTab.peopleList = data.list || [];
            }
        });
        Api.getPlaces(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            if (!err && data) {
                libraryTab.placesList = data.list || [];
            }
        });
    }

    function cityNameOf(item) {
        if (!item) return "";
        if (item.additional && item.additional.address && item.additional.address.city) {
            return item.additional.address.city;
        }
        return "";
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            isMainHeader: true
            showProfile: true
            onProfileClicked: pageStack.push(Qt.resolvedUrl("MorePage.qml"))
        }

        Flickable {
            width: parent.width
            height: parent.height - units.gu(6)
            contentHeight: contentCol.height + units.gu(3)
            clip: true

            Column {
                id: contentCol
                width: parent.width
                spacing: units.gu(2)

                Item { width: 1; height: units.gu(0.5) }

                // --- People & Places cards ---
                Row {
                    id: cardsRow
                    width: parent.width - units.gu(4)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: units.gu(1.5)

                    // People card
                    Column {
                        width: (cardsRow.width - units.gu(1.5)) / 2
                        spacing: units.gu(1)

                        Rectangle {
                            width: parent.width
                            height: parent.width
                            radius: units.gu(2)
                            color: "#F2F3F7"
                            clip: true

                            Grid {
                                id: facesGrid
                                anchors.centerIn: parent
                                width: parent.width - units.gu(3)
                                height: width
                                columns: 2
                                rows: 2
                                spacing: units.gu(1)
                                visible: libraryTab.peopleList.length > 0

                                Repeater {
                                    model: 4
                                    Rectangle {
                                        width: (facesGrid.width - units.gu(1)) / 2
                                        height: width
                                        radius: width / 2
                                        color: "#E2E4EB"
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: (libraryTab.peopleList.length > index)
                                                ? Api.getPersonThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, libraryTab.peopleList[index].id)
                                                : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                            visible: status === Image.Ready
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "stock_person"
                                            width: parent.width * 0.55
                                            height: parent.height * 0.55
                                            color: "#A9AFBC"
                                            visible: (libraryTab.peopleList.length <= index)
                                        }
                                    }
                                }
                            }

                            // Empty state
                            Column {
                                anchors.centerIn: parent
                                spacing: units.gu(1)
                                visible: libraryTab.peopleList.length === 0

                                Icon {
                                    name: "stock_person"
                                    width: units.gu(5)
                                    height: units.gu(5)
                                    color: "#A9AFBC"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }

                                Label {
                                    text: i18n.tr("No people yet")
                                    font.pixelSize: units.gu(1.3)
                                    color: Theme.textMuted
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: pageStack.push(Qt.resolvedUrl("PeoplePage.qml"))
                            }
                        }

                        Label {
                            text: libraryTab.peopleList.length > 0
                                ? i18n.tr("People") + " · " + libraryTab.peopleList.length
                                : i18n.tr("People")
                            font.pixelSize: units.gu(1.6)
                            font.weight: Font.DemiBold
                            color: Theme.textDark
                        }
                    }

                    // Places card
                    Column {
                        width: (cardsRow.width - units.gu(1.5)) / 2
                        spacing: units.gu(1)

                        Rectangle {
                            width: parent.width
                            height: parent.width
                            radius: units.gu(2)
                            color: "#E8F8EF"
                            clip: true

                            Image {
                                id: placeCover
                                anchors.fill: parent
                                source: libraryTab.placesList.length > 0
                                    ? Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, libraryTab.placesList[0].id, "", "m")
                                    : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                visible: status === Image.Ready
                            }

                            // Empty state
                            Column {
                                anchors.centerIn: parent
                                spacing: units.gu(1)
                                visible: libraryTab.placesList.length === 0

                                Icon {
                                    name: "location"
                                    width: units.gu(5)
                                    height: units.gu(5)
                                    color: "#4DB98C"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }

                                Label {
                                    text: i18n.tr("No places yet")
                                    font.pixelSize: units.gu(1.3)
                                    color: Theme.textMuted
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }

                            // City name overlay
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: placeNameOverlay.height + units.gu(1.2)
                                color: "#99000000"
                                visible: placeCover.status === Image.Ready

                                Label {
                                    id: placeNameOverlay
                                    anchors.centerIn: parent
                                    text: libraryTab.placesList.length > 0 ? libraryTab.cityNameOf(libraryTab.placesList[0]) : ""
                                    color: "#ffffff"
                                    font.pixelSize: units.gu(1.4)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    width: parent.width - units.gu(1.5)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: pageStack.push(Qt.resolvedUrl("PlacesPage.qml"))
                            }
                        }

                        Label {
                            text: libraryTab.placesList.length > 0
                                ? i18n.tr("Places") + " · " + libraryTab.placesList.length
                                : i18n.tr("Places")
                            font.pixelSize: units.gu(1.6)
                            font.weight: Font.DemiBold
                            color: Theme.textDark
                        }
                    }
                }

                // --- List card ---
                Rectangle {
                    width: parent.width - units.gu(4)
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: listCol.height
                    radius: units.gu(2)
                    color: "#F6F6F9"
                    clip: true

                    Column {
                        id: listCol
                        width: parent.width

                        // On this device
                        Rectangle {
                            width: parent.width
                            height: units.gu(6)
                            radius: units.gu(2)
                            color: deviceRowMouse.pressed ? "#EBEBEF" : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(1.5)
                                spacing: units.gu(2)

                                Icon {
                                    name: "image-x-generic"
                                    width: units.gu(2.4)
                                    height: units.gu(2.4)
                                    color: Theme.textDark
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Column {
                                    width: parent.width - units.gu(9)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: units.dp(2)

                                    Label {
                                        text: i18n.tr("On this device")
                                        font.pixelSize: units.gu(1.7)
                                        font.weight: Font.DemiBold
                                        color: Theme.textDark
                                    }

                                    Label {
                                        text: libraryTab.deviceCount > 0
                                            ? i18n.tr("%1 photos").arg(libraryTab.deviceCount)
                                            : i18n.tr("No photos")
                                        font.pixelSize: units.gu(1.3)
                                        color: Theme.textMuted
                                    }
                                }

                                Icon {
                                    name: "next"
                                    width: units.gu(2)
                                    height: units.gu(2)
                                    color: Theme.textMuted
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: deviceRowMouse
                                anchors.fill: parent
                                onClicked: pageStack.push(Qt.resolvedUrl("UploadsPage.qml"))
                            }
                        }

                        Rectangle { width: parent.width - units.gu(4); height: units.dp(1); color: Theme.divider; anchors.horizontalCenter: parent.horizontalCenter }

                        // Favorites
                        Rectangle {
                            width: parent.width
                            height: units.gu(6)
                            color: favRowMouse.pressed ? "#EBEBEF" : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(1.5)
                                spacing: units.gu(2)

                                Icon {
                                    name: "like"
                                    width: units.gu(2.4)
                                    height: units.gu(2.4)
                                    color: Theme.textDark
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Label {
                                    text: i18n.tr("Favorites")
                                    font.pixelSize: units.gu(1.7)
                                    font.weight: Font.DemiBold
                                    color: Theme.textDark
                                    width: parent.width - units.gu(9)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Icon {
                                    name: "next"
                                    width: units.gu(2)
                                    height: units.gu(2)
                                    color: Theme.textMuted
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: favRowMouse
                                anchors.fill: parent
                                onClicked: pageStack.push(Qt.resolvedUrl("FavoritesPage.qml"))
                            }
                        }

                        Rectangle { width: parent.width - units.gu(4); height: units.dp(1); color: Theme.divider; anchors.horizontalCenter: parent.horizontalCenter }

                        // Sharing
                        Rectangle {
                            width: parent.width
                            height: units.gu(6)
                            color: shareRowMouse.pressed ? "#EBEBEF" : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(1.5)
                                spacing: units.gu(2)

                                Icon {
                                    name: "share"
                                    width: units.gu(2.4)
                                    height: units.gu(2.4)
                                    color: Theme.textDark
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Label {
                                    text: i18n.tr("Sharing")
                                    font.pixelSize: units.gu(1.7)
                                    font.weight: Font.DemiBold
                                    color: Theme.textDark
                                    width: parent.width - units.gu(9)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Icon {
                                    name: "next"
                                    width: units.gu(2)
                                    height: units.gu(2)
                                    color: Theme.textMuted
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: shareRowMouse
                                anchors.fill: parent
                                onClicked: pageStack.push(Qt.resolvedUrl("SharingPage.qml"))
                            }
                        }

                        Rectangle { width: parent.width - units.gu(4); height: units.dp(1); color: Theme.divider; anchors.horizontalCenter: parent.horizontalCenter }

                        // Archive
                        Rectangle {
                            width: parent.width
                            height: units.gu(6)
                            color: archRowMouse.pressed ? "#EBEBEF" : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(1.5)
                                spacing: units.gu(2)

                                Icon {
                                    name: "stock_folder"
                                    width: units.gu(2.4)
                                    height: units.gu(2.4)
                                    color: Theme.textDark
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Label {
                                    text: i18n.tr("Archive")
                                    font.pixelSize: units.gu(1.7)
                                    font.weight: Font.DemiBold
                                    color: Theme.textDark
                                    width: parent.width - units.gu(9)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Icon {
                                    name: "next"
                                    width: units.gu(2)
                                    height: units.gu(2)
                                    color: Theme.textMuted
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: archRowMouse
                                anchors.fill: parent
                                onClicked: {
                                    pageStack.push(Qt.resolvedUrl("AlbumDetailPage.qml"), {
                                        albumData: { id: -6, name: i18n.tr("Archive") }
                                    });
                                }
                            }
                        }

                        Rectangle { width: parent.width - units.gu(4); height: units.dp(1); color: Theme.divider; anchors.horizontalCenter: parent.horizontalCenter }

                        // Trash
                        Rectangle {
                            width: parent.width
                            height: units.gu(6)
                            radius: units.gu(2)
                            color: trashRowMouse.pressed ? "#EBEBEF" : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(1.5)
                                spacing: units.gu(2)

                                Icon {
                                    name: "delete"
                                    width: units.gu(2.4)
                                    height: units.gu(2.4)
                                    color: Theme.textDark
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Label {
                                    text: i18n.tr("Trash")
                                    font.pixelSize: units.gu(1.7)
                                    font.weight: Font.DemiBold
                                    color: Theme.textDark
                                    width: parent.width - units.gu(9)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Icon {
                                    name: "next"
                                    width: units.gu(2)
                                    height: units.gu(2)
                                    color: Theme.textMuted
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: trashRowMouse
                                anchors.fill: parent
                                onClicked: {
                                    pageStack.push(Qt.resolvedUrl("AlbumDetailPage.qml"), {
                                        albumData: { id: -7, name: i18n.tr("Trash") }
                                    });
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

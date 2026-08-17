import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Page {
    id: placesPage

    header: Item {
        width: placesPage.width
        height: 0
        visible: false
    }

    property var places: []
    property bool loading: false

    function loadPlaces() {
        if (!mainView.sid) return;
        loading = true;
        Api.getPlaces(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            loading = false;
            if (!err && data) {
                placesPage.places = data.list || [];
            } else if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load places"), true, false);
                }
            }
        });
    }

    Component.onCompleted: {
        loadPlaces();
    }

    function cityNameOf(item) {
        if (!item) return "";
        if (item.additional && item.additional.address && item.additional.address.city) {
            return item.additional.address.city;
        }
        return "";
    }

    function countryNameOf(item) {
        if (!item) return "";
        if (item.additional && item.additional.address && item.additional.address.country) {
            return item.additional.address.country;
        }
        return "";
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            title: i18n.tr("Places")
            showBack: true
            onBackClicked: pageStack.pop()
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(6)

            GridView {
                id: placesGrid
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                clip: true
                cellWidth: width / 2
                cellHeight: cellWidth + units.gu(4)
                model: placesPage.places
                visible: placesPage.places.length > 0

                delegate: Item {
                    width: placesGrid.cellWidth
                    height: placesGrid.cellHeight

                    Column {
                        anchors.fill: parent
                        anchors.margins: units.gu(0.75)
                        spacing: units.gu(1)

                        Rectangle {
                            width: parent.width
                            height: parent.width
                            radius: units.gu(2)
                            color: "#EAECEF"
                            clip: true

                            Image {
                                id: placeImage
                                anchors.fill: parent
                                source: Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, modelData.id, "", "m")
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                visible: status === Image.Ready
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "location"
                                width: units.gu(5)
                                height: units.gu(5)
                                color: "#9CA3AF"
                                visible: placeImage.status !== Image.Ready
                            }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: cityLabelOverlay.height + units.gu(1)
                                color: "#99000000"
                                visible: placeImage.status === Image.Ready

                                Label {
                                    id: cityLabelOverlay
                                    anchors.centerIn: parent
                                    text: placesPage.cityNameOf(modelData)
                                    color: "#ffffff"
                                    font.pixelSize: units.gu(1.4)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    width: parent.width - units.gu(1)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: units.dp(2)
                            visible: placeImage.status !== Image.Ready

                            Label {
                                text: placesPage.cityNameOf(modelData)
                                font.pixelSize: units.gu(1.5)
                                font.weight: Font.DemiBold
                                color: Theme.textDark
                                elide: Text.ElideRight
                                width: parent.width
                            }

                            Label {
                                text: placesPage.countryNameOf(modelData)
                                font.pixelSize: units.gu(1.3)
                                color: Theme.textMuted
                                elide: Text.ElideRight
                                width: parent.width
                                visible: text.length > 0
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("FilteredPhotosPage.qml"), {
                                    pageTitle: placesPage.cityNameOf(modelData) || i18n.tr("Place"),
                                    cityName: placesPage.cityNameOf(modelData)
                                });
                            }
                        }
                    }
                }
            }

            // Empty state
            Column {
                anchors.centerIn: parent
                visible: placesPage.places.length === 0 && !loading
                spacing: units.gu(1.5)

                Icon {
                    name: "location"
                    width: units.gu(6)
                    height: units.gu(6)
                    color: "#D0D4DC"
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("No places found")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textMuted
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("Places appear here when your photos have GPS location data")
                    font.pixelSize: units.gu(1.3)
                    color: Theme.textSubtle
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    width: parent.width - units.gu(8)
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}

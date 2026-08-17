import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Page {
    id: peoplePage

    header: Item {
        width: peoplePage.width
        height: 0
        visible: false
    }

    property var people: []
    property bool loading: false

    function loadPeople() {
        if (!mainView.sid) return;
        loading = true;
        Api.getPeople(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            loading = false;
            if (!err && data) {
                peoplePage.people = data.list || [];
            } else if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load people"), true, false);
                }
            }
        });
    }

    Component.onCompleted: {
        loadPeople();
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            title: i18n.tr("People")
            showBack: true
            onBackClicked: pageStack.pop()
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(6)

            ListView {
                id: peopleList
                anchors.fill: parent
                clip: true
                model: peoplePage.people
                visible: peoplePage.people.length > 0

                delegate: Rectangle {
                    width: parent.width
                    height: units.gu(8)

                    Rectangle {
                        anchors.fill: parent
                        color: personMouse.pressed ? "#F5F5F7" : "transparent"

                        Row {
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                margins: units.gu(2)
                            }
                            spacing: units.gu(2)

                            Rectangle {
                                width: units.gu(5)
                                height: units.gu(5)
                                radius: units.gu(2.5)
                                color: "#EAECEF"
                                clip: true
                                anchors.verticalCenter: parent.verticalCenter

                                Image {
                                    id: faceImage
                                    anchors.fill: parent
                                    source: Api.getPersonThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, modelData.id)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    visible: status === Image.Ready
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "contact"
                                    width: units.gu(3)
                                    height: units.gu(3)
                                    color: "#9CA3AF"
                                    visible: faceImage.status !== Image.Ready
                                }
                            }

                            Label {
                                text: modelData.name || i18n.tr("Unknown person")
                                font.pixelSize: units.gu(1.9)
                                font.weight: Font.DemiBold
                                color: Theme.textDark
                                elide: Text.ElideRight
                                width: parent.width - units.gu(9)
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Icon {
                                name: "next"
                                width: units.gu(2.2)
                                height: units.gu(2.2)
                                color: Theme.textMuted
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: personMouse
                            anchors.fill: parent
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("FilteredPhotosPage.qml"), {
                                    pageTitle: modelData.name || i18n.tr("Person"),
                                    personId: modelData.id
                                });
                            }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: units.dp(1)
                        color: Theme.divider
                    }
                }
            }

            // Empty state
            Column {
                anchors.centerIn: parent
                visible: peoplePage.people.length === 0 && !loading
                spacing: units.gu(1.5)

                Icon {
                    name: "contact"
                    width: units.gu(6)
                    height: units.gu(6)
                    color: "#D0D4DC"
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("No people found")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textMuted
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("People appear here after face detection runs on the server")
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

import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api
import "../js/Storage.js" as Storage

Page {
    id: morePage

    header: Item {
        width: morePage.width
        height: 0
        visible: false
    }

    property var serverStats: null
    property string serverVersion: ""

    Component.onCompleted: {
        refreshStats();
        refreshVersion();
    }

    function refreshStats() {
        if (!mainView.sid) return;
        Api.getServerStats(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            if (!err && data) {
                var used = data.usage || 0;
                var total = data.diskSizeRaw || (1024 * 1024 * 1024 * 100);

                var usedGiB = (used / (1024 * 1024 * 1024)).toFixed(1);
                var totalGiB = (total / (1024 * 1024 * 1024)).toFixed(1);

                morePage.serverStats = {
                    used: parseFloat(usedGiB),
                    total: parseFloat(totalGiB)
                };
            }
        });
    }

    function refreshVersion() {
        if (!mainView.sid) return;
        Api.getServerVersion(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, data) {
            if (!err && data) {
                morePage.serverVersion = String(data);
            }
        });
    }

    function doLogout() {
        mainView.showLoading(i18n.tr("Logging out..."));
        Api.logout(mainView.serverUrl, mainView.sid, mainView.synotoken, function() {
            mainView.hideLoading();
            Storage.clearAllCredentials();
            if (typeof immichImageCache !== "undefined") immichImageCache.clearCache();
            mainView.sid = "";
            mainView.synotoken = "";
            mainView.isLoggedIn = false;
            pageStack.clear();
            pageStack.push(Qt.resolvedUrl("LoginPage.qml"));
        });
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            title: i18n.tr("Account")
            showBack: true
            onBackClicked: pageStack.pop()
        }

        Flickable {
            id: pageFlick
            width: parent.width
            height: parent.height - units.gu(6)
            contentHeight: contentCol.height + units.gu(4)
            clip: true

            Column {
                id: contentCol
                width: parent.width
                spacing: 0

                // 1. User Profile Header
                Item {
                    width: parent.width
                    height: units.gu(10)

                    Row {
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: units.gu(2)
                        }
                        spacing: units.gu(2)

                        Rectangle {
                            width: units.gu(6)
                            height: units.gu(6)
                            radius: units.gu(3)
                            color: "#8B5CF6"
                            anchors.verticalCenter: parent.verticalCenter

                            Label {
                                text: mainView.username ? mainView.username.charAt(0).toUpperCase() : "U"
                                font.pixelSize: units.gu(3)
                                font.weight: Font.Bold
                                color: "white"
                                anchors.centerIn: parent
                            }
                        }

                        Column {
                            width: parent.width - units.gu(9)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.dp(2)

                            Label {
                                text: mainView.username || "User"
                                font.pixelSize: units.gu(2.4)
                                color: Theme.primary
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                width: parent.width
                            }

                            Label {
                                text: mainView.serverUrl || ""
                                font.pixelSize: units.gu(1.6)
                                color: Theme.textMuted
                                elide: Text.ElideMiddle
                                width: parent.width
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

                // 2. Server Storage
                Item {
                    width: parent.width
                    height: units.gu(10)

                    Column {
                        anchors.fill: parent
                        anchors.margins: units.gu(2)
                        spacing: units.gu(1.5)

                        Label {
                            text: i18n.tr("Server Storage")
                            font.pixelSize: units.gu(1.8)
                            font.weight: Font.DemiBold
                            color: Theme.textDark
                        }

                        Rectangle {
                            width: parent.width
                            height: units.gu(1)
                            radius: units.gu(0.5)
                            color: "#EAECEF"

                            Rectangle {
                                width: morePage.serverStats ? Math.min(parent.width, parent.width * (morePage.serverStats.used / Math.max(1, morePage.serverStats.total))) : 0
                                height: parent.height
                                radius: units.gu(0.5)
                                color: Theme.primary
                            }
                        }

                        Label {
                            text: morePage.serverStats ? i18n.tr("%1 GiB of %2 GiB used").arg(morePage.serverStats.used).arg(morePage.serverStats.total) : i18n.tr("Calculating...")
                            font.pixelSize: units.gu(1.6)
                            color: Theme.textDark
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: units.dp(1)
                        color: Theme.divider
                    }
                }

                // 3. Info rows
                Column {
                    width: parent.width

                    Item { width: parent.width; height: units.gu(1) } // spacer

                    Repeater {
                        model: [
                            { label: i18n.tr("Server Version"), value: morePage.serverVersion }
                        ]

                        Item {
                            width: parent.width
                            height: units.gu(4)

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(2)
                                anchors.rightMargin: units.gu(2)

                                Label {
                                    text: modelData.label
                                    font.pixelSize: units.gu(1.6)
                                    color: Theme.textDark
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Label {
                                    text: modelData.value || "—"
                                    font.pixelSize: units.gu(1.6)
                                    color: Theme.textMuted
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideMiddle
                                    width: parent.width * 0.6
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }

                    Item { width: parent.width; height: units.gu(1) } // spacer

                    Rectangle {
                        width: parent.width
                        height: units.dp(1)
                        color: Theme.divider
                    }
                }

                // 4. Settings
                Item {
                    width: parent.width
                    height: units.gu(7)

                    Rectangle {
                        anchors.fill: parent
                        color: settingsMouse.pressed ? "#F5F5F7" : "transparent"

                        Row {
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                margins: units.gu(2)
                            }
                            spacing: units.gu(2)

                            Icon {
                                name: "settings"
                                width: units.gu(2.6)
                                height: units.gu(2.6)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Label {
                                text: i18n.tr("Settings")
                                font.pixelSize: units.gu(2)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - units.gu(8)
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
                            id: settingsMouse
                            anchors.fill: parent
                            onClicked: pageStack.push(Qt.resolvedUrl("PreLoginSettingsPage.qml"));
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: units.dp(1)
                        color: Theme.divider
                    }
                }

                // 5. About & Disclaimer
                Item {
                    width: parent.width
                    height: units.gu(7)

                    Rectangle {
                        anchors.fill: parent
                        color: aboutMouse.pressed ? "#F5F5F7" : "transparent"

                        Row {
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                margins: units.gu(2)
                            }
                            spacing: units.gu(2)

                            Icon {
                                name: "dialog-information"
                                width: units.gu(2.6)
                                height: units.gu(2.6)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Label {
                                text: i18n.tr("About & Disclaimer")
                                font.pixelSize: units.gu(2)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - units.gu(8)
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
                            id: aboutMouse
                            anchors.fill: parent
                            onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"));
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: units.dp(1)
                        color: Theme.divider
                    }
                }

                // 6. Log Out
                Item {
                    width: parent.width
                    height: units.gu(7)

                    Rectangle {
                        anchors.fill: parent
                        color: logoutMouse.pressed ? "#F5F5F7" : "transparent"

                        Row {
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                margins: units.gu(2)
                            }
                            spacing: units.gu(2)

                            Icon {
                                name: "system-log-out"
                                width: units.gu(2.6)
                                height: units.gu(2.6)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Label {
                                text: i18n.tr("Log Out")
                                font.pixelSize: units.gu(2)
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: logoutMouse
                            anchors.fill: parent
                            onClicked: doLogout()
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

            Scrollbar {
                id: scrollbar
                flickableItem: pageFlick
                align: Qt.AlignTrailing
            }
        }
    }
}

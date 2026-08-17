import QtQuick 2.9
import Ubuntu.Components 1.3
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Item {
    id: root
    anchors.fill: parent
    visible: false
    z: 999

    property var itemIds: []
    property string shareUrl: ""
    property string linkId: ""
    property bool loading: false
    property bool saved: false
    property bool hasPassword: false
    property string password: ""
    property bool showPassword: false
    property bool hasExpiration: false
    property var expirationDate: null
    property string privacyRole: "view" // "view" | "download"

    function openSheet(ids) {
        itemIds = ids || [];
        shareUrl = "";
        linkId = "";
        loading = true;
        saved = false;
        hasPassword = false; password = ""; showPassword = false;
        hasExpiration = false; expirationDate = null;
        privacyRole = "view";
        root.visible = true;
        // Set the start position imperatively: a y binding would re-evaluate
        // when the view resizes (OSK opens) and snap the sheet off-screen
        contentContainer.y = root.height;
        animY.start();

        Api.createShareLink(mainView.serverUrl, mainView.sid, mainView.synotoken, itemIds, function(err, data) {
            loading = false;
            if (!root.visible) {
                // Dialog was closed while the link was being created: clean it up
                if (!err && data && data.id) {
                    Api.deleteSharedLink(mainView.serverUrl, mainView.sid, mainView.synotoken, data.id, null);
                }
                return;
            }
            if (err || !data || !data.passphrase) {
                mainView.showToast(i18n.tr("Failed to create share link: %1").arg(err ? err.message : i18n.tr("unknown error")), true, false);
                return;
            }
            linkId = data.id;
            shareUrl = data.share_url;
        });
    }

    function closeSheet() {
        animYClose.start();
    }

    function deleteUnsavedLink() {
        if (linkId && !saved) {
            var id = linkId;
            linkId = "";
            Api.deleteSharedLink(mainView.serverUrl, mainView.sid, mainView.synotoken, id, null);
        }
    }

    function copyToClipboard(text) {
        try {
            if (typeof Clipboard !== "undefined" && Clipboard.push) Clipboard.push(text);
        } catch (e) {}
        mainView.showToast(i18n.tr("Link copied to clipboard"), false, true);
    }

    NumberAnimation { id: animY; target: contentContainer; property: "y"; from: root.height; to: 0; duration: 250; easing.type: Easing.OutCubic }
    NumberAnimation {
        id: animYClose
        target: contentContainer
        property: "y"
        to: root.height
        duration: 250
        easing.type: Easing.OutCubic
        onStopped: {
            root.deleteUnsavedLink();
            root.visible = false;
        }
    }

    function saveShare() {
        if (!linkId) {
            if (loading) mainView.showToast(i18n.tr("Still creating share link, please wait"), false, false);
            else closeSheet();
            return;
        }
        var settings = {
            allowDownload: privacyRole === "download",
            showMetadata: false,
            password: hasPassword ? password : "",
            expiresAt: hasExpiration && expirationDate ? expirationDate.toISOString() : null
        };
        mainView.showLoading(i18n.tr("Saving share..."));
        Api.updateShareLink(mainView.serverUrl, mainView.sid, mainView.synotoken, linkId, settings, function(err) {
            mainView.hideLoading();
            if (err) {
                mainView.showToast(i18n.tr("Failed to apply settings: %1").arg(err.message), true, false);
            } else {
                saved = true;
                mainView.showToast(i18n.tr("Share saved successfully"), false, true);
                closeSheet();
            }
        });
    }

    function fmtDate(d) {
        if (!d) return "";
        var m = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
        return d.getDate() + " " + m[d.getMonth()] + " " + d.getFullYear();
    }

    Item {
        id: contentContainer
        width: parent.width; height: parent.height
        // y is set imperatively in openSheet() and animated: no binding here,
        // otherwise OSK-triggered view resizes would snap the sheet away
        Component.onCompleted: y = root.height

        Rectangle { anchors.fill: parent; color: Theme.background }

        // Header
        Item {
            width: parent.width; height: units.gu(6)
            Icon {
                name: "close"; width: units.gu(2.5); height: units.gu(2.5); color: Theme.textDark
                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(1.5)
                MouseArea { anchors.fill: parent; anchors.margins: -units.gu(1); onClicked: closeSheet() }
            }
            Label {
                text: i18n.tr("Share"); font.pixelSize: units.gu(2.2); font.weight: Font.DemiBold; color: Theme.textDark
                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(6)
            }
            Label {
                text: i18n.tr("DONE"); font.pixelSize: units.gu(1.8); font.weight: Font.DemiBold; color: Theme.primary
                anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(1.5)
                MouseArea { anchors.fill: parent; anchors.margins: -units.gu(1); onClicked: saveShare() }
            }
        }

        Flickable {
            width: parent.width; height: parent.height - units.gu(6); y: units.gu(6)
            contentHeight: mainCol.height + units.gu(4); clip: true

            Column {
                id: mainCol
                width: parent.width; spacing: 0

                // Top image preview
                Item {
                    width: parent.width; height: units.gu(18)
                    Rectangle {
                        width: units.gu(12); height: units.gu(12); radius: units.gu(1); color: "#E0E0E0"
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -units.gu(1)
                        clip: true
                        Icon {
                            name: "stock_image"; anchors.centerIn: parent; width: units.gu(4); height: units.gu(4); color: "#B0B0B0"
                            visible: previewImage.status !== Image.Ready
                        }
                        Image {
                            id: previewImage
                            anchors.fill: parent
                            source: (itemIds && itemIds.length > 0) ? Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, itemIds[0], "share", "m") : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }
                    }
                    Label {
                        text: (itemIds && itemIds.length > 1) ? i18n.tr("%1 items").arg(itemIds.length) : i18n.tr("1 item")
                        font.pixelSize: units.gu(1.4)
                        color: Theme.textMuted
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: itemIds && itemIds.length > 0
                    }
                }

                // Share Link section
                Item {
                    width: parent.width; height: units.gu(4)
                    Label {
                        text: i18n.tr("Share Link"); font.pixelSize: units.gu(1.5); color: Theme.primary; font.weight: Font.DemiBold
                        anchors.bottom: parent.bottom; anchors.bottomMargin: units.gu(0.5); anchors.left: parent.left; anchors.leftMargin: units.gu(2)
                    }
                }
                Item {
                    width: parent.width; height: units.gu(4)
                    Label {
                        text: loading ? i18n.tr("Creating link...") : (shareUrl || i18n.tr("Link unavailable"))
                        font.pixelSize: units.gu(1.7); color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2)
                        elide: Text.ElideMiddle; width: parent.width - units.gu(4)
                    }
                }
                Item {
                    width: parent.width; height: units.gu(5)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2); spacing: units.gu(1)
                        Rectangle {
                            width: units.gu(8); height: units.gu(3.5); radius: units.gu(1.75)
                            border.color: Theme.divider; border.width: units.dp(1); color: "transparent"
                            Label { text: i18n.tr("Copy"); anchors.centerIn: parent; font.pixelSize: units.gu(1.6); color: Theme.textDark }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (shareUrl) copyToClipboard(shareUrl);
                                }
                            }
                        }
                        Rectangle {
                            width: units.gu(8); height: units.gu(3.5); radius: units.gu(1.75)
                            border.color: Theme.divider; border.width: units.dp(1); color: "transparent"
                            Label { text: i18n.tr("Open"); anchors.centerIn: parent; font.pixelSize: units.gu(1.6); color: Theme.textDark }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (shareUrl) Qt.openUrlExternally(shareUrl);
                                }
                            }
                        }
                    }
                }
                Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

                // Privacy Settings
                Item {
                    width: parent.width; height: units.gu(5)
                    Label {
                        text: i18n.tr("Privacy Settings"); font.pixelSize: units.gu(1.5); color: Theme.primary; font.weight: Font.DemiBold
                        anchors.bottom: parent.bottom; anchors.bottomMargin: units.gu(0.5); anchors.left: parent.left; anchors.leftMargin: units.gu(2)
                    }
                }
                Rectangle {
                    width: parent.width; height: units.gu(7); color: "transparent"
                    Column {
                        anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2)
                        Label { text: privacyRole === "download" ? i18n.tr("Public") : i18n.tr("Public"); font.pixelSize: units.gu(1.8); color: Theme.textDark }
                        Label { text: privacyRole === "download" ? i18n.tr("Anyone with the link can download") : i18n.tr("Anyone with the link can view"); font.pixelSize: units.gu(1.4); color: Theme.textMuted }
                    }
                    Icon { name: "go-next"; width: units.gu(2); height: units.gu(2); color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(2) }
                    MouseArea { anchors.fill: parent; onClicked: privacyPopup.visible = true }
                }
                Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

                // Require password
                Rectangle {
                    width: parent.width; height: units.gu(6); color: "transparent"
                    Label { text: i18n.tr("Require password"); font.pixelSize: units.gu(1.8); color: Theme.textDark; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2) }
                    Rectangle {
                        width: units.gu(5.5); height: units.gu(3); radius: units.gu(1.5)
                        color: hasPassword ? Theme.primary : "#E0E0E0"
                        anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(2)
                        Rectangle {
                            width: units.gu(2.6); height: units.gu(2.6); radius: units.gu(1.3); color: "#fff"
                            anchors.verticalCenter: parent.verticalCenter
                            x: hasPassword ? parent.width - width - units.dp(2) : units.dp(2)
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (hasPassword) {
                                hasPassword = false;
                                password = "";
                                return;
                            }
                            mainView.showInputDialog(
                                i18n.tr("Enter password"),
                                i18n.tr("Password"),
                                i18n.tr("OK"),
                                i18n.tr("CANCEL"),
                                function(text) {
                                    if (text.length > 0) {
                                        password = text;
                                        hasPassword = true;
                                    }
                                },
                                true
                            );
                        }
                    }
                }
                Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

                // Set expiration date
                Rectangle {
                    width: parent.width; height: units.gu(6); color: "transparent"
                    Label { text: i18n.tr("Set expiration date"); font.pixelSize: units.gu(1.8); color: Theme.textDark; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2) }
                    Label { text: hasExpiration ? fmtDate(expirationDate) : ""; font.pixelSize: units.gu(1.4); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(8) }
                    Rectangle {
                        width: units.gu(5.5); height: units.gu(3); radius: units.gu(1.5)
                        color: hasExpiration ? Theme.primary : "#E0E0E0"
                        anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(2)
                        Rectangle {
                            width: units.gu(2.6); height: units.gu(2.6); radius: units.gu(1.3); color: "#fff"
                            anchors.verticalCenter: parent.verticalCenter
                            x: hasExpiration ? parent.width - width - units.dp(2) : units.dp(2)
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (hasExpiration) {
                                hasExpiration = false;
                                expirationDate = null;
                                return;
                            }
                            mainView.showInputDialog(
                                i18n.tr("Expiration Days"),
                                "30",
                                i18n.tr("OK"),
                                i18n.tr("CANCEL"),
                                function(text) {
                                    var days = parseInt(text || "30", 10);
                                    if (isNaN(days) || days <= 0) days = 30;
                                    var d = new Date();
                                    d.setHours(0, 0, 0, 0);
                                    d.setDate(d.getDate() + days);
                                    expirationDate = d;
                                    hasExpiration = true;
                                },
                                false
                            );
                        }
                    }
                }
                Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

                Item { width: 1; height: units.gu(4) }
            }
        }

        // Privacy Popup
        Rectangle {
            id: privacyPopup; anchors.fill: parent; color: "transparent"; visible: false; z: 10
            Rectangle { anchors.fill: parent; color: "#000"; opacity: 0.5; MouseArea { anchors.fill: parent; onClicked: privacyPopup.visible = false } }
            Rectangle {
                width: parent.width; height: units.gu(16); anchors.bottom: parent.bottom; color: Theme.background; radius: units.gu(2)
                Column {
                    width: parent.width; anchors.bottom: parent.bottom
                    Repeater {
                        model: [
                            { role: "view", title: i18n.tr("Public"), desc: i18n.tr("Anyone with the link can view") },
                            { role: "download", title: i18n.tr("Public"), desc: i18n.tr("Anyone with the link can download") }
                        ]
                        Rectangle {
                            width: parent.width; height: units.gu(7); color: "transparent"
                            Column {
                                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: units.gu(2)
                                Label { text: modelData.title; font.pixelSize: units.gu(1.8); color: Theme.textDark }
                                Label { text: modelData.desc; font.pixelSize: units.gu(1.4); color: Theme.textMuted }
                            }
                            Icon { name: "ok"; width: units.gu(2); height: units.gu(2); color: Theme.primary; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: units.gu(2); visible: privacyRole === modelData.role }
                            Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider; anchors.bottom: parent.bottom }
                            MouseArea { anchors.fill: parent; onClicked: { privacyRole = modelData.role; privacyPopup.visible = false; } }
                        }
                    }
                }
            }
        }
    }
}

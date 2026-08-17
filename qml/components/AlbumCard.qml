import QtQuick 2.9
import Ubuntu.Components 1.3
import "../js/Theme.js" as Theme

Rectangle {
    id: root
    height: width + units.gu(5.5)
    color: "transparent"
    clip: true

    property string title: ""
    property int itemCount: 0
    property string dateText: ""
    property string coverUrl: ""
    property var albumData: null
    signal clicked(var album)

    Rectangle {
        id: coverContainer
        width: parent.width
        height: parent.width
        radius: units.gu(0.8)
        clip: true
        color: "#EAECEF"

        Image {
            id: coverImage
            anchors.fill: parent
            source: root.coverUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            visible: root.coverUrl.length > 0
        }

        Icon {
            anchors.centerIn: parent
            name: "image-x-generic"
            width: units.gu(4.5)
            height: units.gu(4.5)
            color: Theme.textMuted
            visible: root.coverUrl.length === 0 || coverImage.status !== Image.Ready
        }
    }

    Column {
        anchors {
            top: coverContainer.bottom
            topMargin: units.gu(0.6)
            left: parent.left
            right: parent.right
        }
        spacing: units.dp(2)

        Label {
            width: parent.width
            elide: Text.ElideRight
            font.pixelSize: units.gu(1.6)
            font.weight: Font.DemiBold
            color: Theme.textDark
            text: root.title || i18n.tr("Unnamed Album")
            maximumLineCount: 2
            wrapMode: Text.WordWrap
        }

        Label {
            width: parent.width
            font.pixelSize: units.gu(1.4)
            color: Theme.textMuted
            text: {
                var parts = [];
                if (root.dateText) parts.push(root.dateText);
                parts.push(i18n.tr("%1 items").arg(root.itemCount));
                return parts.join("  ");
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            if (root.albumData) {
                root.clicked(root.albumData);
            }
        }
    }
}

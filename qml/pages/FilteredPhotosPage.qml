import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Page {
    id: filteredPhotosPage

    header: Item {
        width: filteredPhotosPage.width
        height: 0
        visible: false
    }

    property string pageTitle: ""
    property string personId: ""
    property string cityName: ""

    property var photos: []
    property bool loading: false
    property int currentPage: 1
    property bool hasMore: false
    property bool loadingMore: false

    function currentFilters() {
        if (filteredPhotosPage.personId) {
            return { personIds: [filteredPhotosPage.personId] };
        }
        if (filteredPhotosPage.cityName) {
            return { city: filteredPhotosPage.cityName };
        }
        return {};
    }

    function loadPhotos() {
        if (!mainView.sid) return;
        loading = true;
        mainView.showLoading(i18n.tr("Loading photos..."));
        Api.searchAssets(mainView.serverUrl, mainView.sid, mainView.synotoken,
            filteredPhotosPage.currentFilters(), 1, 1000, function(err, data) {
            loading = false;
            mainView.hideLoading();
            if (!err && data) {
                filteredPhotosPage.photos = data.list || [];
                filteredPhotosPage.hasMore = !!data.hasMore;
                filteredPhotosPage.currentPage = 1;
            } else if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load photos"), true, false);
                }
            }
        });
    }

    function loadMorePhotos() {
        if (!hasMore || loadingMore || !mainView.sid) return;
        loadingMore = true;
        var nextPage = currentPage + 1;
        Api.searchAssets(mainView.serverUrl, mainView.sid, mainView.synotoken,
            filteredPhotosPage.currentFilters(), nextPage, 1000, function(err, data) {
            loadingMore = false;
            if (!err && data) {
                filteredPhotosPage.photos = filteredPhotosPage.photos.concat(data.list || []);
                filteredPhotosPage.hasMore = !!data.hasMore;
                filteredPhotosPage.currentPage = nextPage;
            }
        });
    }

    Component.onCompleted: {
        loadPhotos();
    }

    Connections {
        target: mainView
        onItemDeleted: loadPhotos()
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            title: filteredPhotosPage.pageTitle || i18n.tr("Photos")
            showBack: true
            onBackClicked: pageStack.pop()
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(6)

            PhotoTimelineView {
                anchors.fill: parent
                photos: filteredPhotosPage.photos
                showFilterPill: false
                loadingMore: filteredPhotosPage.loadingMore
                onLoadMoreRequested: loadMorePhotos()
                onRefreshRequested: loadPhotos()
            }

            // Empty state
            Column {
                anchors.centerIn: parent
                visible: filteredPhotosPage.photos.length === 0 && !loading
                spacing: units.gu(1.5)

                Icon {
                    name: "image-x-generic"
                    width: units.gu(6)
                    height: units.gu(6)
                    color: "#D0D4DC"
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("No photos found")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textMuted
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}

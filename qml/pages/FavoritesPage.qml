import QtQuick 2.9
import Ubuntu.Components 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api

Page {
    id: favoritesPage

    header: Item {
        width: favoritesPage.width
        height: 0
        visible: false
    }

    property var photos: []
    property bool loading: false
    property int currentPage: 1
    property bool hasMore: false
    property bool loadingMore: false

    function loadFavorites() {
        if (!mainView.sid) return;
        loading = true;
        mainView.showLoading(i18n.tr("Loading favorites..."));

        Api.getFavorites(mainView.serverUrl, mainView.sid, mainView.synotoken, 1, 1000, function(err, data) {
            loading = false;
            mainView.hideLoading();
            if (!err && data && data.list) {
                favoritesPage.photos = data.list;
                favoritesPage.hasMore = !!data.hasMore;
                favoritesPage.currentPage = 1;
            } else if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load favorites"), true, false);
                }
            }
        });
    }

    function loadMoreFavorites() {
        if (!hasMore || loadingMore || !mainView.sid) return;
        loadingMore = true;
        var nextPage = currentPage + 1;
        Api.getFavorites(mainView.serverUrl, mainView.sid, mainView.synotoken, nextPage, 1000, function(err, data) {
            loadingMore = false;
            if (!err && data && data.list) {
                favoritesPage.photos = favoritesPage.photos.concat(data.list);
                favoritesPage.hasMore = !!data.hasMore;
                favoritesPage.currentPage = nextPage;
            }
        });
    }

    Component.onCompleted: {
        loadFavorites();
    }

    Connections {
        target: mainView
        onItemDeleted: loadFavorites()
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.background
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            title: i18n.tr("Favorites")
            showBack: true
            onBackClicked: pageStack.pop()
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(6)

            PhotoTimelineView {
                anchors.fill: parent
                photos: favoritesPage.photos
                showFilterPill: false
                loadingMore: favoritesPage.loadingMore
                onLoadMoreRequested: loadMoreFavorites()
                onRefreshRequested: loadFavorites()
            }

            // Empty state
            Column {
                anchors.centerIn: parent
                visible: favoritesPage.photos.length === 0 && !loading
                spacing: units.gu(1)

                Icon {
                    name: "like"
                    width: units.gu(6)
                    height: units.gu(6)
                    color: "#D0D4DC"
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: i18n.tr("No favorites yet")
                    font.pixelSize: units.gu(1.8)
                    color: Theme.textMuted
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}

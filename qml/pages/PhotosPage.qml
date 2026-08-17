import QtQuick 2.9
import Ubuntu.Components 1.3
import Ubuntu.Components.Popups 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api
import "../js/Storage.js" as Storage

Item {
    id: photosTab
    anchors.fill: parent

    property var photos: []
    property bool isSortAsc: false
    property alias timelineView: timelineView
    property int currentPage: 1
    property bool hasMore: false
    property bool loadingMore: false
    property bool isRefreshing: false
    property bool backupEnabled: backupManager.enabled
    property bool showBackupBanner: !backupManager.enabled
        || (backupManager.enabled && backupManager.selRemaining > 0 && !backupManager.running)

    Component.onCompleted: {
        loadPhotos();
    }

    Connections {
        target: backupManager
        onLocalListRefreshed: {
            if (timelineView.lazySource) {
                timelineView.refreshLocalFiles();
            } else {
                updateDisplayList();
            }
        }
    }

    Connections {
        target: mainView
        onItemDeleted: {
            if (timelineView.lazySource) {
                timelineView.removeItem(itemId);
                return;
            }
            var oldLen = photosTab.photos.length;
            var newPhotos = photosTab.photos.filter(function(p) { return p.id !== itemId; });
            if (newPhotos.length < oldLen) {
                photosTab.photos = newPhotos;
                updateDisplayList();
                if (mainView.viewerPhotoList === timelineView.photos) {
                    mainView.viewerPhotoList = timelineView.photos;
                }
            }
        }
        onMemoryCacheCleared: {
            if (timelineView.lazySource) {
                timelineView.resetTimeline();
                timelineView.loadBuckets();
            } else {
                photosTab.photos = [];
                loadPhotos();
            }
        }
    }

    function updateDisplayList() {
        var list = photosTab.photos;
        try {
            var serverItems = photosTab.photos.slice();
            // Drop stale local flags from previous merges (e.g. after "free
            // up space" deleted the files): they are re-applied below only
            // for files that actually exist on the device right now
            for (var fi = 0; fi < serverItems.length; fi++) {
                if (serverItems[fi].isLocal) {
                    serverItems[fi].isLocal = false;
                    serverItems[fi].isBackedUp = false;
                    serverItems[fi].localPath = "";
                    serverItems[fi].remoteThumbId = "";
                }
            }
            var localItems = backupManager.localFiles.slice();

            var serverById = {};
            var serverByName = {};
            for (var i = 0; i < serverItems.length; i++) {
                serverById[serverItems[i].id] = serverItems[i];
                var fn = (serverItems[i].filename || "").toLowerCase();
                if (fn && !serverByName[fn]) serverByName[fn] = serverItems[i];
            }

            var syncedMap = Storage.getSyncedPathMap(); // localPath -> remote asset id
            var usedServerIds = {};
            var toShow = [];

            for (var j = 0; j < localItems.length; j++) {
                var local = localItems[j];
                var remoteId = syncedMap[local.localPath];
                var matched = null;
                if (remoteId && serverById[remoteId]) {
                    matched = serverById[remoteId];
                } else if (!matched) {
                    var n = (local.filename || "").toLowerCase();
                    if (n && serverByName[n]) matched = serverByName[n];
                }

                if (matched) {
                    // Exists on server and locally: show once, with green badge
                    matched.isLocal = true;
                    matched.localPath = local.localPath;
                    matched.isBackedUp = true;
                    matched.remoteThumbId = remoteId || matched.id;
                    usedServerIds[matched.id] = true;
                    toShow.push(matched);
                } else if (remoteId) {
                    // Backed up, but server item not in the loaded pages yet:
                    // still show the server thumbnail for local videos via remote id
                    local.isBackedUp = true;
                    local.remoteThumbId = remoteId;
                    toShow.push(local);
                } else {
                    toShow.push(local);
                }
            }

            for (var k = 0; k < serverItems.length; k++) {
                if (!usedServerIds[serverItems[k].id]) toShow.push(serverItems[k]);
            }

            toShow.sort(function(a, b) { return (b.time || 0) - (a.time || 0); });
            timelineView.photos = toShow;
        } catch(e) {
            console.log("updateDisplayList error:", e);
            timelineView.photos = photosTab.photos;
        }
    }

    function refreshPhotos() {
        if (!mainView.sid) return;
        photosTab.isRefreshing = true;
        mainView.showLoading(i18n.tr("Refreshing photos..."));
        if (timelineView.lazySource) {
            timelineView.refreshTimeline(function() {
                photosTab.isRefreshing = false;
                mainView.hideLoading();
            });
            backupManager.refreshLocalFiles();
            return;
        }
        currentPage = 1;
        hasMore = false;
        loadingMore = false;
        Api.getPhotos(mainView.serverUrl, mainView.sid, mainView.synotoken, 1, 1000, function(err, data) {
            photosTab.isRefreshing = false;
            mainView.hideLoading();
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Connection Error"), err.message);
                }
            } else if (data && data.list) {
                photosTab.photos = photosTab.isSortAsc ? data.list.slice().reverse() : data.list;
                photosTab.hasMore = !!data.hasMore;
                photosTab.currentPage = 1;
                updateDisplayList();
            }
        });
        backupManager.refreshLocalFiles();
    }

    function loadPhotos() {
        if (!mainView.sid) return;
        if (timelineView.lazySource) {
            mainView.showLoading(i18n.tr("Loading photos..."));
            timelineView.loadBuckets();
            backupManager.refreshLocalFiles();
            return;
        }
        currentPage = 1;
        hasMore = false;
        loadingMore = false;
        mainView.showLoading(i18n.tr("Loading photos..."));
        Api.getPhotos(mainView.serverUrl, mainView.sid, mainView.synotoken, 1, 1000, function(err, data) {
            mainView.hideLoading();
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Connection Error"), err.message);
                }
            } else if (data && data.list) {
                photosTab.photos = photosTab.isSortAsc ? data.list.slice().reverse() : data.list;
                photosTab.hasMore = !!data.hasMore;
                photosTab.currentPage = 1;
                updateDisplayList();
            }
        });
        backupManager.refreshLocalFiles();
    }

    function loadMorePhotos() {
        if (timelineView.lazySource) return;
        if (!hasMore || loadingMore || !mainView.sid) return;
        loadingMore = true;
        var nextPage = currentPage + 1;
        Api.getPhotos(mainView.serverUrl, mainView.sid, mainView.synotoken, nextPage, 1000, function(err, data) {
            loadingMore = false;
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load more photos"), true, false);
                }
                return;
            }
            if (data && data.list) {
                var merged = photosTab.photos.concat(data.list);
                photosTab.photos = merged;
                photosTab.hasMore = !!data.hasMore;
                photosTab.currentPage = nextPage;
                updateDisplayList();
            }
        });
    }

    Column {
        anchors.fill: parent

        ImmichHeader {
            isMainHeader: true
            showProfile: true
            showRefresh: true
            isRefreshing: photosTab.isRefreshing || mainView.loading
            showUploads: true
            uploadsBadge: {
                var n = 0;
                var items = backupManager.uploadItems;
                for (var i = 0; i < items.length; i++) {
                    var s = items[i].status;
                    if (s === "failed" || s === "queued" || s === "uploading") n++;
                }
                return n > 0 ? String(n) : "";
            }
            onProfileClicked: pageStack.push(Qt.resolvedUrl("MorePage.qml"))
            onRefreshClicked: refreshPhotos()
            onUploadsClicked: pageStack.push(Qt.resolvedUrl("UploadsPage.qml"))
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(7)

            PhotoTimelineView {
                id: timelineView
                anchors.fill: parent
                lazySource: true
                showFilterPill: true
                topContentPadding: photosTab.showBackupBanner ? units.gu(13) : 0
                loadingMore: photosTab.loadingMore
                showBackupBadges: true
                onRefreshRequested: refreshPhotos()
                onLoadMoreRequested: loadMorePhotos()
                onBucketsReady: mainView.hideLoading()
            }

            // Backup Banner (suspended OR pending files)
            Rectangle {
                id: backupBanner
                anchors.top: parent.top
                anchors.topMargin: units.gu(1)
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - units.gu(4)
                height: units.gu(12)
                radius: units.gu(1)
                color: "#F4F5F7"
                visible: !backupManager.enabled || (backupManager.enabled && backupManager.selRemaining > 0 && !backupManager.running)
                z: 10

                Row {
                    anchors.fill: parent
                    anchors.margins: units.gu(1.5)
                    spacing: units.gu(2)

                    Column {
                        width: parent.width - units.gu(2)
                        spacing: units.gu(1)

                        Label {
                            text: backupManager.enabled
                                ? i18n.tr("%1 files waiting for backup").arg(backupManager.selRemaining)
                                : i18n.tr("Photo Backup Suspended")
                            font.pixelSize: units.gu(1.6)
                            font.weight: Font.DemiBold
                            color: Theme.textDark
                        }

                        Label {
                            text: backupManager.enabled
                                ? i18n.tr("Back up now to upload them to the server.")
                                : i18n.tr("Turn on to continue backing up photos.")
                            font.pixelSize: units.gu(1.4)
                            color: Theme.textMuted
                        }

                        Rectangle {
                            width: units.gu(12)
                            height: units.gu(3.5)
                            radius: units.gu(1.75)
                            color: "#333333"

                            Label {
                                anchors.centerIn: parent
                                text: backupManager.enabled ? i18n.tr("Back up now") : i18n.tr("Set Up Now")
                                color: "#ffffff"
                                font.pixelSize: units.gu(1.4)
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (backupManager.enabled) {
                                        backupManager.startBackup();
                                    } else {
                                        pageStack.push(Qt.resolvedUrl("BackupSettingsPage.qml"));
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

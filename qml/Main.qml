import QtQuick 2.9
import Ubuntu.Components 1.3
import "components"
import "js/Storage.js" as Storage
import "js/ImmichApi.js" as Api
import "js/Theme.js" as Theme

MainView {
    id: mainView
    objectName: "mainView"
    applicationName: "photos-for-immich.puqsoftware"
    width: units.gu(45)
    height: units.gu(80)
    backgroundColor: isLoggedIn ? Theme.background : Theme.primary
    headerColor: isLoggedIn ? Theme.background : Theme.primary
    anchorToKeyboard: true

    // Session State
    property string serverUrl: ""
    property string sid: ""
    property string synotoken: ""
    property string username: ""
    property bool isLoggedIn: false
    property bool loading: false
    property string appVersion: "1.0.0"

    // Viewer Global Properties (ensures 0ms instant transition without array marshaling)
    property var viewerPhotoList: []
    property int viewerCurrentIndex: 0
    signal itemDeleted(var itemId, var alsoLocal)
    signal albumDeleted(var albumId)
    signal albumUpdated(var albumId)
    signal memoryCacheCleared()

    property bool _itemDeleteRefreshPending: false

    onItemDeleted: {
        var localPath = "";
        if (String(itemId).indexOf("local:") === 0) {
            localPath = String(itemId).substring(6);
            alsoLocal = true; // Local-only items are always deleted locally when removed
        } else {
            localPath = Storage.getLocalPathByRemoteId(itemId);
        }

        if (localPath) {
            Storage.removeSyncedRecord(localPath);
            if (alsoLocal && typeof backupEngine !== "undefined") {
                backupEngine.deleteLocalFiles([localPath]);
            }
            if (typeof backupManager !== "undefined") {
                if (alsoLocal) {
                    backupManager.localFiles = backupManager.localFiles.filter(function(f) { return f.localPath !== localPath; });
                }
                // Mass deletes emit many itemDeleted signals: rescan once
                if (!mainView._itemDeleteRefreshPending) {
                    mainView._itemDeleteRefreshPending = true;
                    Qt.callLater(function() {
                        mainView._itemDeleteRefreshPending = false;
                        backupManager.refreshLocalFiles();
                    });
                }
            }
        }
    }
    
    // Favorites Tracking
    property var favoriteIds: []
    function refreshFavorites() {
        if (!sid) return;
        var ids = [];
        var page = 1;
        function nextPage() {
            Api.getFavorites(serverUrl, sid, synotoken, page, 1000, function(err, data) {
                if (!err && data && data.list) {
                    for (var i = 0; i < data.list.length; i++) {
                        ids.push(data.list[i].id);
                    }
                    if (data.hasMore && page < 20) {
                        page++;
                        nextPage();
                    } else {
                        mainView.favoriteIds = ids;
                    }
                }
            });
        }
        nextPage();
    }

    function openViewer(list, index, isReadOnly, passphrase, albumId) {
        viewerPhotoList = list;
        viewerCurrentIndex = index;
        if (photoViewerOverlay) {
            photoViewerOverlay.isReadOnly = !!isReadOnly;
            photoViewerOverlay.passphrase = passphrase || "";
            photoViewerOverlay.albumId = albumId || -1;
        }
        photoViewerOverlay.open();
    }

    PageStack {
        id: pageStack
        anchors.fill: parent
    }

    // Pre-instantiated instant Photo Viewer Overlay
    Loader {
        id: photoViewerLoader
        anchors.fill: parent
        source: "pages/PhotoViewerPage.qml"
        asynchronous: false // load immediately on startup
        z: 1000
    }
    
    property var photoViewerOverlay: photoViewerLoader.item

    // Backup manager (device -> server photo backup)
    BackupManager {
        id: backupManager
    }

    onIsLoggedInChanged: {
        if (isLoggedIn) {
            backupManager.refreshLocalFiles();
        } else {
            backupManager.localFiles = [];
        }
    }

    // Global Immich Loading Modal Popup
    LoadingOverlay {
        id: loadingOverlay
    }

    // Global Alert / Error Dialog
    ImmichDialog {
        id: synoDialog
    }

    // Global Notification Toast
    NotificationBanner {
        id: notificationBanner
    }

    Component.onCompleted: {
        loadVersion();
        Storage.initDb();
        checkSession();
    }

    function loadVersion() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", Qt.resolvedUrl("../manifest.json"));
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) {
                try {
                    var manifest = JSON.parse(xhr.responseText);
                    if (manifest.version) {
                        mainView.appVersion = manifest.version;
                    }
                } catch (e) {
                    console.warn("Failed to parse manifest.json:", e);
                }
            }
        }
        xhr.send();
    }

    function checkSession() {
        var savedUrl = Storage.getSetting("serverUrl", "");
        var savedSid = Storage.getSetting("sid", "");
        var savedToken = Storage.getSetting("synotoken", "");
        var savedUser = Storage.getSetting("username", "");

        if (savedUrl && savedSid) {
            mainView.serverUrl = savedUrl;
            mainView.sid = savedSid;
            mainView.synotoken = savedToken;
            mainView.username = savedUser;
            mainView.isLoggedIn = true;
            mainView.refreshFavorites();
            pageStack.push(Qt.resolvedUrl("pages/MainTabsPage.qml"));
        } else {
            pageStack.push(Qt.resolvedUrl("pages/LoginPage.qml"));
        }
    }

    function showLoading(msg) {
        mainView.loading = true;
        loadingOverlay.show(msg);
    }

    function hideLoading() {
        mainView.loading = false;
        loadingOverlay.hide();
    }

    function handleApiError(err) {
        if (!err) return false;
        // Only an authentication failure (HTTP 401) forces a re-login.
        // Any other error (404, network, timeout, ...) is just reported.
        if (err.code === 401) {
            mainView.isLoggedIn = false;
            mainView.sid = "";
            mainView.synotoken = "";
            Storage.setSetting("sid", "");
            Storage.setSetting("synotoken", "");
            if (typeof immichImageCache !== "undefined") immichImageCache.clearCache();
            pageStack.clear();
            pageStack.push(Qt.resolvedUrl("pages/LoginPage.qml"));
            mainView.showToast(err.message || i18n.tr("Session expired. Please log in again."), true, false);
            return true; // handled
        }
        mainView.showToast(err.message || i18n.tr("Network error"), true, false);
        return false;
    }

    function showErrorDialog(title, message, btnText, cancelText, onOk, onCancel) {
        synoDialog.show(title, message, btnText, cancelText, onOk, onCancel);
    }

    function showToast(msg, isError, isSuccess) {
        notificationBanner.show(msg, isError, isSuccess);
    }
    
    function showInputDialog(title, placeholder, okText, cancelText, onOk, isPassword) {
        synoInputDialog.show(title, placeholder, okText, cancelText, onOk, isPassword);
    }
    
    ImmichInputDialog {
        id: synoInputDialog
    }
}

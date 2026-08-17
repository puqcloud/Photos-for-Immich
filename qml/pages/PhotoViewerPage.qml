import QtQuick 2.9
import Ubuntu.Components 1.3
import QtMultimedia 5.6
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api
import "../js/Storage.js" as Storage

Item {
    id: photoViewerPage
    anchors.fill: parent
    visible: false
    z: 1000
    opacity: visible ? 1.0 : 0.0
    focus: visible
    
    Keys.onBackPressed: close()
    Keys.onEscapePressed: close()
    
    onVisibleChanged: {
        if (!visible && !photoViewerPage.closing) {
            photoViewerPage.close();
        }
    }
    
    Behavior on opacity {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    function resetDetails() {
        photoViewerPage.itemExif = "";
        photoViewerPage.itemDate = "";
        photoViewerPage.itemSize = "";
        photoViewerPage.itemRes = "";
        photoViewerPage.itemLocation = "";
    }

    // Server asset id for a photo, or "" when it exists only on the device.
    // Merged items keep their server UUID as id; backed-up local cells carry
    // the remote id in remoteThumbId. The server preview is pre-generated and
    // cached, so it displays instantly — unlike decoding the local original.
    function serverImageId(item) {
        if (!item) return "";
        var id = String(item.id || "");
        if (id.length > 0 && id.indexOf("local:") !== 0) return id;
        return String(item.remoteThumbId || "");
    }

    function open() {
        photoViewerPage.showDetails = false;
        photoViewerPage.visible = true;
        photoViewerPage.closing = false;
        videoPlayer.muted = false;
        videoPlayer.volume = 1.0;
        photoViewerPage.updateVideoAspect();
        photoViewerPage.forceActiveFocus();
        console.log("VIDEO-DEBUG: viewer open, isVideo=", photoViewerPage.isVideo,
                    "itemId=", currentPhoto ? currentPhoto.id : null,
                    "isLocal=", currentPhoto ? currentPhoto.isLocal : null,
                    "name=", currentPhoto ? (currentPhoto.filename || currentPhoto.localPath || "") : "");
        // Wait for the layout pass so the video surface gets a real size
        openDelayTimer.restart();
    }

    Timer {
        id: openDelayTimer
        interval: 250
        repeat: false
        onTriggered: photoViewerPage.loadStreamLink()
    }

    function close() {
        console.log("VIDEO-DEBUG: viewer close() called");
        openDelayTimer.stop();
        streamWatchdog.stop();
        streamTeardownTimer.stop();
        photoViewerPage.closing = true;
        photoViewerPage.visible = false;
        photoViewerPage.wantPlay = false;
        photoViewerPage.hasPlayedOnce = false;
        photoViewerPage.downloadingVideo = false;
        dragOffsetAnim.stop();
        photoViewerPage.dragOffset = 0;
        photoViewerPage.pagerAnimating = false;
        photoViewerPage.pagerCommitPending = false;
        photoViewerPage.neighborPhoto = null;
        photoViewerPage.draggingPhoto = false;

        // Force mute and stop playback immediately
        videoPlayer.muted = true;
        videoPlayer.volume = 0.0;
        if (videoPlayer.playbackState === MediaPlayer.PlayingState) {
            videoPlayer.pause();
        }
        videoPlayer.stop();

        var link = photoViewerPage.streamLink;
        photoViewerPage.proxyUrl = "";
        photoViewerPage.streamLink = null;

        if (link && !link.local) {
            Api.releaseStreamingUrl(link.itemId);
        }
        if (typeof backupEngine !== "undefined"
                && typeof backupEngine.mediaProxyShutdown === "function") {
            backupEngine.mediaProxyShutdown();
        }
    }

    function applyStreamSource(url) {
        if (photoViewerPage.closing || !photoViewerPage.visible) return;
        console.log("VIDEO-DEBUG: applyStreamSource ->", url);
        videoPlayer.source = url;
        videoPlayer.muted = false;
        videoPlayer.volume = 1.0;
        photoViewerPage.hasPlayedOnce = false;
        photoViewerPage.wantPlay = true;
        photoViewerPage.videoEnded = false;
        videoPlayer.play();
    }

    function loadStreamLink() {
        if (photoViewerPage.closing || !photoViewerPage.visible) return;
        if (!isVideo || !currentPhoto) return;
        var itemId = currentPhoto.id;
        console.log("VIDEO-DEBUG: loadStreamLink itemId=", itemId,
                    "isLocal=", !!currentPhoto.isLocal,
                    "localPath=", currentPhoto.localPath || "");

        // Defer until the viewer is laid out: creating the video surface while
        // the page is still 0x0 breaks aspect ratio on Ubuntu Touch
        if (!photoViewerPage.visible) {
            console.log("VIDEO-DEBUG: viewer not laid out yet, deferring");
            openDelayTimer.restart();
            return;
        }

        // Local video: play from the app cache, because Media Hub blocks
        // direct access to ~/Pictures and ~/Videos for confined apps
        if (currentPhoto.isLocal) {
            var playUrl = "file://" + (currentPhoto.localPath || "");
            if (typeof backupEngine !== "undefined"
                    && typeof backupEngine.cacheMediaForPlayback === "function"
                    && currentPhoto.localPath) {
                playUrl = backupEngine.cacheMediaForPlayback(currentPhoto.localPath);
            }
            if (photoViewerPage.closing || !photoViewerPage.visible) return;
            streamLink = { itemId: itemId, local: true, originalUrl: playUrl };
            photoViewerPage.proxyUrl = playUrl;
            applyStreamSource(playUrl);
            return;
        }

        if (!mainView.sid) return;
        if (streamLink && streamLink.itemId === itemId) return;
        if (streamUrlLoading && streamLoadingItemId === itemId) return;
        streamUrlLoading = true;
        streamLoadingItemId = itemId;
        Api.getStreamingUrlAsync(mainView.serverUrl, mainView.sid, mainView.synotoken, itemId, function(err, link) {
            streamUrlLoading = false;
            streamLoadingItemId = "";
            console.log("VIDEO-DEBUG: streaming url result err=", err ? JSON.stringify(err) : null,
                        "link=", link ? JSON.stringify({ itemId: link.itemId, hasUrl: !!(link.playbackUrl || link.originalUrl) }) : null,
                        "closing=", photoViewerPage.closing, "visible=", photoViewerPage.visible);
            if (photoViewerPage.closing || !photoViewerPage.visible) {
                if (link) Api.releaseStreamingUrl(link.itemId);
                return;
            }
            if (!err && link) {
                if (photoViewerPage.currentPhoto && photoViewerPage.currentPhoto.id === itemId) {
                    var streamTarget = link.playbackUrl || link.originalUrl;
                    var localProxy = streamTarget;
                    if (typeof backupEngine !== "undefined" && typeof backupEngine.mediaProxyUrl === "function") {
                        localProxy = backupEngine.mediaProxyUrl(streamTarget) || streamTarget;
                    }
                    photoViewerPage._proxyEpoch = photoViewerPage._proxyEpoch + 1;
                    photoViewerPage.proxyUrl = localProxy;
                    photoViewerPage.streamLink = link;
                    applyStreamSource(localProxy);
                } else {
                    Api.releaseStreamingUrl(link.itemId);
                }
            } else {
                if (photoViewerPage.currentPhoto && photoViewerPage.currentPhoto.id === itemId) {
                    mainView.showToast(i18n.tr("Failed to fetch video stream link"), true, false);
                }
            }
        });
    }

    property var photoList: (mainView.viewerPhotoList && mainView.viewerPhotoList.length > 0) ? mainView.viewerPhotoList : []
    property int currentIndex: mainView.viewerCurrentIndex
    property var currentPhoto: (photoList && photoList.length > currentIndex) ? photoList[currentIndex] : null
    // When a server-sourced image fails (network hiccup), fall back to the
    // local copy once; reset in onCurrentPhotoChanged below
    property bool useLocalFallback: false
    property string passphrase: ""
    property var albumId: null
    property bool isReadOnly: false
    property bool showDetails: false
    property bool showUi: true
    property bool isVideo: !!(currentPhoto && currentPhoto.type === "video")
    property bool isPureLocal: !!(currentPhoto && currentPhoto.id && String(currentPhoto.id).indexOf("local:") === 0)
    property var streamLink: null
    property string proxyUrl: ""
    property bool streamUrlLoading: false
    property string streamLoadingItemId: ""
    property bool useTranscoded: false
    property bool videoErrorShown: false
    property bool downloadFallbackTried: false
    property bool downloadingVideo: false
    property bool hasPlayedOnce: false
    property bool closing: false
    property bool wantPlay: false
    property bool videoEnded: false
    property real downloadPercent: 0
    property real videoAspect: 0 // display aspect (width/height); 0 = unknown

    // Pager (swipe between photos)
    property real dragOffset: 0
    property real panX: 0
    property real panY: 0
    property bool draggingPhoto: false
    property bool pagerAnimating: false
    property var neighborPhoto: null
    property bool pagerCommitPending: false
    property bool pagerCommitNext: false

    // Stream teardown: the media player is stopped and the source detached
    // first; only after a grace period (so the Aal backend fully releases
    // the HTTP stream) do we release the shared link and kill the proxy.
    // Aborting the proxy while GStreamer is still reading crashes the app.
    property var _pendingTeardownLink: null
    property int _proxyEpoch: 0
    property int _teardownEpoch: -1

    Timer {
        id: streamTeardownTimer
        interval: 800
        repeat: false
        onTriggered: {
            var link = photoViewerPage._pendingTeardownLink;
            photoViewerPage._pendingTeardownLink = null;
            if (!link || link.local) return;
            // A newer stream registered a proxy URL in the meantime: leave
            // the proxy alone, the old connection dies with its player
            if (photoViewerPage._proxyEpoch !== photoViewerPage._teardownEpoch) return;
            Api.releaseStreamingUrl(link.itemId);
            if (typeof backupEngine !== "undefined"
                    && typeof backupEngine.mediaProxyShutdown === "function") {
                backupEngine.mediaProxyShutdown();
            }
        }
    }

    function scheduleStreamTeardown(link) {
        if (!link || link.local) return;
        photoViewerPage._pendingTeardownLink = link;
        photoViewerPage._teardownEpoch = photoViewerPage._proxyEpoch;
        streamTeardownTimer.restart();
    }

    function updateVideoAspect() {
        var asp = 0;
        if (currentPhoto && currentPhoto.isLocal && currentPhoto.localPath
                && typeof backupEngine !== "undefined"
                && typeof backupEngine.mediaDimensions === "function") {
            var dims = backupEngine.mediaDimensions(currentPhoto.localPath);
            console.log("VIDEO-DEBUG: parsed media dimensions =", dims);
            if (dims) {
                var parts = dims.split("x");
                if (parts.length === 2) {
                    var w = parseInt(parts[0], 10);
                    var h = parseInt(parts[1], 10);
                    if (w > 0 && h > 0) asp = w / h;
                }
            }
        }
        if (asp <= 0 && currentPhoto && currentPhoto.additional
                && currentPhoto.additional.resolution
                && currentPhoto.additional.resolution.width > 0
                && currentPhoto.additional.resolution.height > 0) {
            asp = currentPhoto.additional.resolution.width / currentPhoto.additional.resolution.height;
        }
        photoViewerPage.videoAspect = asp;
        console.log("VIDEO-DEBUG: videoAspect =", asp);
    }

    // Media Hub sometimes reports Playing without ever delivering media,
    // so watch for that and step through the fallback chain
    Timer {
        id: streamWatchdog
        interval: 25000
        repeat: false
        onTriggered: {
            var hasMedia = videoPlayer.duration > 0 && videoPlayer.position >= 0;
            console.log("VIDEO-DEBUG: watchdog fired, playbackState=", videoPlayer.playbackState,
                        "duration=", videoPlayer.duration, "position=", videoPlayer.position,
                        "hasPlayedOnce=", photoViewerPage.hasPlayedOnce,
                        "downloading=", photoViewerPage.downloadingVideo);
            if (photoViewerPage.closing || photoViewerPage.downloadingVideo) return;
            if (!photoViewerPage.streamLink || photoViewerPage.streamLink.local) return;
            // Once the stream has proven itself, temporary position hiccups
            // (e.g. after a seek) must not trigger the fallback
            if (photoViewerPage.hasPlayedOnce) return;
            if (videoPlayer.playbackState === MediaPlayer.PlayingState && hasMedia) return;
            handleStreamFailure();
        }
    }

    // Pager slide animation (moves dragOffset; imageContainer and the
    // neighbor photo follow it through property bindings)
    NumberAnimation {
        id: dragOffsetAnim
        target: photoViewerPage
        property: "dragOffset"
        duration: 220
        easing.type: Easing.OutCubic
        onStopped: {
            var commit = photoViewerPage.pagerCommitPending;
            photoViewerPage.pagerCommitPending = false;
            if (commit && !photoViewerPage.closing) {
                if (photoViewerPage.pagerCommitNext) {
                    photoViewerPage.nextPhoto();
                } else {
                    photoViewerPage.prevPhoto();
                }
            }
            photoViewerPage.pagerAnimating = false;
            photoViewerPage.dragOffset = 0;
            photoViewerPage.neighborPhoto = null;
            photoViewerPage.draggingPhoto = false;
        }
    }

    function handleStreamFailure() {
        var link = photoViewerPage.streamLink;
        if (photoViewerPage.closing || !link || link.local || photoViewerPage.downloadingVideo) return;
        if (!photoViewerPage.downloadFallbackTried) {
            startDownloadFallback();
        } else if (!photoViewerPage.videoErrorShown) {
            photoViewerPage.videoErrorShown = true;
            mainView.showErrorDialog(
                i18n.tr("Video Playback Error"),
                i18n.tr("This video cannot be played on this device. You can try opening it in the browser."),
                i18n.tr("Open in Browser"),
                i18n.tr("Cancel"),
                function() {
                    if (photoViewerPage.streamLink && !photoViewerPage.streamLink.local) {
                        Qt.openUrlExternally(photoViewerPage.streamLink.originalUrl);
                    }
                },
                null
            );
        }
    }

    function startDownloadFallback() {
        if (photoViewerPage.closing || photoViewerPage.downloadingVideo
                || photoViewerPage.downloadFallbackTried) return;
        if (typeof backupEngine === "undefined"
                || typeof backupEngine.downloadMediaForPlayback !== "function") return;
        var link = photoViewerPage.streamLink;
        if (!link || link.local) return;
        var dlUrl = link.playbackUrl || link.originalUrl;
        if (!dlUrl) return;
        photoViewerPage.downloadFallbackTried = true;
        photoViewerPage.downloadingVideo = true;
        photoViewerPage.downloadPercent = 0;
        console.log("VIDEO-DEBUG: falling back to download:", dlUrl);
        var dlId = photoViewerPage.currentPhoto ? photoViewerPage.currentPhoto.id : "video";
        backupEngine.downloadMediaForPlayback(dlUrl,
            "playback-dl-" + String(dlId).replace(/[^a-zA-Z0-9-]/g, "_") + ".mp4");
    }

    Connections {
        target: typeof backupEngine !== "undefined" ? backupEngine : null
        onMediaDownloadProgress: {
            if (photoViewerPage.downloadingVideo && total > 0) {
                photoViewerPage.downloadPercent = received * 100 / total;
            }
        }
        onMediaDownloaded: {
            console.log("VIDEO-DEBUG: mediaDownloaded ok=", success, "path=", filePath, "err=", error);
            photoViewerPage.downloadingVideo = false;
            streamWatchdog.stop();
            if (photoViewerPage.closing) return;
            if (!success) {
                photoViewerPage.videoErrorShown = true;
                mainView.showErrorDialog(
                    i18n.tr("Video Playback Error"),
                    i18n.tr("This video cannot be played on this device. You can try opening it in the browser."),
                    i18n.tr("Open in Browser"),
                    i18n.tr("Cancel"),
                    function() {
                        if (photoViewerPage.streamLink && !photoViewerPage.streamLink.local) {
                            Qt.openUrlExternally(photoViewerPage.streamLink.originalUrl);
                        }
                    },
                    null
                );
                return;
            }
            var link = photoViewerPage.streamLink;
            if (link && !link.local) {
                Api.releaseStreamingUrl(link.itemId);
            }
            if (typeof backupEngine !== "undefined" && typeof backupEngine.mediaProxyShutdown === "function") {
                backupEngine.mediaProxyShutdown();
            }
            photoViewerPage.proxyUrl = "";
            photoViewerPage.hasPlayedOnce = false;
            photoViewerPage.wantPlay = true;
            photoViewerPage.streamLink = {
                itemId: photoViewerPage.currentPhoto ? photoViewerPage.currentPhoto.id : "",
                local: true,
                originalUrl: "file://" + filePath
            };
            photoViewerPage.videoErrorShown = false;
            videoPlayer.play();
        }
    }

    onStreamLinkChanged: {
        console.log("VIDEO-DEBUG: streamLink changed ->",
                    photoViewerPage.streamLink ? JSON.stringify({ itemId: photoViewerPage.streamLink.itemId, local: !!photoViewerPage.streamLink.local }) : null);
        photoViewerPage.hasPlayedOnce = false;
        photoViewerPage.wantPlay = !!photoViewerPage.streamLink;
        photoViewerPage.videoEnded = false;
        if (photoViewerPage.streamLink) {
            videoPlayer.muted = false;
            videoPlayer.volume = 1.0;
            videoPlayer.play();
        }
        if (photoViewerPage.streamLink && !photoViewerPage.streamLink.local) {
            streamWatchdog.restart();
        } else {
            streamWatchdog.stop();
        }
    }

    onCurrentPhotoChanged: {
        resetZoom();
        useTranscoded = false;
        videoErrorShown = false;
        downloadFallbackTried = false;
        downloadingVideo = false;
        hasPlayedOnce = false;
        downloadPercent = 0;
        streamWatchdog.stop();
        photoViewerPage.useLocalFallback = false;
        photoViewerPage.dragOffset = 0;
        photoViewerPage.panX = 0;
        photoViewerPage.panY = 0;
        photoViewerPage.draggingPhoto = false;
        photoViewerPage.pagerAnimating = false;
        photoViewerPage.neighborPhoto = null;
        var oldLink = photoViewerPage.streamLink;
        videoPlayer.muted = true;
        videoPlayer.volume = 0.0;
        if (videoPlayer.playbackState === MediaPlayer.PlayingState) {
            videoPlayer.pause();
        }
        // Fully reset the player so the previous video's state/frame disappears
        videoPlayer.stop();
        videoPlayer.source = "";
        photoViewerPage.proxyUrl = "";
        photoViewerPage.videoAspect = 0;
        photoViewerPage.updateVideoAspect();

        var curId = currentPhoto ? currentPhoto.id : null;
        if (oldLink && oldLink.itemId !== curId) {
            photoViewerPage.streamLink = null;
            if (!oldLink.local) Api.releaseStreamingUrl(oldLink.itemId);
            if (typeof backupEngine !== "undefined"
                    && typeof backupEngine.mediaProxyShutdown === "function") {
                backupEngine.mediaProxyShutdown();
            }
        }
        // Refresh the info panel data if it is open on the new photo.
        // (Stale detailData is harmless: it is only used when its id
        // matches the current photo.)
        if (photoViewerPage.showDetails && currentPhoto) {
            loadItemDetail(currentPhoto.id);
        }
        photoViewerPage.wantPlay = true;
        loadStreamLink();
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    // --- PHOTO VIEWER ---
    // Plain Item instead of a Flickable: zoom/pan are managed manually so
    // the image follows the fingers exactly, without bounce/overshoot
    // interference (a Flickable both fights the pinch math and drifts the
    // focal point when its content moves)
    Item {
        id: flickable
        anchors.fill: parent
        clip: true
        visible: !photoViewerPage.isVideo

        Item {
            id: imageContainer
            x: photoViewerPage.dragOffset + photoViewerPage.panX
            y: photoViewerPage.panY
            // The container IS the zoom: images fill it at scale 1, so the
            // zoom never skews toward a corner. Panning is done via panX/panY,
            // which the pinch handler keeps anchored to the fingers.
            width: flickable.width * pinchArea.scale
            height: flickable.height * pinchArea.scale

            // Instant Preview Thumbnail (loads from cache instantly in 0ms)
            Image {
                id: thumbPreview
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: false
                cache: true
                source: {
                    if (!currentPhoto || isVideo) return "";
                    // Prefer the cached server preview for photos that exist
                    // on the server; decode the local file only when there is
                    // no server copy (or the server request failed)
                    var rid = photoViewerPage.useLocalFallback ? "" : photoViewerPage.serverImageId(currentPhoto);
                    if (rid) {
                        var cacheKey = (currentPhoto.additional && currentPhoto.additional.thumbnail) ? currentPhoto.additional.thumbnail.cache_key : "";
                        return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, rid, cacheKey, "m", "unit", photoViewerPage.passphrase);
                    }
                    if (currentPhoto.localPath) {
                        return "image://immich/local/" + encodeURIComponent(currentPhoto.localPath) + "/m";
                    }
                    return "";
                }
                visible: fullImage.status !== Image.Ready
                onStatusChanged: {
                    if (status === Image.Error && !photoViewerPage.useLocalFallback
                            && currentPhoto && currentPhoto.localPath
                            && photoViewerPage.serverImageId(currentPhoto)) {
                        photoViewerPage.useLocalFallback = true;
                    }
                }
            }

            // High-res Image
            Image {
                id: fullImage
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                source: {
                    if (!currentPhoto || isVideo) return "";
                    // Same server-preview preference as the thumbnail: this
                    // removes the slow local full-res decode for photos that
                    // are backed up to the server
                    var rid = photoViewerPage.useLocalFallback ? "" : photoViewerPage.serverImageId(currentPhoto);
                    if (rid) {
                        var cacheKey = currentPhoto.additional && currentPhoto.additional.thumbnail ? currentPhoto.additional.thumbnail.cache_key : "";
                        return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, rid, cacheKey, "xl", "unit", photoViewerPage.passphrase);
                    }
                    if (currentPhoto.localPath) {
                        return "image://immich/local/" + encodeURIComponent(currentPhoto.localPath) + "/xl";
                    }
                    return "";
                }
                opacity: status === Image.Ready ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                onStatusChanged: {
                    if (status === Image.Error && !photoViewerPage.useLocalFallback
                            && currentPhoto && currentPhoto.localPath
                            && photoViewerPage.serverImageId(currentPhoto)) {
                        photoViewerPage.useLocalFallback = true;
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    name: "image-missing"
                    color: Theme.textMuted
                    width: units.gu(6)
                    height: units.gu(6)
                    visible: fullImage.status === Image.Error
                }
            }
            
            // Preloader Spinner
            ActivityIndicator {
                anchors.centerIn: parent
                running: fullImage.status === Image.Loading
                visible: running
                z: 10
            }
        }

        // Neighbor photo sliding in while swiping (thumbnail only, fast)
        Item {
            id: neighborContainer
            width: flickable.width
            height: flickable.height
            x: photoViewerPage.dragOffset < 0
                ? photoViewerPage.dragOffset + flickable.width
                : photoViewerPage.dragOffset - flickable.width
            visible: photoViewerPage.neighborPhoto !== null
                && (photoViewerPage.draggingPhoto || photoViewerPage.pagerAnimating)
                && pinchArea.scale <= 1.0

            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                source: {
                    var n = photoViewerPage.neighborPhoto;
                    if (!n) return "";
                    var rid = photoViewerPage.serverImageId(n);
                    if (rid) {
                        var cacheKey = (n.additional && n.additional.thumbnail) ? n.additional.thumbnail.cache_key : "";
                        return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, rid, cacheKey, "m", "unit", photoViewerPage.passphrase);
                    }
                    if (n.localPath) return "image://immich/local/" + encodeURIComponent(n.localPath) + "/m";
                    return "";
                }
            }
        }

        PinchArea {
            id: pinchArea
            anchors.fill: parent
            property real scale: 1.0
            property real minScale: 1.0
            property real maxScale: 4.0

            // Snapshot of the state at pinch start. The offset computation is
            // anchored to it, so the content point that was under the fingers
            // at the start stays under the fingers throughout the gesture.
            property real startScale: 1.0
            property real startPanX: 0
            property real startPanY: 0
            property real startCenterX: 0
            property real startCenterY: 0

            function clampPanX(v) {
                return Math.min(0, Math.max(flickable.width * (1 - pinchArea.scale), v));
            }
            function clampPanY(v) {
                return Math.min(0, Math.max(flickable.height * (1 - pinchArea.scale), v));
            }

            // Zooms toward a given viewport point: keeps the content under
            // that point stationary
            function zoomAt(px, py, newScale) {
                var ratio = newScale / pinchArea.scale;
                var nx = (px - photoViewerPage.panX) * ratio;
                var ny = (py - photoViewerPage.panY) * ratio;
                pinchArea.scale = newScale;
                photoViewerPage.panX = clampPanX(px - nx);
                photoViewerPage.panY = clampPanY(py - ny);
            }

            onPinchStarted: {
                if (photoViewerPage.isVideo) return;
                startScale = scale;
                startPanX = photoViewerPage.panX;
                startPanY = photoViewerPage.panY;
                startCenterX = pinch.center.x;
                startCenterY = pinch.center.y;
            }

            onPinchUpdated: {
                if (photoViewerPage.isVideo) return;
                // pinch.scale is cumulative since the gesture started, so the
                // new scale is computed from the start snapshot. The exponent
                // dampens the gesture for a slow, comfortable zoom.
                var factor = Math.pow(Math.max(0.01, pinch.scale), 0.35);
                var s = startScale * factor;
                if (s < minScale) s = minScale;
                if (s > maxScale) s = maxScale;
                var ratio = s / startScale;
                // Keep the content point that was under the fingers at the
                // pinch start under the current finger center
                var px = (startCenterX - startPanX) * ratio;
                var py = (startCenterY - startPanY) * ratio;
                scale = s;
                photoViewerPage.panX = clampPanX(pinch.center.x - px);
                photoViewerPage.panY = clampPanY(pinch.center.y - py);
            }

            onPinchFinished: {
                if (photoViewerPage.isVideo) return;
                // Snap the pan into the valid range after the final scale
                photoViewerPage.panX = clampPanX(photoViewerPage.panX);
                photoViewerPage.panY = clampPanY(photoViewerPage.panY);
            }

            MouseArea {
                id: mainMouseArea
                anchors.fill: parent
                property real startX: 0
                property real startY: 0
                property real panStartX: 0
                property real panStartY: 0
                property bool isSwipe: false
                property bool verticalIntent: false
                property bool panMoved: false

                onPressed: {
                    startX = mouse.x;
                    startY = mouse.y;
                    panStartX = photoViewerPage.panX;
                    panStartY = photoViewerPage.panY;
                    panMoved = false;
                    isSwipe = false;
                    verticalIntent = false;
                    if (photoViewerPage.pagerAnimating) return;
                    photoViewerPage.dragOffset = 0;
                    photoViewerPage.draggingPhoto = false;
                    photoViewerPage.neighborPhoto = null;
                }

                onPositionChanged: {
                    if (photoViewerPage.pagerAnimating) return;

                    // While zoomed, drag pans the image directly
                    if (pinchArea.scale > 1.0) {
                        var nx = panStartX + (mouse.x - startX);
                        var ny = panStartY + (mouse.y - startY);
                        photoViewerPage.panX = pinchArea.clampPanX(nx);
                        photoViewerPage.panY = pinchArea.clampPanY(ny);
                        if (Math.abs(mouse.x - startX) > units.gu(0.5)
                                || Math.abs(mouse.y - startY) > units.gu(0.5)) {
                            panMoved = true;
                        }
                        return;
                    }

                    var dx = mouse.x - startX;
                    var dy = mouse.y - startY;

                    if (photoViewerPage.isVideo) {
                        // Videos keep the simple flick gesture (no drag preview)
                        if (Math.abs(dx) > units.gu(3)) {
                            isSwipe = true;
                        }
                        return;
                    }

                    if (!isSwipe) {
                        if (Math.abs(dy) > units.gu(2.5) && Math.abs(dy) > Math.abs(dx)) {
                            verticalIntent = true;
                            return;
                        }
                        if (Math.abs(dx) > units.gu(1.5)) {
                            isSwipe = true;
                            photoViewerPage.draggingPhoto = true;
                        }
                    }
                    if (!isSwipe || !photoViewerPage.draggingPhoto) return;

                    var idx = mainView.viewerCurrentIndex;
                    var offset = dx;

                    // Rubber band at the edges of the list
                    if (offset < 0 && idx >= photoViewerPage.photoList.length - 1) {
                        offset = offset / 3;
                    } else if (offset > 0 && idx <= 0) {
                        offset = offset / 3;
                    }

                    if (photoViewerPage.neighborPhoto === null) {
                        if (offset < 0) {
                            photoViewerPage.neighborPhoto = idx < photoViewerPage.photoList.length - 1
                                ? photoViewerPage.photoList[idx + 1] : null;
                        } else {
                            photoViewerPage.neighborPhoto = idx > 0
                                ? photoViewerPage.photoList[idx - 1] : null;
                        }
                    }

                    photoViewerPage.dragOffset = offset;
                }

                onReleased: {
                    if (photoViewerPage.pagerAnimating) return;

                    if (photoViewerPage.draggingPhoto && photoViewerPage.dragOffset !== 0) {
                        var w = flickable.width;
                        var idx = mainView.viewerCurrentIndex;
                        var off = photoViewerPage.dragOffset;
                        var threshold = Math.min(w * 0.25, units.gu(18));
                        var commitNext = off < -threshold && idx < photoViewerPage.photoList.length - 1;
                        var commitPrev = off > threshold && idx > 0;

                        photoViewerPage.draggingPhoto = false;

                        if (commitNext || commitPrev) {
                            // Slide the current photo out and the neighbor in
                            photoViewerPage.pagerAnimating = true;
                            pagerCommitPending = true;
                            pagerCommitNext = commitNext;
                            dragOffsetAnim.to = commitNext ? -w : w;
                        } else {
                            // Snap back
                            photoViewerPage.pagerAnimating = true;
                            pagerCommitPending = false;
                            dragOffsetAnim.to = 0;
                        }
                        dragOffsetAnim.from = off;
                        dragOffsetAnim.restart();
                        return;
                    }

                    photoViewerPage.draggingPhoto = false;
                    photoViewerPage.dragOffset = 0;
                    photoViewerPage.neighborPhoto = null;

                    if (pinchArea.scale <= 1.0 && isSwipe) {
                        var deltaX = mouse.x - startX;
                        if (deltaX < -units.gu(5)) {
                            nextPhoto();
                        } else if (deltaX > units.gu(5)) {
                            prevPhoto();
                        }
                    } else if (!isSwipe && !verticalIntent && !panMoved) {
                        if (photoViewerPage.showDetails) {
                            photoViewerPage.showDetails = false;
                        } else {
                            photoViewerPage.showUi = !photoViewerPage.showUi;
                        }
                    }
                }

                onDoubleClicked: {
                    if (photoViewerPage.isVideo) return;
                    if (pinchArea.scale > 1.0) {
                        resetZoom();
                    } else {
                        // Zoom toward the double-tap point
                        pinchArea.zoomAt(mouse.x, mouse.y, 2.5);
                    }
                }
            }
        }
    }

    // --- VIDEO PLAYER ---
    Item {
        anchors.fill: parent
        visible: photoViewerPage.isVideo

        // Preloader: black overlay with a spinner, shown until the first
        // real frame of the current video arrives (hides stale frames and
        // blurry thumbnails from the previous video)
        Rectangle {
            id: videoPreloader
            anchors.fill: parent
            color: "#000000"
            visible: isVideo && !photoViewerPage.hasPlayedOnce && (videoPlayer.playbackState !== MediaPlayer.PlayingState)
            z: 2

            // Server thumbnail as a poster while the video is loading
            // (only when the video exists on the server)
            Image {
                id: videoPoster
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                source: {
                    if (!currentPhoto || !isVideo || !mainView.sid) return "";
                    var id = null;
                    var cacheKey = "";
                    if (currentPhoto.remoteThumbId) {
                        id = currentPhoto.remoteThumbId;
                    } else if (String(currentPhoto.id || "").indexOf("local:") !== 0) {
                        // Server item displayed with the local flag: use its own id
                        id = currentPhoto.id;
                        cacheKey = (currentPhoto.additional && currentPhoto.additional.thumbnail)
                            ? currentPhoto.additional.thumbnail.cache_key : "";
                    }
                    if (!id) return "";
                    return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken,
                                               id, cacheKey, "m");
                }
                visible: source !== "" && status !== Image.Error
                opacity: 0.9
            }

            Column {
                anchors.centerIn: parent
                spacing: units.gu(1.5)

                ActivityIndicator {
                    running: videoPreloader.visible
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Label {
                    text: photoViewerPage.downloadingVideo
                        ? i18n.tr("Downloading video") + " " + Math.round(photoViewerPage.downloadPercent) + "%"
                        : i18n.tr("Loading video...")
                    color: "#ffffff"
                    font.pixelSize: units.gu(1.5)
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        MediaPlayer {
            id: videoPlayer
            source: photoViewerPage.proxyUrl || ""
            autoPlay: false
            onStatusChanged: {
                console.log("VIDEO-DEBUG: mediaStatus =", status,
                            "playbackState =", playbackState,
                            "error =", error, "errorString =", errorString,
                            "position =", position, "duration =", duration,
                            "wantPlay =", photoViewerPage.wantPlay,
                            "closing =", photoViewerPage.closing,
                            "visible =", photoViewerPage.visible,
                            "source =", videoPlayer.source);
                if (status === MediaPlayer.BufferedMedia || status === MediaPlayer.LoadedMedia || (duration > 0 && position >= 0)) {
                    photoViewerPage.hasPlayedOnce = true;
                }
                // Auto-start: the Aal backend only leaves LoadingMedia when
                // play() is called, so fire it already on Loading. Exclude
                // InvalidMedia/NoMedia/EndOfMedia to avoid error loops.
                if (photoViewerPage.wantPlay
                        && !photoViewerPage.closing
                        && photoViewerPage.visible
                        && playbackState !== MediaPlayer.PlayingState
                        && videoPlayer.source !== ""
                        && status !== MediaPlayer.InvalidMedia
                        && status !== MediaPlayer.NoMedia
                        && status !== MediaPlayer.EndOfMedia) {
                    console.log("VIDEO-DEBUG: auto-starting playback, status =", status);
                    videoPlayer.play();
                }
                if (status === MediaPlayer.EndOfMedia) {
                    // Do not auto-replay: wait for the user to press play again
                    photoViewerPage.wantPlay = false;
                    photoViewerPage.videoEnded = true;
                    videoPlayer.pause();
                    videoPlayer.seek(0);
                }
            }
            onPlaybackStateChanged: {
                console.log("VIDEO-DEBUG: playbackState changed to", playbackState,
                            "position =", position, "duration =", duration);
                if (playbackState === MediaPlayer.PlayingState || (position >= 0 && duration > 0)) {
                    photoViewerPage.hasPlayedOnce = true;
                }
                if (playbackState === MediaPlayer.PlayingState) {
                    if (typeof videoOutput !== "undefined" && typeof videoOutput.updateDynamicAspect === "function") {
                        videoOutput.updateDynamicAspect();
                    }
                }
            }
            onPositionChanged: {
                if (position >= 0) {
                    photoViewerPage.hasPlayedOnce = true;
                }
            }
            onError: {
                console.log("VIDEO-DEBUG: onError code =", error,
                            "errorString =", errorString,
                            "source =", videoPlayer.source);
                if (photoViewerPage.closing) return;
                if (!photoViewerPage.streamLink) return;
                if (photoViewerPage.streamLink.itemId !== (photoViewerPage.currentPhoto ? photoViewerPage.currentPhoto.id : null)) return;
                if (photoViewerPage.streamLink.local) {
                    if (!photoViewerPage.videoErrorShown) {
                        photoViewerPage.videoErrorShown = true;
                        mainView.showToast(i18n.tr("Video cannot be played on this device"), true, false);
                    }
                    return;
                }
                handleStreamFailure();
            }
        }

        VideoOutput {
            id: videoOutput
            // The UT video backend stretches the frame to the item rect when
            // it does not know the surface size, so letterbox manually using
            // the video's aspect ratio to avoid distortion
            x: (parent.width - width) / 2
            y: (parent.height - height) / 2
            width: photoViewerPage.videoAspect > 0
                ? ((parent.width / parent.height) > photoViewerPage.videoAspect
                    ? parent.height * photoViewerPage.videoAspect
                    : parent.width)
                : parent.width
            height: photoViewerPage.videoAspect > 0
                ? ((parent.width / parent.height) > photoViewerPage.videoAspect
                    ? parent.height
                    : parent.width / photoViewerPage.videoAspect)
                : parent.height
            source: videoPlayer
            fillMode: VideoOutput.PreserveAspectFit
            orientation: (videoPlayer.metaData && videoPlayer.metaData.orientation) ? (videoPlayer.metaData.orientation % 360) : 0
            visible: isVideo

            function updateDynamicAspect() {
                var w = sourceRect.width;
                var h = sourceRect.height;
                if (!w || !h) {
                    if (videoPlayer.metaData && videoPlayer.metaData.resolution) {
                        w = videoPlayer.metaData.resolution.width;
                        h = videoPlayer.metaData.resolution.height;
                    }
                }
                if (w > 0 && h > 0) {
                    var asp = w / h;
                    if (orientation === 90 || orientation === 270) {
                        asp = h / w;
                    }
                    console.log("VIDEO-DEBUG: updated videoAspect =", w + "x" + h, "ori=", orientation, "asp=", asp);
                    if (Math.abs(photoViewerPage.videoAspect - asp) > 0.01) {
                        photoViewerPage.videoAspect = asp;
                    }
                }
            }

            onSourceRectChanged: updateDynamicAspect()
            onOrientationChanged: updateDynamicAspect()

            MouseArea {
                anchors.fill: parent
                property real startX: 0
                property real startY: 0
                property bool isSwipe: false

                onPressed: {
                    startX = mouse.x;
                    startY = mouse.y;
                    isSwipe = false;
                }
                onPositionChanged: {
                    if (Math.abs(mouse.x - startX) > units.gu(2) || Math.abs(mouse.y - startY) > units.gu(2)) {
                        isSwipe = true;
                    }
                }
                onReleased: {
                    if (isSwipe) {
                        var deltaX = mouse.x - startX;
                        if (deltaX < -units.gu(5)) nextPhoto();
                        else if (deltaX > units.gu(5)) prevPhoto();
                    } else {
                        if (photoViewerPage.showDetails) {
                            photoViewerPage.showDetails = false;
                        } else {
                            photoViewerPage.showUi = !photoViewerPage.showUi;
                        }
                    }
                }
            }
        }

        // Black overlay at the end of playback (avoids sink artifacts)
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            visible: photoViewerPage.videoEnded
            z: 2

            Label {
                anchors.centerIn: parent
                text: i18n.tr("Replay")
                color: "#ffffff"
                font.pixelSize: units.gu(1.8)
            }
        }

        // Big Play/Pause Button
        Rectangle {
            anchors.centerIn: parent
            width: units.gu(8)
            height: units.gu(8)
            radius: units.gu(4)
            color: "#66000000"
            visible: photoViewerPage.showUi && videoPlayer.status !== MediaPlayer.Loading

            Icon {
                anchors.centerIn: parent
                name: videoPlayer.playbackState === MediaPlayer.PlayingState ? "media-playback-pause" : "media-playback-start"
                width: units.gu(4)
                height: units.gu(4)
                color: "#ffffff"
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    console.log("VIDEO-DEBUG: play button clicked, source =", videoPlayer.source,
                                "status =", videoPlayer.status,
                                "playbackState =", videoPlayer.playbackState);
                    if (videoPlayer.playbackState === MediaPlayer.PlayingState) {
                        photoViewerPage.wantPlay = false;
                        videoPlayer.pause();
                    } else {
                        photoViewerPage.videoEnded = false;
                        photoViewerPage.wantPlay = true;
                        videoPlayer.play();
                        photoViewerPage.showUi = false;
                    }
                }
            }
        }
        
        // Video Slider (Seek bar)
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: units.gu(8) // above the bottom action bar
            width: parent.width
            height: units.gu(6)
            color: "#66000000"
            visible: photoViewerPage.showUi && photoViewerPage.hasPlayedOnce

            Label {
                id: seekCurrent
                anchors {
                    left: parent.left
                    leftMargin: units.gu(1.5)
                    verticalCenter: parent.verticalCenter
                }
                text: Api.formatDuration(videoPlayer.position)
                color: "white"
                font.pixelSize: units.gu(1.4)
            }

            Label {
                id: seekDuration
                anchors {
                    right: parent.right
                    rightMargin: units.gu(1.5)
                    verticalCenter: parent.verticalCenter
                }
                text: Api.formatDuration(videoPlayer.duration)
                color: "white"
                font.pixelSize: units.gu(1.4)
            }

            // Custom seek bar: the stock Ubuntu Slider does not follow
            // external value updates, so draw our own track/thumb
            Item {
                id: seekArea
                anchors {
                    left: seekCurrent.right
                    right: seekDuration.left
                    leftMargin: units.gu(1)
                    rightMargin: units.gu(1)
                    verticalCenter: parent.verticalCenter
                }
                height: units.gu(2.5)

                property bool dragging: false
                property real dragFrac: 0
                property real displayFrac: {
                    if (seekArea.dragging) return seekArea.dragFrac;
                    if (videoPlayer.duration > 0 && videoPlayer.position >= 0) {
                        return Math.min(1.0, Math.max(0.0, videoPlayer.position / videoPlayer.duration));
                    }
                    return 0;
                }

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: "#66FFFFFF"

                    Rectangle {
                        width: parent.width * seekArea.displayFrac
                        height: parent.height
                        radius: parent.radius
                        color: Theme.primary
                    }
                }

                Rectangle {
                    x: (parent.width - width) * seekArea.displayFrac
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(1.6)
                    height: units.gu(1.6)
                    radius: width / 2
                    color: "#ffffff"
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -units.gu(1)
                    onPressed: {
                        seekArea.dragging = true;
                        seekArea.dragFrac = Math.min(1, Math.max(0, mouse.x / parent.width));
                        photoViewerPage.wantPlay = false;
                        console.log("VIDEO-DEBUG: seek pressed, dragFrac =", seekArea.dragFrac);
                        videoPlayer.pause();
                    }
                    onPositionChanged: {
                        if (seekArea.dragging) {
                            seekArea.dragFrac = Math.min(1, Math.max(0, mouse.x / parent.width));
                        }
                    }
                    onReleased: {
                        var targetPos = Math.round(seekArea.dragFrac * videoPlayer.duration);
                        console.log("VIDEO-DEBUG: seek released, targetPos =", targetPos,
                                    "duration =", videoPlayer.duration,
                                    "seekable =", videoPlayer.seekable,
                                    "status =", videoPlayer.status,
                                    "playbackState =", videoPlayer.playbackState);
                        if (videoPlayer.duration > 0) {
                            videoPlayer.seek(targetPos);
                        }
                        seekArea.dragging = false;
                        photoViewerPage.videoEnded = false;
                        photoViewerPage.wantPlay = true;
                        videoPlayer.play();
                    }
                    onCanceled: {
                        seekArea.dragging = false;
                    }
                }
            }
        }
        
        ActivityIndicator {
            anchors.centerIn: parent
            running: videoPlayer.status === MediaPlayer.Buffering || videoPlayer.status === MediaPlayer.Loading
            visible: running
        }
    }

    // Top Navigation Overlay
    Rectangle {
        id: topNavOverlay
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
        }
        height: units.gu(6.5)
        color: "#99000000"
        visible: photoViewerPage.showUi
        z: 100

        Row {
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: units.gu(1.5)
            }

            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: backBtnMouse.pressed ? "#4D000000" : "transparent"
                anchors.verticalCenter: parent.verticalCenter

                Icon {
                    anchors.centerIn: parent
                    name: "back"
                    width: units.gu(2.8)
                    height: units.gu(2.8)
                    color: "#ffffff"
                }

                MouseArea {
                    id: backBtnMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: photoViewerPage.close()
                }
            }

            Label {
                text: currentPhoto ? (currentPhoto.filename || "") : ""
                font.pixelSize: units.gu(1.8)
                color: "#ffffff"
                elide: Text.ElideMiddle
                width: parent.width - units.gu(12)
                anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: infoBtnMouse.pressed ? "#4D000000" : "transparent"
                anchors.verticalCenter: parent.verticalCenter

                Icon {
                    anchors.centerIn: parent
                    name: "info"
                    width: units.gu(2.6)
                    height: units.gu(2.6)
                    color: "#ffffff"
                }

                MouseArea {
                    id: infoBtnMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: photoViewerPage.showDetails = !photoViewerPage.showDetails
                }
            }
        }
    }

    // Previous / Next arrow overlays
    Rectangle {
        anchors.left: parent.left
        anchors.leftMargin: units.gu(1)
        anchors.verticalCenter: parent.verticalCenter
        width: units.gu(5)
        height: units.gu(5)
        radius: units.gu(2.5)
        color: prevMouse.pressed ? "#99000000" : "#66000000"
        visible: photoViewerPage.showUi && photoViewerPage.currentIndex > 0
        z: 50

        Icon {
            anchors.centerIn: parent
            name: "back"
            width: units.gu(2.5)
            height: units.gu(2.5)
            color: "#ffffff"
        }

        MouseArea {
            id: prevMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: prevPhoto()
        }
    }

    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: units.gu(1)
        anchors.verticalCenter: parent.verticalCenter
        width: units.gu(5)
        height: units.gu(5)
        radius: units.gu(2.5)
        color: nextMouse.pressed ? "#99000000" : "#66000000"
        visible: photoViewerPage.showUi && photoViewerPage.currentIndex < photoViewerPage.photoList.length - 1
        z: 50

        Icon {
            anchors.centerIn: parent
            name: "next"
            width: units.gu(2.5)
            height: units.gu(2.5)
            color: "#ffffff"
        }

        MouseArea {
            id: nextMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: nextPhoto()
        }
    }

    // Bottom date/location label (like Immich original)
    Label {
        id: bottomInfoLabel
        anchors {
            left: parent.left
            right: parent.right
            bottom: bottomActionBar.top
            leftMargin: units.gu(2)
            rightMargin: units.gu(2)
            bottomMargin: units.gu(0.5)
        }
        text: {
            if (!currentPhoto) return "";
            var parts = [];
            if (currentPhoto.time) {
                var d = new Date(currentPhoto.time * 1000);
                var months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
                parts.push(d.getDate() + " " + months[d.getMonth()] + " " + d.getFullYear());
            }
            var addr = currentPhoto.additional ? currentPhoto.additional.address : null;
            if (addr) {
                var loc = [];
                if (addr.country) loc.push(addr.country);
                if (addr.state) loc.push(addr.state);
                if (addr.county) loc.push(addr.county);
                if (loc.length > 0) parts.push(loc.join(", "));
            }
            return parts.join("  ·  ");
        }
        font.pixelSize: units.gu(1.5)
        color: "#ffffff"
        elide: Text.ElideRight
        visible: photoViewerPage.showUi && text.length > 0 && !photoViewerPage.showDetails
        z: 99
    }

    // Bottom Action Bar
    Rectangle {
        id: bottomActionBar
        anchors {
            left: parent.left
            right: parent.right
            bottom: detailsDrawer.visible ? detailsDrawer.top : parent.bottom
        }
        height: units.gu(6)
        color: "#99000000"
        visible: photoViewerPage.showUi
        z: 99

        Row {
            anchors.centerIn: parent
            spacing: units.gu(5)

            // Share / Download
            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: shareMouse.pressed ? "#33ffffff" : "transparent"
                anchors.verticalCenter: parent.verticalCenter
                visible: !photoViewerPage.isReadOnly && !photoViewerPage.isPureLocal

                Icon {
                    anchors.centerIn: parent
                    name: "share"
                    width: units.gu(2.8)
                    height: units.gu(2.8)
                    color: "#ffffff"
                }

                MouseArea {
                    id: shareMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (currentPhoto) {
                            shareDialog.openSheet([currentPhoto.id]);
                        }
                    }
                }
            }

            // Favorite (Heart)
            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: favMouse.pressed ? "#33ffffff" : "transparent"
                anchors.verticalCenter: parent.verticalCenter
                visible: !photoViewerPage.isPureLocal

                Icon {
                    anchors.centerIn: parent
                    name: photoViewerPage.isFavorite ? "like" : "unlike"
                    width: units.gu(2.8)
                    height: units.gu(2.8)
                    color: photoViewerPage.isFavorite ? "#FF3B58" : "#ffffff"
                }

                MouseArea {
                    id: favMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!currentPhoto) return;
                        var currentlyFav = photoViewerPage.isFavorite;
                        var adding = !currentlyFav;
                        
                        // Optimistically update array
                        var ids = mainView.favoriteIds.slice();
                        if (adding) {
                            if (ids.indexOf(currentPhoto.id) === -1) ids.push(currentPhoto.id);
                        } else {
                            var idx = ids.indexOf(currentPhoto.id);
                            if (idx !== -1) ids.splice(idx, 1);
                        }
                        mainView.favoriteIds = ids;
                        
                        Api.toggleFavorite(mainView.serverUrl, mainView.sid, mainView.synotoken, [currentPhoto.id], adding, function(err, data) {
                            if (err) {
                                mainView.showToast(i18n.tr("Failed to update favorite"), true, false);
                                mainView.refreshFavorites();
                            } else {
                                if (adding) {
                                    mainView.showToast(i18n.tr("Added to Favorites"), false, true);
                                } else {
                                    mainView.showToast(i18n.tr("Removed from Favorites"), false, false);
                                }
                            }
                        });
                    }
                }
            }

            // Info toggle
            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: infoBottomMouse.pressed ? "#33ffffff" : "transparent"
                anchors.verticalCenter: parent.verticalCenter

                Icon {
                    anchors.centerIn: parent
                    name: "info"
                    width: units.gu(2.8)
                    height: units.gu(2.8)
                    color: photoViewerPage.showDetails ? "#4FC3F7" : "#ffffff"
                }

                MouseArea {
                    id: infoBottomMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        photoViewerPage.showDetails = !photoViewerPage.showDetails;
                        if (photoViewerPage.showDetails && currentPhoto) {
                            loadItemDetail(currentPhoto.id);
                        }
                    }
                }
            }

            // Delete
            Rectangle {
                width: units.gu(4.5)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: deleteMouse.pressed ? "#33ffffff" : "transparent"
                anchors.verticalCenter: parent.verticalCenter
                visible: !photoViewerPage.isReadOnly

                Icon {
                    anchors.centerIn: parent
                    name: "delete"
                    width: units.gu(2.8)
                    height: units.gu(2.8)
                    color: "#ffffff"
                }

                MouseArea {
                    id: deleteMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!currentPhoto) return;

                        // Local-only photo (not on the server): just remove
                        // the file from this device
                        if (photoViewerPage.isPureLocal) {
                            mainView.showErrorDialog(
                                i18n.tr("Delete Photo"),
                                i18n.tr("Are you sure you want to delete this item from this device?"),
                                i18n.tr("Delete"),
                                i18n.tr("Cancel"),
                                function() { performLocalDelete(); }
                            );
                            return;
                        }

                        var isRemove = (typeof photoViewerPage.albumId === 'string' ? photoViewerPage.albumId.length > 0 : photoViewerPage.albumId > 0);

                        // Find a local copy of this asset, if any
                        var localPath = currentPhoto.localPath || "";
                        if (!localPath) {
                            localPath = Storage.getLocalPathByRemoteId(currentPhoto.id);
                        }

                        if (!isRemove && localPath.length > 0) {
                            // Ask whether to delete the local copy as well
                            mainView.showErrorDialog(
                                i18n.tr("Delete Photo"),
                                i18n.tr("A local copy exists on this device. Delete it too?"),
                                i18n.tr("Delete everywhere"),
                                i18n.tr("Server only"),
                                function() {
                                    performDelete(true, localPath);
                                },
                                function() {
                                    performDelete(false, "");
                                }
                            );
                            return;
                        }

                        mainView.showErrorDialog(
                            isRemove ? i18n.tr("Remove Photo") : i18n.tr("Delete Photo"),
                            isRemove ? i18n.tr("Are you sure you want to remove this item from the album?") : i18n.tr("Are you sure you want to delete this item?"),
                            isRemove ? i18n.tr("Remove") : i18n.tr("Delete"),
                            i18n.tr("Cancel"),
                            function() {
                                if (isRemove) {
                                    performRemove();
                                } else {
                                    performDelete(false, "");
                                }
                            }
                        );
                    }
                }
            }
        }
    }

    // Bottom Information Drawer (scrollable, like Immich Info panel)
    Rectangle {
        id: detailsDrawer
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        height: photoViewerPage.showDetails ? Math.min(detailsFlickable.contentHeight + units.gu(2), parent.height * 0.65) : 0
        visible: photoViewerPage.showDetails && currentPhoto !== null
        color: "#FAFAFA"
        z: 100
        clip: true

        Behavior on height {
            NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
        }

        Flickable {
            id: detailsFlickable
            anchors {
                fill: parent
                margins: units.gu(2)
            }
            contentHeight: detailsCol.height
            clip: true
            flickableDirection: Flickable.VerticalFlick

            Column {
                id: detailsCol
                width: parent.width
                spacing: units.gu(2)

                // --- Header: "Information" with close X ---
                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Rectangle {
                        width: units.gu(4)
                        height: units.gu(4)
                        radius: units.gu(2)
                        color: closeInfoMouse.pressed ? "#E0E0E0" : "transparent"
                        anchors.verticalCenter: parent.verticalCenter

                        Icon {
                            anchors.centerIn: parent
                            name: "close"
                            width: units.gu(2.5)
                            height: units.gu(2.5)
                            color: "#333333"
                        }

                        MouseArea {
                            id: closeInfoMouse
                            anchors.fill: parent
                            onClicked: photoViewerPage.showDetails = false
                        }
                    }

                    Label {
                        text: i18n.tr("Information")
                        font.pixelSize: units.gu(2.2)
                        font.weight: Font.DemiBold
                        color: "#1C1C1E"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // --- Description ---
                Label {
                    text: {
                        var src = photoViewerPage.detailSrc();
                        var desc = src && src.additional ? src.additional.description : "";
                        return desc || i18n.tr("No description");
                    }
                    font.pixelSize: units.gu(1.7)
                    color: {
                        var src = photoViewerPage.detailSrc();
                        var desc = src && src.additional ? src.additional.description : "";
                        return desc ? "#333333" : "#AAAAAA";
                    }
                    width: parent.width
                    wrapMode: Text.Wrap
                }

                // Divider
                Rectangle { width: parent.width; height: units.dp(1); color: "#E0E0E0" }

                // --- Section: Details ---
                Label {
                    text: i18n.tr("Details")
                    font.pixelSize: units.gu(1.6)
                    font.weight: Font.DemiBold
                    color: "#E57373"
                }

                // Date & Time
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)

                    Icon {
                        name: "calendar"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.dp(2)

                        Label {
                            text: {
                                if (!currentPhoto || !currentPhoto.time) return "";
                                var d = new Date(currentPhoto.time * 1000);
                                var months = ["January","February","March","April","May","June","July","August","September","October","November","December"];
                                return d.getDate() + " " + months[d.getMonth()] + " " + d.getFullYear();
                            }
                            font.pixelSize: units.gu(1.7)
                            font.weight: Font.DemiBold
                            color: "#1C1C1E"
                        }

                        Label {
                            text: {
                                if (!currentPhoto || !currentPhoto.time) return "";
                                var d = new Date(currentPhoto.time * 1000);
                                var days = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"];
                                var hh = d.getHours();
                                var mm = d.getMinutes();
                                return days[d.getDay()] + ", " + (hh < 10 ? "0"+hh : hh) + ":" + (mm < 10 ? "0"+mm : mm);
                            }
                            font.pixelSize: units.gu(1.4)
                            color: "#888888"
                        }
                    }
                }

                // Filename, Resolution, Size
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)

                    Icon {
                        name: photoViewerPage.isVideo ? "camcorder" : "image-x-generic-symbolic"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.dp(2)

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                return src ? (src.filename || i18n.tr("Unknown file")) : "";
                            }
                            font.pixelSize: units.gu(1.7)
                            font.weight: Font.DemiBold
                            color: "#1C1C1E"
                            elide: Text.ElideMiddle
                            width: detailsCol.width - units.gu(6)
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src) return "";
                                var add = src.additional || {};
                                var parts = [];
                                if (src.type === "video") parts.push(i18n.tr("Video"));
                                else parts.push(i18n.tr("Photo"));
                                if (add.ext) parts.push(add.ext);
                                if (add.mime) parts.push(add.mime);
                                if (src.filesize) {
                                    parts.push((src.filesize / (1024 * 1024)).toFixed(2) + " MB");
                                }
                                if (add.resolution && add.resolution.width > 0) {
                                    var w = add.resolution.width;
                                    var h = add.resolution.height;
                                    parts.push(w + "×" + h);
                                    parts.push(((w * h) / 1000000).toFixed(1) + " MP");
                                }
                                return parts.join("  ·  ");
                            }
                            font.pixelSize: units.gu(1.4)
                            color: "#888888"
                            wrapMode: Text.Wrap
                            width: detailsCol.width - units.gu(6)
                        }
                    }
                }

                // Asset ID
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: photoViewerPage.detailSrc() && String(photoViewerPage.detailSrc().id || "").indexOf("local:") !== 0

                    Icon {
                        name: "lock"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: {
                            var src = photoViewerPage.detailSrc();
                            return src ? i18n.tr("ID") + ": " + String(src.id) : "";
                        }
                        font.pixelSize: units.gu(1.4)
                        color: "#888888"
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        width: detailsCol.width - units.gu(6)
                    }
                }

                // On this device
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: currentPhoto && !!currentPhoto.localPath

                    Icon {
                        name: "phone"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: currentPhoto ? i18n.tr("On this device") + ": " + currentPhoto.localPath : ""
                        font.pixelSize: units.gu(1.4)
                        color: "#888888"
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        width: detailsCol.width - units.gu(6)
                    }
                }

                // Modified / Updated
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        return !!(src && src.additional && (src.additional.modified_at || src.additional.updated_at || src.additional.checksum));
                    }

                    Icon {
                        name: "edit"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.dp(2)

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional) return "";
                                function fmt(iso) {
                                    var d = new Date(iso);
                                    function p2(n) { return n < 10 ? "0" + n : "" + n; }
                                    return d.getDate() + "." + (d.getMonth() + 1) + "." + d.getFullYear() + " " + p2(d.getHours()) + ":" + p2(d.getMinutes());
                                }
                                var parts = [];
                                if (src.additional.modified_at) parts.push(i18n.tr("Modified") + ": " + fmt(src.additional.modified_at));
                                if (src.additional.updated_at) parts.push(i18n.tr("Uploaded") + ": " + fmt(src.additional.updated_at));
                                return parts.join("\n");
                            }
                            font.pixelSize: units.gu(1.4)
                            color: "#888888"
                            width: detailsCol.width - units.gu(6)
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.checksum) return "";
                                return "SHA1: " + String(src.additional.checksum).substring(0, 12) + "…";
                            }
                            font.pixelSize: units.gu(1.3)
                            color: "#AAAAAA"
                            width: detailsCol.width - units.gu(6)
                            elide: Text.ElideMiddle
                            visible: text.length > 0
                        }
                    }
                }

                // People
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        return !!(src && src.additional && src.additional.people && src.additional.people.length > 0);
                    }

                    Icon {
                        name: "stock_person"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: {
                            var src = photoViewerPage.detailSrc();
                            if (!src || !src.additional || !src.additional.people) return "";
                            return i18n.tr("People") + ": " + src.additional.people.join(", ");
                        }
                        font.pixelSize: units.gu(1.4)
                        color: "#888888"
                        wrapMode: Text.Wrap
                        width: detailsCol.width - units.gu(6)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // Original path on the server
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        return !!(src && src.additional && src.additional.original_path);
                    }

                    Icon {
                        name: "stock_folder"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: {
                            var src = photoViewerPage.detailSrc();
                            if (!src || !src.additional) return "";
                            return i18n.tr("Server path") + ": " + src.additional.original_path;
                        }
                        font.pixelSize: units.gu(1.3)
                        color: "#AAAAAA"
                        elide: Text.ElideMiddle
                        width: detailsCol.width - units.gu(6)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // Flags
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        if (!src || !src.additional) return false;
                        var a = src.additional;
                        return !!(a.is_favorite || a.is_archived || a.is_trashed || a.is_offline || a.is_read_only || a.is_edited);
                    }

                    Icon {
                        name: "info"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: {
                            var src = photoViewerPage.detailSrc();
                            if (!src || !src.additional) return "";
                            var a = src.additional;
                            var flags = [];
                            if (a.is_favorite) flags.push(i18n.tr("Favorite"));
                            if (a.is_archived) flags.push(i18n.tr("Archived"));
                            if (a.is_trashed) flags.push(i18n.tr("Trashed"));
                            if (a.is_offline) flags.push(i18n.tr("Offline"));
                            if (a.is_read_only) flags.push(i18n.tr("Read-only"));
                            if (a.is_edited) flags.push(i18n.tr("Edited"));
                            return flags.join(" · ");
                        }
                        font.pixelSize: units.gu(1.4)
                        color: "#888888"
                        wrapMode: Text.Wrap
                        width: detailsCol.width - units.gu(6)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // Video duration (if video)
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: !!(photoViewerPage.isVideo && photoViewerPage.detailSrc() && photoViewerPage.detailSrc().additional
                        && photoViewerPage.detailSrc().additional.video_meta && photoViewerPage.detailSrc().additional.video_meta.duration > 0)

                    Icon {
                        name: "media-playback-start"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Label {
                        text: {
                            var src = photoViewerPage.detailSrc();
                            if (!src || !src.additional || !src.additional.video_meta) return "";
                            return i18n.tr("Duration") + ": " + Api.formatDuration(src.additional.video_meta.duration || 0);
                        }
                        font.pixelSize: units.gu(1.7)
                        color: "#1C1C1E"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // GPS / Address
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        var add = src ? src.additional : null;
                        return !!(add && add.address && add.address.country);
                    }

                    Icon {
                        name: "location"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.dp(2)

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.address) return "";
                                var a = src.additional.address;
                                var parts = [];
                                if (a.country) parts.push(a.country);
                                if (a.state) parts.push(a.state);
                                if (a.county) parts.push(a.county);
                                return parts.join(", ");
                            }
                            font.pixelSize: units.gu(1.7)
                            font.weight: Font.DemiBold
                            color: "#1C1C1E"
                            wrapMode: Text.Wrap
                            width: detailsCol.width - units.gu(6)
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.address) return "";
                                var a = src.additional.address;
                                var parts = [];
                                if (a.city) parts.push(a.city);
                                if (a.route) parts.push(a.route);
                                return parts.join(", ");
                            }
                            font.pixelSize: units.gu(1.4)
                            color: "#888888"
                            wrapMode: Text.Wrap
                            width: detailsCol.width - units.gu(6)
                            visible: text.length > 0
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.gps) return "";
                                var g = src.additional.gps;
                                if (!g.latitude && !g.longitude) return "";
                                return "GPS " + (g.latitude ? g.latitude.toFixed(5) : "0") + ", " + (g.longitude ? g.longitude.toFixed(5) : "0");
                            }
                            font.pixelSize: units.gu(1.3)
                            color: "#AAAAAA"
                            visible: text.length > 0
                        }
                    }
                }

                // Camera / EXIF
                Row {
                    width: parent.width
                    spacing: units.gu(1.5)
                    visible: {
                        var src = photoViewerPage.detailSrc();
                        var add = src ? src.additional : null;
                        return !!(add && add.exif && add.exif.camera);
                    }

                    Icon {
                        name: "camera-app-symbolic"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: "#666666"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.dp(2)

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.exif) return "";
                                return src.additional.exif.camera || "";
                            }
                            font.pixelSize: units.gu(1.7)
                            font.weight: Font.DemiBold
                            color: "#1C1C1E"
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.exif) return "";
                                var e = src.additional.exif;
                                var parts = [];
                                if (e.aperture) parts.push(e.aperture.toLowerCase());
                                if (e.exposure_time) parts.push(e.exposure_time);
                                if (e.focal_length) parts.push(e.focal_length);
                                if (e.iso) parts.push("ISO" + e.iso);
                                return parts.join("  ");
                            }
                            font.pixelSize: units.gu(1.4)
                            color: "#888888"
                        }

                        Label {
                            text: {
                                var src = photoViewerPage.detailSrc();
                                if (!src || !src.additional || !src.additional.exif) return "";
                                var e = src.additional.exif;
                                var parts = [];
                                if (e.lens) parts.push(e.lens);
                                if (e.orientation) parts.push(i18n.tr("Orientation") + " " + e.orientation);
                                if (e.projection) parts.push(e.projection);
                                if (e.date_time) {
                                    var d = new Date(e.date_time);
                                    function p2(n) { return n < 10 ? "0" + n : "" + n; }
                                    parts.push(i18n.tr("Taken") + ": " + d.getDate() + "." + (d.getMonth() + 1) + "." + d.getFullYear() + " " + p2(d.getHours()) + ":" + p2(d.getMinutes()));
                                }
                                if (e.time_zone) parts.push("TZ " + e.time_zone);
                                if (e.rating) parts.push("★" + e.rating);
                                return parts.join("  ·  ");
                            }
                            font.pixelSize: units.gu(1.3)
                            color: "#AAAAAA"
                            visible: text.length > 0
                            wrapMode: Text.Wrap
                            width: detailsCol.width - units.gu(6)
                        }
                    }
                }

                // Tags section
                Label {
                    text: i18n.tr("Tags")
                    font.pixelSize: units.gu(1.6)
                    font.weight: Font.DemiBold
                    color: "#E57373"
                    visible: true
                }

                Label {
                    text: {
                        var src = photoViewerPage.detailData && currentPhoto
                            && photoViewerPage.detailData.id === currentPhoto.id
                            ? photoViewerPage.detailData : currentPhoto;
                        if (!src || !src.additional || !src.additional.tag || src.additional.tag.length === 0)
                            return i18n.tr("No tags");
                        var names = [];
                        for (var i = 0; i < src.additional.tag.length; i++) {
                            names.push(src.additional.tag[i].name || src.additional.tag[i]);
                        }
                        return names.join(", ");
                    }
                    font.pixelSize: units.gu(1.5)
                    color: "#888888"
                    width: parent.width
                    wrapMode: Text.Wrap
                }

                // Bottom spacer
                Item { width: 1; height: units.gu(2) }
            }
        }
    }

    // Properties for favorites and detail data
    property bool isFavorite: currentPhoto ? (mainView.favoriteIds.indexOf(currentPhoto.id) !== -1) : false
    property string itemExif: ""
    property string itemDate: ""
    property string itemSize: ""
    property string itemRes: ""
    property string itemLocation: ""
    property var detailData: null
    // Best available data source for the info drawer: the full asset record
    // fetched on demand, or the list item until that fetch returns.
    // A function instead of a property binding: it avoids the binding-loop
    // detector while every caller still tracks the dependencies it reads.
    function detailSrc() {
        if (detailData && currentPhoto && detailData.id === currentPhoto.id) return detailData;
        return currentPhoto;
    }

    function loadItemDetail(itemId) {
        if (!itemId || String(itemId).indexOf("local:") === 0) return;
        Api.getItemDetail(mainView.serverUrl, mainView.sid, mainView.synotoken, itemId, function(err, data) {
            if (err) {
                if (!mainView.handleApiError(err)) {
                    console.log("Failed to load item detail: " + err.message);
                }
            } else if (data) {
                photoViewerPage.detailData = data;
            }
        });
    }

    function performRemove() {
        if (!currentPhoto) return;
        mainView.showLoading(i18n.tr("Removing..."));
        Api.removeItemsFromAlbum(mainView.serverUrl, mainView.sid, mainView.synotoken, photoViewerPage.albumId, [currentPhoto.id],
            typeof backupEngine !== "undefined" ? backupEngine : null, function(err) {
            mainView.hideLoading();
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Remove Failed"), err.message);
                }
            } else {
                mainView.showToast(i18n.tr("Item removed from album"), false, true);
                mainView.albumUpdated(photoViewerPage.albumId);
                photoViewerPage.close();
            }
        });
    }

    // Deletes a local-only photo (never uploaded): remove the file and the
    // sync record via the central itemDeleted handler, then close the viewer
    function performLocalDelete() {
        if (!currentPhoto) return;
        var itemId = currentPhoto.id;
        mainView.showLoading(i18n.tr("Deleting..."));
        mainView.itemDeleted(itemId, true);
        mainView.hideLoading();
        mainView.showToast(i18n.tr("Deleted from device"), false, true);
        photoViewerPage.close();
    }

    function performDelete(alsoLocal, localPath) {
        if (!currentPhoto) return;
        var itemId = currentPhoto.id;
        mainView.showLoading(i18n.tr("Deleting..."));
        Api.deleteItems(mainView.serverUrl, mainView.sid, typeof backupEngine !== "undefined" ? backupEngine : null, [itemId], function(err, data) {
            mainView.hideLoading();
            if (err) {
                if (err.code === 400 && err.message && err.message.indexOf("Not found") !== -1) {
                    // The item is already gone from the server (stale entry):
                    // drop it from the lists and close the viewer
                    mainView.showToast(i18n.tr("Item is no longer on the server"), false, false);
                    mainView.itemDeleted(itemId);
                    photoViewerPage.close();
                } else if (!mainView.handleApiError(err)) {
                    mainView.showErrorDialog(i18n.tr("Delete Failed"), err.message);
                }
                return;
            }
            mainView.showToast(alsoLocal ? i18n.tr("Item deleted from server and device") : i18n.tr("Item deleted"), false, true);
            mainView.itemDeleted(itemId, alsoLocal);
            photoViewerPage.close();
        });
    }

    function prevPhoto() {
        if (mainView.viewerCurrentIndex > 0) {
            photoViewerPage.itemDate = "";
            photoViewerPage.itemSize = "";
            photoViewerPage.itemRes = "";
            photoViewerPage.itemLocation = "";
            mainView.viewerCurrentIndex--;
            photoViewerPage.detailData = null;
            resetZoom();
        }
    }

    function nextPhoto() {
        if (mainView.viewerCurrentIndex < photoViewerPage.photoList.length - 1) {
            mainView.viewerCurrentIndex++;
            photoViewerPage.detailData = null;
            resetZoom();
        }
    }

    function resetZoom() {
        pinchArea.scale = 1.0;
        photoViewerPage.panX = 0;
        photoViewerPage.panY = 0;
    }

    ShareDialog {
        id: shareDialog
    }
}

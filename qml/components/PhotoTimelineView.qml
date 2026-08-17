import QtQuick 2.9
import Ubuntu.Components 1.3
import Ubuntu.Components.Popups 1.3
import "../components"
import "../js/Theme.js" as Theme
import "../js/ImmichApi.js" as Api
import "../js/Storage.js" as Storage

Item {
    id: root
    
    property var photos: []
    property bool isSelectionMode: false
    property var selectedIds: []
    property bool showFilterPill: true
    property int filterIndex: filterPill.selectedIndex

    property var groupedSections: []

    property int columnCount: {
        if (filterPill.selectedIndex === 0) return Math.max(6, Math.floor(root.width / units.gu(5.5)));
        if (filterPill.selectedIndex === 1) return Math.max(4, Math.floor(root.width / units.gu(8.5)));
        if (filterPill.selectedIndex === 2) return Math.max(3, Math.floor(root.width / units.gu(12)));
        return 2;
    }
    property real itemSpacing: units.dp(2)

    property bool isReadOnly: false
    property string passphrase: ""
    property var albumId: null
    property real topContentPadding: 0
    property bool loadingMore: false
    property bool showBackupBadges: false

    // Lazy timeline mode: the view builds the full-length skeleton from
    // month bucket counts first, then fetches month items only when they
    // become visible. `photos` is maintained internally in this mode.
    property bool lazySource: false
    property var monthBuckets: []
    property var monthItems: ({})
    property var loadingMonths: ({})
    property var localByMonth: ({})
    property bool bucketsLoading: false
    property bool bucketsLoaded: false
    property int placeholderCap: 40

    // While the user drags the scrollbar, model rebuilds are deferred so the
    // content under the thumb does not change mid-drag
    property bool rebuildPending: false

    // Scroll position to restore after a model reassignment, applied via
    // positionViewAtIndex once the ListView has processed the new model
    property real pendingScrollY: 0
    property bool restoreInProgress: false

    // Bumped periodically while the region loader is visible so its
    // visibility binding re-evaluates as delegates get created
    property int regionCheckTick: 0

    signal refreshRequested()
    signal loadMoreRequested()
    signal bucketsReady()

    function toggleSelection(id) {
        var idx = selectedIds.indexOf(id);
        var newList = selectedIds.slice();
        if (idx === -1) {
            newList.push(id);
        } else {
            newList.splice(idx, 1);
        }
        selectedIds = newList;
        if (selectedIds.length === 0) {
            isSelectionMode = false;
        }
    }

    function clearSelection() {
        selectedIds = [];
        isSelectionMode = false;
    }

    // Server-only ids from the current selection (local files are excluded:
    // they cannot be added to albums, shared, or favorited on the server)
    function selectedServerIds() {
        var out = [];
        for (var i = 0; i < selectedIds.length; i++) {
            var id = selectedIds[i];
            if (typeof id === "string" && id.indexOf("local:") === 0) continue;
            out.push(id);
        }
        return out;
    }

    function updateGroupedSections() {
        var mode = filterPill.selectedIndex;
        var savedContentY = timelineListView.contentY;
        var hdrH = (timelineListView.headerItem && timelineListView.headerItem.height) ? timelineListView.headerItem.height : 0;

        // While dragging custom scrollbar, do not recalculate anchor
        if (customScrollbar.thumbDragging) {
            root.groupedSections = root.lazySource
                ? buildLazySections(mode)
                : buildChronologicalGroups(root.photos, mode);
            return;
        }

        // Find the section and offset that was at the top of the viewport before rebuild
        var currentTopY = savedContentY + hdrH;
        var anchorMonthKey = "";
        var anchorOffset = 0;
        var accH = 0;
        for (var i = 0; i < root.groupedSections.length; i++) {
            var sH = sectionHeightAt(i);
            if (currentTopY >= accH && currentTopY < accH + sH) {
                var sec = root.groupedSections[i];
                anchorMonthKey = sec.monthKey || (sec.monthKeys && sec.monthKeys[0]) || sec.title || "";
                anchorOffset = currentTopY - accH;
                break;
            }
            accH += sH;
        }

        // Rebuild model
        root.groupedSections = root.lazySource
            ? buildLazySections(mode)
            : buildChronologicalGroups(root.photos, mode);

        // Synchronously restore exact scroll position to the anchor section
        if (savedContentY > -hdrH + units.gu(1) && anchorMonthKey) {
            var newAccH = 0;
            var foundAnchor = false;
            for (var j = 0; j < root.groupedSections.length; j++) {
                var nSec = root.groupedSections[j];
                var nKey = nSec.monthKey || (nSec.monthKeys && nSec.monthKeys[0]) || nSec.title || "";
                if (nKey === anchorMonthKey) {
                    var newTargetY = newAccH + anchorOffset - hdrH;
                    timelineListView.contentY = newTargetY;
                    foundAnchor = true;
                    break;
                }
                newAccH += sectionHeightAt(j);
            }
            if (!foundAnchor) {
                timelineListView.contentY = savedContentY;
            }
        } else if (savedContentY <= -hdrH + units.gu(1)) {
            timelineListView.contentY = -hdrH;
        }
    }

    // Exact total height of the timeline (deterministic from the section
    // model), used by the scrollbar so it never flickers during rebuilds
    function estimatedContentHeight() {
        var h = (timelineListView.headerItem && timelineListView.headerItem.height) ? timelineListView.headerItem.height : 0;
        for (var i = 0; i < root.groupedSections.length; i++) {
            h += sectionHeightAt(i);
        }
        h += root.loadingMore ? units.gu(8) : units.gu(10); // footer
        return h;
    }

    // --- LAZY TIMELINE ---

    function monthKeyOfItem(item) {
        if (!item || !item.time) return "";
        var d = new Date(item.time * 1000);
        return d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2) + "-01";
    }

    function resetTimeline() {
        root.monthBuckets = [];
        root.monthItems = {};
        root.loadingMonths = {};
        root.photos = [];
        root.groupedSections = [];
        timelineListView.contentY = 0;
    }

    function requestRebuild() {
        if (timelineListView.moving || customScrollbar.thumbDragging || scrollbarMouseArea.pressed) {
            root.rebuildPending = true;
            settleTimer.restart();
            return;
        }
        updateGroupedSections();
    }

    function refreshTimeline(callback) {
        if (!root.lazySource || !mainView.sid) {
            if (callback) callback();
            return;
        }
        root.bucketsLoading = true;
        root.monthItems = {};
        root.loadingMonths = {};
        Api.getTimelineBuckets(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, list) {
            root.bucketsLoading = false;
            root.bucketsLoaded = true;
            root.bucketsReady();
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load timeline"), true, false);
                }
                if (callback) callback();
                return;
            }
            root.monthBuckets = list || [];
            updateGroupedSections();
            refreshFlatPhotos();
            ensureVisibleLoaded();
            if (callback) callback();
        });
    }

    function loadBuckets() {
        if (!root.lazySource || !mainView.sid || root.bucketsLoading) return;
        root.bucketsLoading = true;
        Api.getTimelineBuckets(mainView.serverUrl, mainView.sid, mainView.synotoken, function(err, list) {
            root.bucketsLoading = false;
            root.bucketsLoaded = true;
            root.bucketsReady();
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load timeline"), true, false);
                }
                return;
            }
            root.monthBuckets = list || [];
            requestRebuild();
            refreshFlatPhotos();
            ensureVisibleLoaded();
        });
    }

    function requestMonth(key) {
        if (root.loadingMonths[key] || root.monthItems.hasOwnProperty(key)) return;
        var state = { xhr: null, cancelled: false };
        root.loadingMonths[key] = state;
        Api.getTimelineBucket(mainView.serverUrl, mainView.sid, mainView.synotoken, key, function(err, items) {
            var wasCancelled = state.cancelled;
            delete root.loadingMonths[key];
            if (wasCancelled) return;
            if (err) {
                if (!mainView.handleApiError(err)) {
                    mainView.showToast(i18n.tr("Failed to load photos"), true, false);
                }
                return;
            }
            root.monthItems[key] = items || [];
            requestRebuild();
            refreshFlatPhotos();
            // Flash the scrollbar so the user can keep navigating while
            // content updates
            customScrollbar.opacity = 1.0;
            scrollbarHideTimer.restart();
            ensureVisibleLoaded();
        }, state);
    }

    function refreshLocalFiles() {
        if (!root.lazySource) return;
        var map = {};
        var syncedMap = Storage.getSyncedPathMap();
        var files = (typeof backupManager !== "undefined") ? backupManager.localFiles : [];
        for (var i = 0; i < files.length; i++) {
            var f = files[i];
            var key = monthKeyOfItem(f);
            if (!key) continue;
            f.isBackedUp = !!(syncedMap[f.localPath]);
            f.remoteThumbId = syncedMap[f.localPath] || "";
            if (!map[key]) map[key] = [];
            map[key].push(f);
        }
        root.localByMonth = map;
        requestRebuild();
        refreshFlatPhotos();
    }

    // Merges server items with the device's local files: backed-up files are
    // folded into their server item (so the grid shows the "on device" badge
    // on a single cell), not-yet-backed-up files are appended as own cells.
    function mergeLocalInto(serverItems, localItems) {
        var syncedMap = Storage.getSyncedPathMap();
        var byId = {};
        for (var i = 0; i < serverItems.length; i++) {
            // Drop stale local flags first (e.g. after "free up space"
            // deleted the files): they are re-applied below only for files
            // that actually exist on the device right now
            if (serverItems[i].isLocal) {
                serverItems[i].isLocal = false;
                serverItems[i].isBackedUp = false;
                serverItems[i].localPath = "";
                serverItems[i].remoteThumbId = "";
            }
            byId[serverItems[i].id] = serverItems[i];
        }
        var result = serverItems.slice();
        for (var j = 0; j < localItems.length; j++) {
            var f = localItems[j];
            var rid = syncedMap[f.localPath] || f.remoteThumbId || "";
            f.isBackedUp = !!rid;
            f.remoteThumbId = rid;
            if (rid && byId[rid]) {
                var m = byId[rid];
                m.isLocal = true;
                m.localPath = f.localPath;
                m.isBackedUp = true;
                m.remoteThumbId = rid;
            } else {
                result.push(f);
            }
        }
        result.sort(function(a, b) { return (b.time || 0) - (a.time || 0); });
        return result;
    }

    function refreshFlatPhotos() {
        if (!root.lazySource) return;
        var arr = [];
        var k;
        var serverById = {};
        for (k in root.monthItems) {
            if (root.monthItems.hasOwnProperty(k)) {
                arr = arr.concat(root.monthItems[k]);
                for (var si = 0; si < root.monthItems[k].length; si++) {
                    serverById[root.monthItems[k][si].id] = true;
                }
            }
        }
        var syncedMap = Storage.getSyncedPathMap();
        for (k in root.localByMonth) {
            if (!root.localByMonth.hasOwnProperty(k)) continue;
            var locs = root.localByMonth[k];
            for (var l = 0; l < locs.length; l++) {
                var rid = syncedMap[locs[l].localPath] || locs[l].remoteThumbId || "";
                if (rid && serverById[rid]) continue;
                arr.push(locs[l]);
            }
        }
        arr.sort(function(a, b) { return (b.time || 0) - (a.time || 0); });
        root.photos = arr;
    }

    function removeItem(id) {
        if (!root.lazySource) return;
        // Local items live in localByMonth; drop the file there right away so
        // the cell disappears without waiting for the next media rescan
        if (typeof id === "string" && id.indexOf("local:") === 0) {
            var localPath = id.substring(6);
            for (var k in root.localByMonth) {
                if (!root.localByMonth.hasOwnProperty(k)) continue;
                var oldLen = root.localByMonth[k].length;
                root.localByMonth[k] = root.localByMonth[k].filter(function(f) { return f.localPath !== localPath; });
                if (root.localByMonth[k].length === 0) delete root.localByMonth[k];
            }
        }
        var found = false;
        var monthK = "";
        for (var k in root.monthItems) {
            if (root.monthItems.hasOwnProperty(k)) {
                var oldLen = root.monthItems[k].length;
                root.monthItems[k] = root.monthItems[k].filter(function(p) { return p.id !== id; });
                if (root.monthItems[k].length < oldLen) {
                    found = true;
                    monthK = k;
                    break;
                }
            }
        }
        if (found && monthK) {
            for (var b = 0; b < root.monthBuckets.length; b++) {
                if (root.monthBuckets[b].timeBucket === monthK) {
                    root.monthBuckets[b].count = Math.max(0, root.monthBuckets[b].count - 1);
                    break;
                }
            }
        }
        requestRebuild();
        refreshFlatPhotos();
    }

    function sectionCellCount(s) {
        if (!s) return 0;
        return s.items.length + (s.placeholderCount || 0);
    }

    function sectionHeightAt(i) {
        var s = root.groupedSections[i];
        if (!s) return 0;
        var total = sectionCellCount(s);
        var rows = Math.ceil(total / root.columnCount);
        var cellW = (root.width - (root.columnCount - 1) * root.itemSpacing) / root.columnCount;
        var flowH = rows * cellW + (rows > 0 ? (rows - 1) * root.itemSpacing : 0);
        return units.gu(4.2) + flowH + units.gu(1) + units.dp(8);
    }

    function sectionIndexesInRange(yTop, yBottom) {
        var idxs = [];
        var h = 0;
        for (var i = 0; i < root.groupedSections.length; i++) {
            var secH = sectionHeightAt(i);
            if (yTop < h + secH && yBottom > h) idxs.push(i);
            h += secH;
            if (h > yBottom + 2 * units.gu(60)) break;
        }
        return idxs;
    }

    // Section title at a given Y position, estimated from cumulative section
    // heights (used when the delegate at that position is not instantiated)
    function estimatedSectionTitleAt(y) {
        if (root.groupedSections.length === 0) return "";
        var h = (timelineListView.headerItem && timelineListView.headerItem.height) ? timelineListView.headerItem.height : 0;
        for (var i = 0; i < root.groupedSections.length; i++) {
            var secH = sectionHeightAt(i);
            if (y < h + secH) return root.groupedSections[i].title;
            h += secH;
        }
        return root.groupedSections[root.groupedSections.length - 1].title;
    }

    function ensureVisibleLoaded() {
        if (!root.lazySource || root.monthBuckets.length === 0) return;

        // Load visible sections plus buffer above and below
        var vp = Math.max(timelineListView.height, units.gu(50));
        var idxs = sectionIndexesInRange(
            timelineListView.contentY - 1.5 * vp,
            timelineListView.contentY + 2.5 * vp);

        var desired = {};
        for (var i = 0; i < idxs.length; i++) {
            var s = root.groupedSections[idxs[i]];
            if (!s) continue;
            var keys = s.monthKeys || (s.monthKey ? [s.monthKey] : []);
            for (var j = 0; j < keys.length; j++) {
                if (keys[j]) desired[keys[j]] = true;
            }
        }

        // Request missing months in range (up to 4 concurrent requests)
        var inflight = 0;
        for (var k in root.loadingMonths) {
            if (root.loadingMonths.hasOwnProperty(k)) inflight++;
        }
        for (var key in desired) {
            if (!desired.hasOwnProperty(key)) continue;
            if (root.monthItems.hasOwnProperty(key) || root.loadingMonths[key]) continue;
            if (inflight >= 4) break;
            inflight++;
            requestMonth(key);
        }
    }

    function makeMonthSection(b, mode, monthNames) {
        var key = b.timeBucket;
        var loaded = root.monthItems.hasOwnProperty(key);
        var locals = root.localByMonth[key] || [];
        var syncedMap = Storage.getSyncedPathMap();
        var items;
        var ph = 0;
        if (loaded) {
            items = mergeLocalInto(root.monthItems[key], locals);
            ph = 0;
        } else {
            items = locals.slice();
            var backedUpN = 0;
            for (var li = 0; li < items.length; li++) {
                if (syncedMap[items[li].localPath]) backedUpN++;
            }
            items.sort(function(a, b2) { return (b2.time || 0) - (a.time || 0); });
            ph = Math.max(0, b.count - backedUpN);
        }
        var dt = new Date(key + "T00:00:00");
        return {
            title: monthNames[dt.getMonth()] + " " + dt.getFullYear(),
            subtitle: "",
            items: items,
            placeholderCount: ph,
            loading: !!root.loadingMonths[key],
            monthKey: key,
            monthKeys: [key]
        };
    }

    function buildLazySections(mode) {
        var sections = [];
        var buckets = root.monthBuckets;
        if (!buckets || buckets.length === 0) return sections;

        var currentYear = new Date().getFullYear();
        var monthNames = [
            i18n.tr("January"), i18n.tr("February"), i18n.tr("March"),
            i18n.tr("April"), i18n.tr("May"), i18n.tr("June"),
            i18n.tr("July"), i18n.tr("August"), i18n.tr("September"),
            i18n.tr("October"), i18n.tr("November"), i18n.tr("December")
        ];
        var days = [i18n.tr("Sunday"), i18n.tr("Monday"), i18n.tr("Tuesday"), i18n.tr("Wednesday"), i18n.tr("Thursday"), i18n.tr("Friday"), i18n.tr("Saturday")];

        if (mode === 1) {
            for (var m = 0; m < buckets.length; m++) {
                sections.push(makeMonthSection(buckets[m], mode, monthNames));
            }
            return sections;
        }

        if (mode === 0) {
            // Group months by year
            var yearMap = {};
            var yearOrder = [];
            for (var y = 0; y < buckets.length; y++) {
                var yr = buckets[y].timeBucket.slice(0, 4);
                if (!yearMap[yr]) {
                    yearMap[yr] = { year: yr, count: 0, months: [], monthKeys: [] };
                    yearOrder.push(yr);
                }
                yearMap[yr].count += buckets[y].count;
                yearMap[yr].months.push(buckets[y]);
                yearMap[yr].monthKeys.push(buckets[y].timeBucket);
            }
            for (var o = 0; o < yearOrder.length; o++) {
                var yg = yearMap[yearOrder[o]];
                var items = [];
                var loading = false;
                var ph = 0;
                var syncedMap = Storage.getSyncedPathMap();
                for (var mi = 0; mi < yg.monthKeys.length; mi++) {
                    var mk = yg.monthKeys[mi];
                    if (root.monthItems.hasOwnProperty(mk)) {
                        items = items.concat(mergeLocalInto(root.monthItems[mk], root.localByMonth[mk] || []));
                    } else {
                        var locs = root.localByMonth[mk] || [];
                        var backedUpLocalsUnloaded = 0;
                        for (var li2 = 0; li2 < locs.length; li2++) {
                            var f = locs[li2];
                            f.isBackedUp = !!(syncedMap[f.localPath]);
                            f.remoteThumbId = syncedMap[f.localPath] || "";
                            if (f.isBackedUp) backedUpLocalsUnloaded++;
                            items.push(f);
                        }
                        var bCount = 0;
                        for (var ygi = 0; ygi < yg.months.length; ygi++) {
                            if (yg.months[ygi].timeBucket === mk) {
                                bCount = yg.months[ygi].count;
                                break;
                            }
                        }
                        ph += Math.max(0, bCount - backedUpLocalsUnloaded);
                    }
                    if (root.loadingMonths[mk]) loading = true;
                }
                items.sort(function(a, b2) { return (b2.time || 0) - (a.time || 0); });
                sections.push({
                    title: yg.year,
                    subtitle: "",
                    items: items,
                    placeholderCount: ph,
                    loading: loading,
                    monthKey: "",
                    monthKeys: yg.monthKeys
                });
            }
            return sections;
        }

        // mode 2: days for loaded months, month sections for unloaded ones
        for (var d = 0; d < buckets.length; d++) {
            var bk = buckets[d];
            var bkey = bk.timeBucket;
            if (!root.monthItems.hasOwnProperty(bkey)) {
                sections.push(makeMonthSection(bk, 2, monthNames));
                continue;
            }
            var all = mergeLocalInto(root.monthItems[bkey], root.localByMonth[bkey] || []);
            all.sort(function(a, b2) { return (b2.time || 0) - (a.time || 0); });
            var dayMap = {};
            var dayOrder = [];
            for (var di = 0; di < all.length; di++) {
                var it = all[di];
                var dd = new Date(it.time * 1000);
                var dk = dd.getFullYear() + "-" + ("0" + (dd.getMonth() + 1)).slice(-2) + "-" + ("0" + dd.getDate()).slice(-2);
                if (!dayMap[dk]) {
                    dayMap[dk] = { key: dk, date: dd, items: [] };
                    dayOrder.push(dk);
                }
                dayMap[dk].items.push(it);
            }
            for (var do2 = 0; do2 < dayOrder.length; do2++) {
                var dg = dayMap[dayOrder[do2]];
                var title = dg.date.getDate() + " " + monthNames[dg.date.getMonth()];
                if (dg.date.getFullYear() !== currentYear) title += " " + dg.date.getFullYear();
                sections.push({
                    title: title,
                    subtitle: days[dg.date.getDay()],
                    items: dg.items,
                    placeholderCount: 0,
                    loading: false,
                    monthKey: "",
                    monthKeys: []
                });
            }
        }
        return sections;
    }

    function buildChronologicalGroups(items, mode) {
        if (!items || items.length === 0) return [];

        var currentYear = new Date().getFullYear();
        var monthNames = [
            i18n.tr("January"), i18n.tr("February"), i18n.tr("March"),
            i18n.tr("April"), i18n.tr("May"), i18n.tr("June"),
            i18n.tr("July"), i18n.tr("August"), i18n.tr("September"),
            i18n.tr("October"), i18n.tr("November"), i18n.tr("December")
        ];

        var groupMap = {};
        var groupOrder = [];

        for (var i = 0; i < items.length; i++) {
            var item = items[i];
            var date = new Date(item.time * 1000);
            
            var key = "";
            var title = "";
            var subtitle = "";

            if (mode === 0) {
                key = date.getFullYear().toString();
                title = key;
            } else if (mode === 1) {
                key = date.getFullYear() + "-" + date.getMonth();
                title = monthNames[date.getMonth()];
                if (date.getFullYear() !== currentYear) {
                    title += " " + date.getFullYear();
                }
            } else {
                key = date.getFullYear() + "-" + date.getMonth() + "-" + date.getDate();
                title = date.getDate() + " " + monthNames[date.getMonth()];
                if (date.getFullYear() !== currentYear) {
                    title += " " + date.getFullYear();
                }
                var days = [i18n.tr("Sunday"), i18n.tr("Monday"), i18n.tr("Tuesday"), i18n.tr("Wednesday"), i18n.tr("Thursday"), i18n.tr("Friday"), i18n.tr("Saturday")];
                subtitle = days[date.getDay()];
            }

            if (!groupMap[key]) {
                groupMap[key] = { title: title, subtitle: subtitle, items: [] };
                groupOrder.push(key);
            }
            groupMap[key].items.push(item);
        }

        var result = [];
        for (var j = 0; j < groupOrder.length; j++) {
            result.push(groupMap[groupOrder[j]]);
        }
        return result;
    }

    onPhotosChanged: {
        if (root.lazySource) return; // photos are maintained internally in lazy mode
        if (customScrollbar.thumbDragging) {
            root.rebuildPending = true;
            return;
        }
        updateGroupedSections();
    }
    Component.onCompleted: {
        updateGroupedSections();
        if (root.lazySource) lazyCheckTimer.start();
    }

    // Periodically loads month items for sections that entered the viewport
    Timer {
        id: lazyCheckTimer
        interval: 250
        repeat: true
        running: false
        onTriggered: ensureVisibleLoaded()
    }

    // Coalesces rebuilds while the list is moving/dragging
    Timer {
        id: settleTimer
        interval: 350
        onTriggered: {
            if (root.rebuildPending
                    && !customScrollbar.thumbDragging
                    && !timelineListView.moving) {
                root.rebuildPending = false;
                updateGroupedSections();
            }
        }
    }

    Item {
        anchors.fill: parent

        // 1. Timeline List View
        ListView {
            id: timelineListView
            anchors.fill: parent
            visible: root.groupedSections.length > 0
            model: root.groupedSections
            clip: true
            cacheBuffer: Math.max(height * 2, units.gu(400))
            boundsBehavior: Flickable.StopAtBounds

            header: Item {
                width: timelineListView.width
                height: (root.isSelectionMode ? units.gu(2) : units.gu(1)) + root.topContentPadding
            }

            onAtYEndChanged: {
                if (timelineListView.atYEnd) root.loadMoreRequested();
            }

            onMovingChanged: {
                if (!timelineListView.moving && root.rebuildPending) {
                    root.rebuildPending = false;
                    updateGroupedSections();
                }
                if (!timelineListView.moving) ensureVisibleLoaded();
            }

            delegate: Item {
                width: timelineListView.width
                height: col.height

                Column {
                    id: col
                    width: parent.width
                    spacing: units.dp(4)

                    Item {
                        width: parent.width
                        height: units.gu(4.2)

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: units.gu(1.5)
                            anchors.right: parent.right
                            anchors.rightMargin: units.gu(1.5)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(1)

                            Label {
                                text: modelData.title
                                font.pixelSize: units.gu(1.8)
                                font.weight: Font.DemiBold
                                color: Theme.textDark
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Label {
                                text: modelData.subtitle || ""
                                font.pixelSize: units.gu(1.5)
                                color: Theme.textMuted
                                visible: text.length > 0
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            ActivityIndicator {
                                anchors.verticalCenter: parent.verticalCenter
                                running: !!modelData.loading
                                visible: running
                                width: units.gu(2.2)
                                height: units.gu(2.2)
                            }
                        }
                    }

                    Flow {
                        width: parent.width
                        height: {
                            var ph = modelData.placeholderCount || 0;
                            var total = modelData.items.length + ph;
                            var rows = Math.ceil(total / root.columnCount);
                            var cellW = (width - (root.columnCount - 1) * root.itemSpacing) / root.columnCount;
                            return rows * cellW + (rows > 0 ? (rows - 1) * root.itemSpacing : 0);
                        }
                        spacing: root.itemSpacing

                        Repeater {
                            model: modelData.items

                            Item {
                                width: (root.width - (root.columnCount - 1) * root.itemSpacing) / root.columnCount
                                height: width

                                PhotoGridItem {
                                    anchors.fill: parent
                                    photoData: modelData
                                    selectionMode: root.isSelectionMode
                                    isSelected: root.selectedIds.indexOf(modelData.id) !== -1
                                    showBackupBadge: root.showBackupBadges
                                    thumbnailUrl: {
                                        // QML Image cannot decode local videos; use the server
                                        // thumbnail when the file is already backed up
                                        if (modelData.isLocal) {
                                            if (modelData.type === "video") {
                                                if (modelData.remoteThumbId) {
                                                    return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken,
                                                                              modelData.remoteThumbId, "", "sm");
                                                }
                                                return "";
                                            }
                                            // Local photos: load through the provider so EXIF
                                            // orientation is applied correctly
                                            return "image://immich/local/" + encodeURIComponent(modelData.localPath) + "/sm";
                                        }
                                        var cacheKey = (modelData.additional && modelData.additional.thumbnail) ? modelData.additional.thumbnail.cache_key : "";
                                        var sizeCode = (filterPill.selectedIndex === 0) ? "sm" : "m";
                                        return Api.getThumbnailUrl(mainView.serverUrl, mainView.sid, mainView.synotoken, modelData.id, cacheKey, sizeCode, "unit", root.passphrase);
                                    }
                                    onClicked: {
                                        if (root.isSelectionMode) {
                                            root.toggleSelection(item.id);
                                        } else {
                                            // Pass the event up. But we need to open viewer.
                                            // The simplest way is to directly call mainView.openViewer
                                            // We need the index of this photo in root.photos
                                            var idx = -1;
                                            for(var i=0; i<root.photos.length; i++) {
                                                if (root.photos[i].id === item.id) {
                                                    idx = i;
                                                    break;
                                                }
                                            }
                                            if (idx !== -1) {
                                                mainView.openViewer(root.photos, idx, root.isReadOnly, root.passphrase, root.albumId);
                                            }
                                        }
                                    }
                                    onPressAndHold: {
                                        if (!root.isSelectionMode) {
                                            root.isSelectionMode = true;
                                            root.toggleSelection(item.id);
                                        }
                                    }
                                }
                            }
                        }

                        // Placeholder cells for sections whose items are not loaded yet
                        Repeater {
                            model: Math.min(modelData.placeholderCount || 0, root.placeholderCap)

                            Rectangle {
                                width: (root.width - (root.columnCount - 1) * root.itemSpacing) / root.columnCount
                                height: width
                                radius: units.dp(3)
                                color: "#E9EBEF"
                                border.color: "#DFE2E7"
                                border.width: units.dp(1)
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: units.gu(1)
                    }
                }
            }

            footer: Item {
                width: timelineListView.width
                height: root.loadingMore ? units.gu(8) : units.gu(10)

                ActivityIndicator {
                    anchors.centerIn: parent
                    running: root.loadingMore
                    visible: root.loadingMore
                }
            }
        }

        // Loading overlay shown while the visible region has no instantiated
        // delegates yet (fast scroll / model rebuild in progress)
        Item {
            id: regionLoadingOverlay
            anchors.fill: parent
            z: 5
            visible: root.restoreInProgress
                || (root.regionCheckTick >= 0
                && timelineListView.contentHeight > timelineListView.height
                && root.groupedSections.length > 0
                && timelineListView.indexAt(10, timelineListView.contentY + timelineListView.height / 2) === -1)

            Rectangle {
                anchors.fill: parent
                color: Theme.background
            }

            Column {
                anchors.centerIn: parent
                spacing: units.gu(1.5)

                ActivityIndicator {
                    running: regionLoadingOverlay.visible
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(4)
                    height: units.gu(4)
                }

                Label {
                    text: i18n.tr("Loading...")
                    font.pixelSize: units.gu(1.6)
                    color: Theme.textMuted
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        // Re-checks the overlay visibility while delegates are being created
        // (indexAt is not a binding dependency by itself)
        Timer {
            id: regionCheckTimer
            interval: 150
            repeat: true
            running: regionLoadingOverlay.visible
            onTriggered: root.regionCheckTick++
        }

        // Custom Scrollbar
        Item {
            id: customScrollbar
            anchors.right: parent.right
            anchors.top: timelineListView.top
            anchors.bottom: timelineListView.bottom
            width: units.gu(4)
            visible: root.groupedSections.length > 0
                && estimatedContentHeight() > timelineListView.height
            opacity: 0.0

            property bool thumbDragging: false
            property real manualThumbY: 0
            property real pressMouseY: 0
            property real pressThumbY: 0

            Behavior on opacity { NumberAnimation { duration: 250 } }

            Timer {
                id: scrollbarHideTimer
                interval: 3000
                onTriggered: {
                    if (!customScrollbar.thumbDragging) customScrollbar.opacity = 0.0;
                }
            }

            Connections {
                target: timelineListView
                onContentYChanged: {
                    if (timelineListView.moving && !customScrollbar.thumbDragging) {
                        customScrollbar.opacity = 1.0;
                        scrollbarHideTimer.restart();
                    }
                }
            }

            Item {
                id: scrollTrack
                anchors.right: parent.right
                anchors.rightMargin: units.dp(4)
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: units.dp(6)
            }

            Rectangle {
                id: scrollThumb
                anchors.horizontalCenter: scrollTrack.horizontalCenter
                width: units.dp(6)
                radius: width / 2
                color: "#99000000"
                height: Math.max(units.gu(4), (timelineListView.height / Math.max(estimatedContentHeight(), 1)) * scrollTrack.height)
                y: {
                    if (customScrollbar.thumbDragging) return customScrollbar.manualThumbY;
                    var totalH = estimatedContentHeight();
                    if (totalH <= timelineListView.height) return 0;
                    // While a rebuild is being restored, contentY is transiently 0;
                    // keep the thumb bound to the saved position instead
                    var effY = root.restoreInProgress ? root.pendingScrollY : timelineListView.contentY;
                    var ratio = effY / (totalH - timelineListView.height);
                    return Math.max(0, Math.min(scrollTrack.height - height, ratio * (scrollTrack.height - height)));
                }

                Rectangle {
                    id: dateIndicator
                    anchors.right: parent.left
                    anchors.rightMargin: units.gu(1)
                    anchors.verticalCenter: parent.verticalCenter
                    width: dateLabel.width + units.gu(3)
                    height: units.gu(4)
                    radius: height / 2
                    color: Theme.primary
                    visible: scrollbarMouseArea.pressed || customScrollbar.opacity > 0.0
                    
                    Label {
                        id: dateLabel
                        anchors.centerIn: parent
                        color: "#ffffff"
                        font.pixelSize: units.gu(1.6)
                        font.weight: Font.DemiBold
                        text: {
                            var baseY = root.restoreInProgress ? root.pendingScrollY : timelineListView.contentY;
                            var y = baseY + timelineListView.height / 2;
                            if (root.restoreInProgress) return estimatedSectionTitleAt(y);
                            var idx = timelineListView.indexAt(10, y);
                            if (idx >= 0 && idx < root.groupedSections.length) {
                                return root.groupedSections[idx].title;
                            }
                            if (root.groupedSections.length === 0) return "";
                            // The delegate at the center is not instantiated yet:
                            // estimate the section from cumulative heights so the
                            // label never disappears
                            return estimatedSectionTitleAt(y);
                        }
                    }
                }
            }

            MouseArea {
                id: scrollbarMouseArea
                anchors.fill: parent

                onPressed: {
                    customScrollbar.opacity = 1.0;
                    scrollbarHideTimer.stop();
                    customScrollbar.pressMouseY = mouse.y;
                    customScrollbar.pressThumbY = scrollThumb.y;
                    // Grab the track: jump the thumb center to the press point
                    if (mouse.y < scrollThumb.y || mouse.y > scrollThumb.y + scrollThumb.height) {
                        var trackH = scrollTrack.height - scrollThumb.height;
                        customScrollbar.pressThumbY = Math.max(0, Math.min(trackH, mouse.y - scrollThumb.height / 2));
                    }
                    customScrollbar.manualThumbY = customScrollbar.pressThumbY;
                    customScrollbar.thumbDragging = true;
                    // Scroll immediately to the grabbed position
                    var totalH = estimatedContentHeight();
                    if (totalH > timelineListView.height) {
                        var trackH2 = scrollTrack.height - scrollThumb.height;
                        if (trackH2 > 0) {
                            timelineListView.contentY = (customScrollbar.manualThumbY / trackH2)
                                * (totalH - timelineListView.height);
                        }
                    }
                }

                onReleased: {
                    customScrollbar.thumbDragging = false;
                    scrollbarHideTimer.restart();
                    if (root.rebuildPending) {
                        root.rebuildPending = false;
                        root.updateGroupedSections();
                    }
                }

                onPositionChanged: {
                    if (!customScrollbar.thumbDragging) return;
                    var trackH = scrollTrack.height - scrollThumb.height;
                    var ny = customScrollbar.pressThumbY + (mouse.y - customScrollbar.pressMouseY);
                    ny = Math.max(0, Math.min(trackH, ny));
                    customScrollbar.manualThumbY = ny;
                    if (trackH > 0) {
                        var totalH = estimatedContentHeight();
                        if (totalH > timelineListView.height) {
                            timelineListView.contentY = (ny / trackH) * (totalH - timelineListView.height);
                        }
                    }
                }
            }
        }

        // Initial loading state (lazy timeline skeleton)
        Column {
            anchors.centerIn: parent
            visible: root.lazySource && !root.bucketsLoaded
            spacing: units.gu(1.5)

            ActivityIndicator {
                running: parent.visible
                anchors.horizontalCenter: parent.horizontalCenter
                width: units.gu(4)
                height: units.gu(4)
            }

            Label {
                text: i18n.tr("Loading photos...")
                font.pixelSize: units.gu(1.6)
                color: Theme.textMuted
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }

        // Empty state for Photos
        Column {
            anchors.centerIn: parent
            visible: root.photos.length === 0 && !mainView.loading
                && (!root.lazySource || root.bucketsLoaded)
            spacing: units.gu(1.5)

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "image-x-generic"
                width: units.gu(6)
                height: units.gu(6)
                color: Theme.textMuted
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: i18n.tr("No photos found")
                font.pixelSize: units.gu(1.8)
                color: Theme.textMuted
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: units.gu(14)
                height: units.gu(4.5)
                radius: units.gu(2.25)
                color: Theme.primary

                Label {
                    anchors.centerIn: parent
                    text: i18n.tr("Refresh")
                    color: "#ffffff"
                    font.pixelSize: units.gu(1.8)
                    font.weight: Font.DemiBold
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.refreshRequested()
                }
            }
        }

        TimelineFilterPill {
            id: filterPill
            anchors.bottom: parent.bottom
            anchors.bottomMargin: units.gu(2)
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.showFilterPill && !root.isSelectionMode && root.photos.length > 0
            onFilterChanged: {
                root.updateGroupedSections();
            }
        }
    }

    // Top Selection Header
    Rectangle {
        id: selectionTopBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: units.gu(7)
        color: Theme.background
        visible: root.isSelectionMode
        z: 100

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: units.dp(1)
            color: Theme.divider
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: units.gu(2)
            anchors.rightMargin: units.gu(2)
            spacing: units.gu(2)

            Icon {
                name: "close"
                width: units.gu(3)
                height: units.gu(3)
                color: Theme.textDark
                anchors.verticalCenter: parent.verticalCenter

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -units.gu(1)
                    onClicked: root.clearSelection()
                }
            }

            Label {
                text: i18n.tr("%1 Selected").arg(root.selectedIds.length)
                font.pixelSize: units.gu(2.2)
                font.weight: Font.DemiBold
                color: Theme.textDark
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // Bottom Selection Actions
    Rectangle {
        id: selectionBottomBar
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: units.gu(8)
        color: Theme.background
        visible: root.isSelectionMode
        z: 100
        
        Rectangle {
            anchors.top: parent.top
            width: parent.width
            height: units.dp(1)
            color: Theme.divider
        }

        Row {
            anchors.fill: parent
            spacing: 0

            // 1. Add to Album
            Item {
                width: parent.width / 3
                height: parent.height
                visible: !root.isReadOnly

                Column {
                    id: addCol
                    anchors.centerIn: parent
                    spacing: units.dp(4)

                    Icon {
                        name: "image-x-generic"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: root.selectedIds.length > 0 ? Theme.textDark : Theme.textSubtle
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Label {
                        text: i18n.tr("Add to Album")
                        font.pixelSize: units.gu(1.2)
                        color: root.selectedIds.length > 0 ? Theme.textDark : Theme.textSubtle
                        anchors.horizontalCenter: parent.horizontalCenter
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -units.gu(1)
                    onClicked: {
                        if (root.selectedServerIds().length === 0) {
                            mainView.showToast(i18n.tr("Only photos on the server can be added to albums"), false, false);
                            return;
                        }
                        addToAlbumSheet.openSheet();
                    }
                }
            }

            // 2. Delete
            Item {
                width: parent.width / 3
                height: parent.height
                visible: !root.isReadOnly

                Column {
                    id: deleteCol
                    anchors.centerIn: parent
                    spacing: units.dp(4)

                    Icon {
                        name: "delete"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: root.selectedIds.length > 0 ? Theme.primaryDark : Theme.textSubtle
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Label {
                        text: (typeof root.albumId === 'string' ? root.albumId.length > 0 : root.albumId > 0) ? i18n.tr("Remove") : i18n.tr("Delete")
                        font.pixelSize: units.gu(1.2)
                        color: root.selectedIds.length > 0 ? Theme.primaryDark : Theme.textSubtle
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -units.gu(1)
                    onClicked: {
                        if (root.selectedIds.length === 0) return;
                        var isRemove = (typeof root.albumId === 'string' ? root.albumId.length > 0 : root.albumId > 0);

                        // Categorize the selection: server assets vs local files.
                        // Backed-up local files (shown as "local:" cells while
                        // their month is not loaded) are resolved to their remote
                        // asset so "delete everywhere" removes both copies.
                        var syncedMap = Storage.getSyncedPathMap();
                        var serverIds = [];
                        var localOnlyPaths = [];
                        var localByServerId = {};
                        function addServerId(rid) {
                            if (serverIds.indexOf(rid) === -1) serverIds.push(rid);
                        }
                        for (var s = 0; s < root.selectedIds.length; s++) {
                            var sel = String(root.selectedIds[s]);
                            if (sel.indexOf("local:") === 0) {
                                var lp = sel.substring(6);
                                var rid = syncedMap[lp] || "";
                                if (rid) {
                                    addServerId(rid);
                                    localByServerId[rid] = lp;
                                } else if (localOnlyPaths.indexOf(lp) === -1) {
                                    localOnlyPaths.push(lp);
                                }
                            } else {
                                addServerId(sel);
                                var lp2 = Storage.getLocalPathByRemoteId(sel);
                                if (lp2) localByServerId[sel] = lp2;
                            }
                        }
                        var hasServer = serverIds.length > 0;
                        var hasLocalCopies = false;
                        for (var ridKey in localByServerId) {
                            if (localByServerId.hasOwnProperty(ridKey)) {
                                hasLocalCopies = true;
                                break;
                            }
                        }

                        // Deletes everything: server assets via API, local-only
                        // files via the itemDeleted handler (which removes the
                        // file, the sync record and refreshes the backup list).
                        var doDelete = function(alsoLocal) {
                            mainView.showLoading(i18n.tr("Deleting..."));
                            var emitLocalOnly = function() {
                                for (var l = 0; l < localOnlyPaths.length; l++) {
                                    mainView.itemDeleted("local:" + localOnlyPaths[l], true);
                                }
                            };
                            var finishOk = function() {
                                root.clearSelection();
                                mainView.showToast(
                                    !hasServer
                                        ? i18n.tr("Items deleted from device")
                                        : (alsoLocal ? i18n.tr("Items deleted everywhere") : i18n.tr("Items deleted")),
                                    false, true);
                                var emitList = serverIds.slice();
                                for (var e = 0; e < emitList.length; e++) {
                                    mainView.itemDeleted(emitList[e], alsoLocal);
                                }
                                emitLocalOnly();
                            };
                            if (!hasServer) {
                                mainView.hideLoading();
                                finishOk();
                                return;
                            }
                            Api.deleteItems(mainView.serverUrl, mainView.sid,
                                typeof backupEngine !== "undefined" ? backupEngine : null,
                                serverIds, function(err) {
                                    mainView.hideLoading();
                                    if (err) {
                                        if (err.partial && err.deletedIds) {
                                            for (var p = 0; p < err.deletedIds.length; p++) {
                                                mainView.itemDeleted(err.deletedIds[p], alsoLocal);
                                            }
                                            emitLocalOnly();
                                            root.clearSelection();
                                            mainView.showToast(
                                                i18n.tr("Deleted %1 of %2 items")
                                                    .arg(err.deletedIds.length + localOnlyPaths.length)
                                                    .arg(root.selectedIds.length),
                                                false, false);
                                        } else {
                                            mainView.showToast(i18n.tr("Delete failed"), true, false);
                                        }
                                    } else {
                                        finishOk();
                                    }
                                });
                        };

                        if (isRemove) {
                            mainView.showErrorDialog(
                                i18n.tr("Remove Items"),
                                i18n.tr("Are you sure you want to remove %1 items from this album?").arg(root.selectedIds.length),
                                i18n.tr("Remove"),
                                i18n.tr("Cancel"),
                                function() {
                                    mainView.showLoading(i18n.tr("Removing..."));
                                    Api.removeItemsFromAlbum(mainView.serverUrl, mainView.sid, mainView.synotoken,
                                        root.albumId, serverIds,
                                        typeof backupEngine !== "undefined" ? backupEngine : null,
                                        function(err) {
                                            mainView.hideLoading();
                                            if (err) {
                                                mainView.showToast(i18n.tr("Failed to remove items"), true, false);
                                            } else {
                                                mainView.showToast(i18n.tr("Items removed from album"), false, true);
                                                root.clearSelection();
                                                mainView.albumUpdated(root.albumId);
                                            }
                                        });
                                }
                            );
                            return;
                        }

                        mainView.showErrorDialog(
                            i18n.tr("Delete Items"),
                            hasServer
                                ? i18n.tr("Are you sure you want to delete %1 items?").arg(root.selectedIds.length)
                                : i18n.tr("Are you sure you want to delete %1 items from this device?").arg(root.selectedIds.length),
                            i18n.tr("Delete"),
                            i18n.tr("Cancel"),
                            function() {
                                if (hasLocalCopies && hasServer) {
                                    mainView.showErrorDialog(
                                        i18n.tr("Local Copies"),
                                        i18n.tr("Some of these items have local copies on this device. Delete them too?"),
                                        i18n.tr("Delete everywhere"),
                                        i18n.tr("Server only"),
                                        function() { doDelete(true); },
                                        function() { doDelete(false); }
                                    );
                                } else {
                                    doDelete(hasServer ? false : true);
                                }
                            }
                        );
                    }
                }
            }

            // 3. More
            Item {
                id: moreButton
                width: parent.width / 3
                height: parent.height

                Column {
                    id: moreCol
                    anchors.centerIn: parent
                    spacing: units.dp(4)

                    Icon {
                        name: "navigation-menu"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: Theme.textDark
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    Label {
                        text: i18n.tr("More")
                        font.pixelSize: units.gu(1.2)
                        color: Theme.textDark
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -units.gu(1)
                    onClicked: {
                        if (root.selectedServerIds().length === 0) {
                            mainView.showToast(i18n.tr("Only photos on the server can use these actions"), false, false);
                            return;
                        }
                        moreSheet.open();
                    }
                }
            }
        }
    }

    // More Options Sheet
    BottomSheet {
        id: moreSheet
        contentHeight: units.gu(24)

        Column {
            width: parent.width
            spacing: 0

            Rectangle {
                width: parent.width
                height: units.gu(6)
                color: "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(2)
                    spacing: units.gu(2)

                    Icon {
                        name: "share"
                        width: units.gu(3); height: units.gu(3)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        text: i18n.tr("Share")
                        font.pixelSize: units.gu(1.8)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        moreSheet.close();
                        var ids = root.selectedServerIds();
                        if (ids.length === 0) return;
                        shareDialog.openSheet(ids);
                        root.clearSelection();
                    }
                }
            }

            Rectangle { width: parent.width; height: units.dp(1); color: Theme.divider }

            Rectangle {
                width: parent.width
                height: units.gu(6)
                color: "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(2)
                    spacing: units.gu(2)

                    Icon {
                        name: "import"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        text: i18n.tr("Download")
                        font.pixelSize: units.gu(1.8)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        moreSheet.close();
                        var ids = root.selectedServerIds();
                        if (ids.length === 0) return;
                        mainView.showLoading(i18n.tr("Creating download link..."));
                        Api.createShareLink(mainView.serverUrl, mainView.sid, mainView.synotoken, ids, function(err, data) {
                            mainView.hideLoading();
                            if (err || !data || !data.share_url) {
                                mainView.showToast(i18n.tr("Failed to prepare download"), true, false);
                            } else {
                                Qt.openUrlExternally(data.share_url);
                                mainView.showToast(i18n.tr("Download page opened in browser"), false, true);
                            }
                            root.clearSelection();
                        });
                    }
                }
            }
            
            Rectangle {
                width: parent.width
                height: units.dp(1)
                color: Theme.divider
            }

            Rectangle {
                width: parent.width
                height: units.gu(6)
                color: "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(2)
                    spacing: units.gu(2)

                    Icon {
                        name: "like"
                        width: units.gu(3)
                        height: units.gu(3)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        text: i18n.tr("Add to Favorites")
                        font.pixelSize: units.gu(1.8)
                        color: Theme.textDark
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        moreSheet.close();
                        var ids = root.selectedServerIds();
                        if (ids.length === 0) return;
                        mainView.showLoading(i18n.tr("Adding to Favorites..."));
                        Api.toggleFavorite(mainView.serverUrl, mainView.sid, mainView.synotoken, ids, true, function(err) {
                            mainView.hideLoading();
                            if (err) {
                                console.log("ToggleFavorite Error:", JSON.stringify(err));
                                mainView.showToast(i18n.tr("Failed to add to Favorites"), true, false);
                            } else {
                                mainView.showToast(i18n.tr("Added to Favorites"), false, true);
                                root.clearSelection();
                                root.refreshRequested();
                            }
                        });
                    }
                }
            }
        }
    }

    ShareDialog {
        id: shareDialog
    }

    AddToAlbumSheet {
        id: addToAlbumSheet
        itemIds: root.selectedServerIds()
    }
}

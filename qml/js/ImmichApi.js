.pragma library

// Immich REST API client for Ubuntu Touch

function cleanUrl(url) {
    if (!url) return "";
    var u = url.trim();
    if (!u.match(/^https?:\/\//i)) {
        u = "https://" + u;
    }
    return u.replace(/\/+$/, "");
}

function sendRequest(url, method, params, headers, callback, isJson, outHandle) {
    var xhr = new XMLHttpRequest();
    var fullUrl = url;
    var postData = null;
    var done = false;

    function finish(err, data) {
        if (done) return;
        done = true;
        callback(err, data);
    }

    if (method.toUpperCase() === "GET") {
        if (params) {
            var paramPairs = [];
            for (var k in params) {
                if (params.hasOwnProperty(k) && params[k] !== undefined && params[k] !== null) {
                    paramPairs.push(encodeURIComponent(k) + "=" + encodeURIComponent(params[k]));
                }
            }
            if (paramPairs.length > 0) {
                fullUrl += (url.indexOf("?") === -1 ? "?" : "&") + paramPairs.join("&");
            }
        }
    } else {
        if (isJson) {
            postData = params ? JSON.stringify(params) : null;
        } else {
            if (params) {
                var p = [];
                for (var key in params) {
                    if (params.hasOwnProperty(key)) {
                        p.push(encodeURIComponent(key) + "=" + encodeURIComponent(params[key]));
                    }
                }
                postData = p.join("&");
            }
        }
    }

    xhr.open(method, fullUrl, true);
    xhr.timeout = 60000;

    if (method.toUpperCase() === "POST" || method.toUpperCase() === "PUT" || method.toUpperCase() === "PATCH" || method.toUpperCase() === "DELETE") {
        if (isJson) {
            xhr.setRequestHeader("Content-Type", "application/json; charset=UTF-8");
        } else {
            xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8");
        }
    }
    xhr.setRequestHeader("Accept", "application/json");

    if (headers) {
        for (var h in headers) {
            if (headers.hasOwnProperty(h) && headers[h]) {
                xhr.setRequestHeader(h, headers[h]);
            }
        }
    }

    xhr.onreadystatechange = function() {
        if (xhr.readyState === XMLHttpRequest.DONE) {
            if (xhr.status >= 200 && xhr.status < 300) {
                try {
                    finish(null, JSON.parse(xhr.responseText));
                } catch(e) {
                    // Sometimes responses are empty (e.g. 204)
                    if (xhr.responseText.length === 0) {
                        finish(null, {});
                    } else {
                        finish({ code: -1, message: "Failed to parse JSON response: " + e.message, raw: xhr.responseText }, null);
                    }
                }
            } else if (xhr.status === 0) {
                finish({ code: 0, message: "Network connection failed or host unreachable. Check URL and SSL settings." }, null);
            } else {
                var rawBody = "";
                try {
                    rawBody = xhr.responseText ? String(xhr.responseText).substring(0, 300) : "";
                } catch(e2) {}
                finish({ code: xhr.status, message: "HTTP error: " + xhr.status + " " + xhr.statusText + (rawBody ? " - " + rawBody : "") }, null);
            }
        }
    };

    xhr.ontimeout = function() {
        finish({ code: -2, message: "Connection timed out. Please check your network and server address." }, null);
    };

    xhr.onerror = function() {
        finish({ code: 0, message: "Network error occurred." }, null);
    };

    xhr.send(postData);
    if (outHandle) outHandle.xhr = xhr;
}

function parseDurationMs(d) {
    if (typeof d === "number") {
        // Immich API (v1.94+): duration is an integer in milliseconds
        return Math.round(d);
    }
    if (typeof d === "string") {
        var parts = d.split(":");
        if (parts.length === 3) {
            return (parseInt(parts[0], 10) * 3600 + parseInt(parts[1], 10) * 60 + parseFloat(parts[2])) * 1000;
        } else if (parts.length === 2) {
            return (parseInt(parts[0], 10) * 60 + parseFloat(parts[1])) * 1000;
        }
        var n = parseFloat(d);
        if (!isNaN(n)) {
            // Plain numeric string: milliseconds if large enough, otherwise seconds
            return Math.round(n >= 1000 ? n : n * 1000);
        }
    }
    return 0;
}

function formatDuration(ms, zeroIsBlank) {
    if (!ms || isNaN(ms) || ms <= 0) {
        return zeroIsBlank ? "" : "00:00";
    }
    var sec = Math.floor(ms / 1000);
    var h = Math.floor(sec / 3600);
    var m = Math.floor((sec % 3600) / 60);
    var s = sec % 60;
    var mm = (m < 10 ? "0" + m : m);
    var ss = (s < 10 ? "0" + s : s);
    if (h > 0) {
        return h + ":" + mm + ":" + ss;
    }
    return mm + ":" + ss;
}

function mapAssetToSynoItem(asset) {
    var ts = new Date(asset.fileCreatedAt).getTime() / 1000;
    var addedTs = new Date(asset.fileModifiedAt).getTime() / 1000;

    var exif = null;
    var address = null;
    var gps = null;
    var description = asset.description || "";
    if (asset.exifInfo) {
        var e = asset.exifInfo;
        var cameraParts = [];
        if (e.make) cameraParts.push(e.make);
        if (e.model) cameraParts.push(e.model);
        exif = {
            camera: cameraParts.length > 0 ? cameraParts.join(" ") : null,
            aperture: e.fNumber ? "f/" + e.fNumber : null,
            exposure_time: e.exposureTime || null,
            focal_length: e.focalLength ? e.focalLength + " mm" : null,
            iso: e.iso || null,
            lens: e.lensModel || null,
            date_time: e.dateTimeOriginal || null,
            modify_date: e.modifyDate || null,
            time_zone: e.timeZone || null,
            orientation: e.orientation || null,
            projection: e.projectionType || null,
            rating: e.rating || null
        };
        if (e.city || e.state || e.country) {
            address = { city: e.city, state: e.state, country: e.country };
        }
        if (typeof e.latitude === "number" || typeof e.longitude === "number") {
            gps = { latitude: e.latitude || 0, longitude: e.longitude || 0 };
        }
        if (!description && e.description) description = e.description;
    }

    var tags = [];
    if (asset.tags && asset.tags.length) {
        for (var t = 0; t < asset.tags.length; t++) {
            var tag = asset.tags[t];
            tags.push(typeof tag === "string" ? tag : (tag.name || tag.id || "tag"));
        }
    }

    var people = [];
    if (asset.people && asset.people.length) {
        for (var p = 0; p < asset.people.length; p++) {
            var person = asset.people[p];
            people.push(person.name || person.id || ("Person " + (p + 1)));
        }
    }

    var width = asset.width || (asset.exifInfo && asset.exifInfo.exifImageWidth);
    var height = asset.height || (asset.exifInfo && asset.exifInfo.exifImageHeight);
    // Modern API removed the top-level filesize: fall back to EXIF byte size
    var fileSize = asset.filesize || (asset.exifInfo && asset.exifInfo.fileSizeInByte) || undefined;

    return {
        id: asset.id,
        filename: asset.originalFileName,
        time: ts,
        indexed_time: addedTs,
        type: asset.type === "VIDEO" ? "video" : "photo",
        filesize: fileSize,
        additional: {
            resolution: { width: width, height: height },
            orientation: asset.exifInfo ? asset.exifInfo.orientation : 1,
            description: description,
            exif: exif,
            address: address,
            gps: gps,
            tag: tags,
            people: people,
            video_meta: asset.type === "VIDEO" ? { duration: parseDurationMs(asset.duration || (asset.exifInfo ? asset.exifInfo.duration : 0)) } : null,
            mime: asset.originalMimeType || "",
            ext: (asset.originalFileName || "").split(".").pop().toUpperCase(),
            checksum: asset.checksum || "",
            original_path: asset.originalPath || "",
            created_at: asset.fileCreatedAt || "",
            modified_at: asset.fileModifiedAt || "",
            updated_at: asset.updatedAt || "",
            local_time: asset.localDateTime || "",
            visibility: asset.visibility || "",
            is_favorite: !!asset.isFavorite,
            is_archived: !!asset.isArchived,
            is_trashed: !!asset.isTrashed,
            is_offline: !!asset.isOffline,
            is_read_only: !!asset.isReadOnly,
            has_metadata: !!asset.hasMetadata,
            is_edited: !!asset.isEdited
        }
    };
}

function mapAlbum(a) {
    return {
        id: a.id,
        name: a.albumName,
        item_count: a.assetCount,
        shared: !!a.shared,
        create_time: a.createdAt ? new Date(a.createdAt).getTime() / 1000 : 0,
        cover: a.albumThumbnailAssetId ? {
            id: a.albumThumbnailAssetId,
            additional: { thumbnail: { cache_key: "default" } }
        } : null
    };
}

// 1. Login
function login(serverUrl, account, password, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/auth/login";
    var params = {
        email: account,
        password: password
    };
    sendRequest(url, "POST", params, null, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            callback(null, {
                sid: data.accessToken,
                synotoken: data.accessToken
            });
        }
    }, true);
}

// 2. Logout
function logout(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/auth/logout";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", null, headers, function(err, data) {
        if (callback) callback(err, data);
    }, true);
}

// 3. Search assets (paginated, server-side)
function searchAssets(serverUrl, sid, synotoken, filters, page, size, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/search/metadata";
    var params = {};
    for (var f in (filters || {})) {
        if (filters.hasOwnProperty(f)) params[f] = filters[f];
    }
    params.page = page || 1;
    params.size = Math.min(size || 1000, 1000);
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", params, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        var items = [];
        var assets = (data && data.assets) ? data.assets : {};
        var rawItems = assets.items || [];
        for (var i = 0; i < rawItems.length; i++) {
            items.push(mapAssetToSynoItem(rawItems[i]));
        }
        callback(null, {
            list: items,
            total: assets.total || 0,
            hasMore: items.length >= params.size
        });
    }, true);
}

// 3a. Fetch Photos (page = 1-based)
function getPhotos(serverUrl, sid, synotoken, page, limit, callback) {
    searchAssets(serverUrl, sid, synotoken, {}, page, limit, callback);
}

// 3b. Fetch Favorites (page = 1-based)
function getFavorites(serverUrl, sid, synotoken, page, limit, callback) {
    searchAssets(serverUrl, sid, synotoken, { isFavorite: true }, page, limit, callback);
}

// 3f. Fetch People
function getPeople(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/people";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        var items = [];
        var raw = (data && data.people) ? data.people : [];
        for (var i = 0; i < raw.length; i++) {
            var p = raw[i];
            items.push({
                id: p.id,
                name: p.name || "",
                birthDate: p.birthDate || null,
                thumbnailPath: p.thumbnailPath || "",
                faceAssetId: p.faceAssetId || "",
                isHidden: !!p.isHidden
            });
        }
        callback(null, { list: items, total: (data && data.total) || items.length });
    }, true);
}

// 3g. Fetch Places (one asset per city)
function getPlaces(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/search/cities";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        var items = [];
        var arr = Array.isArray(data) ? data : [];
        for (var i = 0; i < arr.length; i++) {
            items.push(mapAssetToSynoItem(arr[i]));
        }
        callback(null, { list: items });
    }, true);
}

// 3h. Person thumbnail URL (routed through the auth-aware image provider)
function getPersonThumbnailUrl(serverUrl, sid, synotoken, personId) {
    if (!personId) return "";
    var base = cleanUrl(serverUrl);
    return "image://immich/" + Qt.btoa(base) + "/" + Qt.btoa(sid) + "/" + encodeURIComponent("person:" + personId) + "/preview";
}

// 3i. Timeline skeleton: month buckets with counts (lightweight, no items)
function getTimelineBuckets(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/timeline/buckets";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        var list = [];
        if (Array.isArray(data)) {
            for (var i = 0; i < data.length; i++) {
                list.push({ timeBucket: data[i].timeBucket || "", count: data[i].count || 0 });
            }
        }
        // newest first
        list.sort(function(a, b) { return (a.timeBucket < b.timeBucket) ? 1 : -1; });
        callback(null, list);
    }, true);
}

// 3j. Single month bucket with minimal per-asset data (parallel arrays).
// Pass an optional handle object ({xhr: null}) to be able to abort.
function getTimelineBucket(serverUrl, sid, synotoken, timeBucket, callback, outHandle) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/timeline/bucket";
    var headers = { "Authorization": "Bearer " + sid };
    var params = { timeBucket: timeBucket, size: "MONTH" };
    sendRequest(url, "GET", params, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        callback(null, mapBucketData(data));
    }, true, outHandle);
}

function mapBucketData(d) {
    if (!d || !Array.isArray(d.id)) return [];
    var items = [];
    for (var i = 0; i < d.id.length; i++) {
        var isImg = !!(d.isImage && d.isImage[i]);
        var created = (d.fileCreatedAt && d.fileCreatedAt[i]) ? d.fileCreatedAt[i] : ((d.createdAt && d.createdAt[i]) ? d.createdAt[i] : "");
        var ts = created ? new Date(created).getTime() / 1000 : 0;
        var dur = (d.duration && d.duration[i]) ? d.duration[i] : 0;
        var th = (d.thumbhash && d.thumbhash[i]) ? d.thumbhash[i] : "";
        items.push({
            id: d.id[i],
            filename: "",
            time: ts,
            indexed_time: ts,
            type: isImg ? "photo" : "video",
            filesize: undefined,
            additional: {
                resolution: { width: 0, height: 0 },
                orientation: 1,
                description: "",
                exif: null,
                address: null,
                gps: null,
                tag: [],
                video_meta: isImg ? null : { duration: dur },
                thumbnail: { cache_key: th }
            }
        });
    }
    items.sort(function(a, b) { return b.time - a.time; });
    return items;
}

// 3c. Fetch Archive (page = 1-based)
function getArchivePhotos(serverUrl, sid, synotoken, page, limit, callback) {
    // Older servers filter archives via isArchived; newer ones via
    // visibility=archive. Both keys are silently ignored by servers that
    // don't know them, so sending both works across versions.
    searchAssets(serverUrl, sid, synotoken, { isArchived: true, visibility: "archive" }, page, limit, callback);
}

// 3d. Fetch Trash
function getTrashPhotos(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/trash";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            // Newer Immich removed GET /api/trash. Trashed assets are listed
            // through the search API: withDeleted alone would include ALL
            // assets, so filter by trashedAfter=epoch to keep only trashed.
            console.log("TRASH-DEBUG: /api/trash failed, falling back to search trashedAfter");
            searchAssets(serverUrl, sid, synotoken, { trashedAfter: "1970-01-01T00:00:00.000Z" }, 1, 1000, callback);
            return;
        }
        var items = [];
        var all = (data && data.items) ? data.items : [];
        for (var i = 0; i < all.length; i++) {
            items.push(mapAssetToSynoItem(all[i]));
        }
        callback(null, { list: items });
    }, true);
}

// 3e. Restore items from trash
function restoreItems(serverUrl, sid, synotoken, itemIds, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/trash/restore";
    var params = { ids: itemIds };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", params, headers, function(err, data) {
        callback(err, data);
    }, true);
}

// 4. Toggle Favorite
function toggleFavorite(serverUrl, sid, synotoken, itemIds, isAdding, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/assets";
    var params = { ids: itemIds, isFavorite: isAdding };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "PUT", params, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            callback(null, { success: true });
        }
    }, true);
}

// 5. Fetch Albums
function getAlbums(serverUrl, sid, synotoken, offset, limit, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/albums";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            var items = [];
            if (Array.isArray(data)) {
                for (var i = 0; i < data.length; i++) {
                    items.push(mapAlbum(data[i]));
                }
            }
            callback(null, { list: items });
        }
    }, true);
}

// 5b. Shared albums
function getSharedWithMeAlbums(serverUrl, sid, synotoken, offset, limit, callback) {
    var base = cleanUrl(serverUrl);
    // Older servers filter via shared=true, newer ones via isOwned=false.
    // Servers ignore the parameter they don't know, so both work together.
    var url = base + "/api/albums?shared=true&isOwned=false";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            var items = [];
            if (Array.isArray(data)) {
                for (var i = 0; i < data.length; i++) {
                    items.push(mapAlbum(data[i]));
                }
            }
            callback(null, { list: items });
        }
    }, true);
}

function getSharedWithOthersAlbums(serverUrl, sid, synotoken, offset, limit, callback) {
    var base = cleanUrl(serverUrl);
    // Newer servers filter server-side via isOwned/isShared; older servers
    // ignore those and the response is filtered below by the shared flag
    var url = base + "/api/albums?isOwned=true&isShared=true";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            var items = [];
            if (Array.isArray(data)) {
                for (var i = 0; i < data.length; i++) {
                    if (data[i].shared) items.push(mapAlbum(data[i]));
                }
            }
            callback(null, { list: items });
        }
    }, true);
}

// 6. Get Photos within an Album
function getAlbumPhotos(serverUrl, sid, synotoken, albumId, offset, limit, callback, passphrase) {
    var cb = callback;
    var base = cleanUrl(serverUrl);
    var url = base + "/api/albums/" + encodeURIComponent(albumId) + "?take=" + (limit || 1000) + "&skip=" + (offset || 0);
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (!err && data && Array.isArray(data.assets)) {
            // Legacy endpoint returned the album assets directly
            var items = [];
            for (var i = 0; i < data.assets.length; i++) {
                items.push(mapAssetToSynoItem(data.assets[i]));
            }
            cb(null, { list: items });
            return;
        }
        // Newer Immich removed the take/skip album endpoint (it now returns
        // album info without assets): fetch the assets through search
        console.log("ALBUM-DEBUG: album assets endpoint unavailable, using search albumIds");
        searchAssets(serverUrl, sid, synotoken, { albumIds: [String(albumId)] }, 1, limit || 1000, cb);
    }, true);
}

// 7. Album info
function getAlbumInfo(serverUrl, sid, synotoken, albumId, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/albums/" + encodeURIComponent(albumId);
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            var info = mapAlbum(data);
            var perms = [];
            if (data.albumUsers && data.albumUsers.length) {
                for (var i = 0; i < data.albumUsers.length; i++) {
                    var u = data.albumUsers[i];
                    perms.push({
                        name: (u.user && u.user.name) || "User",
                        role: u.role || "viewer"
                    });
                }
            }
            info.additional = {
                sharing_info: {
                    owner: data.owner ? { name: data.owner.name } : null,
                    permission: perms
                }
            };
            callback(null, info);
        }
    }, true);
}

// 8. Generate Thumbnail URL
function getThumbnailUrl(serverUrl, sid, synotoken, itemId, cacheKey, size, type, passphrase) {
    if (!itemId) return "";
    var base = cleanUrl(serverUrl);
    var sizeToken = (size === "sm") ? "thumbnail" : "preview";
    return "image://immich/" + Qt.btoa(base) + "/" + Qt.btoa(sid) + "/" + encodeURIComponent(itemId) + "/" + sizeToken;
}

// 9. Video streaming URLs (creates a shared link, cached per item)
var _streamLinkCache = {};
var _streamLinkInFlight = {};
function getStreamingUrlAsync(serverUrl, sid, synotoken, itemId, callback) {
    if (_streamLinkCache[itemId]) {
        callback(null, _streamLinkCache[itemId]);
        return;
    }
    if (_streamLinkInFlight[itemId]) {
        _streamLinkInFlight[itemId].push(callback);
        return;
    }
    _streamLinkInFlight[itemId] = [callback];

    var base = cleanUrl(serverUrl);
    var url = base + "/api/shared-links";
    var params = {
        type: "INDIVIDUAL",
        assetIds: [itemId],
        allowUpload: false,
        allowDownload: true,
        showMetadata: false
    };
    var headers = { "Authorization": "Bearer " + sid };

    sendRequest(url, "POST", params, headers, function(err, data) {
        var cbs = _streamLinkInFlight[itemId] || [];
        delete _streamLinkInFlight[itemId];

        if (err || !data || !data.key) {
            var e = err || { code: -1, message: "Failed to create shared link" };
            for (var i = 0; i < cbs.length; i++) cbs[i](e, null);
            return;
        }
        var link = {
            itemId: itemId,
            linkId: data.id,
            serverUrl: base,
            sid: sid,
            synotoken: synotoken,
            originalUrl: base + "/api/assets/" + encodeURIComponent(itemId) + "/original?key=" + encodeURIComponent(data.key),
            playbackUrl: base + "/api/assets/" + encodeURIComponent(itemId) + "/video/playback?key=" + encodeURIComponent(data.key)
        };
        _streamLinkCache[itemId] = link;
        for (var j = 0; j < cbs.length; j++) cbs[j](null, link);
    }, true);
}

function releaseStreamingUrl(itemId, callback) {
    var link = _streamLinkCache[itemId];
    if (!link) {
        if (callback) callback();
        return;
    }
    delete _streamLinkCache[itemId];
    deleteSharedLink(link.serverUrl, link.sid, link.synotoken, link.linkId, callback || function() {});
}

// 10. Search Items (smart search with filename fallback)
function searchItems(serverUrl, sid, synotoken, keyword, offset, limit, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/search/smart";
    var params = { query: keyword, page: 1, withExif: false };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", params, headers, function(err, data) {
        var items = null;
        if (!err && data) {
            if (data.assets && data.assets.items) items = data.assets.items;
            else if (Array.isArray(data.items)) items = data.items;
        }
        if (items) {
            var mapped = [];
            for (var i = 0; i < items.length; i++) {
                mapped.push(mapAssetToSynoItem(items[i]));
            }
            callback(null, { list: mapped });
            return;
        }
        // Fallback: server-side filename filter
        searchAssets(serverUrl, sid, synotoken, { originalFileName: keyword }, 1, limit || 1000, function(err2, data2) {
            if (err2) {
                callback(err2, null);
                return;
            }
            callback(null, { list: (data2 && data2.list) ? data2.list : [] });
        });
    }, true);
}

// 11. Create Album
function createAlbum(serverUrl, sid, synotoken, name, itemIds, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/albums";
    var params = { albumName: name, assetIds: itemIds || [] };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", params, headers, function(err, data) {
        callback(err, data);
    }, true);
}

function addItemsToAlbum(serverUrl, sid, synotoken, albumId, itemIds, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/albums/" + encodeURIComponent(albumId) + "/assets";
    var params = { ids: itemIds };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "PUT", params, headers, callback, true);
}

function removeItemsFromAlbum(serverUrl, sid, synotoken, albumId, itemIds, backupEngineObj, callback) {
    // The body of this DELETE is required by the server, so it must go
    // through the C++ bridge (QML XHR drops DELETE bodies on Qt 5.12)
    httpDeleteJson(serverUrl, sid,
        "/api/albums/" + encodeURIComponent(albumId) + "/assets",
        JSON.stringify({ ids: itemIds }), backupEngineObj, callback);
}

function deleteAlbum(serverUrl, sid, synotoken, albumId, callback) {
    httpDeleteJson(serverUrl, sid, "/api/albums/" + encodeURIComponent(albumId), "{}", function(err) {
        if (callback) callback(err, null);
    });
}

function getItemDetail(serverUrl, sid, synotoken, itemId, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/assets/" + encodeURIComponent(itemId);
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) callback(err, null);
        else callback(null, mapAssetToSynoItem(data));
    }, true);
}

function dumpAssetDebug(serverUrl, sid, itemId) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/assets/" + encodeURIComponent(itemId);
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err) {
            console.log("BackupManager ASSET-DEBUG: failed to fetch", itemId, "err:", JSON.stringify(err));
            return;
        }
        console.log("BackupManager ASSET-DEBUG:", itemId,
                    "type=", data.type,
                    "fileCreatedAt=", data.fileCreatedAt,
                    "fileModifiedAt=", data.fileModifiedAt,
                    "localDateTime=", data.localDateTime,
                    "dateTimeOriginal=", data.dateTimeOriginal,
                    "exifDateTimeOriginal=", data.exifInfo ? data.exifInfo.dateTimeOriginal : undefined,
                    "exifTimeZone=", data.exifInfo ? data.exifInfo.timeZone : undefined,
                    "exifOffset=", data.exifInfo ? data.exifInfo.offsetTime : undefined);
    }, true);
}

// Fix an asset's date on the server (Immich v1.98+). Set the wall-clock
// capture time so videos don't show a timezone-shifted date
// (mp4 creation_time is stored in UTC)
function updateAssetDate(serverUrl, sid, assetIds, dateTimeOriginal) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/assets";
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "PUT", { ids: assetIds, dateTimeOriginal: dateTimeOriginal }, headers, function(err, data) {
        if (err) {
            console.log("BackupManager DATE-PATCH: failed", JSON.stringify(err));
        } else {
            console.log("BackupManager DATE-PATCH: ok", JSON.stringify(data));
        }
    }, true);
}

// QML XMLHttpRequest drops the body of DELETE requests on Qt 5.12, so
// DELETE-with-JSON-body calls go through the C++ bridge (or fall back to
// plain xhr when the bridge is unavailable)
function httpDeleteJson(serverUrl, sid, path, jsonBody, backupEngineObj, callback) {
    // Defensive: older call sites may pass the callback in the engine slot
    if (typeof backupEngineObj === "function") {
        callback = backupEngineObj;
        backupEngineObj = null;
    }
    var base = cleanUrl(serverUrl);
    var url = base + path;
    if (typeof backupEngineObj !== "undefined" && backupEngineObj && typeof backupEngineObj.httpDeleteJson === "function") {
        backupEngineObj.httpDeleteJson(url, sid || "", jsonBody || "{}", function(ok, status, bodyText) {
            if (ok) {
                callback(null, bodyText || "");
                return;
            }
            var raw = bodyText ? String(bodyText).substring(0, 300) : "";
            callback({ code: status, message: "HTTP error: " + status + (raw ? " - " + raw : "") }, null);
        });
        return;
    }
    var paramsObj = {};
    try { paramsObj = JSON.parse(jsonBody || "{}"); } catch(e) {}
    console.log("DELETE-DEBUG: C++ bridge unavailable, using XHR fallback for", path);
    sendRequest(url, "DELETE", paramsObj, { "Authorization": "Bearer " + sid }, callback, true);
}

function deleteItems(serverUrl, sid, backupEngineObj, itemIds, callback) {
    // Keep only well-formed server asset ids (drop local items and anything
    // that would make the server reject the whole batch with 400)
    var cleanIds = [];
    for (var i = 0; i < (itemIds || []).length; i++) {
        var id = itemIds[i];
        if (typeof id !== "string" || id.indexOf("local:") === 0) continue;
        if (!id.match(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i)) continue;
        cleanIds.push(id);
    }
    if (cleanIds.length === 0) {
        callback(null, { success: true, deleted: [], failed: [] });
        return;
    }

    function attempt(ids, finalCb) {
        console.log("DELETE-DEBUG: batch ids=", JSON.stringify(ids), "url=", cleanUrl(serverUrl) + "/api/assets");
        httpDeleteJson(serverUrl, sid, "/api/assets", JSON.stringify({ ids: ids }), backupEngineObj, function(err) {
            if (!err) {
                finalCb(null, ids, []);
                return;
            }
            console.log("DELETE-DEBUG: batch err=", err ? JSON.stringify(err) : null);
            if (ids.length === 1) {
                finalCb(err, [], ids);
                return;
            }
            // One id in the batch is stale/unavailable on the server:
            // fall back to deleting one by one so the rest still succeed
            var ok = [];
            var bad = [];
            var idx2 = 0;
            function step() {
                if (idx2 >= ids.length) {
                    finalCb(bad.length === 0 ? null : { code: err.code, message: err.message }, ok, bad);
                    return;
                }
                var single = ids[idx2];
                idx2++;
                httpDeleteJson(serverUrl, sid, "/api/assets", JSON.stringify({ ids: [single] }), backupEngineObj, function(e2) {
                    if (e2) {
                        console.log("DELETE-DEBUG: single fail id=", single, "err=", e2 ? JSON.stringify(e2) : null);
                        bad.push(single);
                    } else {
                        ok.push(single);
                    }
                    step();
                });
            }
            step();
        });
    }

    attempt(cleanIds, function(err2, okIds, badIds) {
        if (!err2) {
            callback(null, { success: true, deleted: okIds, failed: badIds });
        } else if (okIds.length > 0) {
            err2.partial = true;
            err2.deletedIds = okIds;
            callback(err2, null);
        } else {
            callback(err2, null);
        }
    });
}

// 12. Shared links
function createShareLink(serverUrl, sid, synotoken, itemIds, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/shared-links";
    var params = {
        type: "INDIVIDUAL",
        assetIds: itemIds || [],
        allowUpload: false,
        allowDownload: true,
        showMetadata: false
    };
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", params, headers, function(err, data) {
        if (err) {
            callback(err, null);
        } else {
            callback(null, {
                id: data.id,
                passphrase: data.key,
                share_url: base + "/share/" + data.key
            });
        }
    }, true);
}

function updateShareLink(serverUrl, sid, synotoken, linkId, settings, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/shared-links/" + encodeURIComponent(linkId);
    var headers = { "Authorization": "Bearer " + sid };
    // PATCH is the current API; older servers accepted PUT. Try PATCH first
    // and fall back to PUT for backwards compatibility.
    sendRequest(url, "PATCH", settings, headers, function(err, data) {
        if (!err) {
            callback(err, data);
            return;
        }
        sendRequest(url, "PUT", settings, headers, function(err2, data2) {
            callback(err2, data2);
        }, true);
    }, true);
}

function deleteSharedLink(serverUrl, sid, synotoken, linkId, callback) {
    httpDeleteJson(serverUrl, sid, "/api/shared-links/" + encodeURIComponent(linkId), "{}", function(err) {
        if (callback) callback(err, null);
    });
}

// 13. Server stats (user quota first, admin stats fallback)
function getServerStats(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var headers = { "Authorization": "Bearer " + sid };

    function tryServerStatsFallback(cb) {
        var urlStats = base + "/api/server-info/statistics";
        sendRequest(urlStats, "GET", null, headers, function(err2, data2) {
            if (err2 || !data2) {
                var urlStatsOld = base + "/api/server/statistics";
                sendRequest(urlStatsOld, "GET", null, headers, function(err3, data3) {
                    if (err3 || !data3) {
                        cb(null, { usage: 0, diskSizeRaw: 1024 * 1024 * 1024 * 100 });
                        return;
                    }
                    parseAdminStats(data3, cb);
                }, true);
                return;
            }
            parseAdminStats(data2, cb);
        }, true);
    }

    function parseAdminStats(data, cb) {
        var usage = data.usage || 0;
        var total = 1024 * 1024 * 1024 * 100;
        if (data.usageByUser && data.usageByUser.length > 0) {
            usage = data.usageByUser[0].usage || usage;
            total = data.usageByUser[0].quotaSizeInBytes || total;
        }
        cb(null, { usage: usage, diskSizeRaw: total });
    }

    function checkUserQuota(data) {
        if (data && data.quotaUsageInBytes !== undefined) {
            return {
                usage: data.quotaUsageInBytes || 0,
                diskSizeRaw: data.quotaSizeInBytes || (1024 * 1024 * 1024 * 100)
            };
        }
        return null;
    }

    var urlMe = base + "/api/users/me";
    sendRequest(urlMe, "GET", null, headers, function(err, data) {
        if (!err && data) {
            var quota = checkUserQuota(data);
            if (quota) {
                callback(null, quota);
                return;
            }
            tryServerStatsFallback(callback);
            return;
        }
        
        var urlMeOld = base + "/api/user/me";
        sendRequest(urlMeOld, "GET", null, headers, function(errOld, dataOld) {
            if (!errOld && dataOld) {
                var quotaOld = checkUserQuota(dataOld);
                if (quotaOld) {
                    callback(null, quotaOld);
                    return;
                }
            }
            tryServerStatsFallback(callback);
        }, true);
    }, true);
}

// 14. Server version
function getServerVersion(serverUrl, sid, synotoken, callback) {
    var base = cleanUrl(serverUrl);
    var headers = { "Authorization": "Bearer " + sid };
    
    function parseVersion(data, cb, errToReturn) {
        if (data && data.major !== undefined && data.minor !== undefined) {
            cb(null, data.major + "." + data.minor + (data.patch !== undefined ? "." + data.patch : ""));
        } else if (data && typeof data === "object") {
            cb(null, JSON.stringify(data));
        } else {
            cb(errToReturn || { code: -1, message: "Failed to fetch server version" }, null);
        }
    }

    var url = base + "/api/server-info/version";
    sendRequest(url, "GET", null, headers, function(err, data) {
        if (err || !data) {
            var urlOld = base + "/api/server/version";
            sendRequest(urlOld, "GET", null, headers, function(errOld, dataOld) {
                parseVersion(dataOld, callback, errOld);
            }, true);
            return;
        }
        parseVersion(data, callback, err);
    }, true);
}

// 15. Check which assets already exist on the server (by SHA1 checksum)
function checkBulkUpload(serverUrl, sid, synotoken, checksums, callback) {
    var base = cleanUrl(serverUrl);
    var url = base + "/api/assets/bulk-upload-check";
    var assets = [];
    for (var i = 0; i < checksums.length; i++) {
        assets.push({ id: checksums[i].id, checksum: checksums[i].checksum });
    }
    var headers = { "Authorization": "Bearer " + sid };
    sendRequest(url, "POST", { assets: assets }, headers, function(err, data) {
        if (err) {
            callback(err, null);
            return;
        }
        var results = {};
        var list = (data && data.results) ? data.results : [];
        for (var j = 0; j < list.length; j++) {
            results[list[j].id] = list[j];
        }
        callback(null, results);
    }, true);
}

// 16. Check which asset IDs still exist on the server (re-verification)
function checkAssetsExist(serverUrl, sid, synotoken, idList, callback, progressCb) {
    var base = cleanUrl(serverUrl);
    var existing = {};
    var missing = {};
    var index = 0;
    var inFlight = 0;
    var done = false;
    var total = idList.length;
    var completed = 0;

    function finish() {
        if (done) return;
        done = true;
        callback(null, { existing: existing, missing: missing });
    }

    function next() {
        if (done) return;
        while (inFlight < 6 && index < total) {
            var id = idList[index];
            index++;
            checkOne(id);
        }
        if (inFlight === 0 && index >= total && !done) {
            finish();
        }
    }

    function checkOne(id) {
        var xhr = new XMLHttpRequest();
        var url = base + "/api/assets/" + encodeURIComponent(id);
        inFlight++;
        xhr.open("GET", url, true);
        xhr.timeout = 30000;
        xhr.setRequestHeader("Authorization", "Bearer " + sid);
        xhr.setRequestHeader("Accept", "application/json");
        var settled = false;
        function settle(err) {
            if (settled) return;
            settled = true;
            inFlight--;
            completed++;
            if (progressCb) progressCb(completed, total);
            if (err) {
                if (!done) {
                    done = true;
                    callback(err, null);
                }
                return;
            }
            next();
        }
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || settled) return;
            if (xhr.status === 200) {
                existing[id] = true;
                settle(null);
            } else if (xhr.status === 401) {
                settle({ code: 401, message: "Session expired" });
            } else {
                missing[id] = true;
                settle(null);
            }
        };
        xhr.onerror = function() { missing[id] = true; settle(null); };
        xhr.ontimeout = function() { missing[id] = true; settle(null); };
        xhr.send();
    }

    next();
}

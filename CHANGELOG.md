# Changelog

## 1.0.0 (2026-08-16)

First public release.

### Features
- Connect directly to an Immich server with email/password authentication
- High-performance photo/video timeline grouped by year/month/day with lazy
  loading, date fast-scroll and adjustable grid zoom
- Fullscreen viewer with pinch-to-zoom, pan, swipe navigation, an EXIF
  metadata panel and video playback via a local HTTP media proxy
- Background backup engine: device photo scan, SHA1 deduplication, upload
  queue with progress/pause/resume, uploads history and "Free Up Space"
- Albums: view, create, rename and delete; add and remove photos;
  favorites, archive and trash
- People (facial recognition) and Places (geolocation) browsing, smart text
  search
- Sharing: password-protected, expiring shared links and shared albums
- Session handling: automatic login, soft logout on expired sessions
- Convergence-ready layout that adapts from phones to tablets and desktop
- Security: credentials and tokens stored only in app-local SQLite, cached
  file names sanitized against path traversal, no intermediate servers

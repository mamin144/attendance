/// Shared photo-evidence storage for offline capture and sync.
///
/// Native (Android/iOS/desktop): each photo is a small .jpg file beside
/// the offline database — the same layout used since offline capture
/// was introduced, so existing stored paths keep working.
///
/// Web: browsers have no private file directory (dart:io file APIs
/// throw UnsupportedError at runtime), so captured photo evidence is
/// stored as a blob row inside the SAME offline SQLite database the
/// queue uses — persisted by the browser in IndexedDB.
///
/// Declared as a conditional import so the native implementation is
/// compiled only for VM targets and the Web implementation only for
/// web targets (neither `dart:io` file code nor the inline Sqlite path
/// leaks into the other bundle). Consumers (offline capture + sync
/// upload) stay platform-agnostic: they always keep one opaque
/// reference string in `photoLocalPath` and hand it back for read/delete.
library;

// Re-export the platform-resolved implementation: the native variant on
// VM targets, the Web variant in browsers (`dart.library.html` is the
// web marker used across this codebase, mirroring the report export
// gateway). Consumers see one stable `OfflinePhotoStore` class +
// `webPhotoPrefix` regardless of platform.
export 'offline_photo_store_io.dart'
    if (dart.library.html) 'offline_photo_store_web.dart';

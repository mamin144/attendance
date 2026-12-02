// Web photo evidence store.
//
// NOT imported on native targets. In a browser there is no private file
// directory (dart:io file APIs throw UnsupportedError at runtime), so
// captured photo evidence is stored as a blob row inside the SAME
// SQLite database the offline queue already uses. On Web that database
// is SQLite-over-WASM persisted by the browser in IndexedDB, so photo
// evidence survives reloads and offline launches exactly like the
// native file store survives app restarts.
//
// Storage reference format: '<webPhotoPrefix><eventId>'. The sync
// engine resolves it transparently through the shared gateway.
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';

/// Reference prefix for evidence rows stored inline (never produced by
/// the native variant, which keeps real file paths).
const String webPhotoPrefix = 'webphoto:';

/// Web implementation: photo blobs live in the `photo_store` table
/// (schema v5) inside the offline database.
class OfflinePhotoStore {
  OfflinePhotoStore({Future<OfflineDatabaseLease> Function()? openDatabase})
      : _open = openDatabase ?? OfflineDatabase.open;

  final Future<OfflineDatabaseLease> Function() _open;

  bool _isWebRef(String photoRef) => photoRef.startsWith(webPhotoPrefix);

  String _eventIdOf(String photoRef) {
    if (!_isWebRef(photoRef) || photoRef == webPhotoPrefix) {
      throw AppException(message: 'Stored photo reference is unreadable.');
    }
    return photoRef.substring(webPhotoPrefix.length);
  }

  /// Stores the captured photo bytes inline in the offline database and
  /// returns the `<webphoto:<eventId>>` reference the event row keeps
  /// in `photoLocalPath`. [directory] is ignored (no file system here).
  Future<String> persist({
    required XFile photo,
    required String ownerUid,
    required String eventId,
    required String directory,
  }) async {
    final db = await _open();
    try {
      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty) {
        throw AppException(message: 'The captured photo is empty.');
      }
      await db.insert(
        'photo_store',
        {
          'eventId': eventId,
          'ownerUid': ownerUid,
          'createdAtMs': DateTime.now().millisecondsSinceEpoch,
          'bytes': bytes,
        },
      );
      return '$webPhotoPrefix$eventId';
    } on AppException {
      rethrow;
    } catch (e) {
      throw AppException(message: 'Could not store the photo on this device.');
    } finally {
      await db.close();
    }
  }

  /// Reads stored photo bytes for the sync upload path.
  Future<Uint8List> read(String photoRef) async {
    if (!_isWebRef(photoRef)) {
      // A legacy native path cannot exist on web; treat as unreadable
      // rather than attempting file APIs the browser does not have.
      throw AppException(message: 'Stored photo is unreadable on this device.');
    }
    final db = await _open();
    try {
      final rows = await db.query(
        'photo_store',
        columns: ['bytes'],
        where: 'eventId = ?',
        whereArgs: [_eventIdOf(photoRef)],
      );
      final bytes = rows.isEmpty ? null : rows.first['bytes'];
      if (bytes is! Uint8List || bytes.isEmpty) {
        throw AppException(message: 'Stored photo is unreadable on this device.');
      }
      return bytes;
    } finally {
      await db.close();
    }
  }

  /// Best-effort hygiene: removes the inline row after a successful
  /// upload (uploading from this device is the only reason the row
  /// existed; the event history keeps its own copy on the server).
  Future<void> delete(String photoRef) async {
    if (!_isWebRef(photoRef)) return;
    final db = await _open();
    try {
      await db.delete(
        'photo_store',
        where: 'eventId = ?',
        whereArgs: [_eventIdOf(photoRef)],
      );
    } catch (_) {
      // Best-effort hygiene only.
    } finally {
      await db.close();
    }
  }

  /// Symmetry-only member: the Web variant has no directory concept and
  /// production callers never reach it (capture passes an io path on
  /// native targets only).
  static Future<String> defaultDirectory() {
    throw UnsupportedError(
      'offline photo directory is not available on this platform',
    );
  }
}

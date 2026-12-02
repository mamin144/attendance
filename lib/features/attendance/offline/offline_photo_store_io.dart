// Native (Android/iOS/desktop) photo evidence store.
//
// NOT imported directly on Web: this module uses dart:io file systems,
// which do not exist in browsers. The shared gateway
// (offline_photo_gateway.dart) conditionally selects this variant on
// native targets and the Web variant (offline_photo_store_web.dart) in
// browsers, mirroring the report_export_gateway pattern.
import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:path/path.dart' as p;

/// Storage reference emitted by the Web variant; never produced here.
const String webPhotoPrefix = 'webphoto:';

/// Native implementation: each photo is a small .jpg file beside the
/// offline database (private app directory), named by the immutable
/// event id. Same physical layout the app has used since offline
/// capture was introduced, so previously bound rows keep their stored
/// absolute paths readable.
class OfflinePhotoStore {
  /// Copies the captured photo beside the database. [directory] is the
  /// caller-resolved photo directory (kept so tests and callers that
  /// already resolve one keep full control).
  Future<String> persist({
    required XFile photo,
    required String ownerUid,
    required String eventId,
    required String directory,
  }) async {
    final dir = Directory(directory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final target = p.join(dir.path, '$eventId.jpg');
    final bytes = await photo.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('empty photo');
    }
    await File(target).writeAsBytes(bytes, flush: true);
    return target;
  }

  /// Reads stored photo bytes by reference for the sync upload path.
  Future<Uint8List> read(String photoRef) =>
      File(photoRef).readAsBytes();

  /// Best-effort hygiene after a successful upload (native deletes the
  /// evidence file exactly as before this change).
  Future<void> delete(String photoRef) async {
    try {
      final file = File(photoRef);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best-effort hygiene only.
    }
  }

  /// Shared native default: the directory next to the offline database
  /// file (static mirror of the previous capture-service default).
  static Future<String> defaultDirectory() async {
    final dbPath = await OfflineDatabase.dbFilePath();
    return p.join(p.dirname(dbPath), 'offline_photos');
  }
}

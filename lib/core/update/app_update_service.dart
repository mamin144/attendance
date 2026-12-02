import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/core/update/shorebird_patch.dart';

/// Reads the mandatory-update policy and the running build's version.
///
/// Storage choice: the live Firestore ruleset already permits
/// `read` on `system/{docId}` for any signed-in user, so the policy lives at
/// `system/app_version` and needs **no rules deployment**. The document shape
/// is intentionally loose — every field of [AppUpdatePolicy] is optional and
/// the parser accepts camelCase, snake_case and numeric strings — so an
/// operator can publish it from the console without a schema migration.
///
/// Every failure path returns null / a fallback. A missing policy document, a
/// permission error before sign-in, or an offline device must never be
/// confused with "install a new build".
class AppUpdateService {
  AppUpdateService({FirebaseFirestore? firestore}) : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore? get _db {
    if (_firestore != null) return _firestore;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      // Firebase not initialised (e.g. a widget test without mocks).
      return null;
    }
  }

  /// Reads the policy document once.
  ///
  /// Returns null when the document is absent, unreadable (permission denied
  /// before login is expected and normal) or carries nothing usable.
  Future<AppUpdatePolicy?> loadPolicy() async {
    final db = _db;
    if (db == null) return null;
    try {
      final snapshot = await db
          .collection(AppConstants.systemCollection)
          .doc(AppConstants.appVersionDocId)
          .get();
      final data = snapshot.data();
      if (data == null || data.isEmpty) return null;
      return AppUpdatePolicy.parse(data);
    } catch (_) {
      // Offline, not signed in yet, stale cache, malformed document: all
      // non-fatal by design.
      return null;
    }
  }

  /// The build actually installed on this device.
  ///
  /// `PackageInfo` reads the APK manifest, so it is authoritative and cannot
  /// drift from `pubspec.yaml` the way a hand-written constant can. The
  /// constants are only a fallback for platforms where the plugin is
  /// unavailable.
  Future<AppVersion> currentVersion() async {
    final patch = await ShorebirdPatch.currentPatch();
    try {
      final info = await PackageInfo.fromPlatform();
      final name = info.version.trim();
      final build = int.tryParse(info.buildNumber.trim());
      if (name.isNotEmpty) {
        return AppVersion(name, build ?? AppConstants.appBuildNumber,
            patch: patch);
      }
    } catch (_) {
      // Fall through to the compile-time values.
    }
    return AppVersion(AppConstants.appVersion, AppConstants.appBuildNumber,
        patch: patch);
  }
}

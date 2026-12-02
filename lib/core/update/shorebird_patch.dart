import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Thin, never-throwing wrapper around Shorebird code push.
///
/// Shorebird replaces the Dart code of an installed release without a new
/// APK. A patch does NOT change the build number, so the update gate tracks
/// it separately: `system/app_version.minimumPatch` is the lowest patch
/// accepted for the release at `minimumBuild` (see
/// `AppUpdatePolicy.requiresPatch`).
///
/// Outside a Shorebird release (debug runs, `flutter build`, web, tests)
/// [ShorebirdUpdater.isAvailable] is false: the patch number reads as null and
/// downloads report [PatchDownloadResult.unavailable].
enum PatchDownloadResult {
  /// A newer patch is downloaded; it runs after the app is closed and
  /// reopened.
  restartRequired,

  /// No newer patch is published for this release.
  upToDate,

  /// Not a Shorebird release (web, debug, plain `flutter build`).
  unavailable,

  /// Network or storage failure. Safe to retry.
  failed,
}

class ShorebirdPatch {
  ShorebirdPatch._();

  static ShorebirdUpdater? _updater;

  static ShorebirdUpdater get _instance => _updater ??= ShorebirdUpdater();

  /// The patch running now: 0 on an unpatched release, null when code push
  /// is unavailable (web, debug, plain `flutter build`) or unreadable.
  static Future<int?> currentPatch() async {
    try {
      final updater = _instance;
      if (!updater.isAvailable) return null;
      final patch = await updater.readCurrentPatch();
      return patch?.number ?? 0;
    } catch (_) {
      return null;
    }
  }

  /// Downloads the newest patch for this release if one exists.
  static Future<PatchDownloadResult> download() async {
    try {
      final updater = _instance;
      if (!updater.isAvailable) return PatchDownloadResult.unavailable;
      final status = await updater.checkForUpdate();
      switch (status) {
        case UpdateStatus.upToDate:
          return PatchDownloadResult.upToDate;
        case UpdateStatus.unavailable:
          return PatchDownloadResult.unavailable;
        case UpdateStatus.restartRequired:
          return PatchDownloadResult.restartRequired;
        case UpdateStatus.outdated:
          await updater.update();
          return PatchDownloadResult.restartRequired;
      }
    } catch (_) {
      return PatchDownloadResult.failed;
    }
  }
}

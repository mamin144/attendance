import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:attendance/core/config/constants.dart';

/// The installed build number (`versionCode`, the `+N` in pubspec), stamped on
/// every employee attendance write so `firestore.rules` (`clientBuildOk`) can
/// refuse builds below `system/app_version.minimumBuild`.
///
/// Why a static holder: the attendance write maps
/// (`AttendanceService.checkInWriteMap`, `FirestoreAttendanceTxStore`
/// field maps) are synchronous static functions with many callers and tests.
/// Resolving `PackageInfo` there would make all of them async. Instead the
/// value is resolved once in `main()` via [init], and [value] is read
/// synchronously afterwards.
///
/// Until [init] completes (or if `PackageInfo` fails) the compile-time
/// fallback [AppConstants.appBuildNumber] is used. Keep that constant equal
/// to pubspec's `+N`: if it lagged behind, a plugin failure would make a
/// current build look older to the rules than it is.
class ClientBuild {
  ClientBuild._();

  static int _value = AppConstants.appBuildNumber;

  /// The build number to stamp on writes. Never throws.
  static int get value => _value;

  /// Reads the real build number from the platform. Safe to call more than
  /// once; failures keep the fallback.
  static Future<void> init() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final parsed = int.tryParse(info.buildNumber.trim());
      if (parsed != null && parsed > 0) _value = parsed;
    } catch (_) {
      // Keep the compile-time fallback.
    }
  }

  /// Test-only override.
  @visibleForTesting
  static set debugValue(int value) => _value = value;

  /// Test-only reset to the compile-time fallback.
  @visibleForTesting
  static void debugReset() => _value = AppConstants.appBuildNumber;
}

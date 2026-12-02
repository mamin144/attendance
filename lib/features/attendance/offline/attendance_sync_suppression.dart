import 'package:flutter/foundation.dart';

/// TEST-ONLY attendance-sync kill switch for the physical Excel-export
/// test build (release-gate audit, October 2026).
///
/// WHY: the currently installed production build syncs pending offline
/// attendance as soon as the Attendance tab initializes
/// (`syncIfDue()` from tab entry / app resume / connectivity
/// restoration / manual "Sync Now"), and every successful sync also
/// publishes this device's `needs_review` rows. The export test must
/// never touch production attendance or review records, so the test
/// artifact is built with:
///
///     --dart-define=DISABLE_ATTENDANCE_SYNC_FOR_EXPORT_TEST=true
///
/// INVARIANTS (documented and unit-tested in
/// `test/attendance/offline/attendance_sync_suppression_test.dart`):
/// * When suppressed, no queue entry is read, uploaded, marked, or
///   deleted — the SQLite queue is preserved verbatim.
/// * When suppressed, `attendance_review_requests` submissions never
///   run (`syncFor` returns an empty no-op result).
/// * When the flag is absent or false, behavior is byte-for-byte the
///   normal production behavior; nothing even reads the override.
/// * Every suppressed entry point logs a diagnostic
///   (via [logSuppressedAttendanceSync], default `debugPrint`) so the
///   suppression is observable in `adb logcat` on the test device.
///
/// Suppression points: `AttendanceCubit.syncIfDue`, `syncNow`,
/// `_syncAdminReviewRound` (the cubit is the ONLY orchestrator of
/// triggers), plus defense-in-depth `OfflineSyncService.synchronize`
/// and `AttendanceReviewService.syncFor` themselves.
const bool kExportTestNoSyncDefined = bool.fromEnvironment(
  'DISABLE_ATTENDANCE_SYNC_FOR_EXPORT_TEST',
);

/// Test-only override so unit tests can exercise both the suppressed
/// and the unsuppressed branch of every gate without a second build.
/// Production code never writes this; tests must reset it in teardown.
@visibleForTesting
bool attendanceSyncSuppressedForExportTestOverride = false;

/// Effective suppression signal for every gate.
bool get attendanceSyncSuppressedForExportTest =>
    kExportTestNoSyncDefined || attendanceSyncSuppressedForExportTestOverride;

/// Diagnostic sink, replaceable in tests to assert logging happened.
/// Default: `debugPrint`, which also prints in the `--release` test
/// artifact, so `adb logcat` shows the suppression live.
void Function(String entryPoint) onSuppressedAttendanceSync =
    defaultSuppressedAttendanceSyncLog;

/// The shipped default logger, also re-applied from test teardowns.
void defaultSuppressedAttendanceSyncLog(String entryPoint) {
  debugPrint(
    '[export-test] attendance sync intentionally SUPPRESSED at $entryPoint '
    '(DISABLE_ATTENDANCE_SYNC_FOR_EXPORT_TEST)',
  );
}

/// Logs (default: `debugPrint`) that one entry point was suppressed.
void logSuppressedAttendanceSync(String entryPoint) {
  onSuppressedAttendanceSync(entryPoint);
}

/// Resets the test override. Called from test teardown again for
/// safety, but also exported so any future test suite reuses it.
@visibleForTesting
void resetAttendanceSyncSuppressionForTest() {
  attendanceSyncSuppressedForExportTestOverride = false;
}

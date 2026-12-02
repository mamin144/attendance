import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/offline/attendance_review_service.dart';
import 'package:attendance/features/attendance/offline/attendance_sync_suppression.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import '../fake_attendance_service.dart'
    show
        FakeAttendanceService,
        FakeReviewSyncService,
        FakeSyncService,
        TestAttendanceCubit,
        testEmployee;

/// Export-test suppression contract (see
/// `lib/features/attendance/offline/attendance_sync_suppression.dart`).
///
/// Proves, per the release-gate task, that in the suppressed mode NO
/// synchronization entry point can reach the sync/review engines, the
/// SQLite queue is never opened, and a diagnostic is logged — while the
/// unsuppressed branch behaves exactly like production.
Position testGps() => MockGeolocator.positionAt(30.0507, 31.2489);

void main() {

  TestAttendanceCubit buildCubit({
    FakeSyncService? syncService,
    FakeReviewSyncService? reviewService,
    Stream<List<ConnectivityResult>>? connectivityEvents,
  }) {
    return TestAttendanceCubit(
      attendanceService: FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async => testGps(),
      syncService: syncService ?? FakeSyncService(),
      reviewService: reviewService ?? FakeReviewSyncService(),
      connectivityEvents: connectivityEvents,
    );
  }

  setUp(() {
    logEntries.clear();
    onSuppressedAttendanceSync = (entryPoint) => logEntries.add(entryPoint);
  });

  tearDown(() {
    resetAttendanceSyncSuppressionForTest();
    onSuppressedAttendanceSync = defaultSuppressedAttendanceSyncLog;
  });

  group('suppressed mode (override set)', () {
    setUp(() {
      attendanceSyncSuppressedForExportTestOverride = true;
    });

    test('syncIfDue reaches NEITHER sync nor review engine', () async {
      final sync = FakeSyncService();
      final review = FakeReviewSyncService();
      final cubit = buildCubit(syncService: sync, reviewService: review);
      addTearDown(cubit.close);

      await cubit.syncIfDue();

      expect(sync.calls, 0, reason: 'queue upload must never start');
      expect(review.calls, 0, reason: 'review publish must never start');
    });

    test('manual syncNow is inert: no engine call, no sync/error emission',
        () async {
      final sync = FakeSyncService();
      final review = FakeReviewSyncService();
      final cubit = buildCubit(syncService: sync, reviewService: review);
      addTearDown(cubit.close);
      // The cubit constructor moves status to loadingLocation on its own;
      // the suppression contract is only that no SYNC status is emitted.
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.syncNow();

      expect(sync.calls, 0);
      expect(review.calls, 0);
      expect(cubit.state.status, isNot(anyOf(
        AttendanceStatus.syncing,
        AttendanceStatus.error,
      )));
      expect(cubit.state.errorMessage, isNull);
    });

    test('connectivity-restoration trigger is suppressed too', () async {
      final sync = FakeSyncService();
      final review = FakeReviewSyncService();
      final controller = StreamController<List<ConnectivityResult>>.broadcast();
      final cubit = buildCubit(
        syncService: sync,
        reviewService: review,
        connectivityEvents: controller.stream,
      );
      addTearDown(cubit.close);

      controller.add(<ConnectivityResult>[ConnectivityResult.mobile]);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(sync.calls, 0);
      expect(review.calls, 0);
    });

    test('every suppressed entry point logs a diagnostic', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);

      await cubit.syncIfDue();
      await cubit.syncNow();

      expect(
        logEntries,
        containsAll(<String>['AttendanceCubit.syncIfDue', 'AttendanceCubit.syncNow']),
      );
    });
  });

  group('real engine gates (defense in depth)', () {
    setUp(() {
      attendanceSyncSuppressedForExportTestOverride = true;
    });

    test('OfflineSyncService.synchronize returns busy no-op, never opens DB',
        () async {
      var opened = 0;
      final service = OfflineSyncService(
        openDatabase: () {
          opened++;
          // Never allowed to resolve: the gate must prevent the call at
          // all, so a deliberately unresolvable DB future is fine.
          return Completer<sqflite.Database>().future;
        },
      );

      final result = await service.synchronize();

      expect(result.ran, isFalse);
      expect(result.busy, isTrue);
      expect(opened, 0, reason: 'SQLite queue is preserved verbatim');
      expect(logEntries, contains('OfflineSyncService.synchronize'));
    });

    test('AttendanceReviewService.syncFor returns empty, never opens DB',
        () async {
      var opened = 0;
      final service = AttendanceReviewService(
        openDatabase: () {
          opened++;
          return Completer<sqflite.Database>().future;
        },
      );

      final result = await service.syncFor(ownerUid: 'emp-1');

      expect(result.submitted, 0);
      expect(result.alreadySubmitted, 0);
      expect(result.decided, 0);
      expect(result.ok, isTrue);
      expect(opened, 0);
      expect(logEntries, contains('AttendanceReviewService.syncFor'));
    });
  });

  group('flag absent / false = normal production behavior', () {
    test('override cleared: syncIfDue runs both engines (existing flows)',
        () async {
      final sync = FakeSyncService();
      final review = FakeReviewSyncService();
      final cubit = buildCubit(syncService: sync, reviewService: review);
      addTearDown(cubit.close);

      expect(attendanceSyncSuppressedForExportTest, isFalse);

      await cubit.syncIfDue();

      expect(sync.calls, 1, reason: 'normal auto-sync is untouched');
      expect(review.calls, 1);
    });
  });
}

/// Entries recorded from [onSuppressedAttendanceSync] in setUp.
List<String> logEntries = <String>[];

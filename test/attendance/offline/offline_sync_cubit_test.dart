import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';

import '../fake_attendance_service.dart'
    show FakeAttendanceService, FakeSyncService, TestAttendanceCubit, testEmployee;

/// P3 cubit sync tests (plain unit tests): state transitions around
/// scripted engine results. No Firebase, no SQLite.
void main() {
  TestAttendanceCubit cubit({required FakeSyncService engine}) {
    return TestAttendanceCubit(
      attendanceService: FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async =>
          MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10.0),
      syncService: engine,
    );
  }

  group('syncNow', () {
    test('reports synced and reviewed counts', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(
        ran: true,
        synced: 2,
        reviewed: 1,
        pendingLeft: 0,
      );
      final c = cubit(engine: engine);
      await c.syncNow();
      expect(c.state.status, AttendanceStatus.success);
      expect(c.state.successMessage, contains('Synced 2'));
      expect(c.state.successMessage, contains('1 event(s) need admin review'));
      expect(engine.calls, 1);
      await c.close();
    });

    test('empty queue reports already synced', () async {
      final engine = FakeSyncService();
      final c = cubit(engine: engine);
      await c.syncNow();
      expect(c.state.status, AttendanceStatus.success);
      expect(c.state.successMessage, contains('already synced'));
      await c.close();
    });

    test('no connection reports pending without success', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(
        ran: true,
        pendingLeft: 3,
      );
      final c = cubit(engine: engine);
      await c.syncNow();
      expect(c.state.status, AttendanceStatus.error);
      expect(c.state.successMessage, isNull);
      expect(c.state.errorMessage, contains('No connection'));
      expect(c.state.errorMessage, contains('3'));
      await c.close();
    });

    test('busy engine reports already running', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(ran: false, busy: true);
      final c = cubit(engine: engine);
      await c.syncNow();
      expect(c.state.status, AttendanceStatus.error);
      expect(c.state.errorMessage, contains('already running'));
      await c.close();
    });

    test('blocked account reports eligibility failure', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(
        ran: true,
        reviewed: 1,
        authBlocked: true,
      );
      final c = cubit(engine: engine);
      await c.syncNow();
      expect(c.state.status, AttendanceStatus.error);
      expect(c.state.errorMessage, contains('no longer eligible'));
      await c.close();
    });
  });

  group('syncIfDue (quiet triggers)', () {
    test('silent when nothing happened', () async {
      final engine = FakeSyncService();
      final c = cubit(engine: engine);
      await c.syncIfDue();
      expect(c.state.successMessage, isNull);
      expect(c.state.errorMessage, isNull);
      expect(engine.calls, 1);
      await c.close();
    });

    test('announces real sync results', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(ran: true, synced: 1);
      final c = cubit(engine: engine);
      await c.syncIfDue();
      expect(c.state.status, AttendanceStatus.success);
      expect(c.state.successMessage, contains('Synced 1'));
      await c.close();
    });

    test('skipped engine stays silent', () async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(ran: false);
      final c = cubit(engine: engine);
      await c.syncIfDue();
      expect(c.state.successMessage, isNull);
      expect(c.state.errorMessage, isNull);
      await c.close();
    });
  });
}

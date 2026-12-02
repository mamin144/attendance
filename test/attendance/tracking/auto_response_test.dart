import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import '../fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit;
import 'fake_tracking_service.dart' show FakeTrackingService;

/// Phase 4 auto-response tests: event-driven single answers,
/// duplicate/reconnect safety, restart safety, GPS failure silence,
/// disabled flag, and null-timestamp skips.
void main() {
  TestAttendanceCubit buildResponder({
    required FakeTrackingService tracking,
    double lat = 30.0507,
    double lng = 31.2489,
    bool gpsWorks = true,
    bool autoRespond = true,
  }) {
    return TestAttendanceCubit(
      attendanceService: FakeAttendanceService(),
      currentUser: testAuthUser(),
      positionProvider: () async {
        if (!gpsWorks) throw Exception('GPS unavailable');
        return MockGeolocator.positionAt(lat, lng);
      },
      trackingService: tracking,
      autoRespondEnabled: autoRespond,
      ready: true,
    );
  }

  Future<void> settle([int ms = 150]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  LocationRequest pendingSeed(String uid) => LocationRequest(
    userId: uid,
    requestedBy: 'admin-1',
    requestedAt: DateTime.now(),
    status: LocationRequest.pending,
  );

  group('employee auto-response', () {
    test('pending request answered exactly once', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 1);
      final doc = tracking.current('emp-1')!;
      expect(doc.status, LocationRequest.responded);
      expect(doc.lastKnownLocation, isNotNull);
      expect(cubit.state.requestStatus, LocationRequest.responded);
      expect(cubit.state.lastSharedAt, isNotNull);
    });

    test('duplicate delivery does not double-respond', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();
      // Same snapshot delivered again (reconnect / duplicate callback).
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 1);
    });

    test('restarted cubit never re-answers a responded request', () async {
      final tracking = FakeTrackingService();
      tracking.seed(pendingSeed('emp-1'));

      final first = buildResponder(tracking: tracking);
      await settle(50);
      tracking.emit('emp-1');
      await settle();
      expect(tracking.responseWrites, 1);
      await first.close();

      // App restart: brand-new cubit, same backend state.
      final second = buildResponder(tracking: tracking);
      addTearDown(second.close);
      await settle();

      expect(tracking.responseWrites, 1);
      expect(second.state.requestStatus, isNull);
    });

    test('GPS failure writes nothing, request stays pending', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking, gpsWorks: false);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 0);
      expect(tracking.current('emp-1')!.status, LocationRequest.pending);
    });

    test('disabled flag subscribes to nothing', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking, autoRespond: false);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 0);
      expect(cubit.state.requestStatus, isNull);
    });

    test('null requestedAt is never actionable', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(
        const LocationRequest(
          userId: 'emp-1',
          requestedBy: 'admin-1',
          requestedAt: null,
          status: LocationRequest.pending,
        ),
      );
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 0);
    });

    test('refreshed request answered under its new identity', () async {
      final tracking = FakeTrackingService();
      final cubit = buildResponder(tracking: tracking);
      addTearDown(cubit.close);
      addTearDown(tracking.dispose);
      await settle(50);

      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();
      expect(tracking.responseWrites, 1);

      // Staff refreshes: new identity, old answer cleared.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      tracking.seed(pendingSeed('emp-1'));
      tracking.emit('emp-1');
      await settle();

      expect(tracking.responseWrites, 2);
      expect(tracking.current('emp-1')!.status, LocationRequest.responded);
    });
  });
}

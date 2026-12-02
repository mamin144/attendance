import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';

import 'fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit, testEmployee, testSite;

/// Phase 2 cubit tests: refresh, check-in/out, guards, no-sites.
/// Platform permission APIs are bypassed via [TestAttendanceCubit];
/// positions come from [MockGeolocator] helpers; backend is in-memory.
void main() {
  TestAttendanceCubit buildCubit({
    FakeAttendanceService? service,
    double lat = 30.0507,
    double lng = 31.2489,
    bool ready = true,
  }) {
    final svc = service ?? FakeAttendanceService();
    return TestAttendanceCubit(
      attendanceService: svc,
      currentUser: testEmployee(),
      positionProvider: () async => MockGeolocator.positionAt(lat, lng),
      ready: ready,
    );
  }

  // The header badge (and the drawer) must follow the NETWORK, not the
  // clock. It previously read `isOnline`, which means "checked in and not
  // checked out" — so a fully connected phone showed "Offline" the moment
  // the employee checked out.
  group('connectivity badge state', () {
    test('isConnected is independent of clock-in state', () async {
      final cubit = buildCubit();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Online device, nobody clocked in.
      expect(cubit.state.isConnected, isTrue);
      expect(cubit.state.isOnline, isFalse);

      await cubit.checkIn();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Clocked in: the historical getter flips, the network flag does not.
      expect(cubit.state.isOnline, isTrue);
      expect(cubit.state.isConnected, isTrue);

      await cubit.checkOut();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Clocked out again: `isOnline` false (old bug source), network true.
      expect(cubit.state.isOnline, isFalse);
      expect(cubit.state.isConnected, isTrue);

      await cubit.close();
    });
  });
  group('AttendanceCubit', () {
    test('refreshLocation sets matched site and distance', () async {
      final cubit = buildCubit();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-a');
      expect(cubit.state.distanceMeters, lessThan(5));
      expect(cubit.state.isWithinSiteRadius, isTrue);

      await cubit.close();
    });

    test('out-of-range position keeps nearest site for context', () async {
      final cubit = buildCubit(lat: 30.0600, lng: 31.2600);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-a');
      expect(cubit.state.isWithinSiteRadius, isFalse);

      await cubit.close();
    });

    test('checkIn success stores record and message', () async {
      final cubit = buildCubit();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.success);
      expect(cubit.state.todayRecord?.checkInSiteId, 'site-a');
      expect(cubit.state.todayRecord?.checkInSiteName, 'Site A');
      expect(cubit.state.hasCheckedInToday, isTrue);

      await cubit.close();
    });

    test('out-of-range checkIn emits error with nearest info', () async {
      final cubit = buildCubit(lat: 31.0000, lng: 32.0000);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.error);
      expect(cubit.state.errorMessage, contains('outside the allowed range'));
      expect(cubit.state.errorMessage, contains('Site A'));

      await cubit.close();
    });

    test('duplicate checkIn emits error', () async {
      final cubit = buildCubit();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkIn();
      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.error);
      expect(cubit.state.errorMessage, contains('Already checked in'));

      await cubit.close();
    });

    test('checkout without check-in emits error', () async {
      final cubit = buildCubit();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkOut();

      expect(cubit.state.status, AttendanceStatus.error);
      expect(cubit.state.errorMessage, contains('No check-in record'));

      await cubit.close();
    });

    test('full day flow: cross-site checkout keeps both snapshots', () async {
      final service = FakeAttendanceService(
        sites: [
          testSite(id: 'site-a', name: 'Site A', lat: 30.0000, lng: 31.0000),
          testSite(id: 'site-b', name: 'Site B', lat: 30.0100, lng: 31.0000),
        ],
      );
      var lat = 30.0000;
      const lng = 31.0000;
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(),
        positionProvider: () async => MockGeolocator.positionAt(lat, lng),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkIn();
      expect(cubit.state.todayRecord?.checkInSiteId, 'site-a');

      // Employee moves to site B, then checks out there.
      lat = 30.0100;
      await cubit.checkOut();

      expect(cubit.state.todayRecord?.checkOutSiteId, 'site-b');
      expect(cubit.state.todayRecord?.checkOutSiteName, 'Site B');
      // Check-in snapshot untouched by the cross-site checkout.
      expect(cubit.state.todayRecord?.checkInSiteId, 'site-a');
      expect(cubit.state.hasCheckedOutToday, isTrue);

      await cubit.close();
    });

    test('no active sites yields noSites state', () async {
      final service = FakeAttendanceService(sites: const []);
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(30.0507, 31.2489),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.status, AttendanceStatus.noSites);
      expect(cubit.state.errorMessage, contains('No active attendance sites'));

      await cubit.close();
    });

    test('denied readiness blocks action with permission state', () async {
      final cubit = buildCubit(ready: false);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.status, AttendanceStatus.permissionDenied);

      await cubit.checkIn();
      expect(cubit.state.status, AttendanceStatus.permissionDenied);
      expect(cubit.state.todayRecord, isNull);

      await cubit.close();
    });
  });
}

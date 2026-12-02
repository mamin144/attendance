import 'dart:async';

import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_attendance_service.dart'
    show
        FakeAttendanceService,
        TestAttendanceCubit,
        testEmployee,
        testSite;

/// Regression tests for the two halves of the "wrong site / stuck
/// out-of-range" bug:
///
/// 1. With several assigned sites the punch must land on the NEAREST one,
///    not on the first element of the list.
/// 2. An admin changing `assignedSiteIds` must take effect without a
///    re-login: the cubit watches the employee's own profile and re-runs
///    site resolution when (and only when) the list really changes.
void main() {
  // The employee stands exactly on the unassigned site-c pin; site-b is
  // ~200 m away and site-a ~2.2 km away. Restricting to the assigned list
  // must therefore pick site-b — proving both "nearest wins" and "filter
  // is applied".
  const employeeLat = 30.0200;
  const employeeLng = 31.0000;

  List<SiteModel> sites() => [
    testSite(
      id: 'site-a',
      name: 'Site A',
      lat: 30.0000,
      lng: 31.0000,
      radius: 500,
    ),
    testSite(
      id: 'site-b',
      name: 'Site B',
      lat: 30.0218,
      lng: 31.0000,
      radius: 500,
    ),
    testSite(id: 'site-c', name: 'Site C', lat: 30.0200, lng: 31.0000),
  ];

  group('nearest assigned site wins', () {
    test('picks nearest among assigned, ignores a closer unassigned site',
        () async {
      final service = FakeAttendanceService(
        sites: sites(),
      );
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(assignedSiteIds: const ['site-a', 'site-b']),
        positionProvider: () async =>
            MockGeolocator.positionAt(employeeLat, employeeLng),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-b');
      expect(cubit.state.isWithinSiteRadius, isTrue);

      await cubit.close();
    });

    test('an empty assignment means free choice (closest site overall)',
        () async {
      final service = FakeAttendanceService(
        sites: sites(),
      );
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(employeeLat, employeeLng),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-c');

      await cubit.close();
    });

    test('checkIn records the nearest assigned site', () async {
      final service = FakeAttendanceService(
        sites: sites(),
      );
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(assignedSiteIds: const ['site-a', 'site-b']),
        positionProvider: () async =>
            MockGeolocator.positionAt(employeeLat, employeeLng),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.success);
      expect(cubit.state.todayRecord?.checkInSiteId, 'site-b');
      expect(service.lastCheckInAllowedSiteIds, ['site-a', 'site-b']);

      await cubit.close();
    });
  });

  group('live profile assignment refresh', () {
    test('a new assignment re-resolves the site without a re-login',
        () async {
      final profiles = StreamController<UserModel>();
      addTearDown(profiles.close);

      final service = FakeAttendanceService(
        sites: sites(),
      );
      // Login-time snapshot: no assignment, so the cubit starts on the
      // free-choice nearest site (site-c).
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(employeeLat, employeeLng),
        selfProfileStream: profiles.stream,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-c');
      expect(cubit.state.isWithinSiteRadius, isTrue);

      // Admin binds the employee to site-b while the app is open.
      profiles.add(testEmployee(assignedSiteIds: const ['site-b']));
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Site resolution re-ran against the fresh list.
      expect(cubit.state.matchedSite?.id, 'site-b');
      expect(cubit.state.isWithinSiteRadius, isTrue);

      // The punch uses the refreshed list, not the login-time snapshot
      // (`testEmployee().assignedSiteIds` is empty, which would have kept
      // the free-choice resolution on site-c).
      await cubit.checkIn();
      expect(cubit.state.todayRecord?.checkInSiteId, 'site-b');
      expect(service.lastCheckInAllowedSiteIds, ['site-b']);

      await cubit.close();
    });

    test('an unrelated profile write does not re-read the GPS', () async {
      final profiles = StreamController<UserModel>();
      addTearDown(profiles.close);

      var positionReads = 0;
      final service = FakeAttendanceService(
        sites: sites(),
      );
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(assignedSiteIds: const ['site-b']),
        positionProvider: () async {
          positionReads++;
          return MockGeolocator.positionAt(employeeLat, employeeLng);
        },
        selfProfileStream: profiles.stream,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final readsAfterInit = positionReads;
      expect(cubit.state.matchedSite?.id, 'site-b');

      // Same assignment, different mutable field: nothing to recompute.
      profiles.add(
        UserModel(
          uid: 'emp-1',
          name: 'Test Employee Renamed',
          email: 'emp@mycompany.com',
          phoneNumber: '01000000002',
          title: 'Junior',
          department: 'Sales',
          role: 'employee',
          createdAt: testEmployee().createdAt,
          assignedSiteIds: const ['site-b'],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(positionReads, readsAfterInit);
      expect(cubit.state.matchedSite?.id, 'site-b');

      await cubit.close();
    });

    test('unassignment widens the selection again', () async {
      final profiles = StreamController<UserModel>();
      addTearDown(profiles.close);

      final service = FakeAttendanceService(
        sites: sites(),
      );
      final cubit = TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(assignedSiteIds: const ['site-b']),
        positionProvider: () async =>
            MockGeolocator.positionAt(employeeLat, employeeLng),
        selfProfileStream: profiles.stream,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.matchedSite?.id, 'site-b');

      profiles.add(testEmployee());
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Free choice again => the closest site overall is site-c.
      expect(cubit.state.matchedSite?.id, 'site-c');

      await cubit.close();
    });
  });
}

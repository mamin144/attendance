import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/tracking/cubit/tracking_cubit.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/auth/model/user_model.dart';

import '../../auth/fake_auth_service.dart' show FakeAuthService, testAuthUser;
import 'fake_tracking_service.dart' show FakeTrackingService;

/// Phase 4 cubit tests: directory, dept filtering, request flow,
/// expiry, and error paths.
void main() {
  FakeAuthService directory() => FakeAuthService(
    users: [
      testAuthUser(uid: 'emp-1'),
      testAuthUser(uid: 'emp-2'),
    ],
  );

  TrackingCubit buildCubit({
    FakeTrackingService? tracking,
    FakeAuthService? auth,
    String role = 'admin',
    String uid = 'admin-1',
  }) {
    return TrackingCubit(
      trackingService: tracking ?? FakeTrackingService(),
      authService: auth ?? directory(),
      currentUser: testAuthUser(role: role, uid: uid),
    );
  }

  group('TrackingCubit', () {
    test('admin sees everyone; manager sees own department', () async {
      final auth = FakeAuthService(
        users: [
          testAuthUser(uid: 's1'),
          testAuthUser(uid: 's2'),
        ],
      );
      final adminCubit = TrackingCubit(
        trackingService: FakeTrackingService(),
        authService: auth,
        currentUser: testAuthUser(role: 'admin', uid: 'a'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(adminCubit.state.users.length, 2);
      expect(
        adminCubit.state.visibleUsersFor(adminCubit.currentUser).length,
        2,
      );
      await adminCubit.close();

      // Manager of Sales sees Sales users only (all seeded are Sales).
      final mgrCubit = TrackingCubit(
        trackingService: FakeTrackingService(),
        authService: auth,
        currentUser: testAuthUser(role: 'manager', uid: 'm'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(mgrCubit.state.visibleUsersFor(mgrCubit.currentUser).length, 2);
      await mgrCubit.close();

      // Employee sees nothing (denied at view level too).
      final empCubit = buildCubit(role: 'employee', uid: 'emp-1');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(empCubit.state.visibleUsersFor(empCubit.currentUser), isEmpty);
      await empCubit.close();
    });

    test('request flow updates the map', () async {
      final tracking = FakeTrackingService();
      final cubit = buildCubit(tracking: tracking);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.refreshRequests();
      expect(cubit.state.requests['emp-1'], isNull);

      await cubit.requestLocation('emp-1');
      // Watch-one + refresh propagate the pending request.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(cubit.state.requests['emp-1']?.status, LocationRequest.pending);

      await cubit.close();
      await tracking.dispose();
    });

    test('manager cannot request outside department', () async {
      UserModel itUser(String uid) => UserModel(
        uid: uid,
        name: 'User $uid',
        email: '$uid@mycompany.com',
        phoneNumber: '01000000001',
        title: 'Engineer',
        department: 'IT',
        role: 'employee',
        createdAt: Timestamp.now(),
      );
      final tracking = FakeTrackingService();
      final cubit = TrackingCubit(
        trackingService: tracking,
        authService: FakeAuthService(
          users: [
            testAuthUser(uid: 'emp-1'),
            itUser('it-1'),
          ],
        ),
        currentUser: testAuthUser(role: 'manager', uid: 'm'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // Manager (Sales) sees only Sales; requesting IT is denied by the
      // client gate before any write happens.
      expect(
        cubit.state.visibleUsersFor(cubit.currentUser).map((u) => u.uid),
        contains('emp-1'),
      );
      expect(
        cubit.state.visibleUsersFor(cubit.currentUser).map((u) => u.uid),
        isNot(contains('it-1')),
      );
      await cubit.requestLocation('it-1');

      expect(cubit.state.status, TrackingStatus.error);
      expect(cubit.state.errorMessage, contains('not allowed'));
      expect(tracking.current('it-1'), isNull);

      await cubit.close();
      await tracking.dispose();
    });

    test('expire flow marks expired', () async {
      final tracking = FakeTrackingService();
      final cubit = buildCubit(tracking: tracking);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.requestLocation('emp-1');
      await cubit.expireRequest('emp-1');
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.requests['emp-1']?.status, LocationRequest.expired);

      await cubit.close();
      await tracking.dispose();
    });

    test('directory failure surfaces error', () async {
      final cubit = TrackingCubit(
        trackingService: FakeTrackingService(),
        authService: FakeAuthService(failWith: Exception('down')),
        currentUser: testAuthUser(role: 'admin', uid: 'a'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.status, TrackingStatus.error);

      await cubit.close();
    });

    test('refresh failure surfaces error without losing directory', () async {
      final auth = directory();
      final cubit = TrackingCubit(
        trackingService: FakeTrackingService(failWith: Exception('down')),
        authService: auth,
        currentUser: testAuthUser(role: 'admin', uid: 'a'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(cubit.state.users.length, 2);

      await cubit.refreshRequests();

      expect(cubit.state.status, TrackingStatus.error);
      expect(cubit.state.users.length, 2);

      await cubit.close();
    });
  });
}

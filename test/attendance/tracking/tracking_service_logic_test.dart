import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import 'fake_tracking_service.dart' show FakeTrackingService;

/// Phase 4 tests: request lifecycle, identity-keyed idempotency,
/// expiry, and staff authorization mirror (rules enforce for real).
void main() {
  FakeTrackingService service() => FakeTrackingService();

  group('request lifecycle', () {
    test('pending → responded with GeoPoint + timestamp', () async {
      final svc = service();
      final admin = testAuthUser(role: 'admin', uid: 'admin-1');

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      var doc = svc.current('emp-1')!;
      expect(doc.status, LocationRequest.pending);
      expect(doc.requestedBy, 'admin-1');
      expect(doc.requestedAt, isNotNull);
      expect(doc.lastKnownLocation, isNull);

      final key = doc.requestedAt!;
      final accepted = await svc.respondToRequest(
        employeeId: 'emp-1',
        requestedAtKey: key,
        location: const GeoPoint(30.05, 31.24),
      );

      expect(accepted, isTrue);
      doc = svc.current('emp-1')!;
      expect(doc.status, LocationRequest.responded);
      expect(doc.lastKnownLocation!.latitude, 30.05);
      expect(doc.respondedAt, isNotNull);
      expect(svc.responseWrites, 1);
    });

    test('second response to same request is a no-op', () async {
      final svc = service();
      final admin = testAuthUser(role: 'admin', uid: 'admin-1');

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      final key = svc.current('emp-1')!.requestedAt!;
      const loc = GeoPoint(30.05, 31.24);

      expect(
        await svc.respondToRequest(
          employeeId: 'emp-1',
          requestedAtKey: key,
          location: loc,
        ),
        isTrue,
      );
      expect(
        await svc.respondToRequest(
          employeeId: 'emp-1',
          requestedAtKey: key,
          location: const GeoPoint(30.06, 31.25),
        ),
        isFalse,
      );
      expect(svc.responseWrites, 1);
      // First answer preserved, not overwritten.
      expect(svc.current('emp-1')!.lastKnownLocation, loc);
    });

    test('stale key after refresh is rejected', () async {
      final svc = service();
      final admin = testAuthUser(role: 'admin', uid: 'admin-1');

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      final oldKey = svc.current('emp-1')!.requestedAt!;
      // Small delay so server timestamps differ.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      final newKey = svc.current('emp-1')!.requestedAt!;
      expect(newKey.isAfter(oldKey), isTrue);

      // A response meant for the previous request is refused.
      expect(
        await svc.respondToRequest(
          employeeId: 'emp-1',
          requestedAtKey: oldKey,
          location: const GeoPoint(30.05, 31.24),
        ),
        isFalse,
      );
      expect(svc.responseWrites, 0);
      expect(svc.current('emp-1')!.status, LocationRequest.pending);
    });

    test('refresh clears the stale response', () async {
      final svc = service();
      final admin = testAuthUser(role: 'admin', uid: 'admin-1');

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      final key = svc.current('emp-1')!.requestedAt!;
      await svc.respondToRequest(
        employeeId: 'emp-1',
        requestedAtKey: key,
        location: const GeoPoint(30.05, 31.24),
      );
      expect(svc.current('emp-1')!.status, LocationRequest.responded);

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      final refreshed = svc.current('emp-1')!;
      expect(refreshed.status, LocationRequest.pending);
      expect(refreshed.lastKnownLocation, isNull);
      expect(refreshed.respondedAt, isNull);
    });

    test('pending → expired, and expired is terminal', () async {
      final svc = service();
      final admin = testAuthUser(role: 'admin', uid: 'admin-1');

      await svc.requestLocation(
        employeeId: 'emp-1',
        targetDepartment: 'Sales',
        requester: admin,
      );
      expect(
        await svc.expireRequest(
          employeeId: 'emp-1',
          targetDepartment: 'Sales',
          requester: admin,
        ),
        isTrue,
      );
      expect(svc.current('emp-1')!.status, LocationRequest.expired);

      // Late response to an expired request is refused.
      expect(
        await svc.respondToRequest(
          employeeId: 'emp-1',
          requestedAtKey: svc.current('emp-1')!.requestedAt!,
          location: const GeoPoint(30.05, 31.24),
        ),
        isFalse,
      );
      // Expiring twice is a no-op.
      expect(
        await svc.expireRequest(
          employeeId: 'emp-1',
          targetDepartment: 'Sales',
          requester: admin,
        ),
        isFalse,
      );
    });

    test('missing request responds false (no crash)', () async {
      final svc = service();
      expect(
        await svc.respondToRequest(
          employeeId: 'ghost',
          requestedAtKey: DateTime.now(),
          location: const GeoPoint(0, 0),
        ),
        isFalse,
      );
      expect(
        await svc.expireRequest(
          employeeId: 'ghost',
          targetDepartment: 'Sales',
          requester: testAuthUser(role: 'admin', uid: 'admin-1'),
        ),
        isFalse,
      );
      expect(await svc.getRequest('ghost'), isNull);
    });
  });

  group('staff authorization mirror', () {
    test('manager own department allowed', () {
      expect(
        () => TrackingService.checkStaffAllowed(
          requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
          targetDepartment: 'Sales',
        ),
        returnsNormally,
      );
    });

    test('manager other department denied', () {
      expect(
        () => TrackingService.checkStaffAllowed(
          requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
          targetDepartment: 'IT',
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('employee denied', () {
      expect(
        () => TrackingService.checkStaffAllowed(
          requester: testAuthUser(role: 'employee'),
          targetDepartment: 'Sales',
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('unauthorized request writes nothing', () async {
      final svc = service();
      expect(
        () => svc.requestLocation(
          employeeId: 'emp-1',
          targetDepartment: 'Sales',
          requester: testAuthUser(role: 'employee'),
        ),
        throwsA(isA<AppException>()),
      );
      expect(svc.current('emp-1'), isNull);
    });
  });
}

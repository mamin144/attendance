import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';

import 'fake_attendance_service.dart'
    show FakeAttendanceService, testEmployee, testSite;

/// Phase 2 unit tests: guards, site snapshots, cross-site checkout,
/// record compatibility. Service flow runs against the in-memory fake,
/// which mirrors production semantics; pure guards run against the REAL
/// static production helpers.
void main() {
  AttendanceRecord checkedInRecord() => AttendanceRecord(
    id: 'emp-1_x',
    userId: 'emp-1',
    userName: 'Test Employee',
    department: 'Sales',
    date: DateTime(2026, 1, 1),
    checkInTime: DateTime(2026, 1, 1, 9),
    checkInSiteId: 'site-a',
    checkInSiteName: 'Site A',
    status: 'present',
    createdAt: DateTime(2026, 1, 1, 9),
  );

  group('pure guards (production statics)', () {
    test('duplicate check-in throws', () {
      expect(
        () => AttendanceService.ensureNoDuplicateCheckIn(checkedInRecord()),
        throwsA(isA<AppException>()),
      );
    });

    test('no duplicate when no record or no check-in time', () {
      expect(
        () => AttendanceService.ensureNoDuplicateCheckIn(null),
        returnsNormally,
      );
      final notCheckedIn = AttendanceRecord(
        id: 'emp-1_y',
        userId: 'emp-1',
        userName: 'Test Employee',
        department: 'Sales',
        date: DateTime(2026, 1, 1),
        createdAt: DateTime(2026, 1, 1, 9),
      );
      expect(
        () => AttendanceService.ensureNoDuplicateCheckIn(notCheckedIn),
        returnsNormally,
      );
    });

    test('checkout without check-in throws', () {
      expect(
        () => AttendanceService.ensureCanCheckOut(null),
        throwsA(isA<AppException>()),
      );
    });

    test('double checkout throws', () {
      final done = checkedInRecord().copyWith(
        checkOutTime: DateTime(2026, 1, 1, 17),
      );
      expect(
        () => AttendanceService.ensureCanCheckOut(done),
        throwsA(isA<AppException>()),
      );
    });

    test('valid checkout passes guard', () {
      expect(
        () => AttendanceService.ensureCanCheckOut(checkedInRecord()),
        returnsNormally,
      );
    });
  });

  group('check-in snapshots (fake backend, production semantics)', () {
    test('check-in stores checkIn site snapshot + department', () async {
      final service = FakeAttendanceService();
      final user = testEmployee();

      final record = await service.checkIn(
        user: user,
        location: const GeoPoint(30.0507, 31.2489),
      );

      expect(record.checkInSiteId, 'site-a');
      expect(record.checkInSiteName, 'Site A');
      expect(record.department, 'Sales');
      expect(record.checkInVerified, isFalse);
      expect(
        record.checkInVerification.state,
        AttendanceVerificationState.notAttempted,
      );
      expect(record.status, 'present');
      expect(record.distanceFromOffice, lessThan(5));
    });

    test('duplicate check-in rejected', () async {
      final service = FakeAttendanceService();
      final user = testEmployee();
      final loc = const GeoPoint(30.0507, 31.2489);

      await service.checkIn(user: user, location: loc);
      expect(
        () => service.checkIn(user: user, location: loc),
        throwsA(isA<Exception>()),
      );
    });

    test('checkout without check-in rejected', () async {
      final service = FakeAttendanceService();

      expect(
        () => service.checkOut(
          user: testEmployee(),
          location: const GeoPoint(30.0507, 31.2489),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('cross-site checkout preserves check-in snapshot', () async {
      final service = FakeAttendanceService(
        sites: [
          testSite(id: 'site-a', name: 'Site A', lat: 30.0000, lng: 31.0000),
          testSite(id: 'site-b', name: 'Site B', lat: 30.0100, lng: 31.0000),
        ],
      );
      final user = testEmployee();

      final inRecord = await service.checkIn(
        user: user,
        location: const GeoPoint(30.0000, 31.0000),
      );
      expect(inRecord.checkInSiteId, 'site-a');

      // Check out at site B's door: nearest is B, independent of A.
      final outRecord = await service.checkOut(
        user: user,
        location: const GeoPoint(30.0100, 31.0000),
      );

      expect(outRecord.checkOutSiteId, 'site-b');
      expect(outRecord.checkOutSiteName, 'Site B');
      // Check-in snapshot untouched by the cross-site checkout.
      expect(outRecord.checkInSiteId, 'site-a');
      expect(outRecord.checkInSiteName, 'Site A');
      expect(outRecord.checkOutTime, isNotNull);
      expect(outRecord.checkOutVerified, isFalse);
      expect(
        outRecord.checkOutVerification.state,
        AttendanceVerificationState.notAttempted,
      );
    });

    test('out-of-range check-in rejected with nearest info', () async {
      final service = FakeAttendanceService();

      expect(
        () => service.checkIn(
          user: testEmployee(),
          location: const GeoPoint(31.0000, 32.0000),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('outside the allowed range'),
          ),
        ),
      );
    });
  });

  group('record compatibility', () {
    test('toFirestore includes new snapshot fields', () {
      final map = checkedInRecord().toFirestore();

      expect(map['checkInSiteId'], 'site-a');
      expect(map['checkInSiteName'], 'Site A');
      expect(map.containsKey('checkOutSiteId'), isTrue);
      expect(map.containsKey('checkOutSiteName'), isTrue);
      // Legacy field retained for backward compatibility.
      expect(map.containsKey('distanceFromOffice'), isTrue);
    });

    test('copyWith preserves snapshots independently', () {
      final updated = checkedInRecord().copyWith(
        checkOutSiteId: 'site-b',
        checkOutSiteName: 'Site B',
      );

      expect(updated.checkInSiteId, 'site-a');
      expect(updated.checkOutSiteId, 'site-b');
    });
  });
}

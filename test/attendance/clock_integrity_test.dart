import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';

/// Clock-fraud regression tests.
///
/// The OS date/time setting is user-writable, so a device can lie about the
/// wall clock. The defence has two halves:
///   1. the app never sends a device-produced time for check-in/check-out —
///      it sends [FieldValue.serverTimestamp] and lets Firestore answer;
///   2. `firestore.rules` (`attendanceCreateOk` / `attendanceUpdateOk`)
///      rejects any write whose time is not within minutes of `request.time`,
///      pins `date` to the day `request.time` falls in, and lets a check-out
///      touch only the check-out fields.
///
/// The rules half cannot run in a Dart test, so these tests pin the client
/// half and, critically, pin the client's write keys to the rules allowlist
/// so the two halves cannot drift apart.
AttendanceRecord _record({DateTime? date}) => AttendanceRecord(
  id: 'emp-1_1770000000000',
  userId: 'emp-1',
  userName: 'Test Employee',
  department: 'Sales',
  date: date ?? DateTime(2026, 10, 6),
  checkInTime: DateTime(2026, 10, 6, 9),
  checkInLocation: const GeoPoint(30.0507, 31.2489),
  checkInSiteId: 'site-a',
  checkInSiteName: 'Site A',
  distanceFromOffice: 12.5,
  status: 'present',
  createdAt: DateTime(2026, 10, 6, 9),
);

void main() {
  group('checkInWriteMap', () {
    test('sends no device-produced time for check-in', () {
      final map = AttendanceService.checkInWriteMap(_record());

      expect(map['checkInTime'], equals(FieldValue.serverTimestamp()));
      expect(map['createdAt'], equals(FieldValue.serverTimestamp()));
      // Must not be a client-chosen Timestamp — that is the whole fix.
      expect(map['checkInTime'], isNot(isA<Timestamp>()));
      expect(map['createdAt'], isNot(isA<Timestamp>()));
    });

    test('a tampered device clock cannot move the recorded times', () {
      // Attacker sets the phone to yesterday/tomorrow before checking in.
      for (final tampered in [
        DateTime(2026, 10, 5, 23, 59),
        DateTime(2026, 10, 7, 0, 1),
        DateTime(2020, 1, 1, 12),
      ]) {
        final map = AttendanceService.checkInWriteMap(_record(date: tampered));

        // `date` is the only device-derived claim left; the rules pin it to
        // the day request.time falls in and reject anything else.
        expect((map['date'] as Timestamp).toDate(), tampered);
        expect(map['checkInTime'], equals(FieldValue.serverTimestamp()));
        expect(map['createdAt'], equals(FieldValue.serverTimestamp()));
      }
    });

    test('keeps every record field and starts unchecked-out', () {
      final map = AttendanceService.checkInWriteMap(_record());

      expect(map['userId'], 'emp-1');
      expect(map['status'], 'present');
      expect(map['checkInVerified'], isFalse);
      expect(map['checkOutTime'], isNull);
      expect(map['checkOutLocation'], isNull);
      // Round-trips to the model: nothing in toFirestore() is dropped.
      expect(map.keys.toSet(), containsAll(_record().toFirestore().keys));
    });
  });

  group('checkOutWriteMap', () {
    test('writes exactly the keys firestore.rules allows', () {
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.05, 31.24),
        photoUrl: 'https://example.com/out.jpg',
        siteId: 'site-b',
        siteName: 'Site B',
      );

      // attendanceUpdateOk() is
      //   diff().affectedKeys().hasOnly([...])
      // so a single extra or missing key would reject every check-out.
      expect(
        map.keys.toList(),
        AttendanceService.checkOutWriteKeys,
        reason:
            'The client write keys must match the firestore.rules '
            'attendanceUpdateOk allowlist exactly.',
      );
      expect(map.keys.toSet(), {
        'checkOutTime',
        'checkOutLocation',
        'checkOutPhotoUrl',
        'checkOutSiteId',
        'checkOutSiteName',
        'checkOutVerified',
        // Mandatory-update floor stamp (firestore.rules clientBuildOk).
        'checkOutClientBuild',
        // On-device face result (firestore.rules faceFieldsOk).
        'checkOutFaceMethod',
        'checkOutFaceScore',
      });
    });

    test('never rewrites the check-in side', () {
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.05, 31.24),
        photoUrl: null,
        siteId: 'site-a',
        siteName: 'Site A',
      );

      for (final frozen in [
        'checkInTime',
        'date',
        'createdAt',
        'userId',
        'status',
        'checkInVerified',
        'distanceFromOffice',
      ]) {
        expect(
          map.containsKey(frozen),
          isFalse,
          reason: '$frozen must be immutable after check-in.',
        );
      }
    });

    test('check-out time is server-stamped, not device time', () {
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.05, 31.24),
        photoUrl: null,
        siteId: 'site-a',
        siteName: 'Site A',
      );

      expect(map['checkOutTime'], equals(FieldValue.serverTimestamp()));
      expect(map['checkOutVerified'], isFalse);
    });
  });

  group('ensureClockSane (on-device NTP guard)', () {
    final realProbe = AttendanceService.clockProbe;
    tearDown(() => AttendanceService.clockProbe = realProbe);

    test('passes when the clock agrees with real time', () async {
      AttendanceService.clockProbe = () async => 30 * 1000;
      await expectLater(AttendanceService.ensureClockSane(), completes);
    });

    test('rejects a clock set two days ahead (the day-8 attack)', () async {
      AttendanceService.clockProbe = () async => -2 * 24 * 3600 * 1000;
      await expectLater(
        AttendanceService.ensureClockSane(),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            AttendanceService.clockMismatchMessage,
          ),
        ),
      );
    });

    test('rejects a clock set three days behind', () async {
      AttendanceService.clockProbe = () async => 3 * 24 * 3600 * 1000;
      await expectLater(
        AttendanceService.ensureClockSane(),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            AttendanceService.clockMismatchMessage,
          ),
        ),
      );
    });

    test('rejects a 15-minute skew either way', () async {
      AttendanceService.clockProbe = () async => 15 * 60 * 1000;
      await expectLater(
        AttendanceService.ensureClockSane(),
        throwsA(isA<AppException>()),
      );
      AttendanceService.clockProbe = () async => -15 * 60 * 1000;
      await expectLater(
        AttendanceService.ensureClockSane(),
        throwsA(isA<AppException>()),
      );
    });

    test(
      'fails open when NTP is unreachable (rules stay the backstop)',
      () async {
        AttendanceService.clockProbe = () =>
            throw const SocketException('no network');
        await expectLater(AttendanceService.ensureClockSane(), completes);
      },
    );
  });

  group('isRulesRejection', () {
    test('recognises a rules rejection', () {
      expect(
        AttendanceService.isRulesRejection(
          Exception('[firebase_firestore/permission-denied] ...'),
        ),
        isTrue,
      );
      expect(
        AttendanceService.isRulesRejection(
          'FirebaseException [permission-denied]: Missing or insufficient '
          'permissions.',
        ),
        isTrue,
      );
    });

    test('ignores unrelated errors', () {
      expect(AttendanceService.isRulesRejection(Exception('boom')), isFalse);
      expect(
        AttendanceService.isRulesRejection(
          Exception('[firebase_firestore/unavailable] network down'),
        ),
        isFalse,
      );
    });
  });

  /// WP-02: `checkInVerified`/`checkOutVerified` mean face verification only.
  /// No active path may produce `true`, and the legacy boolean is never
  /// upgraded into a verification claim.
  group('verification honesty (WP-02)', () {
    AttendanceRecord noPunches() => AttendanceRecord(
      id: 'emp-1_plain',
      userId: 'emp-1',
      userName: 'Test Employee',
      department: 'Sales',
      date: DateTime(2026, 10, 6),
      status: 'present',
      createdAt: DateTime(2026, 10, 6, 9),
    );

    test('check-in payload never claims face verification', () {
      expect(
        AttendanceService.checkInWriteMap(_record())['checkInVerified'],
        isFalse,
      );
    });

    test('check-out payload never claims face verification', () {
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.05, 31.24),
        photoUrl: null,
        siteId: 'site-a',
        siteName: 'Site A',
      );
      expect(map['checkOutVerified'], isFalse);
    });

    test('no active attendance writer hard-codes a true flag', () {
      // Source-level tripwire: a future edit that writes `true` anywhere in
      // the attendance feature must fail this test.
      final pattern = RegExp(
        r'''(checkInVerified|checkOutVerified)\s*['"]?\s*:\s*true''',
      );
      final offenders = <String>[
        for (final entity in Directory('lib/features/attendance')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')))
          if (pattern.hasMatch(entity.readAsStringSync())) entity.path,
      ];

      expect(
        offenders,
        isEmpty,
        reason: 'WP-02 forbids any true verification write.',
      );
    });

    test('verification defaults to unknown legacy with no method', () {
      const verification = AttendanceVerification();
      expect(
        verification.state,
        AttendanceVerificationState.unknownLegacy,
      );
      expect(verification.method, AttendanceVerificationMethod.none);
      expect(verification.isVerified, isFalse);
    });

    test('a persisted legacy true is not reinterpreted as verified', () {
      final legacy = noPunches().copyWith(
        checkInVerified: true,
        checkOutVerified: true,
      );
      expect(
        legacy.checkInVerification.state,
        AttendanceVerificationState.unknownLegacy,
      );
      expect(
        legacy.checkOutVerification.state,
        AttendanceVerificationState.unknownLegacy,
      );
      expect(legacy.checkInVerification.isVerified, isFalse);
      expect(legacy.checkOutVerification.isVerified, isFalse);
    });

    test('copyWith updates verification independently', () {
      final record = _record().copyWith(
        checkInVerification: const AttendanceVerification.notAttempted(),
      );
      expect(
        record.checkInVerification.state,
        AttendanceVerificationState.notAttempted,
      );
      expect(
        record.checkOutVerification.state,
        AttendanceVerificationState.unknownLegacy,
      );
    });

    test('local verification state is never serialized', () {
      final map = _record()
          .copyWith(
            checkInVerification: const AttendanceVerification.notAttempted(),
            checkOutVerification: const AttendanceVerification.notAttempted(),
          )
          .toFirestore();

      expect(map.containsKey('checkInVerification'), isFalse);
      expect(map.containsKey('checkOutVerification'), isFalse);
    });

    test('verified check-in requires a check-in time', () {
      expect(
        () => AttendanceService.ensureVerificationEvidenceSane(
          noPunches().copyWith(
            checkInVerification: const AttendanceVerification(
              state: AttendanceVerificationState.verified,
            ),
          ),
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('verified check-out requires a check-out time', () {
      expect(
        () => AttendanceService.ensureVerificationEvidenceSane(
          noPunches().copyWith(
            checkOutVerification: const AttendanceVerification(
              state: AttendanceVerificationState.verified,
            ),
          ),
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('legacy checkOutVerified true without a checkout is invalid', () {
      expect(
        () => AttendanceService.ensureVerificationEvidenceSane(
          noPunches().copyWith(checkOutVerified: true),
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('an honest not-attempted record passes the invariant', () {
      final record = AttendanceRecord(
        id: 'emp-1_honest',
        userId: 'emp-1',
        userName: 'Test Employee',
        department: 'Sales',
        date: DateTime(2026, 10, 6),
        checkInTime: DateTime(2026, 10, 6, 9),
        checkOutTime: DateTime(2026, 10, 6, 17),
        checkInVerified: false,
        checkOutVerified: false,
        checkInVerification: const AttendanceVerification.notAttempted(),
        checkOutVerification: const AttendanceVerification.notAttempted(),
        status: 'present',
        createdAt: DateTime(2026, 10, 6, 9),
      );

      expect(
        () => AttendanceService.ensureVerificationEvidenceSane(record),
        returnsNormally,
      );
    });
  });
}

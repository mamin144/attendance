import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';

/// Auth/authorization guards for the attendance write path.
///
/// Scope (per the current task): the security checks that must pass before
/// a check-in or check-out write reaches Firestore — the fresh device
/// binding guard (`ensureSessionStillBound`) and the pinned parity between
/// the client's write keys and `firestore.rules`.
///
/// The rules file itself cannot run in a Dart test, so the parity group
/// parses `firestore.rules` and asserts the client side matches it exactly.
class _FixedIdDevices extends DeviceIdentityProvider {
  _FixedIdDevices(this.id) : wrapAppException = false;

  /// `null` simulates an unreadable identity; when [wrapAppException] is
  /// true the failure is thrown as AppException (the production shape for
  /// "unsupported platform" / "empty android id"), otherwise as a plain
  /// exception (the shape for a plugin failure).
  _FixedIdDevices.unreadable({this.wrapAppException = false}) : id = null;

  final String? id;
  final bool wrapAppException;

  @override
  Future<DeviceIdentity> current() async {
    if (id != null) {
      return DeviceIdentity(id: id!, label: 'Test device');
    }
    if (wrapAppException) {
      throw AppException(
        message:
            'Could not read this device. Please contact your administrator.',
      );
    }
    throw StateError('device plugin failure');
  }
}

/// Parses `function <name>() { ... }` out of the rules text.
String _functionBody(String rules, String name) {
  final marker = 'function $name()';
  final start = rules.indexOf(marker);
  expect(start, isNonNegative, reason: '$marker missing in firestore.rules');
  final end = rules.indexOf('}', start);
  return rules.substring(start, end);
}

List<String> _hasOnlyNames(String body) {
  final i = body.indexOf('hasOnly(');
  expect(i, isNonNegative, reason: 'hasOnly(...) missing in: $body');
  final j = body.indexOf(')', i);
  final chunk = body.substring(i + 'hasOnly('.length, j);
  return RegExp("'([^']+)'").allMatches(chunk).map((m) => m.group(1)!).toList();
}

void main() {
  final rulesText = File('firestore.rules').readAsStringSync();

  group('ensureSessionStillBound (fresh-binding guard before punches)', () {
    late FakeFirebaseFirestore fs;
    late AttendanceService service;
    late int probeReads;
    late DocumentSnapshot<Map<String, dynamic>>? probeDoc;
    late Object? probeError;

    setUp(() {
      fs = FakeFirebaseFirestore();
      service = AttendanceService(firestore: fs);
      service.bindingIdentityOverride = _FixedIdDevices('android:abc123');
      probeReads = 0;
      probeDoc = null;
      probeError = null;
      service.bindingProbe = (uid) async {
        probeReads++;
        assert(uid == 'emp-1');
        if (probeError != null) throw probeError!;
        return probeDoc!;
      };
    });

    Future<void> seedBound(String? boundDeviceId) async {
      final data = <String, dynamic>{'name': 'Sara'};
      if (boundDeviceId != null) data['boundDeviceId'] = boundDeviceId;
      await fs.collection(AppConstants.usersCollection).doc('emp-1').set(data);
      probeDoc = await fs
          .collection(AppConstants.usersCollection)
          .doc('emp-1')
          .get();
    }

    test('matching binding passes and re-reads the live profile', () async {
      await seedBound('android:abc123');
      await expectLater(service.ensureSessionStillBound('emp-1'), completes);
      expect(probeReads, 1, reason: 'guard must re-read, never trust cache');
    });

    test('rebound elsewhere fails CLOSED with sessionInvalidated', () async {
      await seedBound('android:other');
      await expectLater(
        service.ensureSessionStillBound('emp-1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            SessionMessages.sessionInvalidated,
          ),
        ),
      );
    });

    test('admin-unbound (null) fails CLOSED', () async {
      await seedBound(null);
      await expectLater(
        service.ensureSessionStillBound('emp-1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            SessionMessages.sessionInvalidated,
          ),
        ),
      );
    });

    test('cleared binding (empty string) fails CLOSED like null', () async {
      await seedBound('');
      await expectLater(
        service.ensureSessionStillBound('emp-1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            SessionMessages.sessionInvalidated,
          ),
        ),
      );
    });

    test('missing user doc fails CLOSED (no profile, no punch)', () async {
      // The profile read succeeds but the document is absent: data() is
      // null so `bound` resolves to null → same closed behavior as an
      // admin unbind. A stale session must never punch on a vanished
      // profile.
      probeDoc = await fs
          .collection(AppConstants.usersCollection)
          .doc('ghost')
          .get();
      await expectLater(
        service.ensureSessionStillBound('emp-1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            SessionMessages.sessionInvalidated,
          ),
        ),
      );
    });

    test('unavailable profile read fails OPEN (backstop: rules)', () async {
      // A non-App infrastructure failure during the guard mirrors the
      // documented fail-open contract: the write proceeds and the
      // Firestore rules stay the enforcing backstop.
      probeError = StateError('offline / network flap');
      await expectLater(service.ensureSessionStillBound('emp-1'), completes);
      expect(probeReads, 1);
    });

    test(
      'probe AppException propagates verbatim (never sessionInvalidated)',
      () async {
        probeError = AppException(message: 'Profile read refused');
        Object err;
        try {
          await service.ensureSessionStillBound('emp-1');
          err = 'expected to throw';
        } catch (e) {
          err = e;
        }
        expect(err, isA<AppException>());
        expect((err as AppException).message, 'Profile read refused');
      },
    );

    test(
      'unreadable identity (AppException) fails CLOSED with its message',
      () async {
        // Current documented-in-code production shape: an unsupported
        // platform or empty android id throws AppException, which the guard
        // rethrows — i.e. the punch is refused with "Could not read this
        // device..." instead of proceeding blind.
        await seedBound('android:abc123');
        service.bindingIdentityOverride = _FixedIdDevices.unreadable(
          wrapAppException: true,
        );
        await expectLater(
          service.ensureSessionStillBound('emp-1'),
          throwsA(
            isA<AppException>().having(
              (e) => e.message,
              'message',
              contains('Could not read this device'),
            ),
          ),
        );
      },
    );

    test('unreadable identity (plain failure) fails OPEN', () async {
      // A plugin-level crash (non-AppException) follows the fail-open
      // contract: capture is not blocked, the rules remain the backstop.
      await seedBound('android:abc123');
      service.bindingIdentityOverride = _FixedIdDevices.unreadable();
      await expectLater(service.ensureSessionStillBound('emp-1'), completes);
    });

    test(
      'mock-only mode skips the guard entirely (no profile reads)',
      () async {
        AttendanceService.setMockOnlyMode(true);
        addTearDown(() => AttendanceService.setMockOnlyMode(false));
        service.bindingProbe = (uid) async {
          probeReads++;
          fail('mock-only mode must never read the profile');
        };
        await expectLater(service.ensureSessionStillBound('emp-1'), completes);
      },
    );
  });

  group('firestore.rules ⇄ attendance client (pinned parity)', () {
    test('attendanceUpdateOk allowlist == checked-in freeze policy', () {
      final allowed = _hasOnlyNames(
        _functionBody(rulesText, 'attendanceUpdateOk'),
      );

      // Ordering-sensitive on purpose: the write map builds keys in the
      // same sequence, and any extra/missing key rejects every check-out.
      expect(allowed, AttendanceService.checkOutWriteKeys);
    });

    test('check-out write map produces exactly the allowed keys', () {
      final map = AttendanceService.checkOutWriteMap(
        location: const GeoPoint(30.05, 31.24),
        photoUrl: null,
        siteId: 'site-a',
        siteName: 'Site A',
      );
      expect(
        map.keys.toSet(),
        _hasOnlyNames(_functionBody(rulesText, 'attendanceUpdateOk')).toSet(),
      );
      // timestamp sentinel: the rules reconcile against request.time.
      expect(map['checkOutTime'], equals(FieldValue.serverTimestamp()));
    });

    test('check-in write map keeps frozen fields server-stamped for '
        'attendanceCreateOk', () {
      final body = _functionBody(rulesText, 'attendanceCreateOk')
          // Comments must not confuse the requirement parse.
          .replaceAll(RegExp(r'//[^\n]*'), '')
          .replaceAll(RegExp(r'\s+'), ' ');
      final reqs = body.split('&&').map((s) => s.trim()).toList();

      // createdAt == request.time ⇔ the client sends serverTimestamp().
      expect(reqs, contains("d.get('createdAt', null) == request.time"));
      // Fresh records cannot arrive already checked out.
      expect(reqs, contains("d.get('checkOutTime', null) == null"));
    });

    test('attendance write gates pin identity + account state', () {
      // Extract the attendance match block (up to the next collection).
      final start = rulesText.indexOf('match /attendance/');
      final end = rulesText.indexOf('match /location_requests');
      final block = rulesText.substring(start, end);

      // Create + update both require an ACTIVE account (disabled users
      // cannot punch even with a live session) and a bound device for
      // non-admins.
      expect(block, contains('requesterIsActive()'));
      expect(block, contains('requesterIsBound()'));
      // Private-feature information: attendance is owner-or-department
      // readable, never open.
      expect(block, contains('resource.data.userId == requesterUid()'));
      // Deletion (attendance is evidence) is admin-only.
      expect(block, contains('isAdmin()'));
    });

    test('requesterIsBound means "binding exists in the profile"', () {
      final body = _functionBody(rulesText, 'requesterIsBound');
      expect(body, contains("get('boundDeviceId', null) != null"));
      expect(body, contains('requesterExists()'));
    });
  });
}

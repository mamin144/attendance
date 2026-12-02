import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_auth_service.dart' show testAuthUser;

/// Phase 3 unit tests: binding fields on the user model.
void main() {
  group('UserModel device binding fields', () {
    test('old users read as unbound (null-safe defaults)', () {
      final user = testAuthUser();

      expect(user.boundDeviceId, isNull);
      expect(user.boundDeviceLabel, isNull);
      expect(user.boundDeviceAt, isNull);
      expect(user.hasBoundDevice, isFalse);
    });

    test('toFirestore omits null binding keys (create-rule safe)', () {
      final map = testAuthUser().toFirestore();

      expect(map.containsKey('boundDeviceId'), isFalse);
      expect(map.containsKey('boundDeviceLabel'), isFalse);
      expect(map.containsKey('boundDeviceAt'), isFalse);
      // Core identity fields still present.
      expect(map['role'], 'employee');
      expect(map['department'], 'Sales');
    });

    test('toFirestore includes binding keys when bound', () {
      final map = testAuthUser(
        boundDeviceId: 'android:x',
        boundDeviceLabel: 'Pixel 8',
      ).toFirestore();

      expect(map['boundDeviceId'], 'android:x');
      expect(map['boundDeviceLabel'], 'Pixel 8');
      expect(map['boundDeviceAt'], isA<Timestamp>());
    });

    test('copyWith sets binding without touching identity', () {
      final bound = testAuthUser().copyWith(
        boundDeviceId: 'ios:y',
        boundDeviceLabel: 'iPhone',
        boundDeviceAt: Timestamp.now(),
      );

      expect(bound.hasBoundDevice, isTrue);
      expect(bound.uid, 'emp-1');
      expect(bound.role, 'employee');
      expect(bound.department, 'Sales');
    });

    test('copyWith without binding args preserves binding', () {
      final bound = testAuthUser(
        boundDeviceId: 'android:x',
        boundDeviceLabel: 'Pixel 8',
      );
      final same = bound.copyWith(isOnline: true);

      expect(same.boundDeviceId, 'android:x');
      expect(same.isOnline, isTrue);
    });
  });
}

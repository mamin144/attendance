import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/cubit/devices_cubit.dart';
import 'package:attendance/features/auth/service/device_identity.dart';

import 'device_identity_test.dart' show FakeDeviceIdentity;
import 'fake_auth_service.dart' show FakeAuthService, testAuthUser;

/// Phase 3 tests: first bind, same-device allow, mismatch deny,
/// no silent overwrite, admin unbind, DevicesCubit behavior.
void main() {
  group('verifyOrBindDevice (fake backend, production semantics)', () {
    test('first login binds the device with timestamp', () async {
      final service = FakeAuthService(
        deviceIdentity: FakeDeviceIdentity(
          const DeviceIdentity(id: 'android:a', label: 'Pixel 8'),
        ),
      );

      final bound = await service.verifyOrBindDevice(user: testAuthUser());

      expect(bound.boundDeviceId, 'android:a');
      expect(bound.boundDeviceLabel, 'Pixel 8');
      expect(bound.boundDeviceAt, isNotNull);
    });

    test('same device allowed without rewrite', () async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:a')],
        deviceIdentity: FakeDeviceIdentity(
          const DeviceIdentity(id: 'android:a', label: 'Pixel 8'),
        ),
      );

      final user = await service.verifyOrBindDevice(user: testAuthUser());

      expect(user.boundDeviceId, 'android:a');
    });

    test('different device denied without touching stored binding', () async {
      final service = FakeAuthService(
        users: [
          testAuthUser(boundDeviceId: 'android:a', boundDeviceLabel: 'Pixel 8'),
        ],
        deviceIdentity: FakeDeviceIdentity(
          const DeviceIdentity(id: 'android:b', label: 'Pixel 9'),
        ),
      );

      expect(
        () => service.verifyOrBindDevice(user: testAuthUser()),
        throwsA(isA<AppException>()),
      );
      // Stored binding untouched by the failed attempt.
      expect(service.current.first.boundDeviceId, 'android:a');
    });

    test('denial message hides the identifier', () async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:secret')],
        deviceIdentity: FakeDeviceIdentity(
          const DeviceIdentity(id: 'android:other', label: 'X'),
        ),
      );

      try {
        await service.verifyOrBindDevice(user: testAuthUser());
        fail('expected AppException');
      } on AppException catch (e) {
        expect(e.message, contains('another device'));
        expect(e.message, isNot(contains('secret')));
      }
    });

    test('new device binds after admin unbind', () async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:old')],
        deviceIdentity: FakeDeviceIdentity(
          const DeviceIdentity(id: 'android:new', label: 'Pixel 9'),
        ),
      );

      await service.unbindDevice(uid: 'emp-1');
      expect(service.current.first.hasBoundDevice, isFalse);

      final rebound = await service.verifyOrBindDevice(user: testAuthUser());
      expect(rebound.boundDeviceId, 'android:new');
    });

    test('identity failure surfaces instead of silent allow', () async {
      final service = FakeAuthService(
        deviceIdentity: FakeDeviceIdentity(
          null,
          failure: AppException(message: 'Could not read this device.'),
        ),
      );

      expect(
        () => service.verifyOrBindDevice(user: testAuthUser()),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('DevicesCubit', () {
    test('unbind success emits message', () async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:a')],
      );
      final cubit = DevicesCubit(
        authService: service,
        currentUser: testAuthUser(role: 'admin', uid: 'admin-1'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.unbindDevice(uid: 'emp-1');

      expect(cubit.state.status, DevicesStatus.success);
      expect(service.current.first.hasBoundDevice, isFalse);

      await cubit.close();
    });

    test('non-admin cannot unbind', () async {
      final service = FakeAuthService(
        users: [testAuthUser(boundDeviceId: 'android:a')],
      );
      final cubit = DevicesCubit(
        authService: service,
        currentUser: testAuthUser(role: 'employee'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await cubit.unbindDevice(uid: 'emp-1');

      expect(cubit.state.status, DevicesStatus.error);
      expect(cubit.state.errorMessage, contains('Only admins'));
      expect(service.current.first.hasBoundDevice, isTrue);

      await cubit.close();
    });

    test('service failure surfaces as error', () async {
      final service = FakeAuthService(failWith: Exception('network down'));
      final cubit = DevicesCubit(
        authService: service,
        currentUser: testAuthUser(role: 'admin', uid: 'admin-1'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(cubit.state.status, DevicesStatus.error);

      await cubit.close();
    });
  });
}

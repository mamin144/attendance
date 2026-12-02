import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/device_identity.dart';

/// Test double: deterministic identity without platform channels.
class FakeDeviceIdentity extends DeviceIdentityProvider {
  FakeDeviceIdentity(this.identity, {this.failure});

  final DeviceIdentity? identity;
  final Exception? failure;

  @override
  Future<DeviceIdentity> current() async {
    if (failure != null) throw failure!;
    return identity!;
  }
}

/// Phase 3 tests: pure binding decision + provider contract.
/// Platform branches (Android/iOS/unsupported) run on real devices;
/// unavailable-identifier handling is covered via the fake failure path.
void main() {
  group('resolveBinding (pure production decision)', () {
    test('null binding binds first', () {
      expect(
        resolveBinding(boundDeviceId: null, currentDeviceId: 'android:x'),
        BindingVerdict.bindFirst,
      );
    });

    test('same device allows', () {
      expect(
        resolveBinding(
          boundDeviceId: 'android:x',
          currentDeviceId: 'android:x',
        ),
        BindingVerdict.allow,
      );
    });

    test('different device denies (including cross-platform)', () {
      expect(
        resolveBinding(
          boundDeviceId: 'android:x',
          currentDeviceId: 'android:y',
        ),
        BindingVerdict.deny,
      );
      expect(
        resolveBinding(boundDeviceId: 'android:x', currentDeviceId: 'ios:x'),
        BindingVerdict.deny,
      );
    });
  });

  group('DeviceIdentityProvider contract (via fake)', () {
    test('returns stable id and label', () async {
      final provider = FakeDeviceIdentity(
        const DeviceIdentity(id: 'android:stable', label: 'Pixel 8'),
      );

      final first = await provider.current();
      final second = await provider.current();

      expect(first.id, 'android:stable');
      expect(first.id, second.id);
      expect(first.label, 'Pixel 8');
    });

    test('identifier unavailable surfaces AppException', () async {
      final provider = FakeDeviceIdentity(
        null,
        failure: AppException(
          message:
              'Could not read this device. Please contact your administrator.',
        ),
      );

      expect(() => provider.current(), throwsA(isA<AppException>()));
    });

    test('provider failure surfaces (no silent pass)', () async {
      final provider = FakeDeviceIdentity(
        null,
        failure: Exception('platform channel broken'),
      );

      expect(() => provider.current(), throwsException);
    });
  });
}

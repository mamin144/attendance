import 'package:attendance/core/firebase/firebase_emulator_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('firebase emulator config', () {
    test('disabled by default (dart-define absent/false)', () {
      expect(kUseFirebaseEmulator, isFalse);
      expect(isFirebaseEmulatorEnabledFromDefine(), isFalse);
    });

    test('explicit define parsing enables only for true', () {
      expect(isFirebaseEmulatorEnabledFromDefine(rawValue: 'true'), isTrue);
      expect(isFirebaseEmulatorEnabledFromDefine(rawValue: 'TRUE'), isTrue);
      expect(isFirebaseEmulatorEnabledFromDefine(rawValue: 'false'), isFalse);
      expect(isFirebaseEmulatorEnabledFromDefine(rawValue: ''), isFalse);
      expect(isFirebaseEmulatorEnabledFromDefine(rawValue: '1'), isFalse);
    });

    test('default emulator host/ports and host override resolution', () {
      expect(kFirebaseEmulatorHost, '127.0.0.1');
      expect(kFirebaseAuthEmulatorPort, 9099);
      expect(kFirebaseFirestoreEmulatorPort, 8080);
      expect(resolveFirebaseEmulatorHost(), '127.0.0.1');
      expect(resolveFirebaseEmulatorHost(rawValue: '192.168.0.206'),
          '192.168.0.206');
      expect(resolveFirebaseEmulatorHost(rawValue: ' 10.0.2.2 '), '10.0.2.2');
      expect(resolveFirebaseEmulatorHost(rawValue: ''), '127.0.0.1');
      expect(resolveFirebaseEmulatorHost(rawValue: '   '), '127.0.0.1');
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';
import 'package:attendance/features/attendance/security/cubit/mock_alerts_cubit.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import 'fake_mock_alert_service.dart';

/// Item 3 tests: mock-fraud alert pipeline and the admin screen's
/// controller. Storage itself is faked (same seam as tracking tests);
/// what is under test here is the CONTRACT: fire-and-forget submit,
/// immutable evidence, admin-only reads.
void main() {
  group('MockAlertModel', () {
    test('toFirestore stamps the server time and keeps the identity', () {
      final map = testAlert(accuracy: 8).toFirestore();

      expect(map['uid'], 'emp-1');
      expect(map['name'], 'Ahmed Employee');
      expect(map['department'], 'Sales');
      expect(map['latitude'], 30.0507);
      expect(map['isCheckIn'], isTrue);
      // Server clock, not a client-supplied DateTime.
      expect(map['reportedAt'], isNotNull);
      expect(map.containsKey('accuracy'), isTrue);
    });

    test('accuracy is omitted when null (rules allow both shapes)', () {
      final map = testAlert(accuracy: null).toFirestore();
      expect(map.containsKey('accuracy'), isFalse);
    });
  });

  group('MockAlertService contract (fake storage)', () {
    test('submit is fire-and-forget: a failure is swallowed', () async {
      final svc = FakeMockAlertService(failSubmit: true);
      // Must NOT throw — the rejection path depends on this.
      await svc.submit(testAlert());
      expect(svc.submitted, isEmpty);
    });

    test('successful submit stores the alert', () async {
      final svc = FakeMockAlertService();
      await svc.submit(testAlert());
      expect(svc.submitted, hasLength(1));
      expect(svc.submitted.first.uid, 'emp-1');
    });
  });

  group('MockAlertsCubit', () {
    MockAlertsCubit cubit(FakeMockAlertService service) =>
        MockAlertsCubit(service: service, currentUser: testAuthUser(role: 'admin'));

    test('admin load lists submitted alerts', () async {
      final svc = FakeMockAlertService();
      await svc.submit(testAlert());
      await svc.submit(testAlert(name: 'Sara Employee'));

      final c = cubit(svc);
      await c.load();

      expect(c.state.isLoading, isFalse);
      expect(c.state.alerts, hasLength(2));
      expect(c.state.errorMessage, isNull);
      c.close();
    });

    test('non-admin load is rejected with an error message', () async {
      final svc = FakeMockAlertService();
      await svc.submit(testAlert());

      final c = MockAlertsCubit(
        service: svc,
        currentUser: testAuthUser(role: 'employee'),
      );
      await c.load();

      expect(c.state.alerts, isEmpty);
      expect(c.state.errorMessage, isNotNull);
      c.close();
    });

    test('storage failure lands on the error state, not a crash', () async {
      final svc = FakeMockAlertService(failFetch: true);

      final c = cubit(svc);
      await c.load();

      expect(c.state.isLoading, isFalse);
      expect(c.state.alerts, isEmpty);
      expect(c.state.errorMessage, isNotNull);
      c.close();
    });

    test('alerts carry the fake-fix coordinates the device reported', () async {
      final svc = FakeMockAlertService();
      await svc.submit(
        testAlert(lat: 1.0, lng: 2.0, accuracy: 8.0),
      );

      final c = cubit(svc);
      await c.load();

      final alert = c.state.alerts.single;
      expect(alert.latitude, 1.0);
      expect(alert.longitude, 2.0);
      expect(alert.accuracy, 8.0);
      c.close();
    });
  });
}

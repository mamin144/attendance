import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/cubit/overtime_cubit.dart';
import 'package:attendance/features/overtime/cubit/overtime_state.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';
import 'package:attendance/features/overtime/service/overtime_service.dart';

import '../attendance/security/fake_mock_alert_service.dart';

/// Overtime punches follow the attendance mock-location policy: a mocked
/// fix writes nothing, shows no error, and files one admin alert.
class _RecordingOvertimeService extends OvertimeService {
  int resolveCalls = 0;
  int startCalls = 0;
  int endCalls = 0;

  @override
  Future<SiteMatch> resolveSite(Position pos) async {
    resolveCalls++;
    throw StateError('stop after trust check');
  }

  @override
  Future<OvertimeSession> start({
    required UserModel user,
    required Position position,
    SiteMatch? site,
    required String reason,
  }) async {
    startCalls++;
    throw StateError('must not write');
  }

  @override
  Future<OvertimeSession> end({
    required OvertimeSession session,
    required Position position,
    SiteMatch? site,
  }) async {
    endCalls++;
    throw StateError('must not write');
  }
}

final _user = UserModel(
  uid: 'emp',
  name: 'Emp',
  email: 'emp@example.com',
  phoneNumber: '',
  title: 'Engineer',
  department: 'IT',
  role: 'employee',
  createdAt: Timestamp.fromDate(DateTime(2026)),
);

final _session = OvertimeSession(
  id: 's1',
  userId: 'emp',
  userName: 'Emp',
  department: 'IT',
  date: DateTime(2026, 12, 1),
  startTime: DateTime(2026, 12, 1, 18),
  reason: 'Release',
  status: OvertimeStatus.inProgress,
  createdAt: DateTime(2026, 12, 1, 18),
);

class _Harness {
  _Harness(Position fix)
      : svc = _RecordingOvertimeService(),
        alerts = FakeMockAlertService() {
    cubit = OvertimeCubit(
      user: _user,
      service: svc,
      positionProvider: () async => fix,
      locationTrust: const LocationTrustEvaluator(mockSignalAvailable: true),
      mockAlertService: alerts,
    );
    addTearDown(cubit.close);
  }

  final _RecordingOvertimeService svc;
  final FakeMockAlertService alerts;
  late final OvertimeCubit cubit;
}

void main() {
  final mocked =
      MockGeolocator.positionAt(30.05, 31.24, accuracy: 5, isMocked: true);
  final genuine = MockGeolocator.positionAt(30.05, 31.24, accuracy: 5);

  test('mocked fix on start writes nothing, shows no error, files an alert',
      () async {
    final t = _Harness(mocked);
    await t.cubit.startOvertime(reason: 'Release');

    expect(t.svc.resolveCalls, 0);
    expect(t.svc.startCalls, 0);
    expect(t.cubit.state.status, OvertimeUiStatus.loaded);
    expect(t.cubit.state.errorMessage, isNull);
    expect(t.cubit.state.successMessage, isNull);
    expect(t.alerts.submitted, hasLength(1));
    expect(t.alerts.submitted.single.uid, 'emp');
    expect(t.alerts.submitted.single.isCheckIn, isTrue);
  });

  test('mocked fix on end writes nothing and files a check-out alert',
      () async {
    final t = _Harness(mocked);
    await t.cubit.endOvertime(_session);

    expect(t.svc.resolveCalls, 0);
    expect(t.svc.endCalls, 0);
    expect(t.cubit.state.errorMessage, isNull);
    expect(t.alerts.submitted.single.isCheckIn, isFalse);
  });

  test('genuine fix passes the trust check and files no alert', () async {
    final t = _Harness(genuine);
    await t.cubit.startOvertime(reason: 'Release');

    expect(t.svc.resolveCalls, 1);
    expect(t.alerts.submitted, isEmpty);
  });

  test('unusable fix is rejected with an error and no alert', () async {
    final t = _Harness(MockGeolocator.positionAt(200, 31.24, accuracy: 5));
    await t.cubit.startOvertime(reason: 'Release');

    expect(t.svc.resolveCalls, 0);
    expect(t.cubit.state.status, OvertimeUiStatus.error);
    expect(t.alerts.submitted, isEmpty);
  });
}

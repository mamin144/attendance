import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';
import 'package:attendance/features/attendance/security/service/mock_alert_service.dart';

/// In-memory stand-in for [MockAlertService] — same seam discipline as
/// [FakeTrackingService]: overrides the two touchpoints (submit/fetch)
/// and keeps a plain list so tests inspect exactly what was stored.
class FakeMockAlertService extends MockAlertService {
  FakeMockAlertService({this.failSubmit = false, this.failFetch = false})
    : super();

  final List<MockAlertModel> submitted = [];
  bool failSubmit;
  bool failFetch;

  @override
  Future<void> submit(MockAlertModel alert) async {
    if (failSubmit) {
      // Mirrors the production contract: a failed alert write is
      // swallowed, never thrown to the caller.
      return;
    }
    submitted.add(alert);
  }

  @override
  Future<List<MockAlertModel>> fetchRecent({int limit = 100}) async {
    if (failFetch) {
      // The real service maps any storage failure to AppException; the
      // cubit only needs *a* throw to land on its error state.
      throw StateError('firestore down');
    }
    return List.of(submitted);
  }
}

/// Builds a representative alert with sensible defaults for tests.
MockAlertModel testAlert({
  String uid = 'emp-1',
  String name = 'Ahmed Employee',
  double lat = 30.0507,
  double lng = 31.2489,
  double? accuracy,
  bool isCheckIn = true,
}) {
  return MockAlertModel(
    id: '',
    uid: uid,
    name: name,
    email: 'ahmed@company.test',
    department: 'Sales',
    jobTitle: 'Sales rep',
    latitude: lat,
    longitude: lng,
    accuracy: accuracy,
    isCheckIn: isCheckIn,
  );
}

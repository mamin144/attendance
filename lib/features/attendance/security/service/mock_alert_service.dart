import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';

/// Item 3 (WP-03): mock-location fraud logging.
///
/// Employee side: one fire-and-forget write per positively mocked fix.
/// Deliberately best-effort — a failed alert write must NEVER block or
/// alter the rejection the employee sees, so every failure is swallowed
/// here and the caller moves on.
///
/// Admin side: a bounded read of recent alerts for the alerts screen.
/// Firestore rules (once deployed) are the real gate: employees may only
/// create alerts about THEMSELVES; only admins may read/list; nobody
/// updates or deletes (audit evidence is immutable).
///
/// Follows existing service conventions: constructor injection, lazy
/// Firestore default (test seam), AppException mapping, no UI deps.
class MockAlertService {
  final FirebaseFirestore? _firestoreOverride;

  MockAlertService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference get _alerts =>
      _firestore.companyCollection(AppConstants.mockAlertsCollection);

  /// Records one fraud attempt. Fire-and-forget by contract: callers
  /// `unawaited` this and never branch on the outcome.
  Future<void> submit(MockAlertModel alert) async {
    try {
      await _alerts.add(alert.toFirestore());
    } catch (e) {
      // Best-effort evidence: swallow. The rejection path must not be
      // coupled to alert-delivery success.
    }
  }

  /// Newest-first page of recent alerts for the admin screen.
  Future<List<MockAlertModel>> fetchRecent({int limit = 100}) async {
    try {
      final snap = await _alerts
          .orderBy('reportedAt', descending: true)
          .limit(limit)
          .get();
      return snap.docs.map(MockAlertModel.fromFirestore).toList();
    } catch (e) {
      throw AppException(
        message: 'Failed to load mock-location alerts. '
            '${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }
}

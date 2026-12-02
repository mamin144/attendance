import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/auth/model/user_model.dart';

/// Service building daily/weekly/monthly attendance reports.
///
/// Query discipline (free-tier + index safety):
/// - Exactly ONE bounded read per report (single filter + limit; the
///   admin range case uses one single-field range — no composite index
///   needed anywhere), then client-side date filtering + aggregation.
/// - No listeners, no polling, no writes of any kind (reports and flags
///   are computed in memory via [ReportBuilder]).
///
/// Follows existing service conventions: constructor injection, lazy
/// Firestore default (test seam), AppException mapping, no UI deps.
class ReportsService {
  /// Explicit upper bound for every report query. The dataset is small
  /// (one record per user per day); pagination is deferred until this
  /// bound is actually hit, per YAGNI. Until then, a full page flags the
  /// report as possibly incomplete (queryTruncated) — the UI surfaces
  /// that instead of silently presenting partial data as complete.
  static const int reportPageLimit = 500;

  // Nullable override + lazy default (same seam as other services).
  final FirebaseFirestore? _firestoreOverride;

  ReportsService({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  /// Resolve who-may-see-what. Pure and unit-testable; Firestore rules
  /// enforce the same boundaries per document.
  ///
  /// - Admin: any scope (user, department, or everyone in range).
  /// - Manager: own department only (single-user targeting is rejected:
  ///   cross-user department membership cannot be proven client-side).
  /// - Employee: own uid only.
  static ReportScope resolveScope({
    required UserModel requester,
    String? userId,
    String? department,
  }) {
    if (requester.isAdmin) {
      if (userId != null) return ReportScope(userId: userId);
      if (department != null) return ReportScope(department: department);
      return const ReportScope.everyone();
    }
    if (requester.isManager) {
      if (department != null && department != requester.department) {
        throw AppException(
          message: 'Managers can only view their own department.',
        );
      }
      if (userId != null) {
        throw AppException(
          message: 'Managers use department reports, not user reports.',
        );
      }
      return ReportScope(department: requester.department);
    }
    if (userId != null && userId != requester.uid) {
      throw AppException(message: 'You can only view your own report.');
    }
    if (department != null) {
      throw AppException(message: 'You can only view your own report.');
    }
    return ReportScope(userId: requester.uid);
  }

  /// Daily report (the single calendar day containing [referenceDate]).
  ///
  /// Not a separate reporting system: it resolves the same scope, runs the
  /// same bounded query through [_buildScopedReport] and aggregates with
  /// the same [ReportBuilder]. Only the [ReportRange] differs, so the
  /// duplicate quarantine, anomaly detection and `queryTruncated` guard
  /// behave identically to week/month.
  Future<AttendanceReport> getDailyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) async {
    final range = ReportRange.dayOf(referenceDate ?? DateTime.now());
    return _buildScopedReport(
      requester: requester,
      userId: userId,
      department: department,
      range: range,
    );
  }

  /// Weekly report (Monday-start week containing [referenceDate]).
  Future<AttendanceReport> getWeeklyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) async {
    final range = ReportRange.weekOf(referenceDate ?? DateTime.now());
    return _buildScopedReport(
      requester: requester,
      userId: userId,
      department: department,
      range: range,
    );
  }

  /// Monthly report (calendar month containing [referenceDate]).
  Future<AttendanceReport> getMonthlyReport({
    required UserModel requester,
    String? userId,
    String? department,
    DateTime? referenceDate,
  }) async {
    final range = ReportRange.monthOf(referenceDate ?? DateTime.now());
    return _buildScopedReport(
      requester: requester,
      userId: userId,
      department: department,
      range: range,
    );
  }

  Future<AttendanceReport> _buildScopedReport({
    required UserModel requester,
    String? userId,
    String? department,
    required ReportRange range,
  }) async {
    final scope = resolveScope(
      requester: requester,
      userId: userId,
      department: department,
    );
    try {
      Query query = _firestore.companyCollection(AppConstants.attendanceCollection);
      if (scope.userId != null) {
        // Single equality filter: no composite index, bounded.
        query = query
            .where('userId', isEqualTo: scope.userId)
            .limit(reportPageLimit);
      } else if (scope.department != null) {
        // Single equality filter: no composite index, bounded.
        query = query
            .where('department', isEqualTo: scope.department)
            .limit(reportPageLimit);
      } else {
        // Admin-wide: single-field date range (same field twice is one
        // single-field index) + limit. No composite index needed.
        query = query
            .where(
              'date',
              isGreaterThanOrEqualTo: Timestamp.fromDate(range.start),
            )
            .where(
              'date',
              isLessThanOrEqualTo: Timestamp.fromDate(range.endOfDay),
            )
            .limit(reportPageLimit);
      }

      final snap = await query.get();
      final records = snap.docs
          .map((d) => AttendanceRecord.fromFirestore(d))
          .toList();
      // A full page means the dataset may extend past the cap — flag it
      // so the UI can say so instead of presenting a partial report as
      // complete (exact-500 is still "may be incomplete": safe side).
      final truncated = snap.docs.length == reportPageLimit;
      // Uniform client-side date filter (also covers the equality-filter
      // branches, which fetch-then-filter like the existing codebase).
      return ReportBuilder.build(
        records: records,
        range: range,
        queryTruncated: truncated,
      );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }
}

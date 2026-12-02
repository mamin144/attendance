import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

/// Day, week or month report period.
enum ReportPeriod { day, week, month }

/// Inclusive local-date range for a report.
///
/// Days are a single local midnight. Weeks run Monday 00:00 → Sunday 23:59
/// (local device time, matching the midnight-normalized `date` stored on
/// attendance records). Months are calendar months. Pure and
/// unit-testable.
class ReportRange extends Equatable {
  final ReportPeriod period;
  final DateTime start; // Inclusive, local midnight.
  final DateTime
  end; // Inclusive date (midnight); query upper bound is end-of-day.

  const ReportRange({
    required this.period,
    required this.start,
    required this.end,
  });

  static DateTime _midnight(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Single calendar day containing [reference].
  ///
  /// Same local-midnight convention as [weekOf]/[monthOf], so it reuses
  /// the stored attendance `date` field without any second day-boundary
  /// rule. [start] and [end] are the same instant, which makes the
  /// existing inclusive containment and end-of-day query bound work
  /// unchanged.
  static ReportRange dayOf(DateTime reference) {
    final day = _midnight(reference);
    return ReportRange(period: ReportPeriod.day, start: day, end: day);
  }

  /// Monday-start week containing [reference].
  static ReportRange weekOf(DateTime reference) {
    final start = _midnight(
      reference,
    ).subtract(Duration(days: reference.weekday - 1));
    return ReportRange(
      period: ReportPeriod.week,
      start: start,
      end: start.add(const Duration(days: 6)),
    );
  }

  /// Calendar month containing [reference].
  static ReportRange monthOf(DateTime reference) {
    final start = DateTime(reference.year, reference.month, 1);
    // Day 0 of next month == last day of this month (incl. leap February).
    final end = DateTime(reference.year, reference.month + 1, 0);
    return ReportRange(period: ReportPeriod.month, start: start, end: end);
  }

  /// Date-only containment (inclusive both ends).
  bool containsDate(DateTime date) {
    final day = _midnight(date);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  /// End-of-day bound for Firestore range queries (inclusive).
  DateTime get endOfDay =>
      DateTime(end.year, end.month, end.day, 23, 59, 59, 999);

  /// Human label, e.g. "Oct 18, 2026", "Mar 3 – 9, 2026" or "March 2026".
  String get label {
    if (period == ReportPeriod.month) {
      return DateFormat('MMMM y').format(start);
    }
    if (period == ReportPeriod.day) {
      return DateFormat('MMM d, y').format(start);
    }
    final sameMonth = start.month == end.month;
    final left = DateFormat('MMM d').format(start);
    final right = sameMonth
        ? DateFormat('d, y').format(end)
        : DateFormat('MMM d, y').format(end);
    return '$left – $right';
  }

  @override
  List<Object?> get props => [period, start, end];
}

/// Record-based summary. Counts are RECORD counts (not scheduled workdays:
/// the system has no shift/calendar concept, so "absent" is intentionally
/// NOT computed — see ReportBuilder docs). `late` counts records whose
/// stored status is 'late' (no writer sets it today, so expect 0: the
/// existing semantics are preserved, not redefined).
class ReportSummary extends Equatable {
  final int recordCount;
  final int present;
  final int late;
  final int totalMinutes;
  final int distinctUsers;

  const ReportSummary({
    required this.recordCount,
    required this.present,
    required this.late,
    required this.totalMinutes,
    required this.distinctUsers,
  });

  const ReportSummary.empty()
    : recordCount = 0,
      present = 0,
      late = 0,
      totalMinutes = 0,
      distinctUsers = 0;

  /// e.g. "12h 30m" or "45m".
  String get totalHoursDisplay {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '${minutes}m';
    return '${hours}h ${minutes}m';
  }

  @override
  List<Object?> get props => [
    recordCount,
    present,
    late,
    totalMinutes,
    distinctUsers,
  ];
}

/// One row of the detailed log.
class ReportDetail extends Equatable {
  final String recordId;
  final String userId;
  final String userName;
  final DateTime date;
  final DateTime? checkIn;
  final DateTime? checkOut;

  /// Whole minutes, null when incomplete (missing checkout) or invalid
  /// (checkout before check-in). Never negative, never guessed.
  final int? durationMinutes;

  final String? checkInSiteName;
  final String? checkOutSiteName;
  final String status;

  /// Coordinates carried for the in-memory travel analysis only
  /// (never persisted, never displayed as history).
  final GeoPoint? checkInLocation;
  final GeoPoint? checkOutLocation;

  /// Detective-only review marker (see ReportBuilder). Never blocks,
  /// never writes.
  final bool reviewFlag;
  final String? flagReason;

  /// True when another record for the same employee and attendance day
  /// was also fetched. Such groups are quarantined from aggregates
  /// (see ReportBuilder) but every row is preserved for review.
  final bool isDuplicateDay;

  const ReportDetail({
    required this.recordId,
    required this.userId,
    required this.userName,
    required this.date,
    this.checkIn,
    this.checkOut,
    this.durationMinutes,
    this.checkInSiteName,
    this.checkOutSiteName,
    this.status = 'absent',
    this.checkInLocation,
    this.checkOutLocation,
    this.reviewFlag = false,
    this.flagReason,
    this.isDuplicateDay = false,
  });

  @override
  List<Object?> get props => [
    recordId,
    userId,
    userName,
    date,
    checkIn,
    checkOut,
    durationMinutes,
    checkInSiteName,
    checkOutSiteName,
    status,
    checkInLocation,
    checkOutLocation,
    reviewFlag,
    flagReason,
    isDuplicateDay,
  ];
}

/// A complete report: range + summary + details (recent first).
/// Computed fully in memory; never persisted.
class AttendanceReport extends Equatable {
  final ReportRange range;
  final ReportSummary summary;
  final List<ReportDetail> details;

  /// True when the source query hit the service's record page limit —
  /// the fetched page may have been cut short, so totals/dates may not
  /// cover the whole period. Surfaced in the UI instead of silently
  /// presenting a truncated report as complete.
  final bool queryTruncated;

  const AttendanceReport({
    required this.range,
    required this.summary,
    required this.details,
    this.queryTruncated = false,
  });

  const AttendanceReport.empty(ReportRange range)
    : this(
        range: range,
        summary: const ReportSummary.empty(),
        details: const [],
      );

  /// Details flagged for review.
  List<ReportDetail> get flagged => details.where((d) => d.reviewFlag).toList();

  @override
  List<Object?> get props => [range, summary, details, queryTruncated];
}

/// Authorization scope for a report query. Admins may use any (or none =
/// everyone in range); managers are forced to their department; employees
/// to their own uid — enforced by [ReportsService.resolveScope] and by
/// Firestore rules per document.
class ReportScope extends Equatable {
  final String? userId;
  final String? department;
  final bool all;

  const ReportScope({this.userId, this.department, this.all = false});

  const ReportScope.everyone() : userId = null, department = null, all = true;

  @override
  List<Object?> get props => [userId, department, all];
}

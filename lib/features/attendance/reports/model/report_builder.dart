import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

/// Pure client-side report aggregation + anomaly detection.
///
/// No Firestore, no platform channels ([Geolocator.distanceBetween] is
/// synchronous math): everything here is directly unit-testable.
/// Results are computed in memory and never written anywhere.
///
/// Absent is intentionally NOT computed: the system has no shift/work
/// calendar, and inventing "expected workdays" would fabricate a business
/// rule. The summary counts what the data actually supports.
class ReportBuilder {
  /// Speed above which inter-event travel is flagged for review.
  ///
  /// Chosen conservatively at 300 km/h: far faster than any plausible
  /// same-day ground travel between company sites in Egypt (highways
  /// ~120 km/h), with wide margin against GPS jitter inflating speeds
  /// over short intervals — while still catching true credential-sharing
  /// across distant cities. Strictly-greater comparison: exactly at the
  /// threshold does NOT flag (defined behavior, tested).
  static const double maxPlausibleSpeedKmh = 300.0;

  /// Pure threshold comparison (unit-testable, including exact equality).
  /// Returns false for zero/negative elapsed time (skipped, never
  /// divide-by-zero) and for speeds at or below the threshold —
  /// strictly-greater comparison, so exactly-at-threshold does NOT flag.
  static bool isImpossibleSpeed({
    required double distanceMeters,
    required Duration elapsed,
  }) {
    if (elapsed.inMicroseconds <= 0) return false;
    final hours = elapsed.inMicroseconds / 3.6e9;
    final speedKmh = distanceMeters / 1000.0 / hours;
    return speedKmh > maxPlausibleSpeedKmh;
  }

  /// Build a full report from already-fetched records.
  ///
  /// [queryTruncated] forwards the caller's "the fetch hit the record
  /// page limit" signal so the report never presents a cut-short page
  /// as complete (see AttendanceReport.queryTruncated).
  ///
  /// Duplicate employee/day groups are quarantined from the aggregates:
  /// every row is preserved and flagged ([ReportDetail.isDuplicateDay]),
  /// but `present`/`late`/`totalMinutes` count only unambiguous records.
  /// Quarantine is a documented reporting policy, not a deletion — the
  /// raw evidence stays visible for admin review.
  static AttendanceReport build({
    required List<AttendanceRecord> records,
    required ReportRange range,
    bool queryTruncated = false,
  }) {
    final inRange = records.where((r) => range.containsDate(r.date)).toList();

    var details = inRange
        .map(
          (record) => ReportDetail(
            recordId: record.id,
            userId: record.userId,
            userName: record.userName,
            date: record.date,
            checkIn: record.checkInTime,
            checkOut: record.checkOutTime,
            durationMinutes: _durationMinutes(record),
            checkInSiteName: record.checkInSiteName,
            checkOutSiteName: record.checkOutSiteName,
            status: record.status,
            checkInLocation: record.checkInLocation,
            checkOutLocation: record.checkOutLocation,
          ),
        )
        .toList();

    details = _flagDuplicateDays(details);

    var present = 0;
    var late = 0;
    var totalMinutes = 0;
    final users = <String>{};
    for (final detail in details) {
      users.add(detail.userId);
      if (detail.isDuplicateDay) continue;
      if (detail.status == 'present') present++;
      if (detail.status == 'late') late++;
      if (detail.durationMinutes != null) {
        totalMinutes += detail.durationMinutes!;
      }
    }

    // Recent first for display; anomaly pass runs on chronological order.
    details.sort((a, b) {
      final dateOrder = b.date.compareTo(a.date);
      if (dateOrder != 0) return dateOrder;
      return b.recordId.compareTo(a.recordId);
    });

    _flagImpossibleTravel(details);

    return AttendanceReport(
      range: range,
      summary: ReportSummary(
        recordCount: inRange.length,
        present: present,
        late: late,
        totalMinutes: totalMinutes,
        distinctUsers: users.length,
      ),
      details: details,
      queryTruncated: queryTruncated,
    );
  }

  /// Local day key under the project's local-midnight convention.
  static String _dayKey(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  /// Flags every row of an employee/day group fetched more than once.
  /// Deterministic: grouping key only, no timestamps consulted, no row
  /// preferred over another. Existing review reasons are preserved and
  /// combined, never replaced.
  static List<ReportDetail> _flagDuplicateDays(List<ReportDetail> details) {
    final counts = <String, int>{};
    for (final detail in details) {
      final key = '${detail.userId}|${_dayKey(detail.date)}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return details.map((detail) {
      final key = '${detail.userId}|${_dayKey(detail.date)}';
      if ((counts[key] ?? 0) < 2) return detail;
      return ReportDetail(
        recordId: detail.recordId,
        userId: detail.userId,
        userName: detail.userName,
        date: detail.date,
        checkIn: detail.checkIn,
        checkOut: detail.checkOut,
        durationMinutes: detail.durationMinutes,
        checkInSiteName: detail.checkInSiteName,
        checkOutSiteName: detail.checkOutSiteName,
        status: detail.status,
        checkInLocation: detail.checkInLocation,
        checkOutLocation: detail.checkOutLocation,
        reviewFlag: true,
        flagReason: _combineReasons(
          detail.flagReason,
          'Possible duplicate record for this day — please review.',
        ),
        isDuplicateDay: true,
      );
    }).toList();
  }

  static String _combineReasons(String? existing, String addition) {
    if (existing == null || existing.isEmpty) return addition;
    return '$existing • $addition';
  }

  /// Whole minutes between check-in and check-out, or null when
  /// incomplete (missing checkout — never guessed) or invalid
  /// (checkout before check-in — never negative).
  static int? _durationMinutes(AttendanceRecord record) {
    final start = record.checkInTime;
    final end = record.checkOutTime;
    if (start == null || end == null) return null;
    final minutes = end.difference(start).inMinutes;
    if (minutes < 0) return null;
    return minutes;
  }

  /// The single approved detector: impossible travel speed.
  ///
  /// Compares consecutive attendance events (check-in/check-out points
  /// carrying both a timestamp and a location) per user in chronological
  /// order. Pairs with missing data, zero/negative elapsed time, or
  /// speeds at/below the threshold are skipped. The LATER event's detail
  /// is flagged — detective indicator only, never proof, never blocking.
  static void _flagImpossibleTravel(List<ReportDetail> details) {
    final byUser = <String, List<ReportDetail>>{};
    for (final detail in details) {
      byUser.putIfAbsent(detail.userId, () => []).add(detail);
    }

    for (final entry in byUser.entries) {
      final points = <_TravelPoint>[];
      final ordered = List<ReportDetail>.of(entry.value)
        ..sort((a, b) => _eventOrder(a, b));
      for (final detail in ordered) {
        if (detail.checkIn != null) {
          points.add(
            _TravelPoint(
              time: detail.checkIn!,
              location: detail.checkInLocation,
              detail: detail,
            ),
          );
        }
        if (detail.checkOut != null) {
          points.add(
            _TravelPoint(
              time: detail.checkOut!,
              location: detail.checkOutLocation,
              detail: detail,
            ),
          );
        }
      }

      for (var i = 1; i < points.length; i++) {
        final prev = points[i - 1];
        final curr = points[i];
        if (prev.location == null || curr.location == null) continue;
        final elapsed = curr.time.difference(prev.time);
        final distanceMeters = Geolocator.distanceBetween(
          prev.location!.latitude,
          prev.location!.longitude,
          curr.location!.latitude,
          curr.location!.longitude,
        );
        if (!isImpossibleSpeed(
          distanceMeters: distanceMeters,
          elapsed: elapsed,
        )) {
          continue;
        }
        final km = distanceMeters / 1000.0;
        {
          final index = details.indexOf(curr.detail);
          if (index != -1) {
            final flagged = details[index];
            details[index] = ReportDetail(
              recordId: flagged.recordId,
              userId: flagged.userId,
              userName: flagged.userName,
              date: flagged.date,
              checkIn: flagged.checkIn,
              checkOut: flagged.checkOut,
              durationMinutes: flagged.durationMinutes,
              checkInSiteName: flagged.checkInSiteName,
              checkOutSiteName: flagged.checkOutSiteName,
              status: flagged.status,
              checkInLocation: flagged.checkInLocation,
              checkOutLocation: flagged.checkOutLocation,
              reviewFlag: true,
              flagReason: _combineReasons(
                flagged.flagReason,
                'Impossible travel: ~${km.toStringAsFixed(1)} km in '
                '${_formatElapsed(elapsed)} — please review.',
              ),
              isDuplicateDay: flagged.isDuplicateDay,
            );
          }
        }
      }
    }
  }

  /// Details carry their own coordinates (populated by [build] from the
  /// source records); anything without coordinates is skipped safely —
  /// never guessed, never fetched.
  static int _eventOrder(ReportDetail a, ReportDetail b) {
    final aTime = a.checkIn ?? a.checkOut ?? a.date;
    final bTime = b.checkIn ?? b.checkOut ?? b.date;
    final order = aTime.compareTo(bTime);
    if (order != 0) return order;
    return a.recordId.compareTo(b.recordId);
  }

  static String _formatElapsed(Duration elapsed) {
    if (elapsed.inHours > 0) {
      return '${elapsed.inHours}h ${elapsed.inMinutes.remainder(60)}m';
    }
    return '${elapsed.inMinutes}m';
  }
}

/// One timestamped position in the per-user travel sequence.
class _TravelPoint {
  final DateTime time;
  final GeoPoint? location;
  final ReportDetail detail;

  const _TravelPoint({
    required this.time,
    required this.location,
    required this.detail,
  });
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

import 'report_test_helpers.dart' show testRecord;

/// Phase 5 anomaly tests: the single approved impossible-travel rule.
/// Only this rule is tested; no other anomaly rules exist by design.
///
/// P4.1 note: travel is measured between CONSECUTIVE events of one
/// employee, so the scenarios below straddle midnight (late shift out,
/// early shift in) instead of stacking two documents on one day — two
/// documents for the same employee and day are a quarantined duplicate
/// group now (see report_duplicates_test.dart).
void main() {
  // Reference week Mon 2026-03-02 – Sun 2026-03-08.
  ReportRange week() => ReportRange.weekOf(DateTime(2026, 3, 4));

  AttendanceReport buildWith(List<AttendanceRecordBuilder> specs) {
    return ReportBuilder.build(
      records: specs.map((s) => s.build()).toList(),
      range: week(),
    );
  }

  group('threshold comparison (exact, deterministic)', () {
    test('documented threshold value', () {
      expect(ReportBuilder.maxPlausibleSpeedKmh, 300.0);
    });

    test('below threshold → false', () {
      expect(
        ReportBuilder.isImpossibleSpeed(
          distanceMeters: 299000,
          elapsed: const Duration(hours: 1),
        ),
        isFalse,
      );
    });

    test('exactly at threshold → false (defined: strictly greater)', () {
      expect(
        ReportBuilder.isImpossibleSpeed(
          distanceMeters: 300000,
          elapsed: const Duration(hours: 1),
        ),
        isFalse,
      );
    });

    test('above threshold → true', () {
      expect(
        ReportBuilder.isImpossibleSpeed(
          distanceMeters: 300001,
          elapsed: const Duration(hours: 1),
        ),
        isTrue,
      );
    });

    test('zero elapsed → false (no divide-by-zero)', () {
      expect(
        ReportBuilder.isImpossibleSpeed(
          distanceMeters: 999999,
          elapsed: Duration.zero,
        ),
        isFalse,
      );
    });

    test('negative elapsed → false', () {
      expect(
        ReportBuilder.isImpossibleSpeed(
          distanceMeters: 999999,
          elapsed: const Duration(minutes: -5),
        ),
        isFalse,
      );
    });
  });

  group('end-to-end flagging', () {
    test('above threshold flags the later event only', () {
      // Check out at A 23:55 (Mar 4), check in ~111km north 10 min later.
      final report = buildWith([
        AttendanceRecordBuilder(
          id: 'r1',
          checkIn: DateTime(2026, 3, 4, 23, 30),
          checkOut: DateTime(2026, 3, 4, 23, 55),
          location: const GeoPoint(30.0, 31.0),
        ),
        AttendanceRecordBuilder(
          id: 'r2',
          date: DateTime(2026, 3, 5),
          checkIn: DateTime(2026, 3, 5, 0, 5),
          location: const GeoPoint(31.0, 31.0),
        ),
      ]);

      final flagged = report.flagged;
      expect(flagged.length, 1);
      expect(flagged.single.recordId, 'r2');
      expect(flagged.single.flagReason, contains('Impossible travel'));
      // The earlier record is untouched.
      expect(
        report.details.firstWhere((d) => d.recordId == 'r1').reviewFlag,
        isFalse,
      );
    });

    test('reasonable movement does not flag', () {
      // 5km in 30 min ≈ 10 km/h (same day, one after the other).
      final report = buildWith([
        AttendanceRecordBuilder(
          id: 'r1',
          checkIn: DateTime(2026, 3, 4, 8),
          checkOut: DateTime(2026, 3, 4, 8, 30),
          location: const GeoPoint(30.0, 31.0),
        ),
        AttendanceRecordBuilder(
          id: 'r2',
          date: DateTime(2026, 3, 5),
          checkIn: DateTime(2026, 3, 5, 9),
          location: const GeoPoint(30.045, 31.0),
        ),
      ]);

      expect(report.flagged, isEmpty);
    });

    test('same location never flags', () {
      final report = buildWith([
        AttendanceRecordBuilder(
          id: 'r1',
          checkIn: DateTime(2026, 3, 4, 8),
          checkOut: DateTime(2026, 3, 4, 17),
          location: const GeoPoint(30.05, 31.24),
        ),
      ]);

      expect(report.flagged, isEmpty);
    });

    test('missing location or timestamp skips safely', () {
      final report = buildWith([
        AttendanceRecordBuilder(
          id: 'r1',
          checkIn: DateTime(2026, 3, 4, 23, 30),
          checkOut: DateTime(2026, 3, 4, 23, 55),
          location: null, // No coordinates at all.
        ),
        AttendanceRecordBuilder(
          id: 'r2',
          date: DateTime(2026, 3, 5),
          checkIn: DateTime(2026, 3, 5, 0, 5),
          location: const GeoPoint(35.0, 35.0), // Far, but r1 has no fix.
        ),
      ]);

      expect(report.flagged, isEmpty);
    });

    test('flag is detective only (record preserved)', () {
      final report = buildWith([
        AttendanceRecordBuilder(
          id: 'r1',
          checkIn: DateTime(2026, 3, 4, 23, 30),
          checkOut: DateTime(2026, 3, 4, 23, 55),
          location: const GeoPoint(30.0, 31.0),
        ),
        AttendanceRecordBuilder(
          id: 'r2',
          date: DateTime(2026, 3, 5),
          checkIn: DateTime(2026, 3, 5, 0, 5),
          location: const GeoPoint(31.0, 31.0),
        ),
      ]);

      // Still counted, still complete — only marked.
      expect(report.summary.present, 2);
      expect(
        report.details.firstWhere((d) => d.recordId == 'r2').durationMinutes,
        isNull, // No checkout yet; duration honestly unknown.
      );
    });
  });
}

/// Compact record builder for anomaly scenarios: one location shared by
/// both events unless overridden.
class AttendanceRecordBuilder {
  final String id;
  final DateTime? date;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final GeoPoint? location;

  AttendanceRecordBuilder({
    required this.id,
    this.date,
    this.checkIn,
    this.checkOut,
    this.location,
  });

  AttendanceRecord build() => testRecord(
    id: id,
    date: date ?? DateTime(2026, 3, 4),
    checkIn: checkIn,
    checkOut: checkOut,
    checkInLocation: location,
    checkOutLocation: location,
  );
}

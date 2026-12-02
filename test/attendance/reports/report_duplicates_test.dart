import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';

import 'report_test_helpers.dart' show testRecord;

/// P4.1 duplicate-day quarantine tests (pure, no Firebase).
///
/// Policy under test: same employee + same attendance day fetched more
/// than once quarantines the whole group from aggregates (present /
/// late / hours) while every row stays visible and flagged. Raw
/// evidence is never deleted, merged, or silently preferred.
void main() {
  ReportRange march2026() => ReportRange.monthOf(DateTime(2026, 3, 15));

  group('duplicate employee/day quarantine', () {
    test('single records are unaffected (no flags, full totals)', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'a',
            userId: 'u1',
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
        ],
        range: march2026(),
      );
      expect(report.summary.present, 1);
      expect(report.summary.totalMinutes, 480);
      expect(report.summary.recordCount, 1);
      expect(report.details.single.isDuplicateDay, isFalse);
      expect(report.details.single.reviewFlag, isFalse);
    });

    test('duplicate group is flagged and excluded from aggregates', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'a',
            userId: 'u1',
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
          testRecord(
            id: 'b',
            userId: 'u1',
            date: DateTime(2026, 3, 4),
            checkIn: DateTime(2026, 3, 4, 9, 5),
            checkOut: DateTime(2026, 3, 4, 17, 5),
          ),
        ],
        range: march2026(),
      );
      // Both rows preserved and flagged; neither counted.
      expect(report.details, hasLength(2));
      expect(
        report.details.every((d) => d.isDuplicateDay),
        isTrue,
      );
      expect(report.details.every((d) => d.reviewFlag), isTrue);
      expect(
        report.details.every(
          (d) => d.flagReason != null && d.flagReason!.contains('duplicate'),
        ),
        isTrue,
      );
      expect(report.summary.present, 0);
      expect(report.summary.totalMinutes, 0);
      // Fetch count stays honest (two records really arrived).
      expect(report.summary.recordCount, 2);
      expect(report.summary.distinctUsers, 1);
    });

    test('different users or days never quarantine each other', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'a',
            userId: 'u1',
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
          testRecord(
            id: 'b',
            userId: 'u2',
            date: DateTime(2026, 3, 4),
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
          testRecord(
            id: 'c',
            userId: 'u1',
            date: DateTime(2026, 3, 5),
            checkIn: DateTime(2026, 3, 5, 9),
            checkOut: DateTime(2026, 3, 5, 17),
          ),
        ],
        range: march2026(),
      );
      expect(report.details.every((d) => !d.isDuplicateDay), isTrue);
      expect(report.summary.present, 3);
      expect(report.summary.totalMinutes, 3 * 480);
    });

    test('duplicate rows keep anomaly reasons combined, not replaced', () {
      // Two far-apart same-day check-ins: both duplicate-flagged AND
      // the later one impossible-travel flagged (~700km in 30 minutes).
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'a',
            userId: 'u1',
            date: DateTime(2026, 3, 4),
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 9, 30),
            checkOutLocation: const GeoPoint(30.0507, 31.2489),
          ),
          testRecord(
            id: 'b',
            userId: 'u1',
            date: DateTime(2026, 3, 4),
            checkIn: DateTime(2026, 3, 4, 10),
            checkOut: DateTime(2026, 3, 4, 10, 30),
            checkInLocation: const GeoPoint(24.0889, 32.8998),
          ),
        ],
        range: march2026(),
      );
      expect(report.details.every((d) => d.isDuplicateDay), isTrue);
      final later = report.details.firstWhere((d) => d.recordId == 'b');
      expect(later.flagReason, contains('duplicate'));
      expect(later.flagReason, contains('Impossible travel'));
      final earlier = report.details.firstWhere((d) => d.recordId == 'a');
      expect(earlier.flagReason, contains('duplicate'));
      expect(earlier.flagReason, isNot(contains('Impossible travel')));
      expect(report.summary.present, 0);
      expect(report.summary.totalMinutes, 0);
    });
  });

  group('pickTodayRecord determinism', () {
    test('empty list yields null', () {
      expect(AttendanceService.pickTodayRecord([]), isNull);
    });

    test('single match returns as before', () {
      final record = testRecord(id: 'only');
      expect(AttendanceService.pickTodayRecord([record]), same(record));
    });

    test('latest check-in wins deterministically', () {
      final early = testRecord(
        id: 'early',
        checkIn: DateTime(2026, 3, 4, 8),
      );
      final late = testRecord(
        id: 'late',
        checkIn: DateTime(2026, 3, 4, 18),
      );
      expect(
        AttendanceService.pickTodayRecord([early, late]),
        same(late),
      );
      expect(
        AttendanceService.pickTodayRecord([late, early]),
        same(late),
      );
    });

    test('missing check-in times sort last, ties break by id', () {
      final noTime = testRecord(id: 'b-no-time');
      final alsoNoTime = testRecord(id: 'a-no-time');
      expect(
        AttendanceService.pickTodayRecord([noTime, alsoNoTime])?.id,
        'a-no-time',
      );
    });
  });
}

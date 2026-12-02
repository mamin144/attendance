import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';

import 'report_test_helpers.dart' show testRecord;

/// Phase 5 unit tests: ranges, aggregation, hours, edge cases,
/// compatibility, and query bounds. Pure production code throughout.
///
/// P4.1 note: several records for the SAME employee on the SAME day are
/// a quarantined duplicate group (see report_duplicates_test.dart) and are
/// excluded from the aggregates by policy. Fixtures below that mean to
/// test ordinary aggregation therefore spread their records across
/// distinct days, which is what real (non-duplicate) data looks like.
void main() {
  // Reference: Wednesday 2026-03-04 → week Mon Mar 2 – Sun Mar 8.
  DateTime ref([int day = 4]) => DateTime(2026, 3, day);

  group('ReportRange', () {
    test('week starts Monday, ends Sunday, inclusive', () {
      final range = ReportRange.weekOf(ref());

      expect(range.start, DateTime(2026, 3, 2)); // Monday
      expect(range.end, DateTime(2026, 3, 8)); // Sunday
      expect(range.containsDate(DateTime(2026, 3, 2)), isTrue);
      expect(range.containsDate(DateTime(2026, 3, 8)), isTrue);
      expect(range.containsDate(DateTime(2026, 3, 1)), isFalse);
      expect(range.containsDate(DateTime(2026, 3, 9)), isFalse);
    });

    test('week label handles cross-month span', () {
      // Week Mon Dec 29 2025 – Sun Jan 4 2026.
      final range = ReportRange.weekOf(DateTime(2026, 1, 1));
      expect(range.start, DateTime(2025, 12, 29));
      expect(range.end, DateTime(2026, 1, 4));
      expect(range.label, contains('2026'));
    });

    test('month covers first to last day, leap February included', () {
      final feb = ReportRange.monthOf(DateTime(2024, 2, 15));
      expect(feb.start, DateTime(2024, 2, 1));
      expect(feb.end, DateTime(2024, 2, 29)); // Leap year.
      expect(feb.containsDate(DateTime(2024, 2, 29)), isTrue);
      expect(feb.containsDate(DateTime(2024, 3, 1)), isFalse);

      final mar = ReportRange.monthOf(DateTime(2026, 3, 4));
      expect(mar.end, DateTime(2026, 3, 31));
      expect(mar.label, contains('2026'));
    });

    test('endOfDay is inclusive for query bounds', () {
      final end = ReportRange.weekOf(ref()).endOfDay;
      expect(end.hour, 23);
      expect(end.minute, 59);
    });
  });

  group('aggregation', () {
    test('present/late counts respect stored status only', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(id: 'a', status: 'present', date: ref(2)),
          testRecord(id: 'b', status: 'present', date: ref(3)),
          testRecord(id: 'c', status: 'late', date: ref(4)),
        ],
        range: ReportRange.weekOf(ref()),
      );

      expect(report.summary.present, 2);
      expect(report.summary.late, 1);
      expect(report.summary.recordCount, 3);
    });

    test('out-of-range records excluded', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(id: 'in', date: DateTime(2026, 3, 4)),
          testRecord(id: 'out', date: DateTime(2026, 3, 20)),
        ],
        range: ReportRange.weekOf(ref()),
      );

      expect(report.summary.recordCount, 1);
      expect(report.details.map((d) => d.recordId), ['in']);
    });

    test('total hours sum valid durations only', () {
      final report = ReportBuilder.build(
        records: [
          // 8h shift.
          testRecord(
            id: 'full',
            date: ref(4),
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
          // Missing checkout: present but no duration (never guessed).
          testRecord(
            id: 'open',
            date: ref(5),
            checkIn: DateTime(2026, 3, 5, 9),
            checkOut: null,
          ),
        ],
        range: ReportRange.weekOf(ref()),
      );

      expect(report.summary.present, 2);
      expect(report.summary.totalMinutes, 480);
      expect(
        report.details.firstWhere((d) => d.recordId == 'open').durationMinutes,
        isNull,
      );
    });

    test(
      'invalid duration (checkout before check-in) is null, not negative',
      () {
        final report = ReportBuilder.build(
          records: [
            testRecord(
              id: 'bad',
              checkIn: DateTime(2026, 3, 4, 17),
              checkOut: DateTime(2026, 3, 4, 9),
            ),
          ],
          range: ReportRange.weekOf(ref()),
        );

        expect(report.details.single.durationMinutes, isNull);
        expect(report.summary.totalMinutes, 0);
        // The record still counts as present: data preserved, not hidden.
        expect(report.summary.present, 1);
      },
    );

    test('multi-user aggregation counts distinct users', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(id: 'a', userId: 'u1', date: ref(2)),
          testRecord(id: 'b', userId: 'u1', date: ref(3)),
          testRecord(id: 'c', userId: 'u2', date: ref(4)),
        ],
        range: ReportRange.weekOf(ref()),
      );

      expect(report.summary.recordCount, 3);
      expect(report.summary.distinctUsers, 2);
    });

    test('empty input yields empty report', () {
      final range = ReportRange.weekOf(ref());
      final report = ReportBuilder.build(records: const [], range: range);

      expect(report.summary, const ReportSummary.empty());
      expect(report.details, isEmpty);
      expect(report.flagged, isEmpty);
    });

    test('cross-site snapshots carried independently', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'x',
            checkInSiteName: 'Site A',
            checkOutSiteName: 'Site B',
          ),
        ],
        range: ReportRange.weekOf(ref()),
      );

      final detail = report.details.single;
      expect(detail.checkInSiteName, 'Site A');
      expect(detail.checkOutSiteName, 'Site B');
    });

    test('old records without site fields are compatible', () {
      final report = ReportBuilder.build(
        records: [testRecord(id: 'old')],
        range: ReportRange.weekOf(ref()),
      );

      final detail = report.details.single;
      expect(detail.checkInSiteName, isNull);
      expect(detail.checkOutSiteName, isNull);
      expect(detail.status, 'present');
    });

    test('details sorted recent-first', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(id: 'mon', date: DateTime(2026, 3, 2)),
          testRecord(id: 'wed', date: DateTime(2026, 3, 4)),
          testRecord(id: 'fri', date: DateTime(2026, 3, 6)),
        ],
        range: ReportRange.weekOf(ref()),
      );

      expect(report.details.map((d) => d.recordId).toList(), [
        'fri',
        'wed',
        'mon',
      ]);
    });
  });

  group('query bounds', () {
    test('explicit page limit exists', () {
      expect(ReportsService.reportPageLimit, 500);
    });

    test('queryTruncated flag is forwarded, defaults to false', () {
      final records = [testRecord(id: 'r1', date: DateTime(2026, 3, 4))];

      final complete = ReportBuilder.build(
        records: records,
        range: ReportRange.weekOf(ref()),
      );
      expect(complete.queryTruncated, isFalse);

      final flagged = ReportBuilder.build(
        records: records,
        range: ReportRange.weekOf(ref()),
        queryTruncated: true,
      );
      expect(flagged.queryTruncated, isTrue);
      // Flagging changes nothing else: same summary and details.
      expect(flagged.summary, complete.summary);
      expect(flagged.details, complete.details);
    });
  });
}

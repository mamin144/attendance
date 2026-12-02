import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/reports/export/report_export_naming.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

/// Range boundaries and export naming — pure logic, no I/O.
///
/// The day/week/month conventions are the contract the whole reporting
/// feature (and therefore every exported file) rests on, so they are
/// pinned here rather than only inside the Excel writer.
void main() {
  group('ReportRange.dayOf', () {
    test('collapses to the single local calendar day', () {
      final range = ReportRange.dayOf(DateTime(2026, 10, 18, 14, 32, 7));

      expect(range.period, ReportPeriod.day);
      expect(range.start, DateTime(2026, 10, 18));
      expect(range.end, DateTime(2026, 10, 18));
      // The time of day must not leak into the boundary.
      expect(range.start.hour, 0);
      expect(range.end.hour, 0);
    });

    test('contains only that exact day', () {
      final range = ReportRange.dayOf(DateTime(2026, 10, 18));

      expect(range.containsDate(DateTime(2026, 10, 18, 0, 0)), isTrue);
      expect(range.containsDate(DateTime(2026, 10, 18, 23, 59)), isTrue);
      expect(range.containsDate(DateTime(2026, 10, 17, 23, 59)), isFalse);
      expect(range.containsDate(DateTime(2026, 10, 19)), isFalse);
    });

    test('endOfDay covers the whole day for the range query', () {
      final range = ReportRange.dayOf(DateTime(2026, 10, 18));

      expect(range.endOfDay, DateTime(2026, 10, 18, 23, 59, 59, 999));
    });

    test('label shows a single explicit date', () {
      expect(ReportRange.dayOf(DateTime(2026, 10, 18)).label, 'Oct 18, 2026');
    });
  });

  group('ReportRange boundaries', () {
    test('week runs Monday through Sunday', () {
      // 2026-10-18 is a Sunday, so its Monday-start week begins 2026-10-12.
      final range = ReportRange.weekOf(DateTime(2026, 10, 18, 9, 0));

      expect(range.start, DateTime(2026, 10, 12));
      expect(range.end, DateTime(2026, 10, 18));
      expect(range.start.weekday, DateTime.monday);
      expect(range.end.weekday, DateTime.sunday);
      // end - start, not the reverse: a week spans six day-boundaries.
      expect(range.end.difference(range.start).inDays, 6);
    });

    test('month covers the calendar month with leap February', () {
      final feb = ReportRange.monthOf(DateTime(2026, 2, 14));
      expect(feb.start, DateTime(2026, 2, 1));
      expect(feb.end, DateTime(2026, 2, 28));

      final leap = ReportRange.monthOf(DateTime(2028, 2, 14));
      expect(leap.end, DateTime(2028, 2, 29));
    });

    test('month boundary rejects the neighbouring days', () {
      final range = ReportRange.monthOf(DateTime(2026, 9, 15));

      expect(range.containsDate(DateTime(2026, 8, 31)), isFalse);
      expect(range.containsDate(DateTime(2026, 9, 1)), isTrue);
      expect(range.containsDate(DateTime(2026, 9, 30)), isTrue);
      expect(range.containsDate(DateTime(2026, 10, 1)), isFalse);
    });
  });

  group('ReportExportNaming', () {
    test('daily file name carries the exact day', () {
      final name = ReportExportNaming.fileName(
        ReportRange.dayOf(DateTime(2026, 10, 18)),
      );

      expect(name, 'Attendance_Daily_2026-10-18.xlsx');
    });

    test('weekly file name spans both boundaries', () {
      final name = ReportExportNaming.fileName(
        ReportRange.weekOf(DateTime(2026, 10, 14)),
      );

      expect(
        name,
        'Attendance_Weekly_2026-10-12_to_2026-10-18.xlsx',
      );
    });

    test('monthly file name uses year-month only', () {
      final name = ReportExportNaming.fileName(
        ReportRange.monthOf(DateTime(2026, 9, 30)),
      );

      expect(name, 'Attendance_Monthly_2026-09.xlsx');
    });

    test('previous month selects the right calendar month', () {
      // October -> September, i.e. the last completed calendar month.
      final previous = DateTime(DateTime.now().year, DateTime.now().month - 1);
      final name = ReportExportNaming.fileName(ReportRange.monthOf(previous));

      expect(name, endsWith('${previous.year}-${previous.month.toString().padLeft(2, '0')}.xlsx'));
    });

    test('isoRange states both boundaries for every period', () {
      expect(
        ReportExportNaming.isoRange(ReportRange.dayOf(DateTime(2026, 10, 18))),
        '2026-10-18 → 2026-10-18',
      );
      expect(
        ReportExportNaming.isoRange(ReportRange.weekOf(DateTime(2026, 10, 14))),
        '2026-10-12 → 2026-10-18',
      );
      expect(
        ReportExportNaming.isoRange(ReportRange.monthOf(DateTime(2026, 9, 15))),
        '2026-09-01 → 2026-09-30',
      );
    });

    test('every period has a type word and an .xlsx extension', () {
      for (final period in ReportPeriod.values) {
        final range = switch (period) {
          ReportPeriod.day => ReportRange.dayOf(DateTime(2026, 10, 18)),
          ReportPeriod.week => ReportRange.weekOf(DateTime(2026, 10, 18)),
          ReportPeriod.month => ReportRange.monthOf(DateTime(2026, 10, 18)),
        };

        expect(ReportExportNaming.typeName(period), isNotEmpty);
        expect(ReportExportNaming.fileName(range), endsWith('.xlsx'));
        // No path separators: the name must be safe as a bare filename.
        expect(ReportExportNaming.fileName(range), isNot(contains('/')));
      }
    });
  });
}
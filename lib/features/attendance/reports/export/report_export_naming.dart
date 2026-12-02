import 'package:attendance/features/attendance/reports/model/report_models.dart';

/// Filename and range-label construction for exported workbooks.
///
/// Pure string logic with no I/O and no locale-dependent formatting: the
/// exported file name and the range printed inside the workbook must
/// match byte-for-byte, so both come from the same ISO-8601 helpers here.
/// A localized label would vary with device language and break that
/// correspondence.
class ReportExportNaming {
  const ReportExportNaming._();

  /// File-name stem prefix.
  static const String filePrefix = 'Attendance';

  /// `yyyy-MM-dd` for a local [date].
  static String isoDay(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Exact inclusive range printed inside the workbook, e.g.
  /// `2026-10-12 → 2026-10-18` (weekly) or `2026-10-18 → 2026-10-18`
  /// (daily). Always both boundaries, never a friendly approximation.
  static String isoRange(ReportRange range) =>
      '${isoDay(range.start)} → ${isoDay(range.end)}';

  /// Report-type word used in the filename and the workbook header.
  static String typeName(ReportPeriod period) => switch (period) {
    ReportPeriod.day => 'Daily',
    ReportPeriod.week => 'Weekly',
    ReportPeriod.month => 'Monthly',
  };

  /// Export filename, e.g.
  /// `Attendance_Monthly_2026-09.xlsx`.
  ///
  /// Monthly uses year-month (no day) because a calendar month needs no
  /// day disambiguator; daily and weekly use full days because a range
  /// can span several of them.
  static String fileName(ReportRange range) {
    final type = typeName(range.period);
    return switch (range.period) {
      ReportPeriod.day => '${filePrefix}_${type}_${isoDay(range.start)}.xlsx',
      ReportPeriod.week =>
        '${filePrefix}_${type}_${isoDay(range.start)}'
            '_to_${isoDay(range.end)}.xlsx',
      ReportPeriod.month =>
        '${filePrefix}_${type}_'
            '${range.start.year}-${range.start.month.toString().padLeft(2, '0')}'
            '.xlsx',
    };
  }
}
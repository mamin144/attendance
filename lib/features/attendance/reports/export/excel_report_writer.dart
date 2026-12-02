import 'package:excel_plus/excel_plus.dart';
import 'package:intl/intl.dart';
import 'package:attendance/features/attendance/reports/export/report_export_naming.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

// Industrial palette: neutral greys, one warning ink. No decorative
// colours, so the sheet stays print-friendly.
const String _ink = 'FF1B1B1B';
const String _subtleInk = 'FF546E7A';
const String _mutedInk = 'FF90A4AE';
const String _headerFill = 'FF263238';
const String _headerInk = 'FFFFFFFF';
const String _bannerFill = 'FFECEFF1';
const String _warningInk = 'FFB3261E';
const String _warningFill = 'FFFDECEA';
const String _flagInk = 'FF8A5A00';

/// Builds the `.xlsx` workbook for an attendance report.
///
/// Pure: it takes an already-built [AttendanceReport] and returns bytes.
/// No Firestore, no platform channels, no file system — so the whole
/// workbook (including its OOXML structure) is verifiable in unit tests
/// by decoding the result with the same library.
///
/// Design rules kept deliberately narrow:
/// - The workbook is an OUTPUT format only. It never re-queries, never
///   re-aggregates and never writes anything back; every number comes
///   from [AttendanceReport], which the existing [ReportBuilder] produced.
/// - No business rule is invented. Present/late/totalMinutes/distinctUsers
///   are copied verbatim from `ReportSummary`, so the file can never
///   disagree with the on-screen report.
/// - Quarantined duplicates keep their raw rows, stay visible, and carry
///   an explicit marker — they are excluded from the totals already, by
///   the builder, before this file ever sees them.
class ExcelReportWriter {
  const ExcelReportWriter._();

  /// Sheet holding one row per source attendance record.
  static const String detailsSheetName = 'Attendance Details';

  /// Sheet holding the range, totals and every warning.
  static const String summarySheetName = 'Summary';

  /// Marker for a value that does not exist. Matches the on-screen
  /// report's em dash so a missing value looks the same in both places.
  static const String missingValue = '—';

  /// Required column order. The first eight are the specification's
  /// columns; the last two are the justified audit columns needed to
  /// identify review conditions on an individual row.
  static const List<String> detailHeaders = [
    'Employee Name',
    'Employee Code',
    'Date',
    'Check-in Location',
    'Check-in Time',
    'Check-out Location',
    'Check-out Time',
    'Total Worked Hours',
    'Status',
    'Review Notes',
  ];

  /// Reported inside the workbook so nobody mistakes a capped query for a
  /// complete period. Kept in step with `ReportsService.reportPageLimit`.
  static const int recordPageLimit = 500;

  // Zero-based row indexes on the details sheet. The layout is FIXED so
  // the frozen pane and the autofilter range never move: the completeness
  // notice row exists even when there is nothing to warn about.
  static const int _titleRow = 0;
  static const int _typeRow = 1;
  static const int _rangeRow = 2;
  static const int _generatedRow = 3;
  static const int _noticeRow = 4;
  static const int _headerRow = 6;

  static const String _title = 'Attendance Report';

  /// `"<company> — Attendance Report"`; the plain title without a company.
  static String _titled(String base, String? companyName) {
    final name = companyName?.trim();
    return (name == null || name.isEmpty) ? base : '$name — $base';
  }
  static const double _minutesPerDay = 1440.0;

  /// Builds the workbook bytes.
  ///
  /// [generatedAt] is stamped into the file so an exported copy can be
  /// traced back to the moment it was produced. [rightToLeft] switches the
  /// worksheet's own direction for Arabic users; the physical column order
  /// never changes, so the required column sequence holds either way.
  static List<int> write({
    required AttendanceReport report,
    required DateTime generatedAt,
    bool rightToLeft = false,
    String? companyName,
  }) {
    // createExcel() seeds a default sheet. Rename it instead of leaving an
    // empty "Sheet1" behind: the workbook must contain exactly the two
    // documented sheets, in the documented order.
    final excel = Excel.createExcel()..rename('Sheet1', detailsSheetName);
    final details = excel[detailsSheetName];
    final summary = excel[summarySheetName];
    details.isRTL = rightToLeft;
    summary.isRTL = rightToLeft;

    final title = _titled(_title, companyName);
    _writeDetails(details, report, generatedAt, title);
    _writeSummary(summary, report, generatedAt, title);
    excel.setDefaultSheet(detailsSheetName);

    final bytes = excel.save();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Excel workbook encoding produced no bytes.');
    }
    return bytes;
  }

  // ---------------------------------------------------------------------
  // Sheet 1 — Attendance Details
  // ---------------------------------------------------------------------

  static void _writeDetails(
    Sheet sheet,
    AttendanceReport report,
    DateTime generatedAt,
    String title,
  ) {
    final s = _DetailStyles();

    _banner(
      sheet,
      _titleRow,
      TextCellValue(title),
      s.title,
      lastColumn: detailHeaders.length - 1,
    );
    _banner(
      sheet,
      _typeRow,
      TextCellValue(
        'Report type: ${ReportExportNaming.typeName(report.range.period)}',
      ),
      s.meta,
      lastColumn: detailHeaders.length - 1,
    );
    _banner(
      sheet,
      _rangeRow,
      TextCellValue('Range: ${ReportExportNaming.isoRange(report.range)}'),
      s.meta,
      lastColumn: detailHeaders.length - 1,
    );
    _banner(
      sheet,
      _generatedRow,
      TextCellValue('Generated: ${_stamp(generatedAt)}'),
      s.meta,
      lastColumn: detailHeaders.length - 1,
    );
    // Fixed row: blank when complete, loud when not. Never renumbered, so
    // the frozen pane and filter range stay stable.
    _banner(
      sheet,
      _noticeRow,
      TextCellValue(report.queryTruncated ? truncationNotice : ''),
      report.queryTruncated ? s.warning : s.meta,
      lastColumn: detailHeaders.length - 1,
    );

    for (var c = 0; c < detailHeaders.length; c++) {
      _setText(sheet, _headerRow, c, detailHeaders[c], s.header);
    }

    var row = _headerRow + 1;
    for (final detail in report.details) {
      final flagged = detail.reviewFlag || detail.isDuplicateDay;

      _setText(sheet, row, 0, detail.userName, s.text);
      // No employee-code field exists in the attendance data model, so
      // this column carries the documented missing marker rather than a
      // value derived from the name or the account id.
      _setText(sheet, row, 1, missingValue, s.muted);

      final dateCell = CellIndex.indexByString('${_col(2)}${row + 1}');
      sheet.updateCell(dateCell, DateCellValue.fromDateTime(detail.date));
      sheet.cell(dateCell).cellStyle = s.date;

      _setText(sheet, row, 3, _orMissing(detail.checkInSiteName), s.text);
      _setTime(sheet, row, 4, detail.checkIn, s);
      _setText(sheet, row, 5, _orMissing(detail.checkOutSiteName), s.text);
      _setTime(sheet, row, 6, detail.checkOut, s);
      _setDuration(sheet, row, 7, detail.durationMinutes, s);
      _setText(sheet, row, 8, _orMissing(detail.status), s.text);
      _setText(
        sheet,
        row,
        9,
        _reviewNotes(detail),
        flagged ? s.flaggedText : s.muted,
      );
      row++;
    }

    for (var c = 0; c < _columnWidths.length; c++) {
      sheet.setColumnWidth(c, _columnWidths[c]);
    }

    // Frozen title block + header row; filters across the detail table.
    sheet.freezePanes(rows: _headerRow + 1);
    sheet.setAutoFilter(
      CellIndex.indexByString('${_col(0)}${_headerRow + 1}'),
      CellIndex.indexByString(
        '${_col(detailHeaders.length - 1)}${row.clamp(1, 1048576)}',
      ),
    );
  }

  /// Row-level review label. The marker is greppable and filterable, so a
  /// duplicate can never pass as an ordinary record.
  static String _reviewNotes(ReportDetail detail) {
    if (detail.isDuplicateDay) {
      return '[DUPLICATE?] ${detail.flagReason ?? duplicateReason}';
    }
    if (detail.reviewFlag) {
      final reason = detail.flagReason;
      return (reason == null || reason.isEmpty) ? '[REVIEW]' : '[REVIEW] $reason';
    }
    return missingValue;
  }

  /// Stated in the workbook and mirrored by the export UI.
  static String get truncationNotice =>
      'POTENTIALLY INCOMPLETE — the source query reached its '
      '$recordPageLimit-record limit, so this period may contain records '
      'that are not shown and the totals may not cover the whole range.';

  /// Reason used when a duplicate row carries no text of its own.
  static const String duplicateReason =
      'Possible duplicate record for this day — please review.';

  static String _orMissing(String? value) =>
      (value == null || value.isEmpty) ? missingValue : value;

  // ---------------------------------------------------------------------
  // Sheet 2 — Summary
  // ---------------------------------------------------------------------

  static void _writeSummary(
    Sheet sheet,
    AttendanceReport report,
    DateTime generatedAt,
    String title,
  ) {
    final s = report.summary;
    final styles = _SummaryStyles();

    _banner(
      sheet,
      0,
      TextCellValue('$title Summary'),
      styles.title,
      lastColumn: 1,
    );

    var row = 1;
    _kv(
      sheet,
      row++,
      'Report type',
      ReportExportNaming.typeName(report.range.period),
      styles,
    );
    _kv(
      sheet,
      row++,
      'Date range',
      ReportExportNaming.isoRange(report.range),
      styles,
    );
    _kv(sheet, row++, 'Generated', _stamp(generatedAt), styles);
    _kv(
      sheet,
      row++,
      'Report completeness',
      report.queryTruncated ? 'POTENTIALLY INCOMPLETE' : 'Complete',
      styles,
      valueStyle: report.queryTruncated ? styles.warning : styles.text,
    );
    row++; // spacer

    _kv(sheet, row++, 'Metric', 'Value', styles, header: true);

    // Verbatim report totals — deliberately no new business calculations.
    _kvNumber(sheet, row++, 'Source records in range', s.recordCount, styles);
    _kvNumber(sheet, row++, 'Distinct employees', s.distinctUsers, styles);
    _kvNumber(sheet, row++, 'Present records', s.present, styles);
    _kvNumber(sheet, row++, 'Late records', s.late, styles);

    final duplicateCount = report.details
        .where((d) => d.isDuplicateDay)
        .length;
    final reviewCount = report.details.where((d) => d.reviewFlag).length;
    final noDurationCount = report.details
        .where((d) => d.durationMinutes == null)
        .length;

    _kvNumber(
      sheet,
      row++,
      'Records excluded from totals (possible duplicate day)',
      duplicateCount,
      styles,
    );
    _kvNumber(
      sheet,
      row++,
      'Records flagged for review',
      reviewCount,
      styles,
    );
    _kvNumber(
      sheet,
      row++,
      'Records without a worked duration',
      noDurationCount,
      styles,
    );

    // Total worked hours as a real, sortable Excel duration, with the
    // report's own human string alongside it so the file matches the UI.
    _kvDuration(sheet, row, 'Total worked hours', s, styles);
    row++;

    row++; // spacer
    _kv(sheet, row++, 'Notes', '', styles, header: true);
    for (final note in _notes(
      report,
      duplicateCount,
      reviewCount,
      noDurationCount,
    )) {
      _kv(sheet, row++, '', note, styles);
    }

    sheet.setColumnWidth(0, 52);
    sheet.setColumnWidth(1, 24);
    sheet.setColumnWidth(2, 24);
    sheet.freezePanes(rows: 2);
  }

  /// Every note is either a documented data-model gap or a warning about
  /// the exported data. Nothing here calls a capped query complete, and
  /// nothing here asserts wrongdoing from a warning alone.
  static List<String> _notes(
    AttendanceReport report,
    int duplicateCount,
    int reviewCount,
    int noDurationCount,
  ) {
    final notes = <String>[
      'Employee Code: the attendance data model has no employee-code '
          'field, so this column is exported as "$missingValue" on every '
          'row. It is deliberately not derived from the employee name or '
          'the account id.',
      'Total Worked Hours: blank when the record has no check-out, or when '
          'the check-out precedes the check-in. No duration is ever guessed '
          'and no negative duration is ever exported as valid working time.',
      'Check-in and Check-out locations are independent historical site '
          'snapshots; neither is ever copied from the other.',
    ];

    if (report.queryTruncated) {
      notes.insert(
        0,
        'POTENTIALLY INCOMPLETE: the source query reached its '
            '$recordPageLimit-record limit. This file may not contain every '
            'record in the selected range — do not treat it as complete.',
      );
    }
    if (duplicateCount > 0) {
      notes.add(
        '$duplicateCount record(s) are a possible duplicate for the same '
            'employee and day. Every raw row is kept and marked '
            '[DUPLICATE?] in the details sheet, and they are excluded from '
            'the present, late and worked-hours totals. Nothing was merged '
            'or deleted, and no duplicate was chosen as authoritative.',
      );
    }
    if (reviewCount > 0) {
      notes.add(
        '$reviewCount record(s) carry a review flag (see Review Notes). A '
            'flag is a request to verify the record — not evidence of '
            'wrongdoing.',
      );
    }
    if (noDurationCount > 0) {
      notes.add(
        '$noDurationCount record(s) have no valid worked duration, so their '
            'Total Worked Hours cell is left empty.',
      );
    }
    return notes;
  }

  // ---------------------------------------------------------------------
  // Cell helpers
  // ---------------------------------------------------------------------

  static String _stamp(DateTime t) => DateFormat('yyyy-MM-dd HH:mm').format(t);

  static String _col(int index) {
    var n = index;
    var out = '';
    do {
      out = String.fromCharCode(65 + (n % 26)) + out;
      n = n ~/ 26 - 1;
    } while (n >= 0);
    return out;
  }

  static void _banner(
    Sheet sheet,
    int row,
    CellValue value,
    CellStyle style, {
    required int lastColumn,
  }) {
    final first = CellIndex.indexByString('A${row + 1}');
    final last = CellIndex.indexByString('${_col(lastColumn)}${row + 1}');
    sheet.updateCell(first, value);
    sheet.merge(first, last);
    sheet.setMergedCellStyle(first, style);
  }

  static void _setText(
    Sheet sheet,
    int row,
    int column,
    String value,
    CellStyle style,
  ) {
    final cell = CellIndex.indexByString('${_col(column)}${row + 1}');
    sheet.updateCell(cell, TextCellValue(value));
    sheet.cell(cell).cellStyle = style;
  }

  static void _setTime(
    Sheet sheet,
    int row,
    int column,
    DateTime? value,
    _DetailStyles s,
  ) {
    final cell = CellIndex.indexByString('${_col(column)}${row + 1}');
    if (value == null) {
      sheet.updateCell(cell, TextCellValue(missingValue));
      sheet.cell(cell).cellStyle = s.missingTime;
      return;
    }
    // TimeCellValue, not a raw fraction: the encoder pairs time-of-day
    // cells with a TimeNumFormat, and a typed cell also lets Excel treat
    // the column as sortable times rather than arbitrary decimals.
    sheet.updateCell(cell, TimeCellValue.fromTimeOfDateTime(value));
    sheet.cell(cell).cellStyle = s.time;
  }

  /// Leaves the cell genuinely empty when there is no duration, so the
  /// column stays numeric and sortable and Excel never reads a text
  /// marker as a value.
  static void _setDuration(
    Sheet sheet,
    int row,
    int column,
    int? minutes,
    _DetailStyles s,
  ) {
    if (minutes == null) return;
    final cell = CellIndex.indexByString('${_col(column)}${row + 1}');
    sheet.updateCell(cell, DoubleCellValue(minutes / _minutesPerDay));
    sheet.cell(cell).cellStyle = s.duration;
  }

  static void _kv(
    Sheet sheet,
    int row,
    String label,
    String value,
    _SummaryStyles s, {
    bool header = false,
    CellStyle? valueStyle,
  }) {
    final labelCell = CellIndex.indexByString('A${row + 1}');
    sheet.updateCell(labelCell, TextCellValue(label));
    sheet.cell(labelCell).cellStyle = header ? s.header : s.label;

    final valueCell = CellIndex.indexByString('B${row + 1}');
    sheet.updateCell(valueCell, TextCellValue(value));
    sheet.cell(valueCell).cellStyle =
        valueStyle ?? (header ? s.header : s.text);
  }

  static void _kvNumber(
    Sheet sheet,
    int row,
    String label,
    int value,
    _SummaryStyles s,
  ) {
    final labelCell = CellIndex.indexByString('A${row + 1}');
    sheet.updateCell(labelCell, TextCellValue(label));
    sheet.cell(labelCell).cellStyle = s.label;

    final valueCell = CellIndex.indexByString('B${row + 1}');
    sheet.updateCell(valueCell, IntCellValue(value));
    sheet.cell(valueCell).cellStyle = s.number;
  }

  static void _kvDuration(
    Sheet sheet,
    int row,
    String label,
    ReportSummary summary,
    _SummaryStyles s,
  ) {
    final labelCell = CellIndex.indexByString('A${row + 1}');
    sheet.updateCell(labelCell, TextCellValue(label));
    sheet.cell(labelCell).cellStyle = s.label;

    final valueCell = CellIndex.indexByString('B${row + 1}');
    sheet.updateCell(
      valueCell,
      DoubleCellValue(summary.totalMinutes / _minutesPerDay),
    );
    sheet.cell(valueCell).cellStyle = s.duration;

    // The report's own display string, kept beside the numeric duration.
    final textCell = CellIndex.indexByString('C${row + 1}');
    sheet.updateCell(textCell, TextCellValue(summary.totalHoursDisplay));
    sheet.cell(textCell).cellStyle = s.text;
  }

  static const List<double> _columnWidths = [
    26, // Employee Name
    14, // Employee Code
    12, // Date
    22, // Check-in Location
    14, // Check-in Time
    22, // Check-out Location
    14, // Check-out Time
    18, // Total Worked Hours
    12, // Status
    52, // Review Notes
  ];
}

/// Shared style factory. [CellStyle] is mutable, so every instance here is
/// created once per export and then only read.
CellStyle _style({
  required String fontColor,
  String? background,
  bool bold = false,
  int? fontSize,
  HorizontalAlign align = HorizontalAlign.Left,
  NumFormat? numberFormat,
  TextWrapping? wrap,
}) {
  return CellStyle(
    fontColorHex: ExcelColor.fromHexString(fontColor),
    backgroundColorHex: background == null
        ? ExcelColor.none
        : ExcelColor.fromHexString(background),
    fillPattern: background == null ? null : FillPatternType.solid,
    bold: bold,
    fontSize: fontSize,
    numberFormat: numberFormat ?? NumFormat.standard_0,
    horizontalAlign: align,
    verticalAlign: VerticalAlign.Center,
    textWrapping: wrap,
  );
}

class _DetailStyles {
  _DetailStyles()
    : title = _style(
        fontColor: 'FF102027',
        background: _bannerFill,
        bold: true,
        fontSize: 14,
      ),
      meta = _style(fontColor: _subtleInk, background: _bannerFill),
      warning = _style(
        fontColor: _warningInk,
        background: _warningFill,
        bold: true,
        wrap: TextWrapping.WrapText,
      ),
      header = _style(
        fontColor: _headerInk,
        background: _headerFill,
        bold: true,
        align: HorizontalAlign.Center,
        wrap: TextWrapping.WrapText,
      ),
      text = _style(fontColor: _ink),
      muted = _style(fontColor: _mutedInk),
      missingTime = _style(
        fontColor: _mutedInk,
        align: HorizontalAlign.Center,
      ),
      flaggedText = _style(
        fontColor: _flagInk,
        bold: true,
        wrap: TextWrapping.WrapText,
      ),
      // Explicit format classes, not NumFormat.custom(): the factory
      // classifies by the letters in the code, so '[h]:mm' and
      // 'hh:mm AM/PM' come back as date-time formats and the encoder then
      // refuses a DoubleCellValue / TimeCellValue. Naming the subclasses
      // pins each column to the value type it actually holds. Excel
      // itself renders an elapsed-time format on a plain numeric cell, so
      // this is the correct on-disk representation either way.
      date = _style(
        fontColor: _ink,
        align: HorizontalAlign.Center,
        numberFormat: const CustomDateTimeNumFormat(formatCode: 'yyyy-mm-dd'),
      ),
      time = _style(
        fontColor: _ink,
        align: HorizontalAlign.Center,
        numberFormat: const CustomTimeNumFormat(formatCode: 'hh:mm AM/PM'),
      ),
      duration = _style(
        fontColor: _ink,
        align: HorizontalAlign.Center,
        numberFormat: const CustomNumericNumFormat(formatCode: '[h]:mm'),
      );

  final CellStyle title;
  final CellStyle meta;
  final CellStyle warning;
  final CellStyle header;
  final CellStyle text;
  final CellStyle muted;
  final CellStyle missingTime;
  final CellStyle flaggedText;
  final CellStyle date;
  final CellStyle time;
  final CellStyle duration;
}

class _SummaryStyles {
  _SummaryStyles()
    : title = _style(
        fontColor: 'FF102027',
        background: _bannerFill,
        bold: true,
        fontSize: 14,
      ),
      header = _style(
        fontColor: _headerInk,
        background: _headerFill,
        bold: true,
      ),
      label = _style(fontColor: _subtleInk, wrap: TextWrapping.WrapText),
      text = _style(fontColor: _ink, wrap: TextWrapping.WrapText),
      warning = _style(fontColor: _warningInk, bold: true),
      number = _style(
        fontColor: _ink,
        align: HorizontalAlign.Center,
        numberFormat: const CustomNumericNumFormat(formatCode: '#,##0'),
      ),
      duration = _style(
        fontColor: _ink,
        align: HorizontalAlign.Center,
        numberFormat: const CustomNumericNumFormat(formatCode: '[h]:mm'),
      );

  final CellStyle title;
  final CellStyle header;
  final CellStyle label;
  final CellStyle text;
  final CellStyle warning;
  final CellStyle number;
  final CellStyle duration;
}
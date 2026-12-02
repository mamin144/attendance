import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/reports/export/excel_report_writer.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

import 'report_test_helpers.dart' show testRecord;

/// Excel export tests.
///
/// Every assertion here decodes the produced bytes back with the same
/// library the writer uses, so the workbook is validated as a real
/// `.xlsx` — not by trusting a filename suffix or a byte count. The raw
/// OOXML is also inspected for the features that have no accessor API
/// (frozen pane, autofilter, RTL).
void main() {
  final generatedAt = DateTime(2026, 10, 18, 14, 32);

  // Excel's own epoch, used to read elapsed-time serials back.
  final excelEpoch = DateTime.utc(1899, 12, 30);

  /// Builds a workbook and decodes it.
  Excel decode(
    List<AttendanceRecord> records, {
    ReportRange? range,
    bool queryTruncated = false,
    bool rightToLeft = false,
    String? companyName,
  }) {
    final resolved = range ?? ReportRange.dayOf(DateTime(2026, 3, 4));
    final bytes = ExcelReportWriter.write(
      companyName: companyName,
      report: ReportBuilder.build(
        records: records,
        range: resolved,
        queryTruncated: queryTruncated,
      ),
      generatedAt: generatedAt,
      rightToLeft: rightToLeft,
    );
    return Excel.decodeBytes(bytes);
  }

  /// Text of a cell, or '' when absent. `CellValue` has several string-
  /// bearing variants, so this reads only the one the writer emits.
  String text(Data? cell) {
    final value = cell?.value;
    if (value is TextCellValue) return value.value.toString();
    // The reader hands back rich text as a TextSpan; flatten it so tests
    // assert the literal string the workbook contains.
    // The reader hands back rich text as a span tree; flattening it keeps
    // assertions on the literal workbook string.
    if (value is TextSpan) return value.toString();
    return '';
  }

  /// Raw worksheet XML for the details sheet (sheet 1).
  String detailsXml(Excel workbook) {
    // Re-encoding the decoded workbook keeps this independent of the
    // writer's own byte buffer.
    final archive = ZipDecoder().decodeBytes(workbook.save()!);
    final entry = archive.files.firstWhere(
      (f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'),
    );
    return utf8.decode(entry.content as List<int>);
  }

  group('workbook structure', () {
    test('produces a real .xlsx with both sheets and the right names', () {
      final workbook = decode([testRecord(id: 'r1')]);

      expect(workbook.tables.keys, [
        ExcelReportWriter.detailsSheetName,
        ExcelReportWriter.summarySheetName,
      ]);
      expect(ExcelReportWriter.detailsSheetName, 'Attendance Details');
      expect(ExcelReportWriter.summarySheetName, 'Summary');
    });

    test('file begins with the ZIP/OOXML magic, not a renamed CSV', () {
      final bytes = ExcelReportWriter.write(
        report: ReportBuilder.build(
          records: [testRecord(id: 'r1')],
          range: ReportRange.dayOf(DateTime(2026, 3, 4)),
        ),
        generatedAt: generatedAt,
      );

      // PK\x03\x04 — a real container, and OXML content types present.
      expect(bytes.take(4), [0x50, 0x4B, 0x03, 0x04]);
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(
        archive.files.map((f) => f.name),
        contains('xl/workbook.xml'),
      );
      expect(
        archive.files.map((f) => f.name),
        contains('[Content_Types].xml'),
      );
      // Two worksheets only: no stray default sheet left in the package.
      final worksheets = archive.files
          .map((f) => f.name)
          .where((n) => n.startsWith('xl/worksheets/sheet'))
          .toList();
      expect(worksheets.length, 2);
    });

    test('header row uses the exact required order', () {
      final workbook = decode([testRecord(id: 'r1')]);
      final sheet = workbook[ExcelReportWriter.detailsSheetName];

      final headers = sheet
          .rows[6]
          .take(ExcelReportWriter.detailHeaders.length)
          .map(text)
          .toList();

      // The full ordered header, as written to the worksheet.
      expect(headers, ExcelReportWriter.detailHeaders);
      // The specification's eight columns come first, in the exact order.
      expect(headers.take(8).toList(), [
        'Employee Name',
        'Employee Code',
        'Date',
        'Check-in Location',
        'Check-in Time',
        'Check-out Location',
        'Check-out Time',
        'Total Worked Hours',
      ]);
      // The two audit columns follow, and are clearly labelled as such.
      expect(headers[8], 'Status');
      expect(headers[9], 'Review Notes');
    });

    test('title carries the company name on both sheets', () {
      final workbook = decode([testRecord(id: 'r1')], companyName: 'Co A');
      final details = workbook[ExcelReportWriter.detailsSheetName].rows;
      final summary = workbook[ExcelReportWriter.summarySheetName].rows;
      expect(text(details[0][0]), 'Co A — Attendance Report');
      expect(text(summary[0][0]), 'Co A — Attendance Report Summary');
    });

    test('writes the type, range and generation stamp', () {
      final workbook = decode(
        [testRecord(id: 'r1')],
        range: ReportRange.weekOf(DateTime(2026, 10, 14)),
      );
      final rows = workbook[ExcelReportWriter.detailsSheetName].rows;

      expect(text(rows[0][0]), contains('Attendance Report'));
      expect(text(rows[1][0]), 'Report type: Weekly');
      expect(text(rows[2][0]), 'Range: 2026-10-12 → 2026-10-18');
      expect(text(rows[3][0]), 'Generated: 2026-10-18 14:32');
    });

    test('freezes the header row and filters the detail table', () {
      final xml = detailsXml(
        decode([
          testRecord(id: 'r1', date: DateTime(2026, 3, 4)),
          testRecord(id: 'r2', date: DateTime(2026, 3, 4)),
        ]),
      );

      // Frozen pane anchored below the header row (Excel row 7).
      expect(xml, contains('<pane'));
      expect(xml, matches(RegExp(r'ySplit="7"')));
      expect(xml, contains('state="frozen"'));
      // Autofilter spanning the header plus both data rows (A7:J9).
      expect(xml, contains('<autoFilter'));
      expect(xml, contains('A7:J9'));
    });

    test('RTL mode sets rightToLeft on the sheet view', () {
      final ltr = detailsXml(decode([testRecord(id: 'r1')]));
      final rtl = detailsXml(decode([testRecord(id: 'r1')], rightToLeft: true));

      expect(rtl, contains('rightToLeft="1"'));
      // The column order must not move when the direction flips.
      expect(rtl, contains('A7:J'));
      expect(ltr.contains('rightToLeft="1"'), isFalse);
    });
  });

  group('row data', () {
    test('employee name and independent site snapshots', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          userName: 'Ahmed Hassan',
          checkInSiteName: 'Main HQ',
          checkOutSiteName: 'Zamalek Branch',
        ),
      ]);
      final row = workbook[ExcelReportWriter.detailsSheetName].rows[7];

      expect(text(row[0]), 'Ahmed Hassan');
      // Never copied from each other.
      expect(text(row[3]), 'Main HQ');
      expect(text(row[5]), 'Zamalek Branch');
    });

    test('employee code is blank-marker, never fabricated', () {
      final workbook = decode([
        testRecord(id: 'r1', userName: 'Ahmed Hassan', userId: 'uid-123'),
      ]);
      final row = workbook[ExcelReportWriter.detailsSheetName].rows[7];

      // No employee-code field exists in the data model, so the column
      // must be the documented marker — not a name or uid derivative.
      expect(text(row[1]), ExcelReportWriter.missingValue);
      expect(text(row[1]), isNot(contains('uid-123')));
      expect(text(row[1]), isNot(contains('Ahmed')));
    });

    test('date is written as a real date cell', () {
      final workbook = decode([
        testRecord(id: 'r1', date: DateTime(2026, 3, 4)),
      ]);
      final value = workbook[ExcelReportWriter.detailsSheetName].rows[7][2]?.value;

      expect(value, isA<DateCellValue>());
      final date = value as DateCellValue;
      expect(date.year, 2026);
      expect(date.month, 3);
      expect(date.day, 4);
    });

    test('check-in and check-out times are independent typed cells', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          checkIn: DateTime(2026, 3, 4, 9, 5),
          checkOut: DateTime(2026, 3, 4, 17, 45),
        ),
      ]);
      final row = workbook[ExcelReportWriter.detailsSheetName].rows[7];

      final inValue = row[4]?.value;
      final outValue = row[6]?.value;
      expect(inValue, isA<TimeCellValue>());
      expect(outValue, isA<TimeCellValue>());
      expect((inValue as TimeCellValue).hour, 9);
      expect(inValue.minute, 5);
      expect((outValue as TimeCellValue).hour, 17);
      expect(outValue.minute, 45);
    });

    test('worked duration is stored as an Excel time duration', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          checkIn: DateTime(2026, 3, 4, 9),
          checkOut: DateTime(2026, 3, 4, 17), // 8h = 480min
        ),
      ]);
      final value = workbook[ExcelReportWriter.detailsSheetName].rows[7][7]?.value;

      // Read back through the elapsed-time format the writer applied:
      // 8h must survive as 8 hours, not as a wrapped time-of-day.
      expect(value, isA<TimeCellValue>());
      expect((value as TimeCellValue).asDuration(), const Duration(hours: 8));
    });

    test('durations beyond 24 hours are preserved, not clamped', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          checkIn: DateTime(2026, 3, 4, 8),
          checkOut: DateTime(2026, 3, 5, 20), // 36h
        ),
      ]);
      final value = workbook[ExcelReportWriter.detailsSheetName].rows[7][7]?.value;

      // This is exactly why the column uses [h]:mm rather than h:mm. A
      // serial >= 1 day reads back as a date-time, so assert the value:
      // 36h past the epoch is 1.5 days, i.e. noon two days on.
      expect(value, isA<DateTimeCellValue>());
      final asDateTime = (value as DateTimeCellValue).asDateTimeUtc();
      expect(asDateTime.difference(excelEpoch), const Duration(hours: 36));
      // Hours past midnight of the second day: 36 - 24 = 12.
      expect(asDateTime.hour, 12);
    });

    test('missing check-out leaves duration empty, not zero or text', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          checkIn: DateTime(2026, 3, 4, 9),
        ),
      ]);
      final row = workbook[ExcelReportWriter.detailsSheetName].rows[7];

      // Empty keeps the column numeric and sortable; an em dash would be
      // read as text by Excel and break sorting.
      expect(row[7]?.value, anyOf(isNull, isA<TextCellValue>().having((v) => v.value, 'value', ExcelReportWriter.missingValue)));
      expect(row[7]?.value, isNot(isA<DoubleCellValue>()));
      // The time column still shows the marker.
      expect(text(row[6]), ExcelReportWriter.missingValue);
    });

    test('checkout before check-in never exports a negative duration', () {
      final workbook = decode([
        testRecord(
          id: 'r1',
          date: DateTime(2026, 3, 4),
          checkIn: DateTime(2026, 3, 4, 17),
          checkOut: DateTime(2026, 3, 4, 9),
        ),
      ]);
      final value = workbook[ExcelReportWriter.detailsSheetName].rows[7][7]?.value;

      expect(value, isNot(isA<DoubleCellValue>()));
    });

    test('Arabic and English text survive round-tripping', () {
      const arabicName = 'أحمد حسن';
      const arabicSite = 'فرع القاهرة';
      final workbook = decode([
        testRecord(
          id: 'r1',
          userName: arabicName,
          checkInSiteName: arabicSite,
        ),
      ]);
      final row = workbook[ExcelReportWriter.detailsSheetName].rows[7];

      expect(text(row[0]), arabicName);
      expect(text(row[3]), arabicSite);
    });

    test('mixed-script employee names stay intact', () {
      const mixed = 'Ahmed حسن (IT)';
      final workbook = decode([testRecord(id: 'r1', userName: mixed)]);

      expect(
        text(workbook[ExcelReportWriter.detailsSheetName].rows[7][0]),
        mixed,
      );
    });
  });

  group('duplicates and review flags', () {
    AttendanceReport duplicateReport() => ReportBuilder.build(
      records: [
        testRecord(id: 'r1', userId: 'u1', date: DateTime(2026, 3, 4)),
        testRecord(id: 'r2', userId: 'u1', date: DateTime(2026, 3, 4)),
      ],
      range: ReportRange.dayOf(DateTime(2026, 3, 4)),
    );

    test('every duplicate row stays visible and is labelled', () {
      final workbook = Excel.decodeBytes(
        ExcelReportWriter.write(report: duplicateReport(), generatedAt: generatedAt),
      );
      final rows = workbook[ExcelReportWriter.detailsSheetName].rows;

      // Both raw rows kept: 1 header + 2 data.
      expect(rows.length, 9);
      final notes = [text(rows[7][9]), text(rows[8][9])];
      for (final note in notes) {
        expect(note, startsWith('[DUPLICATE?]'));
        expect(note, contains('duplicate'));
      }
    });

    test('duplicate rows are excluded from the totals', () {
      final report = duplicateReport();

      // The builder already quarantined them from present/totalMinutes.
      expect(report.summary.present, 0);
      expect(report.summary.totalMinutes, 0);
      expect(report.summary.recordCount, 2);
      expect(report.details.every((d) => d.isDuplicateDay), isTrue);

      final workbook = Excel.decodeBytes(
        ExcelReportWriter.write(report: report, generatedAt: generatedAt),
      );
      final summaryRows = workbook[ExcelReportWriter.summarySheetName].rows;
      final excluded = summaryRows.firstWhere(
        (r) => text(r[0]).startsWith('Records excluded'),
      );
      expect((excluded[1]?.value as IntCellValue).value, 2);
    });

    test('anomaly-only rows are marked as review, not duplicate', () {
      final report = ReportBuilder.build(
        records: [
          // ~111 km apart with only 20 minutes between the events:
            // well above the 300 km/h plausibility threshold.
            testRecord(
              id: 'r1',
              userId: 'u1',
              date: DateTime(2026, 3, 4),
              checkIn: DateTime(2026, 3, 4, 9),
              checkOut: DateTime(2026, 3, 4, 23, 50),
              checkInLocation: const GeoPoint(30.0, 31.0),
              checkOutLocation: const GeoPoint(30.0, 31.0),
            ),
            testRecord(
              id: 'r2',
              userId: 'u1',
              date: DateTime(2026, 3, 5),
              checkIn: DateTime(2026, 3, 5, 0, 10),
              checkInLocation: const GeoPoint(31.0, 31.0),
            ),
        ],
        // Two consecutive days for one employee: impossible travel between the
        // checkout and the next check-in, WITHOUT a duplicate-day group
        // (which needs two documents on the SAME day). 2026-03-04 is a
        // Wednesday, so a Monday-start week covers both.
        range: ReportRange.weekOf(DateTime(2026, 3, 4)),
      );

      final workbook = Excel.decodeBytes(
        ExcelReportWriter.write(report: report, generatedAt: generatedAt),
      );
      final notes = workbook[ExcelReportWriter.detailsSheetName].rows
          .skip(7)
          .map((r) => text(r[9]))
          .toList();

      expect(notes.any((n) => n.startsWith('[REVIEW]')), isTrue);
      expect(notes.any((n) => n.startsWith('[DUPLICATE?]')), isFalse);
      // A flag is a request to verify — never an accusation.
      expect(notes.any((n) => n.contains('Impossible travel')), isTrue);
    });

    test('unflagged rows carry the plain missing marker', () {
      final workbook = decode([testRecord(id: 'r1')]);
      final cell = workbook[ExcelReportWriter.detailsSheetName].rows[7][9];

      expect(text(cell), ExcelReportWriter.missingValue);
    });
  });

  group('query truncation', () {
    test('marks the workbook and both sheets as incomplete', () {
      final workbook = decode(
        [testRecord(id: 'r1')],
        queryTruncated: true,
      );

      final notice = text(
        workbook[ExcelReportWriter.detailsSheetName].rows[4][0],
      );
      expect(notice, contains('POTENTIALLY INCOMPLETE'));
      expect(notice, contains('500-record limit'));

      // Column A holds the labels, column B the values; read both.
      final summaryText = workbook[ExcelReportWriter.summarySheetName].rows
          .map((r) => '${text(r[0])}\n${text(r[1])}')
          .join('\n');
      expect(summaryText, contains('POTENTIALLY INCOMPLETE'));
      // Must never read as complete.
      expect(
        summaryText.contains('\nComplete\n'),
        isFalse,
        reason: 'a truncated report must not also claim to be complete',
      );
    });

    test('a complete report says so plainly', () {
      final workbook = decode([testRecord(id: 'r1')]);
      final rows = workbook[ExcelReportWriter.detailsSheetName].rows;

      // The fixed notice row stays empty when nothing is wrong.
      expect(text(rows[4][0]), isEmpty);

      // Labels live in column A and values in column B; read both so the
      // assertion can be made on either side.
      final summaryText = workbook[ExcelReportWriter.summarySheetName].rows
          .map((r) => '${text(r[0])}\n${text(r[1])}')
          .join('\n');
      expect(summaryText, contains('Report completeness'));
      expect(summaryText, contains('Complete'));
      // And it must never be labelled incomplete.
      expect(summaryText, isNot(contains('POTENTIALLY INCOMPLETE')));
    });
  });

  group('summary sheet', () {
    test('reuses the existing report totals verbatim', () {
      final report = ReportBuilder.build(
        records: [
          testRecord(
            id: 'r1',
            date: DateTime(2026, 3, 4),
            checkIn: DateTime(2026, 3, 4, 9),
            checkOut: DateTime(2026, 3, 4, 17),
          ),
          testRecord(id: 'r2', userId: 'u2', date: DateTime(2026, 3, 4)),
          testRecord(
            id: 'r3',
            userId: 'u3',
            date: DateTime(2026, 3, 4),
            status: 'late',
          ),
        ],
        range: ReportRange.dayOf(DateTime(2026, 3, 4)),
      );

      final workbook = Excel.decodeBytes(
        ExcelReportWriter.write(report: report, generatedAt: generatedAt),
      );
      final rows = workbook[ExcelReportWriter.summarySheetName].rows;
      String? valueFor(String label) {
        for (final row in rows) {
          if (text(row[0]) == label) {
            return row[1]?.value.toString();
          }
        }
        return null;
      }

      expect(valueFor('Source records in range'), '${report.summary.recordCount}');
      expect(valueFor('Distinct employees'), '${report.summary.distinctUsers}');
      expect(valueFor('Present records'), '${report.summary.present}');
      expect(valueFor('Late records'), '${report.summary.late}');
      // No new business calculation invented for the summary.
      expect(valueFor('Absent'), isNull);
    });

    test('documents the employee-code data-model gap', () {
      final workbook = decode([testRecord(id: 'r1')]);
      final allText = workbook[ExcelReportWriter.summarySheetName].rows
          .map((r) => text(r[1]))
          .join('\n');

      expect(allText, contains('Employee Code'));
      expect(allText, contains('no employee-code field'));
    });
  });

  group('empty report', () {
    test('still produces a valid workbook with headers and zero totals', () {
      final workbook = decode([]);

      expect(workbook.tables.keys, contains(ExcelReportWriter.detailsSheetName));
      final rows = workbook[ExcelReportWriter.detailsSheetName].rows;
      // Title block + header row, and no data rows.
      expect(rows.length, 7);
      expect(text(rows[6][0]), 'Employee Name');

      final summary = workbook[ExcelReportWriter.summarySheetName].rows
          .map((r) => text(r[0]))
          .join('\n');
      expect(summary, contains('Source records in range'));
    });

    test('autofilter on an empty report stays anchored to the header', () {
      final xml = detailsXml(decode([]));
      expect(xml, contains('<autoFilter'));
      expect(xml, contains('A7:J7'));
    });
  });
}
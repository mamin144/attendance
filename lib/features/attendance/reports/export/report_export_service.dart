import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/reports/export/excel_report_writer.dart';
import 'package:attendance/features/attendance/reports/export/report_export_gateway.dart';
import 'package:attendance/features/attendance/reports/export/report_export_naming.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

/// Outcome of one export attempt.
class ReportExportResult {
  /// Filename handed to the share sheet.
  final String fileName;

  /// Absolute path the bytes were written to.
  final String savedPath;

  /// Size of the generated workbook in bytes.
  final int byteCount;

  /// True when the source query had hit its record page limit, so the
  /// caller can repeat the incompleteness warning to the user.
  final bool potentiallyIncomplete;

  const ReportExportResult({
    required this.fileName,
    required this.savedPath,
    required this.byteCount,
    required this.potentiallyIncomplete,
  });
}

/// Turns an already-loaded [AttendanceReport] into a shareable `.xlsx`.
///
/// Deliberately thin: it owns no aggregation and no querying. It reuses
/// the report the user is already looking at, so the export can never
/// contain more data than the screen is allowed to show — the workbook is
/// an output format, not a way around report scoping.
class ReportExportService {
  // Nullable override + lazy default, matching the other services.
  final ReportExportGateway? _gatewayOverride;

  ReportExportService({ReportExportGateway? gateway})
      : _gatewayOverride = gateway;

  ReportExportGateway get _resolvedGateway =>
      _gatewayOverride ?? createDefaultExportGateway();

  /// Builds the workbook bytes for [report] without saving them.
  ///
  /// Exposed separately so callers (and tests) can inspect the file
  /// without touching the file system. Workbook generation itself is
  /// pure, so failures here are programming/encoding errors rather than
  /// anything environmental.
  List<int> buildBytes({
    required AttendanceReport report,
    DateTime? generatedAt,
    bool rightToLeft = false,
  }) {
    try {
      return ExcelReportWriter.write(
        report: report,
        generatedAt: generatedAt ?? DateTime.now(),
        rightToLeft: rightToLeft,
        companyName: CompanyScope.currentName,
      );
    } on AppException {
      rethrow;
    } catch (e) {
      throw AppException(
        message: 'Could not build the Excel file. Please try again.',
        originalException: e,
      );
    }
  }

  /// The export filename for [range], e.g.
  /// `Attendance_Weekly_2026-10-12_to_2026-10-18.xlsx`.
  String fileNameFor(ReportRange range) => ReportExportNaming.fileName(range);

  /// Generates and shares the workbook for [report].
  ///
  /// Writes nothing to Firestore: this path only reads the report it is
  /// given and produces a file.
  Future<ReportExportResult> export({
    required AttendanceReport report,
    bool rightToLeft = false,
    DateTime? generatedAt,
  }) async {
    final stamp = generatedAt ?? DateTime.now();
    final fileName = fileNameFor(report.range);
    final bytes = buildBytes(
      report: report,
      generatedAt: stamp,
      rightToLeft: rightToLeft,
    );

    String savedPath;
    try {
      savedPath = await _resolvedGateway.saveAndShare(
        fileName: fileName,
        bytes: bytes,
        subject: 'Attendance report ($fileName)',
      );
    } on AppException {
      rethrow;
    } catch (e) {
      throw AppException(
        message: 'Could not save or share the Excel file. '
            'Check your storage and try again.',
        originalException: e,
      );
    }

    return ReportExportResult(
      fileName: fileName,
      savedPath: savedPath,
      byteCount: bytes.length,
      potentiallyIncomplete: report.queryTruncated,
    );
  }
}
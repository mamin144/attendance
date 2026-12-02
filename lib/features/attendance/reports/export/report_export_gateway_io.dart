/// Native (Android/iOS) export implementation: writes the workbook into the
/// application documents directory and hands it to the Android share/save
/// sheet via `share_plus`.
///
/// Android behavior is preserved exactly as before (same directory policy,
/// same share-sheet flow, no unrestricted public storage path).
library;

import 'dart:io';

import 'package:attendance/features/attendance/reports/export/report_export_gateway.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Native default gateway instance (see the conditional selector in
/// `report_export_gateway.dart`).
const ReportExportGateway kDefaultGateway = PlatformReportExportGateway();

/// Platform implementation backed by `path_provider` + `share_plus`.
class PlatformReportExportGateway implements ReportExportGateway {
  const PlatformReportExportGateway();

  /// Sub-directory used for exports inside the app documents directory.
  static const String folderName = 'Attendance Reports';

  @override
  Future<String> saveAndShare({
    required String fileName,
    required List<int> bytes,
    String? subject,
  }) async {
    final directory = await _targetDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: subject,
        // No body text: the file IS the message, and prepending chatter
        // would end up in the recipient's email body.
        text: null,
      ),
    );
    return file.path;
  }

  Future<Directory> _targetDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${base.path}${Platform.pathSeparator}$folderName',
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }
}

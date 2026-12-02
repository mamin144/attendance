/// Web-only export gateway: hands the generated workbook to the browser as
/// a native file download (`Blob` → object URL → anchor download).
///
/// Nothing is written to any file system on Web: the bytes stay in memory
/// for the duration of the download and the browser (or the PWA host page)
/// decides where to save them. The share-sheet concept does not exist on
/// Web, so [saveAndShare] here means "trigger a download with the same
/// filename and same bytes as the Android share sheet would carry".
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:attendance/features/attendance/reports/export/report_export_gateway.dart';
import 'package:web/web.dart' as web;

/// MIME type for .xlsx binaries (used for the Blob).
const _xlsxMimeType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Marker returned as `savedPath` on Web: there is no filesystem path, but
/// `ReportExportResult` needs a non-empty honest value. UI shows the plain
/// `fileName`; the marker only makes the underlying platform explicit.
const String fileDownloadMarkerPrefix = 'download:';

/// Web default gateway instance (see the conditional selector in
/// `report_export_gateway.dart`).
const ReportExportGateway kDefaultGateway = WebReportExportGateway();

class WebReportExportGateway implements ReportExportGateway {
  const WebReportExportGateway();

  @override
  Future<String> saveAndShare({
    required String fileName,
    required List<int> bytes,
    String? subject,
  }) async {
    // [subject] is accepted for gateway-contract parity; a download has
    // no share metadata on Web.
    //
    // Errors propagate raw: ReportExportService already wraps ANY gateway
    // error into the user-facing AppException ('Could not save or share
    // the Excel file...'), including browser download blockers.
    final data = Uint8List.fromList(bytes).toJS;

    final blob = web.Blob(
      <web.BlobPart>[data].toJS,
      web.BlobPropertyBag(type: _xlsxMimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final link = web.HTMLAnchorElement();
    link.href = url;
    link.download = fileName;
    // Download instead of navigating: the current page must stay alive
    // so the reported session/queue state is not dismissed.
    link.target = '_self';
    web.document.body!.appendChild(link);
    link.click();
    link.remove();
    // Revoke on a defer, not inline: revoking synchronously after click()
    // can cancel a just-started download in some browsers (especially
    // WebKit/Safari). The URL is tiny metadata; a 2s lifecycle is safe.
    Timer(const Duration(seconds: 2), () => web.URL.revokeObjectURL(url));
    return '$fileDownloadMarkerPrefix$fileName';
  }
}

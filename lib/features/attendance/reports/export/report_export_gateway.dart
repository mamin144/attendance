/// Writes the generated workbook to storage and hands it to the platform
/// share/save sheet (native) or triggers a browser download (Web).
///
/// Declared as an interface so the export flow can be exercised in unit
/// tests without platform channels: `path_provider` and `share_plus` both
/// resolve through method channels that simply do not exist under
/// `flutter test`.
///
/// Saving lives in the application documents directory, never in shared
/// public storage: Android's scoped storage rejects unrestricted public
/// paths, and the share sheet is the supported way for the user to place
/// the file wherever they want it (Drive, Downloads, mail, …).
///
/// Platform selection is a conditional import: the native implementation
/// is compiled only for VM targets, the Web implementation only for web
/// targets, so neither `dart:io` nor `package:web` leaks into the other
/// bundle. Report contents, format, naming and access handling stay
/// identical across platforms — only the delivery step differs.
library;

import 'report_export_gateway_io.dart'
    if (dart.library.html) 'report_export_gateway_web.dart' as impl;

/// Exports always go through this interface; [createDefaultExportGateway]
/// resolves the platform implementation.
abstract class ReportExportGateway {
  /// Persists [bytes] under [fileName] and opens the share sheet (native)
  /// or triggers a download (Web).
  ///
  /// Returns the written path (native) or a `download:` marker (Web).
  /// Throws on any failure so the caller can surface it — a silently
  /// skipped export would look like a successful one.
  Future<String> saveAndShare({
    required String fileName,
    required List<int> bytes,
    String? subject,
  });
}

/// Platform default: `report_export_gateway_io.dart` on native targets,
/// `report_export_gateway_web.dart` on web targets. Both files expose a
/// `kDefaultGateway` const implementing this interface.
ReportExportGateway createDefaultExportGateway() => impl.kDefaultGateway;

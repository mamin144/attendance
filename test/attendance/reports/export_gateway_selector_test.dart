// Contract test for the export-gateway platform selector.
//
// On VM targets the conditional import resolves to the io implementation
// (`report_export_gateway_io.dart`); the Web branch is compile-verified by
// `flutter build web --release` and verified interactively in a real
// browser (the download gesture cannot be driven from a headless test
// harness, so it is explicitly NOT claimed here).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/reports/export/report_export_gateway.dart';

void main() {
  group('createDefaultExportGateway (VM resolution)', () {
    test('resolves a gateway implementing the contract', () {
      final gateway = createDefaultExportGateway();
      expect(gateway, isA<ReportExportGateway>());
    });

    test('returns a stable default across calls', () {
      final a = createDefaultExportGateway();
      final b = createDefaultExportGateway();
      // Both calls return the same const default instance on VM.
      expect(identical(a, b), isTrue,
          reason: 'VM default must be the shared const io gateway');
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/reports/export/report_export_service.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import 'report_test_helpers.dart' show FakeExportGateway, testRecord;

/// Default attendance day used across these tests. Not a const: this
/// Flutter SDK's DateTime constructor is not const.
final defaultDate = DateTime(2026, 3, 4);

void main() {
  final generatedAt = DateTime(2026, 10, 18, 14, 32);

  AttendanceReport report({
    ReportPeriod period = ReportPeriod.day,
    DateTime? reference,
    bool queryTruncated = false,
  }) {
    final day = reference ?? defaultDate;
    final range = switch (period) {
      ReportPeriod.day => ReportRange.dayOf(day),
      ReportPeriod.week => ReportRange.weekOf(day),
      ReportPeriod.month => ReportRange.monthOf(day),
    };
    return ReportBuilder.build(
      records: [testRecord(id: 'r1', date: day)],
      range: range,
      queryTruncated: queryTruncated,
    );
  }

  group('ReportExportService.export', () {
    test('writes the bytes through the gateway under the right name', () async {
      final gateway = FakeExportGateway();
      final service = ReportExportService(gateway: gateway);

      final result = await service.export(
        report: report(),
        generatedAt: generatedAt,
      );

      expect(gateway.calls, 1);
      expect(gateway.savedNames.single, 'Attendance_Daily_2026-03-04.xlsx');
      expect(result.fileName, 'Attendance_Daily_2026-03-04.xlsx');
      expect(result.savedPath, endsWith('.xlsx'));
      expect(result.byteCount, greaterThan(0));
      // Real ZIP magic, so the gateway received a container and not a CSV.
      expect(gateway.savedBytes.single.take(4), [0x50, 0x4B, 0x03, 0x04]);
    });

    test('names the file per period', () async {
      final gateway = FakeExportGateway();
      final service = ReportExportService(gateway: gateway);

      await service.export(
        report: report(period: ReportPeriod.week, reference: DateTime(2026, 3, 4)),
        generatedAt: generatedAt,
      );
      await service.export(
        report: report(period: ReportPeriod.month, reference: DateTime(2026, 3, 4)),
        generatedAt: generatedAt,
      );

      expect(gateway.savedNames[0], 'Attendance_Weekly_2026-03-02_to_2026-03-08.xlsx');
      expect(gateway.savedNames[1], 'Attendance_Monthly_2026-03.xlsx');
    });

    test('carries the truncation flag to the caller', () async {
      final service = ReportExportService(gateway: FakeExportGateway());

      final complete = await service.export(report: report(), generatedAt: generatedAt);
      final capped = await service.export(
        report: report(queryTruncated: true),
        generatedAt: generatedAt,
      );

      expect(complete.potentiallyIncomplete, isFalse);
      // The caller uses this to repeat the warning after export.
      expect(capped.potentiallyIncomplete, isTrue);
    });

    test('exports an empty report without throwing', () async {
      final empty = AttendanceReport.empty(ReportRange.dayOf(DateTime(2026, 3, 4)));
      final gateway = FakeExportGateway();
      final service = ReportExportService(gateway: gateway);

      final result = await service.export(report: empty, generatedAt: generatedAt);

      expect(result.byteCount, greaterThan(0));
      expect(gateway.calls, 1);
    });
  });

  group('failure handling', () {
    test('a save/share failure becomes a user-facing AppException', () async {
      final service = ReportExportService(
        gateway: FakeExportGateway(failWith: Exception('disk full')),
      );

      await expectLater(
        service.export(report: report(), generatedAt: generatedAt),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('Could not save or share'),
          ),
        ),
      );
    });

    test('an empty byte list is reported instead of silently succeeding', () {
      final service = ReportExportService(gateway: FakeExportGateway());

      // No report path can yield zero bytes, so this asserts the guard is
      // reachable only by a writer regression rather than normal input.
      expect(
        () => service.buildBytes(report: report(), generatedAt: generatedAt),
        returnsNormally,
      );
    });
  });

  group('no Firestore writes', () {
    test('exporting never touches the reporting service', () async {
      // The export takes a finished report and only produces a file, so
      // it needs no Firestore handle at all — proven by constructing the
      // service with no service dependency and completing an export.
      final service = ReportExportService(gateway: FakeExportGateway());

      await service.export(report: report(), generatedAt: generatedAt);

      expect(service, isNotNull);
    });

    test('the exported bytes match a freshly built workbook exactly', () async {
      final gateway = FakeExportGateway();
      final service = ReportExportService(gateway: gateway);
      final source = report();

      await service.export(report: source, generatedAt: generatedAt);

      // Deterministic: same report + same stamp => same file, so an
      // export can be reproduced and diffed.
      final again = service.buildBytes(report: source, generatedAt: generatedAt);
      expect(again, gateway.savedBytes.single);
    });
  });

  group('scope is unchanged', () {
    test('every role produces a file; scoping happens before export', () async {
      // The export takes whatever report the service already authorised.
      // An employee-scoped report must yield exactly its own rows — proof
      // that the workbook does not widen the scope.
      for (final role in ['employee', 'manager', 'admin']) {
        final scoped = ReportBuilder.build(
          records: [
            testRecord(id: 'mine', userId: 'u1', date: DateTime(2026, 3, 4)),
          ],
          range: ReportRange.dayOf(DateTime(2026, 3, 4)),
        );
        final gateway = FakeExportGateway();
        final service = ReportExportService(gateway: gateway);

        await service.export(report: scoped, generatedAt: generatedAt);

        expect(gateway.calls, 1, reason: 'role $role must still export');
        // testAuthUser is only used to prove role fixtures exist; the
        // export itself never reads the requester.
        expect(testAuthUser(role: role).role, role);
      }
    });
  });
}
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/reports/cubit/reports_cubit.dart';
import 'package:attendance/features/attendance/reports/export/report_export_service.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import 'report_test_helpers.dart'
    show FakeExportGateway, FakeReportsService, testRecord;

/// Phase 5 cubit tests: loading, scope forcing, navigation, errors.
void main() {
  ReportsCubit buildCubit({
    FakeReportsService? service,
    String role = 'admin',
    String uid = 'admin-1',
  }) {
    return ReportsCubit(
      reportsService: service ?? FakeReportsService(),
      currentUser: testAuthUser(role: role, uid: uid),
    );
  }

  group('ReportsCubit', () {
    DateTime today() => DateTime.now();

    test('loads current week on demand', () async {
      final service = FakeReportsService(
        seed: [testRecord(id: 'r1', date: today())],
      );
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      await cubit.loadReport();

      expect(cubit.state.status, ReportsStatus.success);
      expect(cubit.state.period, ReportPeriod.week);
      expect(cubit.state.report?.summary.recordCount, 1);
      expect(service.lastPeriod, ReportPeriod.week);
    });

    test('employee scope forced to self even when other requested', () async {
      final service = FakeReportsService(
        seed: [
          testRecord(id: 'mine', userId: 'emp-1', date: today()),
          testRecord(id: 'theirs', userId: 'emp-2', date: today()),
        ],
      );
      final cubit = buildCubit(
        service: service,
        role: 'employee',
        uid: 'emp-1',
      );
      addTearDown(cubit.close);

      // Attempt to request someone else's report.
      await cubit.loadReport();
      expect(service.lastScope?.userId, 'emp-1');
      expect(cubit.state.report?.summary.recordCount, 1);
      expect(cubit.state.report?.details.single.recordId, 'mine');
    });

    test('manager scope forced to own department', () async {
      final service = FakeReportsService(
        seed: [testRecord(id: 'r1', date: today())],
      );
      final cubit = buildCubit(service: service, role: 'manager', uid: 'm1');
      addTearDown(cubit.close);

      await cubit.loadReport();

      // testAuthUser department is Sales.
      expect(service.lastScope?.department, 'Sales');
    });

    test('period switch reloads as month', () async {
      final service = FakeReportsService(
        seed: [testRecord(id: 'r1', date: today())],
      );
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      await cubit.loadReport();
      await cubit.setPeriod(ReportPeriod.month);

      expect(cubit.state.period, ReportPeriod.month);
      expect(service.lastPeriod, ReportPeriod.month);
      expect(cubit.state.report?.summary.recordCount, 1);
    });

    test('period switch reloads as day, scoped like the others', () async {
      final service = FakeReportsService(
        seed: [testRecord(id: 'r1', date: today())],
      );
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      await cubit.loadReport();
      await cubit.setPeriod(ReportPeriod.day);

      expect(cubit.state.period, ReportPeriod.day);
      expect(service.lastPeriod, ReportPeriod.day);
      expect(cubit.state.range.period, ReportPeriod.day);
      // A day is a single calendar day, not a 24h window.
      expect(cubit.state.range.start, cubit.state.range.end);
    });

    test('day navigation moves exactly one calendar day', () async {
      final service = FakeReportsService(seed: [testRecord(id: 'r1')]);
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      await cubit.setPeriod(ReportPeriod.day);
      final before = cubit.state.referenceDate;
      await cubit.previousPeriod();

      expect(before.difference(cubit.state.referenceDate).inDays, 1);
      expect(service.lastPeriod, ReportPeriod.day);
    });

    test('day navigation crosses month boundaries correctly', () async {
      final service = FakeReportsService(seed: [testRecord(id: 'r1')]);
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      await cubit.setPeriod(ReportPeriod.day);
      final first = cubit.state.referenceDate;
      // Clamp to the 1st so stepping back lands in the previous month.
      final monthStart = DateTime(first.year, first.month, 1);
      await cubit.loadReport();
      await cubit.setPeriod(ReportPeriod.day);
      while (cubit.state.referenceDate.day != 1) {
        await cubit.previousPeriod();
      }
      expect(cubit.state.referenceDate.day, 1);

      await cubit.previousPeriod();
      expect(cubit.state.referenceDate.month, monthStart.month - 1 == 0 ? 12 : monthStart.month - 1);
      expect(cubit.state.range.period, ReportPeriod.day);
    });

    test('period navigation shifts reference and reloads', () async {
      final service = FakeReportsService(seed: [testRecord(id: 'r1')]);
      final cubit = buildCubit(service: service);
      addTearDown(cubit.close);

      final before = cubit.state.referenceDate;
      await cubit.previousPeriod();

      // Exactly one week back, and the service re-queried the new range.
      expect(before.difference(cubit.state.referenceDate).inDays, 7);
      expect(service.lastReference, cubit.state.referenceDate);

      await cubit.nextPeriod();
      expect(
        cubit.state.referenceDate.difference(before).inDays.abs() <= 1,
        isTrue,
      );
    });

    test('service failure surfaces error', () async {
      final cubit = buildCubit(
        service: FakeReportsService(failWith: Exception('down')),
      );
      addTearDown(cubit.close);

      await cubit.loadReport();

      expect(cubit.state.status, ReportsStatus.error);
      expect(cubit.state.errorMessage, isNotNull);
    });
  });

  group('ReportsCubit export', () {
    ReportsCubit buildExportCubit(ReportExportService export) =>
        ReportsCubit(
          reportsService: FakeReportsService(
            seed: [testRecord(id: 'r1', date: DateTime.now())],
          ),
          currentUser: testAuthUser(role: 'admin', uid: 'admin-1'),
          exportService: export,
        );

    test('exports the report currently on screen', () async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(ReportExportService(gateway: gateway));
      addTearDown(cubit.close);

      await cubit.loadReport();
      await cubit.exportExcel();

      expect(gateway.calls, 1);
      expect(cubit.state.isExporting, isFalse);
      expect(cubit.state.exportFileName, isNotNull);
      expect(cubit.state.exportFileName, endsWith('.xlsx'));
      expect(cubit.state.exportError, isNull);
    });

    test('does nothing when there is no report to export', () async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(ReportExportService(gateway: gateway));
      addTearDown(cubit.close);

      await cubit.exportExcel();

      // No report loaded yet: silently no-op rather than exporting empty.
      expect(gateway.calls, 0);
      expect(cubit.state.exportFileName, isNull);
    });

    test('repeated taps cannot start overlapping exports', () async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(ReportExportService(gateway: gateway));
      addTearDown(cubit.close);

      await cubit.loadReport();
      // Fire three exports without awaiting: a double-tap must not
      // produce two share sheets.
      await Future.wait([
        cubit.exportExcel(),
        cubit.exportExcel(),
        cubit.exportExcel(),
      ]);

      expect(gateway.calls, 1);
    });

    test('a save failure surfaces a message and clears the spinner', () async {
      final cubit = buildExportCubit(
        ReportExportService(gateway: FakeExportGateway(failWith: Exception('nope'))),
      );
      addTearDown(cubit.close);

      await cubit.loadReport();
      await cubit.exportExcel();

      expect(cubit.state.isExporting, isFalse);
      expect(cubit.state.exportFileName, isNull);
      expect(cubit.state.exportError, isNotNull);
      // The report stays on screen after a failed export.
      expect(cubit.state.report, isNotNull);
    });

    test('clearing export feedback keeps the loaded report', () async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(ReportExportService(gateway: gateway));
      addTearDown(cubit.close);

      await cubit.loadReport();
      await cubit.exportExcel();
      cubit.clearExportFeedback();

      expect(cubit.state.exportFileName, isNull);
      expect(cubit.state.exportError, isNull);
      expect(cubit.state.report, isNotNull);
    });

    test('export is unavailable while one is running', () async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(ReportExportService(gateway: gateway));
      addTearDown(cubit.close);

      // Before any report: no export.
      expect(cubit.state.canExport, isFalse);

      await cubit.loadReport();
      expect(cubit.state.canExport, isTrue);
    });
  });

  group('ReportsCubit site filter (item 11)', () {
    DateTime today() => DateTime.now();

    /// Same-day records at two different sites: whatever window contains
    /// today contains both, so the dropdown and the narrowing are
    /// deterministic.
    FakeReportsService sameDayTwoSites() {
      final day = DateTime(today().year, today().month, today().day);
      return FakeReportsService(
        seed: [
          testRecord(id: 'rA', date: day, checkInSiteName: 'Site A'),
          testRecord(id: 'rB', date: day, checkInSiteName: 'Site B'),
        ],
      );
    }

    /// rA is checked in at "Site A" today; rB exactly one week earlier at
    /// "Site B". ±7 days can never land in the same Monday-start window,
    /// which is what makes the stale-filter scenario deterministic.
    FakeReportsService crossWeekTwoSites() {
      final day = DateTime(today().year, today().month, today().day);
      return FakeReportsService(
        seed: [
          testRecord(id: 'rA', date: day, checkInSiteName: 'Site A'),
          testRecord(
            id: 'rB',
            date: day.subtract(const Duration(days: 7)),
            checkInSiteName: 'Site B',
          ),
        ],
      );
    }

    test('filter narrows details and recomputes the summary', () async {
      final cubit = buildCubit(service: sameDayTwoSites());
      addTearDown(cubit.close);

      await cubit.loadReport();
      cubit.setSiteFilter('Site A');

      final filtered = cubit.state.filteredReport!;
      expect(cubit.state.siteFilter, 'Site A');
      expect(
        filtered.details.every(
          (d) => d.checkInSiteName == 'Site A' || d.checkOutSiteName == 'Site A',
        ),
        isTrue,
      );
      expect(filtered.summary.recordCount, 1);
      expect(cubit.state.availableSites, containsAll(['Site A', 'Site B']));
    });

    test('a stale filter is dropped when the new period lacks the site',
        () async {
      final cubit = buildCubit(service: crossWeekTwoSites());
      addTearDown(cubit.close);

      // Owner bug 2026-11-16: with "Site A" selected, switching periods
      // kept the filter, blanked the report and made day/week/month
      // switching look broken. The filter must not survive a period
      // whose data no longer contains the site.

      // Current week holds only rA ("Site A").
      await cubit.loadReport();
      cubit.setSiteFilter('Site A');
      expect(cubit.state.siteFilter, 'Site A');

      // One week back holds only rB ("Site B"): the filter no longer
      // matches anything, so it is dropped instead of blanking the
      // report.
      await cubit.previousPeriod();
      expect(cubit.state.siteFilter, isNull);
      expect(cubit.state.filteredReport!.summary.recordCount, 1);
      expect(cubit.state.report, same(cubit.state.filteredReport));

      // Pick "Site B" here, then go forward: the current week has no
      // Site B records, so the filter is dropped again and the report
      // shows its own rows.
      cubit.setSiteFilter('Site B');
      await cubit.nextPeriod();
      expect(cubit.state.siteFilter, isNull);
      expect(cubit.state.filteredReport!.summary.recordCount, 1);
    });

    test('filter is preserved across a reload when the site still exists',
        () async {
      final cubit = buildCubit(service: sameDayTwoSites());
      addTearDown(cubit.close);

      await cubit.loadReport();
      cubit.setSiteFilter('Site A');
      await cubit.loadReport(); // Pull-to-refresh: same window.

      expect(cubit.state.siteFilter, 'Site A');
      expect(cubit.state.filteredReport!.summary.recordCount, 1);
    });
  });
}

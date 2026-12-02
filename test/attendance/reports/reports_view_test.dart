import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/reports/cubit/reports_cubit.dart';
import 'package:attendance/features/attendance/reports/view/reports_view.dart';
import 'package:attendance/features/attendance/reports/export/report_export_service.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';
import 'package:attendance/l10n/app_localizations.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;
import 'report_test_helpers.dart'
    show FakeExportGateway, FakeReportsService, testRecord;

/// Phase 5 widget tests: selectors, summary, details, states, badges.
/// Bounded pumps (message auto-dismiss timers).
void main() {
  /// Redesigned surfaces resolve theme extensions, so the harness
  /// provides the real theme plus an initialized ScreenUtil.
  Widget wrap(ReportsCubit cubit) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReportsView(
            user: testAuthUser(role: 'admin', uid: 'admin-1'),
            reportsCubit: cubit,
          ),
        ),
      ),
    );
  }

  ReportsCubit buildCubit(FakeReportsService service) {
    // No manual close: the view's provider owns disposal (single close).
    return ReportsCubit(
      reportsService: service,
      currentUser: testAuthUser(role: 'admin', uid: 'admin-1'),
    );
  }

  /// Cubit whose export path never touches a platform channel.
  ReportsCubit buildExportCubit(
    FakeReportsService service,
    FakeExportGateway gateway,
  ) {
    return ReportsCubit(
      reportsService: service,
      currentUser: testAuthUser(role: 'admin', uid: 'admin-1'),
      exportService: ReportExportService(gateway: gateway),
    );
  }

  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  DateTime today() => DateTime.now();

  group('ReportsView', () {
    testWidgets('week/month selector switches period label', (tester) async {
      final cubit = buildCubit(
        FakeReportsService(
          seed: [testRecord(id: 'r1', date: today())],
        ),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.text('Day'), findsOneWidget);
      expect(find.text('Week'), findsOneWidget);
      expect(find.text('Month'), findsOneWidget);

      await tester.tap(find.text('Month'));
      await settleShort(tester);

      // Month label contains the year; week label contains an en dash.
      expect(find.textContaining('202'), findsWidgets);
    });

    testWidgets('day period selector shows a single-date range', (
      tester,
    ) async {
      final now = today();
      final cubit = buildCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: now)]),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Day'));
      await settleShort(tester);

      expect(cubit.state.period, ReportPeriod.day);
      // A day range carries an explicit month, not an en-dashed span.
      final label = cubit.state.range.label;
      expect(label, contains(DateFormat('MMM d').format(now)));
      expect(label, isNot(contains('–')));
    });

    testWidgets('summary cards show present/late/hours', (tester) async {
      final now = today();
      final cubit = buildCubit(
        FakeReportsService(
          seed: [
            testRecord(
              id: 'full',
              date: now,
              checkIn: DateTime(now.year, now.month, now.day, 9),
              checkOut: DateTime(now.year, now.month, now.day, 17),
            ),
            testRecord(id: 'open', date: now, status: 'late', userId: 'u2'),
          ],
        ),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.text('Present'), findsWidgets);
      expect(find.text('Late'), findsWidgets);
      expect(find.text('Hours'), findsOneWidget);
      expect(find.text('8h 0m'), findsOneWidget);
    });

    testWidgets('details show times, sites, and status', (tester) async {
      final cubit = buildCubit(
        FakeReportsService(
          seed: [
            testRecord(
              id: 'r1',
              date: today(),
              checkInSiteName: 'Site A',
              checkOutSiteName: 'Site B',
            ),
          ],
        ),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.textContaining('In: Site A'), findsOneWidget);
      expect(find.textContaining('Out: Site B'), findsOneWidget);
      expect(find.text('present'), findsNothing);
    });

    testWidgets('anomaly badge with reason displays', (tester) async {
      final now = today();
      // Same-day impossible travel: 09:00 checkout at A, 09:20 check-in
      // ~111km north. Times keep it inside any week containing today.
      // P4.1: two documents for one employee on one day are also a
      // quarantined duplicate group, so BOTH rows carry a Review badge
      // here; only the later row shows the travel reason. The
      // "later event only" rule itself is covered in anomaly_test.dart.
      final inTime = DateTime(now.year, now.month, now.day, 9);
      final cubit = buildCubit(
        FakeReportsService(
          seed: [
            testRecord(
              id: 'r1',
              date: now,
              checkIn: inTime.subtract(const Duration(hours: 1)),
              checkOut: inTime,
              checkInLocation: const GeoPoint(30.0, 31.0),
              checkOutLocation: const GeoPoint(30.0, 31.0),
            ),
            testRecord(
              id: 'r2',
              date: now,
              checkIn: inTime.add(const Duration(minutes: 20)),
              checkInLocation: const GeoPoint(31.0, 31.0),
            ),
          ],
        ),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.text('Review'), findsNWidgets(2));
      expect(find.textContaining('Impossible travel'), findsOneWidget);
      expect(
        find.textContaining('Possible duplicate record for this day'),
        findsNWidgets(2),
      );
    });

    testWidgets('empty period shows empty state', (tester) async {
      final cubit = buildCubit(FakeReportsService());

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.text('No attendance in this period.'), findsOneWidget);
    });

    testWidgets('truncated query shows incompleteness notice', (
      tester,
    ) async {
      final cubit = buildCubit(
        FakeReportsService(
          seed: [testRecord(id: 'r1', date: today())],
          forceTruncated: true,
        ),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      // Report still renders… summary stays visible.
      expect(find.text('Present'), findsWidgets);
      // …but never as "complete": the limit notice is shown.
      expect(find.textContaining('may be incomplete'), findsOneWidget);
      expect(
        find.textContaining('${ReportsService.reportPageLimit}-record limit'),
        findsOneWidget,
      );
    });

    testWidgets('complete report shows no truncation notice', (tester) async {
      final cubit = buildCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.text('Present'), findsWidgets);
      expect(find.textContaining('may be incomplete'), findsNothing);
    });

    testWidgets('service failure shows error feedback', (tester) async {
      final cubit = buildCubit(FakeReportsService(failWith: Exception('down')));

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      expect(find.textContaining('down'), findsOneWidget);
    });

    testWidgets('loading indicator shows while fetching', (tester) async {
      final service = FakeReportsService(
        seed: [testRecord(id: 'r1', date: today())],
      )..hold();
      final cubit = buildCubit(service);

      await tester.pumpWidget(wrap(cubit));
      final pending = cubit.loadReport();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      service.release();
      await pending;
      await settleShort(tester);

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('ReportsView export', () {
    testWidgets('export action is disabled until a report is loaded', (
      tester,
    ) async {
      // The view loads a report on creation, so assert the invariant on the
      // cubit rather than a race with that initial load.
      final cubit = buildCubit(FakeReportsService());

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      // With a loaded report the action is live...
      expect(cubit.state.canExport, isTrue);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Export Excel'),
            )
            .onPressed,
        isNotNull,
      );

      // ...and an empty report still allows an export (an empty workbook
      // is a legitimate result), so availability is tied to load state.
      final reloaded = buildCubit(FakeReportsService());
      addTearDown(reloaded.close);
      expect(reloaded.state.canExport, isFalse);
    });

    testWidgets('export action is enabled once a report is on screen', (
      tester,
    ) async {
      final cubit = buildCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Export Excel'),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('tapping export writes a file and confirms it', (tester) async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
        gateway,
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(gateway.calls, 1);
      expect(gateway.savedNames.single, endsWith('.xlsx'));
      expect(find.textContaining('exported'), findsOneWidget);
    });

    testWidgets('a truncated report must be confirmed before export', (
      tester,
    ) async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(
        FakeReportsService(
          seed: [testRecord(id: 'r1', date: today())],
          forceTruncated: true,
        ),
        gateway,
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The gate appears, and nothing was exported yet.
      expect(find.text('Export possibly incomplete report?'), findsOneWidget);
      expect(gateway.calls, 0);

      // Cancelling leaves the report untouched and exports nothing.
      await tester.tap(find.text('Cancel'));
      await settleShort(tester);
      expect(gateway.calls, 0);

      // Confirming proceeds.
      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Export anyway'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(gateway.calls, 1);
    });

    testWidgets('a complete report exports without a confirmation', (
      tester,
    ) async {
      final gateway = FakeExportGateway();
      final cubit = buildExportCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
        gateway,
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Export possibly incomplete report?'), findsNothing);
      expect(gateway.calls, 1);
    });

    testWidgets('a save failure shows an error and keeps the report', (
      tester,
    ) async {
      final cubit = buildExportCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
        FakeExportGateway(failWith: Exception('disk full')),
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Could not save or share'), findsOneWidget);
      // The report is still on screen: a failed export is not a reload.
      expect(find.text('Present'), findsWidgets);
    });

    testWidgets('the export button cannot be tapped twice in a row', (
      tester,
    ) async {
      // Hold the first save open so the second tap lands mid-export: the
      // real risk is two share sheets, not two completed exports.
      final gateway = FakeExportGateway()..holdSave();
      final cubit = buildExportCubit(
        FakeReportsService(seed: [testRecord(id: 'r1', date: today())]),
        gateway,
      );

      await tester.pumpWidget(wrap(cubit));
      await cubit.loadReport();
      await settleShort(tester);

      await tester.tap(find.text('Export Excel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The label flips to the in-progress state and the control disables
      // itself: `canExport` is false while a save is in flight, so the
      // action is unreachable rather than merely slow.
      expect(find.text('Exporting…'), findsOneWidget);
      expect(find.text('Export Excel'), findsNothing);
      expect(cubit.state.isExporting, isTrue);
      expect(cubit.state.canExport, isFalse);

      // Tapping it again must not start a second save.
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.calls, 1);

      gateway.releaseSave();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(gateway.calls, 1);
      expect(cubit.state.isExporting, isFalse);
    });
  });
}

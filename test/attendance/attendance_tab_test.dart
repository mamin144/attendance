import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/flow/punch_face_step.dart';
import 'package:attendance/l10n/app_localizations.dart';

import 'fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit, testEmployee;

/// Phase 2 widget tests: site display, out-of-range, permission-denied,
/// and check-in feedback. Backend and positions are faked; platform
/// permission APIs are bypassed via [TestAttendanceCubit].
///
/// NOTE: these tests use bounded [tester.pump] calls instead of
/// pumpAndSettle, because the cubit auto-dismisses messages on a timer
/// and settling would advance past transient feedback UI.
void main() {
  /// Redesigned surfaces resolve theme extensions (AppStatusColors) and
  /// responsive units, so the harness provides the real theme plus an
  /// initialized ScreenUtil — same contract as test/helpers/test_app.dart.
  Widget wrap(
    TestAttendanceCubit cubit, {
    PunchFaceStep faceStep = const NoFaceStep(),
  }) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: AttendanceTab(
            user: testEmployee(),
            attendanceCubit: cubit,
            faceStep: faceStep,
          ),
        ),
      ),
    );
  }

  TestAttendanceCubit buildCubit({
    FakeAttendanceService? service,
    double lat = 30.0507,
    double lng = 31.2489,
    bool ready = true,
  }) {
    return TestAttendanceCubit(
      attendanceService: service ?? FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async => MockGeolocator.positionAt(lat, lng),
      ready: ready,
    );
  }

  /// Flush async gaps without advancing past feedback timers.
  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('AttendanceTab', () {
    testWidgets('shows nearest site name and distance', (tester) async {
      final cubit = buildCubit();

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('Site A'), findsOneWidget);
      expect(find.textContaining('Inside the allowed area'), findsOneWidget);
      // The metric-tile label also reads 'Check in': scope to the button.
      expect(find.widgetWithText(FilledButton, 'Check in'), findsOneWidget);
    });

    testWidgets('out-of-range shows reason with site context', (tester) async {
      final cubit = buildCubit(lat: 30.0600, lng: 31.2600);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('Site A'), findsOneWidget);
      expect(find.textContaining('Outside the allowed area'), findsOneWidget);
    });

    testWidgets('permission denied shows settings action', (tester) async {
      final cubit = buildCubit(ready: false);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('Location permission needed'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
    });

    testWidgets('no active sites shows dedicated state', (tester) async {
      final cubit = buildCubit(service: FakeAttendanceService(sites: const []));

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('No attendance sites yet'), findsOneWidget);
    });

    testWidgets('check-in shows success feedback and state', (tester) async {
      final cubit = buildCubit();

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      // Transient snackbar (asserted before the auto-dismiss timer).
      expect(find.text('Checked in successfully! ✓'), findsOneWidget);
      // Persistent state: button reflects checked-in, checkout enabled.
      // Scoped to the button: the overview metric tile uses the same
      // 'Check out' label, so a bare find.text would match 2 widgets.
      expect(find.widgetWithText(FilledButton, 'Checked in'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Check out'), findsOneWidget);
    });

    testWidgets('check-in result card shows verdict and map action', (
      tester,
    ) async {
      final cubit = buildCubit();

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      expect(find.text('Check in • Inside the allowed area'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Show on map'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('result card opens the check-in result map', (tester) async {
      final cubit = buildCubit();

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      final showOnMap = find.widgetWithText(OutlinedButton, 'Show on map');
      await tester.ensureVisible(showOnMap);
      await tester.pump();
      await tester.tap(showOnMap);

      // Bounded pumps: route transition only (no pumpAndSettle — the map
      // keeps the tile queue alive).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Check-in location'), findsOneWidget);
      expect(find.textContaining('Distance'), findsOneWidget);
      expect(find.text('Your position'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('history separates verification from attendance status', (
      tester,
    ) async {
      final cubit = buildCubit();

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      // Verification is reported on its own line and never upgraded into a
      // "verified" claim by the GPS check.
      expect(
        find.text('Check-in verification: Not attempted'),
        findsOneWidget,
      );
      // Attendance status stays a separate label.
      expect(find.text('Present'), findsOneWidget);
    });

    testWidgets('out-of-range check-in shows error feedback', (tester) async {
      final cubit = buildCubit(lat: 31.0000, lng: 32.0000);

      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      expect(find.textContaining('outside the allowed range'), findsWidgets);
    });
  });

  group('face step before the punch', () {
    testWidgets('the face result goes with the check-in', (tester) async {
      final service = FakeAttendanceService();
      final cubit = buildCubit(service: service);
      final face = FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.83);
      final step = _FixedFaceStep(face);

      await tester.pumpWidget(wrap(cubit, faceStep: step));
      await settleShort(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      expect(step.uids, [testEmployee().uid]);
      expect(service.lastCheckInFace, face);
      expect(find.widgetWithText(FilledButton, 'Checked in'), findsOneWidget);
    });

    testWidgets('tapping again while the face step runs does nothing', (
      tester,
    ) async {
      final service = FakeAttendanceService();
      final cubit = buildCubit(service: service);
      final gate = Completer<FaceCheckResult?>();
      final step = _SlowFaceStep(gate.future);

      await tester.pumpWidget(wrap(cubit, faceStep: step));
      await settleShort(tester);
      final button = find.widgetWithText(FilledButton, 'Check in');
      await tester.tap(button);
      await tester.pump();
      // A loading screen covers the button at once, says what is going
      // on and asks the person to wait.
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.byKey(const Key('punchWaitStep')), findsOneWidget);
      expect(find.text('Please wait and keep this page open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('3'), findsWidgets);
      await tester.tap(button, warnIfMissed: false);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(step.calls, 1);

      gate.complete(FaceCheckResult.none);
      await settleShort(tester);
      expect(step.calls, 1);
      expect(find.widgetWithText(FilledButton, 'Checked in'), findsOneWidget);
    });

    testWidgets('no face result: no check-in at all', (tester) async {
      final service = FakeAttendanceService();
      final cubit = buildCubit(service: service);

      await tester.pumpWidget(wrap(cubit, faceStep: _FixedFaceStep(null)));
      await settleShort(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await settleShort(tester);

      expect(service.lastCheckInFace, isNull);
      expect(find.widgetWithText(FilledButton, 'Check in'), findsOneWidget);
    });
  });
}

class _SlowFaceStep implements PunchFaceStep {
  _SlowFaceStep(this.result);
  final Future<FaceCheckResult?> result;
  int calls = 0;

  @override
  Future<FaceCheckResult?> run(BuildContext context, {required String uid}) {
    calls++;
    return result;
  }
}

class _FixedFaceStep implements PunchFaceStep {
  _FixedFaceStep(this.result);
  final FaceCheckResult? result;
  final uids = <String>[];

  @override
  Future<FaceCheckResult?> run(BuildContext context, {required String uid}) async {
    uids.add(uid);
    return result;
  }
}

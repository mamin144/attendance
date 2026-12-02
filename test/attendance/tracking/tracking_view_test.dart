import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/tracking/cubit/tracking_cubit.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/view/tracking_view.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';

import '../../auth/fake_auth_service.dart' show FakeAuthService, testAuthUser;
import '../fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit;
import 'fake_tracking_service.dart' show FakeTrackingService;
import 'package:attendance/l10n/app_localizations.dart';

/// Phase 4 widget tests: tracking list/roles/states + the employee
/// privacy notice. Bounded pumps (message auto-dismiss timers).
void main() {
  /// TrackingView resolves theme extensions, so its pumps provide the
  /// real theme plus an initialized ScreenUtil.
  Widget wrapTracking(TrackingCubit cubit, {String role = 'admin'}) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: TrackingView(
            user: testAuthUser(role: role, uid: 'admin-1'),
            trackingCubit: cubit,
          ),
        ),
      ),
    );
  }

  /// AttendanceTab now resolves theme extensions + responsive units, so
  /// its pumps provide the real theme and an initialized ScreenUtil.
  Widget wrapTab(TestAttendanceCubit cubit) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: AttendanceTab(user: testAuthUser(), attendanceCubit: cubit),
        ),
      ),
    );
  }

  TrackingCubit buildTracking({
    FakeTrackingService? tracking,
    FakeAuthService? auth,
    String role = 'admin',
  }) {
    return TrackingCubit(
      trackingService: tracking ?? FakeTrackingService(),
      authService:
          auth ??
          FakeAuthService(
            users: [
              testAuthUser(uid: 'emp-1'),
              testAuthUser(uid: 'emp-2'),
            ],
          ),
      currentUser: testAuthUser(role: role, uid: 'admin-1'),
    );
  }

  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('TrackingView', () {
    testWidgets('admin sees all employees and request action', (tester) async {
      final cubit = buildTracking();

      await tester.pumpWidget(wrapTracking(cubit));
      await settleShort(tester);

      expect(find.text('User emp-1'), findsOneWidget);
      expect(find.text('User emp-2'), findsOneWidget);
      expect(find.text('Request location'), findsNWidgets(2));
      expect(find.text('No request yet.'), findsNWidgets(2));
    });

    testWidgets('manager sees own department only', (tester) async {
      final cubit = TrackingCubit(
        trackingService: FakeTrackingService(),
        authService: FakeAuthService(users: [testAuthUser(uid: 'emp-1')]),
        currentUser: testAuthUser(role: 'manager', uid: 'mgr-1'),
      );

      await tester.pumpWidget(wrapTracking(cubit, role: 'manager'));
      await settleShort(tester);

      expect(find.text('User emp-1'), findsOneWidget);
    });

    testWidgets('directory failure shows error, not empty text', (
      tester,
    ) async {
      final cubit = buildTracking(
        auth: FakeAuthService(failWith: Exception('directory down')),
      );

      await tester.pumpWidget(wrapTracking(cubit));
      await settleShort(tester);

      expect(find.textContaining('directory down'), findsOneWidget);
      expect(find.text('No employees found.'), findsNothing);
    });

    testWidgets('employee sees access denied', (tester) async {
      final cubit = buildTracking(role: 'employee');

      await tester.pumpWidget(wrapTracking(cubit, role: 'employee'));
      await settleShort(tester);

      expect(
        find.text('Only admins and managers can view tracking.'),
        findsOneWidget,
      );
      expect(find.text('Request location'), findsNothing);
    });

    testWidgets('pending and responded states display', (tester) async {
      final now = DateTime.now();
      final tracking = FakeTrackingService(
        seed: {
          'emp-1': LocationRequest(
            userId: 'emp-1',
            requestedBy: 'admin-1',
            requestedAt: now,
            status: LocationRequest.pending,
          ),
          'emp-2': LocationRequest(
            userId: 'emp-2',
            requestedBy: 'admin-1',
            requestedAt: now,
            status: LocationRequest.responded,
            lastKnownLocation: const GeoPoint(30.05, 31.24),
            respondedAt: now,
          ),
        },
      );
      final cubit = buildTracking(tracking: tracking);
      addTearDown(tracking.dispose);

      await tester.pumpWidget(wrapTracking(cubit));
      await settleShort(tester);
      await cubit.refreshRequests();
      await settleShort(tester);

      expect(find.textContaining('Waiting for response'), findsOneWidget);
      expect(find.textContaining('Responded'), findsOneWidget);
      expect(find.textContaining('30.05000'), findsOneWidget);
      // Expire action only on the pending row.
      expect(find.text('Expire'), findsOneWidget);
    });

    testWidgets('request button creates pending request', (tester) async {
      final tracking = FakeTrackingService();
      final cubit = buildTracking(tracking: tracking);
      addTearDown(tracking.dispose);

      await tester.pumpWidget(wrapTracking(cubit));
      await settleShort(tester);

      await tester.tap(find.text('Request location').first);
      await settleShort(tester);

      // Two matches by design: the row status and the transient success
      // snackbar (still visible inside the auto-dismiss window).
      expect(find.textContaining('Waiting for response'), findsNWidgets(2));
      expect(tracking.current('emp-1')?.status, LocationRequest.pending);
    });
  });

  group('Tracking result map', () {
    /// The answered row is the only one that can offer a map: emp-1 stays
    /// pending, emp-2 has replied with a fix.
    Future<FakeTrackingService> pumpAnswered(WidgetTester tester) async {
      final now = DateTime.now();
      final tracking = FakeTrackingService(
        seed: {
          'emp-1': LocationRequest(
            userId: 'emp-1',
            requestedBy: 'admin-1',
            requestedAt: now,
            status: LocationRequest.pending,
          ),
          'emp-2': LocationRequest(
            userId: 'emp-2',
            requestedBy: 'admin-1',
            requestedAt: now,
            status: LocationRequest.responded,
            lastKnownLocation: const GeoPoint(30.05, 31.24),
            respondedAt: now,
          ),
        },
      );
      addTearDown(tracking.dispose);

      final cubit = buildTracking(tracking: tracking);
      await tester.pumpWidget(wrapTracking(cubit));
      await settleShort(tester);
      await cubit.refreshRequests();
      await settleShort(tester);
      return tracking;
    }

    testWidgets('only the answered row offers Show on map', (tester) async {
      await pumpAnswered(tester);

      expect(
        find.widgetWithText(OutlinedButton, 'Show on map'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens the same result map as check-in', (tester) async {
      await pumpAnswered(tester);

      final showOnMap = find.widgetWithText(OutlinedButton, 'Show on map');
      await tester.ensureVisible(showOnMap);
      await tester.pump();
      await tester.tap(showOnMap);

      // Bounded pumps: route transition plus one frame for the site
      // resolution microtask (no pumpAndSettle — the map's tile queue
      // and the progress bar never go idle).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Location response'), findsOneWidget);
      expect(
        find.text('Location response • Inside the allowed area'),
        findsOneWidget,
      );
      expect(find.text('User emp-2'), findsWidgets);
      expect(find.text('Site A'), findsOneWidget);
      expect(find.text('27 m (allowed 100 m)'), findsOneWidget);
      expect(find.text('30.050000, 31.240000'), findsOneWidget);
      expect(find.textContaining('Responded'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the fix when the company has no active site', (
      tester,
    ) async {
      final tracking = await pumpAnswered(tester);
      tracking.siteMatch = null;

      final showOnMap = find.widgetWithText(OutlinedButton, 'Show on map');
      await tester.ensureVisible(showOnMap);
      await tester.pump();
      await tester.tap(showOnMap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(FlutterMap), findsOneWidget);
      // No geofence means no inside/outside verdict — only the fix.
      expect(
        find.text('Location response • Position recorded'),
        findsOneWidget,
      );
      expect(find.text('No active attendance site'), findsOneWidget);
      expect(find.text('30.050000, 31.240000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AttendanceTab privacy notice', () {
    testWidgets('persistent notice is always visible', (tester) async {
      final cubit = TestAttendanceCubit(
        attendanceService: FakeAttendanceService(),
        currentUser: testAuthUser(),
        positionProvider: () async => throw Exception('no GPS in this test'),
      );

      await tester.pumpWidget(wrapTab(cubit));
      await settleShort(tester);

      expect(find.text('Location sharing'), findsOneWidget);
      expect(
        find.textContaining(
          'shared only when an authorized location request is received',
        ),
        findsOneWidget,
      );
    });

    testWidgets('location services disabled shows dedicated card', (
      tester,
    ) async {
      final cubit = TestAttendanceCubit(
        attendanceService: FakeAttendanceService(),
        currentUser: testAuthUser(),
        positionProvider: () async => throw Exception('no GPS in this test'),
        forceStatus: AttendanceStatus.serviceDisabled,
      );

      await tester.pumpWidget(wrapTab(cubit));
      await settleShort(tester);

      expect(find.text('Location services are off'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
    });
  });
}

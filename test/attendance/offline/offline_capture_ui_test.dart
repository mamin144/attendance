import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';
import 'package:attendance/features/auth/model/user_model.dart';

import 'package:attendance/features/face/flow/punch_face_step.dart';
import 'package:attendance/l10n/app_localizations.dart';

import '../fake_attendance_service.dart'
    show
        FakeAttendanceService,
        FakeSyncService,
        TestAttendanceCubit,
        testEmployee;

/// P2 widget tests: offline UI states with an in-memory fake capture
/// service (no SQLite/FFI inside `testWidgets`, no Firebase).
void main() {
  Widget wrap(TestAttendanceCubit cubit) {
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
            faceStep: const NoFaceStep(),
          ),
        ),
      ),
    );
  }

  TestAttendanceCubit buildCubit({
    FakeAttendanceService? service,
    _FakeCapture? capture,
    OfflineSyncService? syncService,
    double lat = 30.0507,
    double lng = 31.2489,
    double accuracy = 10.0,
  }) {
    return TestAttendanceCubit(
      attendanceService: service ?? FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async =>
          MockGeolocator.positionAt(lat, lng, accuracy: accuracy),
      connectivity: _FakeProbe.offline,
      captureService: capture ?? _FakeCapture(),
      syncService: syncService ?? FakeSyncService(),
    );
  }

  Future<void> settleShort(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tapCheckIn(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await settleShort(tester);
    await settleShort(tester);
  }

  group('AttendanceTab offline capture', () {
    testWidgets('success shows device-saved notice with pending count',
        (tester) async {
      final cubit = buildCubit();
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tapCheckIn(tester);

      expect(find.textContaining('Saved on this device'), findsWidgets);
      expect(find.textContaining('1 pending'), findsWidgets);
      expect(find.textContaining('successfully'), findsNothing);
      expect(cubit.state.status, AttendanceStatus.savedOffline);
    });

    testWidgets('outside radius surfaces the reject reason', (tester) async {
      final cubit = buildCubit(lat: 30.0600, lng: 31.2600);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tapCheckIn(tester);

      expect(find.textContaining('outside the allowed range'), findsWidgets);
      expect(cubit.state.status, AttendanceStatus.error);
    });

    testWidgets('checkout enables after a local check-in', (tester) async {
      final cubit = buildCubit();
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      OutlinedButton checkout() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Check out'),
      );
      expect(checkout().onPressed, isNull);

      await tapCheckIn(tester);

      expect(checkout().onPressed, isNotNull);
    });

    testWidgets('ambiguous online timeout shows unconfirmed notice',
        (tester) async {
      final cubit = TestAttendanceCubit(
        attendanceService: _TimeoutService(),
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10.0),
        connectivity: _FakeProbe.online,
        captureService: _FakeCapture(),
      );
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      await tapCheckIn(tester);

      expect(find.text('Submission unconfirmed'), findsOneWidget);
      expect(cubit.state.status, AttendanceStatus.unconfirmedWrite);
    });
  });

  group('AttendanceTab sync UI', () {
    testWidgets('tab open triggers one automatic sync attempt',
        (tester) async {
      final engine = FakeSyncService();
      final cubit = buildCubit(syncService: engine);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(engine.calls, 1);
    });

    testWidgets('Sync Now runs the bounded sync and reports', (tester) async {
      final engine = FakeSyncService();
      engine.result = const SyncBatchResult(ran: true, synced: 1);
      final cubit = buildCubit(syncService: engine);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      // P3 behaviour preserved: right after an offline save the success
      // notice owns the action (the queue notice is for other states).
      await tapCheckIn(tester);
      expect(find.widgetWithText(OutlinedButton, 'Sync now'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Sync now'));
      await settleShort(tester);
      await settleShort(tester);

      expect(engine.calls, greaterThanOrEqualTo(2));
      expect(find.textContaining('Synced 1'), findsWidgets);
    });

    testWidgets('queue notice opens the on-device queue browser',
        (tester) async {
      final capture = _FakeCapture()
        ..summaryOverride = const OfflineLocalSummary(
          pendingCount: 2,
          hasLocalCheckInToday: true,
          reviewCount: 1,
          reviewReason: 'Site configuration changed.',
          syncedCount: 5,
        );
      final cubit = buildCubit(capture: capture);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(
        find.widgetWithText(OutlinedButton, 'Review & sync'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Review & sync'));
      await settleShort(tester);

      expect(find.text('On-device queue'), findsWidgets);
      expect(
        find.text('Pending 2 • Syncing 0 • Synced 5 • Review 1'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Sync now (2 pending)'),
        findsOneWidget,
      );
    });

    testWidgets('review-only queue offers no sync action', (tester) async {
      final capture = _FakeCapture()
        ..summaryOverride = const OfflineLocalSummary(
          pendingCount: 0,
          hasLocalCheckInToday: false,
          reviewCount: 3,
          reviewReason: 'Server refused this event.',
        );
      final cubit = buildCubit(capture: capture);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      // Nothing is uploadable, so no sync button is offered at all.
      expect(
        find.widgetWithText(OutlinedButton, 'Review queue'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Review queue'));
      await settleShort(tester);

      expect(find.text('On-device queue'), findsWidgets);
      // Scoped to the sheet: the tab behind it still has its own button.
      expect(find.textContaining('Sync now'), findsNothing);
    });

    testWidgets('review notice shows the reason', (tester) async {
      final capture = _FakeCapture()
        ..summaryOverride = const OfflineLocalSummary(
          pendingCount: 0,
          hasLocalCheckInToday: false,
          reviewCount: 2,
          reviewReason: 'Site configuration changed.',
        );
      final cubit = buildCubit(capture: capture);
      await tester.pumpWidget(wrap(cubit));
      await settleShort(tester);

      expect(find.text('On-device queue'), findsOneWidget);
      expect(find.textContaining('2 event(s) need admin review'), findsOneWidget);
      expect(find.textContaining('Site configuration changed.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Sync now'), findsNothing);
    });
  });
}

class _FakeProbe implements ConnectivityProbe {
  _FakeProbe(this.interface);

  static final offline = _FakeProbe(false);
  static final online = _FakeProbe(true);

  final bool interface;

  @override
  Future<bool> hasUsableInterface() async => interface;
}

/// In-memory capture double: canned success, real GPS verdicts.
/// Mirrors production duplicate semantics for the same owner/day/kind.
class _FakeCapture extends OfflineCaptureService {
  _FakeCapture() : super();

  final List<OfflineEvent> saved = [];

  /// Overrides the summary (e.g. review rows) for UI tests.
  OfflineLocalSummary? summaryOverride;

  @override
  Future<OfflineLocalSummary> localSummary({required String ownerUid}) async {
    if (summaryOverride != null) return summaryOverride!;
    final mine = saved.where((e) => e.ownerUid == ownerUid).toList();
    return OfflineLocalSummary(
      pendingCount: mine.length,
      hasLocalCheckInToday: mine.any(
        (e) => e.kind == OfflineEventKind.checkIn,
      ),
    );
  }

  @override
  Future<OfflineCaptureResult> captureCheckIn({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    final position = await readPosition();
    return _save(
      kind: OfflineEventKind.checkIn,
      user: user,
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
    );
  }

  @override
  Future<OfflineCaptureResult> captureCheckOut({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    required AttendanceRecord? todayRecordEvidence,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    final position = await readPosition();
    return _save(
      kind: OfflineEventKind.checkOut,
      user: user,
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
    );
  }

  OfflineCaptureResult _save({    required OfflineEventKind kind,
    required UserModel user,
    required double latitude,
    required double longitude,
    required double? accuracy,
  }) {
    if (saved.any((e) => e.kind == kind)) {
      throw AppException(message: 'Already saved on this device for today.');
    }
    // Honest GPS gate without SQLite: the real pure verdict over the
    // fixed test site (full loop covered in service tests).
    final pick = selectEligibleSite(
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      sites: [
        SiteModel(
          id: 'site-a',
          name: 'Site A',
          latitude: 30.0507,
          longitude: 31.2489,
          radiusMeters: 100.0,
          isActive: true,
          createdBy: 'admin',
          createdAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    if (pick == null) {
      throw AppException(
        message: 'You are outside the allowed range. Nearest site: Site A.',
      );
    }
    final event = kind == OfflineEventKind.checkIn
        ? OfflineEvent.createCheckIn(
            ownerUid: user.uid,
            eventTime: DateTime(2026, 10, 5, 9, 30),
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy,
            siteId: 'site-a',
            siteName: 'Site A',
            siteLatitude: 30.0507,
            siteLongitude: 31.2489,
            siteRadiusMeters: 100.0,
            siteCachedAtMs: 1,
            deviceId: 'd',
            userName: user.name,
            department: user.department,
          )
        : OfflineEvent.createCheckOut(
            ownerUid: user.uid,
            eventTime: DateTime(2026, 10, 5, 18, 0),
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy,
            siteId: 'site-a',
            siteName: 'Site A',
            siteLatitude: 30.0507,
            siteLongitude: 31.2489,
            siteRadiusMeters: 100.0,
            siteCachedAtMs: 1,
            deviceId: 'd',
            userName: user.name,
            department: user.department,
          );
    saved.add(event);
    return OfflineCaptureResult(event: event, pendingCount: saved.length);
  }
}

class _TimeoutService extends FakeAttendanceService {
  _TimeoutService() : super();

  @override
  Future<AttendanceRecord> checkIn({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    throw TimeoutException('hung commit');
  }
}

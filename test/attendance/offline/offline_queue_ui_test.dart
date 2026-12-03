import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/view/offline_queue_sheet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fake_attendance_service.dart'
    show
        FakeAttendanceService,
        FakeSyncService,
        TestAttendanceCubit,
        testEmployee;

/// P4.1 review management tests: service-level discard guarantees
/// (real SQLite) + sheet UI (in-memory fakes, no FFI in widgets).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_review_test_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  String dbPath() =>
      '${tmp.path}/r_${DateTime.now().microsecondsSinceEpoch}.db';

  /// A locally flagged row: exactly what the sync engine leaves behind
  /// after a confirmed server denial.
  OfflineEvent reviewRow({
    String id = 'evt-rev-1',
    String ownerUid = 'emp-1',
    String? reason = 'Conflicts with an already accepted record.',
  }) =>
      OfflineEvent.createCheckIn(
        ownerUid: ownerUid,
        eventTime: DateTime(2026, 10, 5, 9, 30),
        latitude: 30.0507,
        longitude: 31.2489,
        accuracy: 10.0,
        siteId: 'site-a',
        siteName: 'HQ',
        siteLatitude: 30.0507,
        siteLongitude: 31.2489,
        siteRadiusMeters: 100.0,
        siteCachedAtMs: 1,
        deviceId: 'android:abc123',
        userName: 'Sara',
        department: 'HR',
        eventId: id,
      ).copyWith(
        status: OfflineEventStatus.needsReview,
        reviewReason: reason,
      );

  /// A row still waiting for the next sync drain (the sync batch's
  /// only input; never a discard candidate).
  OfflineEvent pendingRow({
    String id = 'evt-p-1',
    String ownerUid = 'emp-1',
    String siteName = 'Plant',
  }) =>
      OfflineEvent.createCheckIn(
        ownerUid: ownerUid,
        eventTime: DateTime(2026, 10, 5, 8, 15),
        latitude: 30.06,
        longitude: 31.26,
        accuracy: 10.0,
        siteId: 'site-b',
        siteName: siteName,
        siteLatitude: 30.06,
        siteLongitude: 31.26,
        siteRadiusMeters: 100.0,
        siteCachedAtMs: 1,
        deviceId: 'android:abc123',
        userName: 'Sara',
        department: 'HR',
        eventId: id,
      );

  OfflineCaptureService realCapture(String path) {
    return OfflineCaptureService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
    );
  }

  group('OfflineCaptureService.discardEvent (real SQLite)', () {
    test('discarded row leaves every upload/review input immediately',
        () async {
      final path = dbPath();
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await OfflineQueue(db).insertEvent(reviewRow());
      await db.close();

      final service = realCapture(path);
      await service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1');

      final db2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final queue = OfflineQueue(db2);
      // The sync drain only ever reads pending rows: the discarded row
      // can never be uploaded, and it is no longer offered as review.
      expect(await queue.pendingForOwner('emp-1'), isEmpty);
      expect(await queue.reviewForOwner('emp-1'), isEmpty);
      final counts = await queue.countByStatus('emp-1');
      expect(counts[OfflineEventStatus.discarded.storageValue], 1);
      // The audit row survives locally (soft delete, no silent purge).
      final row = await queue.getById('evt-rev-1');
      expect(row, isNotNull);
      expect(row!.status, OfflineEventStatus.discarded);
      await db2.close();
    });

    test('discard is idempotent on an already-discarded row', () async {
      final path = dbPath();
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await OfflineQueue(db).insertEvent(reviewRow());
      await db.close();

      final service = realCapture(path);
      await service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1');
      // Second call succeeds silently instead of throwing.
      await service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1');
    });

    test('missing row throws and nothing is removed', () async {
      final path = dbPath();
      final service = realCapture(path);
      await expectLater(
        service.discardEvent(eventId: 'nope', ownerUid: 'emp-1'),
        throwsA(isA<AppException>()),
      );
    });

    test('another owner row throws and stays intact', () async {
      final path = dbPath();
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await OfflineQueue(db).insertEvent(reviewRow(ownerUid: 'emp-2'));
      await db.close();

      final service = realCapture(path);
      await expectLater(
        service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1'),
        throwsA(isA<AppException>()),
      );
      final db2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final other = await OfflineQueue(db2).listByOwner('emp-2');
      await db2.close();
      expect(other, hasLength(1));
      expect(other.single.status, OfflineEventStatus.needsReview);
      expect(
        other.single.reviewReason,
        'Conflicts with an already accepted record.',
      );
    });
  });

  group('OfflineQueueSheet', () {
    Widget wrap(TestAttendanceCubit cubit) {
      return ScreenUtilInit(
        designSize: const Size(375, 812),
        minTextAdapt: true,
        builder: (_, _) => MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: BlocProvider<AttendanceCubit>.value(
              value: cubit,
              child: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showOfflineQueueSheet(context),
                    child: const Text('open sheet'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    TestAttendanceCubit buildCubit(_SheetCapture capture) {
      return TestAttendanceCubit(
        attendanceService: FakeAttendanceService(),
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(30.0507, 31.2489, accuracy: 10.0),
        captureService: capture,
        syncService: FakeSyncService(),
      );
    }

    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.text('open sheet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('lists every own pending and review row with its reason',
        (tester) async {
      final capture = _SheetCapture()
        ..reviews.add(reviewRow());
      capture.pending
        ..add(pendingRow())
        ..add(pendingRow(id: 'evt-p-2', siteName: 'Warehouse'));
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      expect(find.text('On-device queue'), findsWidgets);
      expect(find.text('Awaiting sync'), findsOneWidget);
      expect(find.text('Needs review'), findsOneWidget);
      // The full local status picture is on screen, so a pending row can
      // never be read as server-confirmed.
      expect(
        find.text('Pending 2 • Syncing 0 • Synced 0 • Review 1'),
        findsOneWidget,
      );
      // Every own row is listed, in both groups.
      expect(find.textContaining('Plant'), findsOneWidget);
      expect(find.textContaining('Warehouse'), findsOneWidget);
      expect(find.textContaining('HQ'), findsOneWidget);
      // Type + local time + site + stable reason are all on screen.
      expect(find.textContaining('Check-in'), findsWidgets);
      expect(find.textContaining('Oct 5'), findsWidgets);
      expect(
        find.textContaining('Conflicts with an already accepted record.'),
        findsOneWidget,
      );
      expect(find.text('Pending'), findsNWidgets(2));
      expect(find.text('Review'), findsOneWidget);
      // Discard is offered for review rows only.
      expect(find.text('Discard locally'), findsOneWidget);
    });

    testWidgets("another account's local rows stay invisible", (tester) async {
      final capture = _SheetCapture()
        ..pending.add(pendingRow(id: 'evt-other', ownerUid: 'emp-2'))
        ..reviews.add(
          reviewRow(id: 'evt-other-rev', ownerUid: 'emp-2'),
        );
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      expect(find.textContaining('Awaiting sync'), findsNothing);
      expect(find.text('Needs review'), findsNothing);
      expect(find.text('Discard locally'), findsNothing);
      expect(
        find.text('Pending 0 • Syncing 0 • Synced 0 • Review 0'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Queue is empty. Nothing is waiting'),
        findsOneWidget,
      );
      expect(cubit.state.reviewEvents, isEmpty);
      expect(cubit.state.pendingEvents, isEmpty);
    });

    testWidgets('discard requires confirmation; cancel keeps the row',
        (tester) async {
      final capture = _SheetCapture()..reviews.add(reviewRow());
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      await tester.tap(find.text('Discard locally'));
      await tester.pump();
      expect(find.text('Discard this event?'), findsOneWidget);
      expect(
        find.textContaining('never count'),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(capture.discarded, isEmpty);
      expect(find.textContaining('HQ'), findsOneWidget);
    });

    testWidgets(
        'confirmed discard removes only the review row and reports back',
        (tester) async {
      final capture = _SheetCapture()
        ..pending.add(pendingRow())
        ..reviews.add(reviewRow());
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      await tester.tap(find.text('Discard locally'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(capture.discarded, ['evt-rev-1']);
      // Review row gone, pending row untouched.
      expect(find.textContaining('HQ'), findsNothing);
      expect(find.textContaining('Plant'), findsOneWidget);
      expect(cubit.state.reviewEvents, isEmpty);
      expect(cubit.state.pendingEvents, hasLength(1));
      // Let the transient success toast timer expire before teardown.
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('repeated taps discard exactly once', (tester) async {
      final capture = _SheetCapture()..reviews.add(reviewRow());
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      await tester.tap(find.text('Discard locally'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      // A second confirmation has nothing left to act on: the row is
      // already gone, so the action disappears entirely.
      expect(find.text('Discard locally'), findsNothing);
      expect(find.text('Discard this event?'), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));

      expect(capture.discarded, ['evt-rev-1']);
      expect(find.textContaining('HQ'), findsNothing);
      // Let the transient success toast timer expire before teardown.
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('failed discard keeps the row and shows an error',
        (tester) async {
      final capture = _SheetCapture(failDiscard: true)
        ..reviews.add(reviewRow());
      final cubit = buildCubit(capture);
      await tester.pumpWidget(wrap(cubit));
      await tester.pump();
      await openSheet(tester);

      await tester.tap(find.text('Discard locally'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(capture.discarded, isEmpty);
      expect(find.textContaining('HQ'), findsOneWidget);
      expect(cubit.state.reviewEvents, hasLength(1));
      expect(cubit.state.status, AttendanceStatus.error);
    });
  });
}

/// In-memory sheet double with discard recording.
class _SheetCapture extends OfflineCaptureService {
  _SheetCapture({this.failDiscard = false}) : super();

  final bool failDiscard;
  final List<OfflineEvent> pending = [];
  final List<OfflineEvent> reviews = [];
  final List<String> discarded = [];

  @override
  Future<OfflineLocalSummary> localSummary({required String ownerUid}) async {
    final mine = pending.where((e) => e.ownerUid == ownerUid).toList();
    final flagged = reviews.where((e) => e.ownerUid == ownerUid).toList();
    return OfflineLocalSummary(
      pendingCount: mine.length,
      hasLocalCheckInToday: mine.any(
        (e) => e.kind == OfflineEventKind.checkIn,
      ),
      reviewCount: flagged.length,
      reviewReason: flagged.isEmpty ? null : flagged.first.reviewReason,
      pendingEvents: List.of(mine),
      reviewEvents: List.of(flagged),
    );
  }

  @override
  Future<void> discardEvent({
    required String eventId,
    required String ownerUid,
  }) async {
    if (failDiscard) {
      throw AppException(message: 'Database is unavailable.');
    }
    final index = reviews.indexWhere(
      (e) => e.eventId == eventId && e.ownerUid == ownerUid,
    );
    if (index == -1) {
      final pendingIndex = pending.indexWhere(
        (e) => e.eventId == eventId && e.ownerUid == ownerUid,
      );
      if (pendingIndex == -1) {
        throw AppException(message: 'Offline event not found on this device.');
      }
      pending.removeAt(pendingIndex);
      discarded.add(eventId);
      return;
    }
    reviews.removeAt(index);
    discarded.add(eventId);
  }
}

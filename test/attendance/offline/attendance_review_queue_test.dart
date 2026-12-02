import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// P7-review SQLite invariants (real FFI database, no fakes).
///
/// These are the client-side half of the workflow's safety contract; the
/// server half lives in the Firestore Rules emulator tests:
/// - a verdict is applied exactly once and never reverted;
/// - the submission receipt only ever moves forward;
/// - a row an admin already ruled on cannot be discarded locally.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_revq_test_');
  });

  tearDown(() {
    // A failed expectation can leave a lease open; never let cleanup
    // noise replace the real failure message.
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Ignore: the OS still holds the file handle for this process.
    }
  });

  String dbPath() =>
      '${tmp.path}/r_${DateTime.now().microsecondsSinceEpoch}.db';

  /// One review row per day: the queue allows only one check-in per
  /// owner per day, so multi-row tests spread across distinct days.
  OfflineEvent reviewRow({
    String id = 'evt-rev-1',
    String ownerUid = 'emp-1',
    OfflineEventStatus status = OfflineEventStatus.needsReview,
    DateTime? at,
  }) => OfflineEvent.createCheckIn(
    ownerUid: ownerUid,
    eventTime: at ?? DateTime(2026, 10, 5, 9, 30),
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
    status: status,
    reviewReason: 'Conflicts with an already accepted record.',
  );

  Future<OfflineDatabaseLease> openDb(String path) =>
      OfflineDatabase.open(factory: databaseFactoryFfi, path: path);

  OfflineCaptureService realCapture(String path) => OfflineCaptureService(
    openDatabase: () => OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
  );

  Future<void> seeded(String path, List<OfflineEvent> rows) async {
    final db = await openDb(path);
    final queue = OfflineQueue(db);
    for (final row in rows) {
      await queue.insertEvent(row);
    }
    await db.close();
  }

  group('OfflineQueue.applyAdminDecision (exactly once)', () {
    test('applies one verdict and never changes the row status', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      final result = await queue.applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );

      expect(result, AdminDecisionApplyResult.applied);
      final row = await queue.getById('evt-rev-1');
      expect(row, isNotNull);
      expect(row!.adminDecision, OfflineAdminDecision.approved);
      expect(row.adminDecidedBy, 'admin-1');
      expect(row.adminDecidedAtMs, 1000);
      // Server-confirmed attendance is NOT implied by an approval: the
      // row keeps its own lifecycle status.
      expect(row.status, OfflineEventStatus.needsReview);
      await db.close();
    });

    test('a replayed verdict is alreadyDecided; nothing is overwritten',
        () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      final replay = await queue.applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.rejected,
        decidedBy: 'admin-2',
        decidedAtMs: 2000,
      );

      expect(replay, AdminDecisionApplyResult.alreadyDecided);
      final row = await queue.getById('evt-rev-1');
      expect(row!.adminDecision, OfflineAdminDecision.approved);
      expect(row.adminDecidedBy, 'admin-1');
      expect(row.adminDecidedAtMs, 1000);
      await db.close();
    });

    test('a pending (not yet review-flagged) row is notEligible', () async {
      final path = dbPath();
      await seeded(path, [reviewRow(status: OfflineEventStatus.pending)]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      final result = await queue.applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );

      expect(result, AdminDecisionApplyResult.notEligible);
      final row = await queue.getById('evt-rev-1');
      expect(row!.adminDecision, isNull);
      expect(row.status, OfflineEventStatus.pending);
      await db.close();
    });

    test('a synced row is notEligible — verdicts never touch uploads',
        () async {
      final path = dbPath();
      await seeded(path, [reviewRow(status: OfflineEventStatus.synced)]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      final result = await queue.applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.rejected,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );

      expect(result, AdminDecisionApplyResult.notEligible);
      final row = await queue.getById('evt-rev-1');
      expect(row!.adminDecision, isNull);
      expect(row.status, OfflineEventStatus.synced);
      await db.close();
    });

    test('an unknown event id is notFound, not an exception', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      final result = await queue.applyAdminDecision(
        'evt-does-not-exist',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      expect(result, AdminDecisionApplyResult.notFound);
      await db.close();
    });
  });

  group('OfflineQueue.markReviewRequestSubmitted (monotonic receipt)', () {
    test('stamps an unstamped needs_review row', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.markReviewRequestSubmitted('evt-rev-1', submittedAtMs: 5000);

      final row = await queue.getById('evt-rev-1');
      expect(row!.reviewRequestSubmittedAtMs, 5000);
      expect(row.adminDecision, isNull, reason: 'submitting is not deciding');
      await db.close();
    });

    test('a stale replay never pulls the receipt backwards', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.markReviewRequestSubmitted('evt-rev-1', submittedAtMs: 9000);
      await queue.markReviewRequestSubmitted('evt-rev-1', submittedAtMs: 4000);

      final row = await queue.getById('evt-rev-1');
      expect(row!.reviewRequestSubmittedAtMs, 9000);
      await db.close();
    });

    test('an undecided submitted row can never be unstamped', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.markReviewRequestSubmitted('evt-rev-1', submittedAtMs: 5000);
      // There is no API that clears the receipt: only a later, higher
      // stamp is accepted, and a decision path never writes this column.
      final row = await queue.getById('evt-rev-1');
      expect(row!.reviewRequestSubmittedAtMs, 5000);
      await db.close();
    });

    test('a non-review row is a silent no-op, a missing row throws',
        () async {
      final path = dbPath();
      await seeded(path, [reviewRow(status: OfflineEventStatus.pending)]);

      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.markReviewRequestSubmitted('evt-rev-1', submittedAtMs: 5000);
      final row = await queue.getById('evt-rev-1');
      expect(row!.reviewRequestSubmittedAtMs, isNull);

      await expectLater(
        queue.markReviewRequestSubmitted('evt-nope', submittedAtMs: 5000),
        throwsA(isA<AppException>()),
      );
      await db.close();
    });
  });

  group('review queues (submission due vs. open)', () {
    test('due-for-submission excludes submitted, decided and other statuses',
        () async {
      final path = dbPath();
      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.insertEvent(reviewRow(id: 'evt-a', at: DateTime(2026, 10, 3)));
      await queue.insertEvent(
        reviewRow(id: 'evt-b', at: DateTime(2026, 10, 4)),
      );
      await queue.insertEvent(
        reviewRow(id: 'evt-c', at: DateTime(2026, 10, 5)),
      );
      await queue.insertEvent(
        reviewRow(
          id: 'evt-pending',
          status: OfflineEventStatus.pending,
          at: DateTime(2026, 10, 6),
        ),
      );
      await queue.markReviewRequestSubmitted('evt-b', submittedAtMs: 5000);
      await queue.applyAdminDecision(
        'evt-c',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 6000,
      );
      await db.close();

      final db2 = await openDb(path);
      final queue2 = OfflineQueue(db2);
      final due = await queue2.reviewSubmissionsDue('emp-1');
      expect(
        due.map((e) => e.eventId).toList(),
        ['evt-a'],
        reason: 'only the undecided, never-submitted review row is due',
      );
      expect(await queue2.reviewSubmissionsDue('emp-2'), isEmpty);
      await db2.close();
    });

    test('open-for-decision includes only submitted, undecided review rows',
        () async {
      final path = dbPath();
      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.insertEvent(
        reviewRow(id: 'evt-a', at: DateTime(2026, 10, 3)),
      ); // never submitted
      await queue.insertEvent(
        reviewRow(id: 'evt-b', at: DateTime(2026, 10, 4)),
      );
      await queue.insertEvent(
        reviewRow(id: 'evt-c', at: DateTime(2026, 10, 5)),
      );
      await queue.markReviewRequestSubmitted('evt-b', submittedAtMs: 5000);
      await queue.markReviewRequestSubmitted('evt-c', submittedAtMs: 5000);
      await queue.applyAdminDecision(
        'evt-c',
        decision: OfflineAdminDecision.rejected,
        decidedBy: 'admin-1',
        decidedAtMs: 6000,
      );
      await db.close();

      final db2 = await openDb(path);
      final queue2 = OfflineQueue(db2);
      final open = await queue2.openReviewEvents('emp-1');
      expect(
        open.map((e) => e.eventId).toList(),
        ['evt-b'],
        reason: 'a decided row leaves the pull set; an unstamped row never enters it',
      );
      await db2.close();
    });
  });

  group('OfflineCaptureService.discardEvent verdict guard', () {
    test('a decided row refuses to be discarded locally', () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);

      var db = await openDb(path);
      await OfflineQueue(db).applyAdminDecision(
        'evt-rev-1',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      await db.close();

      final service = realCapture(path);
      await expectLater(
        service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('already reviewed by an admin'),
          ),
        ),
      );

      // The row survives untouched: evidence a ruling covered is never
      // destroyed from the device.
      db = await openDb(path);
      final row = await OfflineQueue(db).getById('evt-rev-1');
      expect(row, isNotNull);
      expect(row!.status, OfflineEventStatus.needsReview);
      expect(row.adminDecision, OfflineAdminDecision.approved);
      await db.close();
    });

    test('an undecided row — submitted or not — is still discardable',
        () async {
      final path = dbPath();
      await seeded(path, [reviewRow()]);
      final db = await openDb(path);
      await OfflineQueue(db).markReviewRequestSubmitted(
        'evt-rev-1',
        submittedAtMs: 5000,
      );
      await db.close();

      final service = realCapture(path);
      await service.discardEvent(eventId: 'evt-rev-1', ownerUid: 'emp-1');

      final db2 = await openDb(path);
      final row = await OfflineQueue(db2).getById('evt-rev-1');
      expect(row!.status, OfflineEventStatus.discarded);
      expect(row.adminDecision, isNull);
      await db2.close();
    });
  });

  group('OfflineLocalSummary verdict counts', () {
    test('counts approved / rejected / submitted / waiting over review rows',
        () async {
      final path = dbPath();
      final db = await openDb(path);
      final queue = OfflineQueue(db);
      await queue.insertEvent(
        reviewRow(id: 'evt-a', at: DateTime(2026, 10, 3)),
      );
      await queue.insertEvent(
        reviewRow(id: 'evt-b', at: DateTime(2026, 10, 4)),
      );
      await queue.insertEvent(
        reviewRow(id: 'evt-c', at: DateTime(2026, 10, 5)),
      );
      await queue.insertEvent(
        reviewRow(id: 'evt-d', at: DateTime(2026, 10, 6)),
      );
      await queue.insertEvent(
        reviewRow(
          id: 'evt-p',
          status: OfflineEventStatus.pending,
          at: DateTime(2026, 10, 7),
        ),
      );
      await queue.applyAdminDecision(
        'evt-a',
        decision: OfflineAdminDecision.approved,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      await queue.applyAdminDecision(
        'evt-b',
        decision: OfflineAdminDecision.rejected,
        decidedBy: 'admin-1',
        decidedAtMs: 1000,
      );
      await queue.markReviewRequestSubmitted('evt-c', submittedAtMs: 5000);
      await queue.markReviewRequestSubmitted('evt-a', submittedAtMs: 5000);
      await db.close();

      final summary = await realCapture(path).localSummary(ownerUid: 'emp-1');
      expect(summary.reviewCount, 4, reason: 'pending rows are not review rows');
      expect(summary.reviewApprovedCount, 1);
      expect(summary.reviewRejectedCount, 1);
      expect(summary.reviewSubmittedCount, 2);
      // Derived waiter count: review rows nobody has ruled on yet.
      expect(summary.reviewUndecidedCount, 2);
      expect(summary.pendingCount, 1);
    });
  });
}

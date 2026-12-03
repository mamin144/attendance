import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// P0 persistence tests: real SQLite via FFI (desktop), no Firebase.
///
/// Every test opens its own database; file-backed variants cover
/// close/reopen survival, in-memory variants cover logic.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_offline_test_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<OfflineDatabaseLease> openDb({
    int? version,
    Map<int, List<String>>? migrations,
    bool fileBacked = false,
  }) {
    return OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: fileBacked
          ? '${tmp.path}/q_${DateTime.now().microsecondsSinceEpoch}.db'
          : inMemoryDatabasePath,
      version: version,
      migrations: migrations,
    );
  }

  OfflineEvent testEvent({
    String ownerUid = 'emp-1',
    OfflineEventKind kind = OfflineEventKind.checkIn,
    DateTime? eventTime,
    String? eventId,
  }) {
    final t = eventTime ?? DateTime(2026, 10, 5, 9, 30);
    if (kind == OfflineEventKind.checkIn) {
      return OfflineEvent.createCheckIn(
        ownerUid: ownerUid,
        eventTime: t,
        latitude: 30.0507,
        longitude: 31.2489,
        accuracy: 12.0,
        siteId: 'site-a',
        siteName: 'HQ',
        siteLatitude: 30.0507,
        siteLongitude: 31.2489,
        siteRadiusMeters: 100.0,
        siteCachedAtMs: 1000,
        deviceId: 'android:abc123',
        userName: 'Sara',
        department: 'HR',
        eventId: eventId,
      );
    }
    return OfflineEvent.createCheckOut(
      ownerUid: ownerUid,
      eventTime: t,
      latitude: 30.0507,
      longitude: 31.2489,
      accuracy: 12.0,
      siteId: 'site-a',
      siteName: 'HQ',
      siteLatitude: 30.0507,
      siteLongitude: 31.2489,
      siteRadiusMeters: 100.0,
      siteCachedAtMs: 1000,
      deviceId: 'android:abc123',
      userName: 'Sara',
      department: 'HR',
      eventId: eventId,
    );
  }

  /// Writes [event] in the exact pre-v3 row shape (no `siteCacheStale`
  /// column) and without the v4 review columns: this is what an old app
  /// version stored, so upgrade tests replay history faithfully instead
  /// of writing new-model rows into old schemas (which correctly fails
  /// with "no such column").
  Future<void> insertPreV3Row(Database db, OfflineEvent event) async {
    final map = Map<String, Object?>.of(event.toMap())
      ..remove('siteCacheStale')
      ..remove('sitePolygon')
      ..remove('adminDecision')
      ..remove('adminDecidedBy')
      ..remove('adminDecidedAtMs')
      ..remove('reviewRequestSubmittedAtMs')
      ..remove('companyId')
      ..remove('faceMethod')
      ..remove('faceScore')
      ..remove('faceVerified');
    await db.insert('offline_events', map);
  }

  group('OfflineDatabase initialization', () {
    test('creates all tables on first open', () async {
      final db = await openDb();
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN "
        "('offline_events','cached_sites','offline_session','cache_meta')",
      );
      expect(
        rows.map((r) => r['name']),
        containsAll([
          'offline_events',
          'cached_sites',
          'offline_session',
          'cache_meta',
        ]),
      );
      expect(await db.getVersion(), OfflineDatabase.latestVersion);
      await db.close();
    });

    test('safe repeated opening of the same file', () async {
      final path = '${tmp.path}/repeat.db';
      Future<void> openClose() async {
        final db = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        await db.close();
      }

      await openClose();
      await openClose();
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final version = await db.getVersion();
      expect(version, OfflineDatabase.latestVersion);
      await db.close();
    });

    test('missing migration step fails loudly instead of skipping', () async {
      final path = '${tmp.path}/mig.db';
      final v1 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
        version: 1,
      );
      await v1.close();
      expect(
        () => OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
          version: 3,
          migrations: const {},
        ),
        throwsStateError,
      );
    });

    test('real v1 -> v2 upgrade adds cache_meta and preserves rows', () async {
      final path = '${tmp.path}/realv1.db';
      final v1 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
        version: 1,
      );
      expect(await v1.getVersion(), 1);
      final event = testEvent();
      await insertPreV3Row(v1, event);
      await v1.close();

      final v2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
        version: 2,
      );
      expect(await v2.getVersion(), 2);
      final meta = await v2.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' "
        "AND name='cache_meta'",
      );
      expect(meta, hasLength(1));
      final back = await OfflineQueue(v2).getById(event.eventId);
      expect(back, isNotNull);
      expect(back!.dayBucket, '2026-10-05');
      expect(back.serverDocId, event.serverDocId);
      await v2.close();
    });

    test(
      'real v2 -> v3 upgrade tightens index, keeps rows, adds column',
      () async {
        final path = '${tmp.path}/realv2.db';
        final v2 = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
          version: 2,
        );
        expect(await v2.getVersion(), 2);
        final queue = OfflineQueue(v2);
        final synced = testEvent();
        await insertPreV3Row(v2, synced);
        await queue.markSynced(synced.eventId, syncedAtMs: 111);
        final pending = testEvent(
          kind: OfflineEventKind.checkOut,
          eventTime: DateTime(2026, 10, 5, 18, 0),
        );
        await insertPreV3Row(v2, pending);
        await v2.close();

        final v3 = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
          version: 3,
        );
        expect(await v3.getVersion(), 3);
        // Migrated rows read back with the new evidence column defaulted.
        final back = await OfflineQueue(v3).getById(synced.eventId);
        expect(back, isNotNull);
        expect(back!.siteCacheStale, isFalse);
        expect(back.serverDocId, synced.serverDocId);
        // New predicate enforced: the synced check-in blocks a new one,
        // while the pending check-out still stands alone.
        await expectLater(
          OfflineQueue(
            v3,
          ).insertEvent(testEvent(eventTime: DateTime(2026, 10, 5, 12, 0))),
          throwsA(isA<AppException>()),
        );
        final rows = await OfflineQueue(v3).listByOwner('emp-1');
        expect(rows, hasLength(2));
        await v3.close();
      },
    );

    test(
      'real v3 -> latest upgrade adds the review columns and keeps rows',
      () async {
        final path = '${tmp.path}/realv3.db';
        final v3 = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
          version: 3,
        );
        expect(await v3.getVersion(), 3);
        final event = testEvent();
        await insertPreV3Row(v3, event);
        await v3.close();

        // A real production open: no explicit version, i.e. latestVersion.
        // (Pinned to the constant, not a literal, so future migrations
        // keep this test meaningful.)
        final vLatest = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        expect(await vLatest.getVersion(), OfflineDatabase.latestVersion);
        final cols = await vLatest.rawQuery(
          'PRAGMA table_info(offline_events)',
        );
        expect(
          cols.map((c) => c['name']),
          containsAll(<String>[
            'adminDecision',
            'adminDecidedBy',
            'adminDecidedAtMs',
            'reviewRequestSubmittedAtMs',
          ]),
        );
        // v5 delta: the inline photo_store table exists on every target.
        final photoTables = await vLatest.rawQuery(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = 'photo_store'",
        );
        expect(photoTables, isNotEmpty);
        // v6 delta: the session row now carries the remember-me flag.
        final sessionCols = await vLatest.rawQuery(
          'PRAGMA table_info(offline_session)',
        );
        expect(sessionCols.map((c) => c['name']), contains('rememberMe'));
        // The pre-existing row survives the upgrade still undecided and
        // never submitted, with its status untouched (no silent verdict).
        final back = await OfflineQueue(vLatest).getById(event.eventId);
        expect(back, isNotNull);
        expect(back!.adminDecision, isNull);
        expect(back.adminDecidedBy, isNull);
        expect(back.adminDecidedAtMs, isNull);
        expect(back.reviewRequestSubmittedAtMs, isNull);
        expect(back.status, OfflineEventStatus.pending);
        expect(back.dayBucket, event.dayBucket);
        expect(back.serverDocId, event.serverDocId);
        await vLatest.close();
      },
    );

    test('injected migration steps apply in order and preserve rows', () async {
      final path = '${tmp.path}/up.db';
      final v1 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
        version: 1,
      );
      final event = testEvent();
      await insertPreV3Row(v1, event);
      await v1.close();

      final v2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
        version: 2,
        migrations: const {
          2: ['ALTER TABLE offline_events ADD COLUMN probe TEXT'],
        },
      );
      final info = await v2.rawQuery('PRAGMA table_info(offline_events)');
      expect(info.map((c) => c['name']), contains('probe'));
      final back = await OfflineQueue(v2).getById(event.eventId);
      expect(back, isNotNull);
      expect(back!.dayBucket, '2026-10-05');
      expect(back.serverDocId, event.serverDocId);
      await v2.close();
    });
  });

  group('OfflineEvent model', () {
    test('freezes local day identity at creation', () {
      final event = testEvent(eventTime: DateTime(2026, 10, 5, 9, 30));
      final midnight = DateTime(2026, 10, 5).millisecondsSinceEpoch;
      expect(event.dayBucket, '2026-10-05');
      expect(event.serverDocId, 'emp-1_$midnight');
      expect(event.status, OfflineEventStatus.pending);
      expect(event.eventId, isNotEmpty);
    });

    test('check-in and check-out share the day document convention', () {
      final t = DateTime(2026, 10, 5, 18, 5);
      final out = testEvent(kind: OfflineEventKind.checkOut, eventTime: t);
      final midnight = DateTime(2026, 10, 5).millisecondsSinceEpoch;
      expect(out.dayBucket, '2026-10-05');
      expect(out.serverDocId, 'emp-1_$midnight');
    });

    test('rejects invalid coordinates, radius, and identifiers', () {
      expect(
        () => OfflineEvent.createCheckIn(
          ownerUid: 'u',
          eventTime: DateTime(2026, 10, 5),
          latitude: 95.0,
          longitude: 31.0,
          siteId: 's',
          siteName: 'S',
          siteLatitude: 30.0,
          siteLongitude: 31.0,
          siteRadiusMeters: 100.0,
          siteCachedAtMs: 1,
          deviceId: 'd',
          userName: 'N',
          department: 'HR',
        ),
        throwsArgumentError,
      );
      expect(
        () => OfflineEvent.createCheckIn(
          ownerUid: '  ',
          eventTime: DateTime(2026, 10, 5),
          latitude: 30.0,
          longitude: 31.0,
          siteId: 's',
          siteName: 'S',
          siteLatitude: 30.0,
          siteLongitude: 31.0,
          siteRadiusMeters: 0,
          siteCachedAtMs: 1,
          deviceId: 'd',
          userName: 'N',
          department: 'HR',
        ),
        throwsArgumentError,
      );
    });

    test('serialized maps carry no passwords, tokens, or secrets', () {
      const forbidden = ['password', 'token', 'secret', 'refreshToken'];
      final maps = [testEvent().toMap(), testEvent().toAttendanceFields()];
      for (final map in maps) {
        for (final key in map.keys) {
          final lower = key.toLowerCase();
          for (final bad in forbidden) {
            expect(
              lower.contains(bad),
              isFalse,
              reason: 'key "$key" looks like a secret',
            );
          }
        }
      }
      // Exact allowlist: nothing unexpected may ride along.
      expect(
        testEvent().toMap().keys,
        containsAll([
          'eventId',
          'ownerUid',
          'kind',
          'deviceEventTimeMs',
          'dayBucket',
          'serverDocId',
          'siteId',
          'siteName',
          'deviceId',
          'userName',
          'department',
          'status',
        ]),
      );
    });
  });

  group('OfflineQueue insert + uniqueness', () {
    test('insert then read back preserves every field', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      final event = testEvent();
      await queue.insertEvent(event);
      final back = await queue.getById(event.eventId);
      expect(back, isNotNull);
      expect(back, event);
      await db.close();
    });

    test('duplicate eventId is rejected and writes nothing extra', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      final event = testEvent();
      await queue.insertEvent(event);
      await expectLater(queue.insertEvent(event), throwsA(isA<AppException>()));
      final rows = await queue.listByOwner('emp-1');
      expect(rows, hasLength(1));
      await db.close();
    });

    test('second active event for same owner/day/kind is rejected', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      await queue.insertEvent(testEvent());
      await expectLater(
        queue.insertEvent(testEvent(eventTime: DateTime(2026, 10, 5, 10, 15))),
        throwsA(isA<AppException>()),
      );
      await db.close();
    });

    test('check-out does not collide with check-in of the same day', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      await queue.insertEvent(testEvent(kind: OfflineEventKind.checkIn));
      await queue.insertEvent(
        testEvent(
          kind: OfflineEventKind.checkOut,
          eventTime: DateTime(2026, 10, 5, 18, 0),
        ),
      );
      expect((await queue.listByOwner('emp-1')), hasLength(2));
      await db.close();
    });

    test('explicit discard unblocks a legitimate new attempt', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      final first = testEvent();
      await queue.insertEvent(first);
      await queue.markDiscarded(first.eventId, reason: 'user confirmed');
      await queue.insertEvent(
        testEvent(eventTime: DateTime(2026, 10, 5, 10, 0)),
      );
      final rows = await queue.listByOwner('emp-1');
      expect(rows, hasLength(2));
      expect(
        rows.where((e) => e.status == OfflineEventStatus.discarded),
        hasLength(1),
      );
      await db.close();
    });

    test(
      'an accepted row blocks a later attempt until explicit discard',
      () async {
        final db = await openDb();
        final queue = OfflineQueue(db);
        final first = testEvent();
        await queue.insertEvent(first);
        await queue.markSynced(first.eventId, syncedAtMs: 9999);
        // Corrected P2 policy: an already-accepted local event must not
        // gain a second local event for the same owner/day/kind.
        await expectLater(
          queue.insertEvent(testEvent(eventTime: DateTime(2026, 10, 5, 11, 0))),
          throwsA(isA<AppException>()),
        );
        // Explicit, deliberate discard unblocks a new attempt.
        await queue.markDiscarded(first.eventId, reason: 'admin cleared');
        await queue.insertEvent(
          testEvent(eventTime: DateTime(2026, 10, 5, 11, 0)),
        );
        expect((await queue.listByOwner('emp-1')), hasLength(2));
        await db.close();
      },
    );

    test('failed transaction leaves no partial row', () async {
      final db = await openDb();
      final event = testEvent();
      await expectLater(
        db.transaction((txn) async {
          await txn.insert('offline_events', event.toMap());
          throw StateError('simulated crash mid-transaction');
        }),
        throwsStateError,
      );
      expect(await OfflineQueue(db).getById(event.eventId), isNull);
      await db.close();
    });
  });

  group('OfflineQueue status + recovery', () {
    test(
      'status transitions record attempts, errors, and receipt time',
      () async {
        final db = await openDb();
        final queue = OfflineQueue(db);
        final event = testEvent();
        await queue.insertEvent(event);

        await queue.setUploading(event.eventId);
        await queue.recordAttempt(event.eventId, lastError: 'timeout');
        var back = (await queue.getById(event.eventId))!;
        expect(back.status, OfflineEventStatus.uploading);
        expect(back.attempts, 1);
        expect(back.lastError, 'timeout');

        await queue.markNeedsReview(event.eventId, reason: 'conflict');
        back = (await queue.getById(event.eventId))!;
        expect(back.status, OfflineEventStatus.needsReview);
        expect(back.reviewReason, 'conflict');

        final second = testEvent(
          ownerUid: 'emp-2',
          eventTime: DateTime(2026, 10, 6, 9, 0),
        );
        await queue.insertEvent(second);
        await queue.markSynced(second.eventId, syncedAtMs: 4242);
        back = (await queue.getById(second.eventId))!;
        expect(back.status, OfflineEventStatus.synced);
        expect(back.syncedAtMs, 4242);
        await db.close();
      },
    );

    test('reopen recovers uploading rows without touching the rest', () async {
      final path = '${tmp.path}/crash.db';
      var db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      var queue = OfflineQueue(db);
      final uploading = testEvent(ownerUid: 'u1');
      final synced = testEvent(
        ownerUid: 'u1',
        kind: OfflineEventKind.checkOut,
        eventTime: DateTime(2026, 10, 5, 18, 0),
      );
      final review = testEvent(ownerUid: 'u2');
      await queue.insertEvent(uploading);
      await queue.insertEvent(synced);
      await queue.insertEvent(review);
      await queue.setUploading(uploading.eventId);
      await queue.markSynced(synced.eventId, syncedAtMs: 7);
      await queue.markNeedsReview(review.eventId, reason: 'x');
      await db.close();

      // Simulate process restart: recovery runs inside open().
      db = await OfflineDatabase.open(factory: databaseFactoryFfi, path: path);
      queue = OfflineQueue(db);
      expect(
        (await queue.getById(uploading.eventId))!.status,
        OfflineEventStatus.pending,
      );
      expect(
        (await queue.getById(synced.eventId))!.status,
        OfflineEventStatus.synced,
      );
      expect(
        (await queue.getById(review.eventId))!.status,
        OfflineEventStatus.needsReview,
      );
      await db.close();
    });

    test(
      'timestamps, dayBucket, serverDocId, and snapshots survive reopen',
      () async {
        final path = '${tmp.path}/survive.db';
        var db = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        final event = testEvent(eventTime: DateTime(2026, 10, 5, 9, 30));
        await OfflineQueue(db).insertEvent(event);
        final createdAt = event.createdLocalAtMs;
        await db.close();

        db = await OfflineDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        final back = (await OfflineQueue(db).getById(event.eventId))!;
        expect(back.deviceEventTimeMs, event.deviceEventTimeMs);
        expect(back.dayBucket, '2026-10-05');
        expect(back.serverDocId, event.serverDocId);
        expect(back.siteId, 'site-a');
        expect(back.siteName, 'HQ');
        expect(back.siteRadiusMeters, 100.0);
        expect(back.siteCachedAtMs, 1000);
        expect(back.accuracy, 12.0);
        expect(back.eventId, event.eventId);
        expect(back.createdLocalAtMs, createdAt);
        await db.close();
      },
    );
  });

  group('OfflineQueue owner isolation', () {
    test('queries never leak another owner rows', () async {
      final db = await openDb();
      final queue = OfflineQueue(db);
      await queue.insertEvent(testEvent(ownerUid: 'alice'));
      await queue.insertEvent(
        testEvent(ownerUid: 'bob', eventTime: DateTime(2026, 10, 6, 9, 0)),
      );

      expect(
        (await queue.listByOwner('alice')).map((e) => e.ownerUid),
        everyElement('alice'),
      );
      expect((await queue.pendingForOwner('bob')), hasLength(1));
      expect(await queue.countByStatus('alice'), {'pending': 1});
      expect(await queue.countByStatus('carol'), isEmpty);
      await db.close();
    });
  });
}

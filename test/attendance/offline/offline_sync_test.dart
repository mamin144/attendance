import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// P3 engine tests: deterministic MemoryTxStore (same decider, no
/// Firestore) + real SQLite via FFI in plain unit tests.
///
/// All instants derive from device-local constructors, so day buckets
/// are host-timezone independent.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_sync_test_');
  });

  tearDown(() {
    CompanyScope.clear();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  // Every event in these tests belongs to company A unless a test says
  // otherwise (events freeze the active company at creation).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));

  // Day 0 = 2024-05-01 local; "now" = 08:00 local on day 0.
  final day0Midnight = DateTime(2024, 5, 1).millisecondsSinceEpoch;
  final nowMs = day0Midnight + 8 * 3600000;
  const hourMs = 3600000;
  const dayMs = 86400000;

  String dayBucketOf(int timeMs) {
    final local = DateTime.fromMillisecondsSinceEpoch(timeMs).toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  String dbPath() =>
      '${tmp.path}/s_${DateTime.now().microsecondsSinceEpoch}.db';

  SiteModel site({
    String id = 'site-a',
    String name = 'HQ',
    double lat = 30.0507,
    double lng = 31.2489,
    double radius = 100.0,
    bool active = true,
  }) => SiteModel(
    id: id,
    name: name,
    latitude: lat,
    longitude: lng,
    radiusMeters: radius,
    isActive: active,
    createdBy: 'admin',
    createdAt: DateTime(2024, 1, 1),
  );

  SiteModel plant() => site(id: 'site-b', name: 'Plant', lat: 30.06, lng: 31.26);

  UserModel profile({
    String status = UserModel.statusActive,
    String? boundDeviceId = 'android:abc123',
  }) =>
      UserModel(
        uid: 'emp-1',
        name: 'Sara',
        email: 'sara@company.com',
        phoneNumber: '01000000001',
        title: 'Rep',
        department: 'HR',
        role: 'employee',
        status: status,
        createdAt: Timestamp.now(),
        boundDeviceId: boundDeviceId,
      );

  OfflineEvent checkIn({
    String id = 'evt-in-1',
    int? time,
    bool stale = false,
    String ownerUid = 'emp-1',
    String? photoPath,
  }) {
    final t = time ?? nowMs - hourMs;
    return OfflineEvent.createCheckIn(
      ownerUid: ownerUid,
      eventTime: DateTime.fromMillisecondsSinceEpoch(t),
      latitude: 30.0507,
      longitude: 31.2489,
      accuracy: 10.0,
      siteId: 'site-a',
      siteName: 'HQ',
      siteLatitude: 30.0507,
      siteLongitude: 31.2489,
      siteRadiusMeters: 100.0,
      siteCachedAtMs: t,
      siteCacheStale: stale,
      deviceId: 'android:abc123',
      userName: 'Sara',
      department: 'HR',
      photoLocalPath: photoPath,
      eventId: id,
    );
  }

  OfflineEvent checkOut({String id = 'evt-out-1', int? time}) {
    final t = time ?? nowMs;
    return OfflineEvent.createCheckOut(
      ownerUid: 'emp-1',
      eventTime: DateTime.fromMillisecondsSinceEpoch(t),
      latitude: 30.05,
      longitude: 31.24,
      accuracy: 10.0,
      siteId: 'site-b',
      siteName: 'Plant',
      siteLatitude: 30.06,
      siteLongitude: 31.26,
      siteRadiusMeters: 100.0,
      siteCachedAtMs: t,
      deviceId: 'android:abc123',
      userName: 'Sara',
      department: 'HR',
      eventId: id,
    );
  }

  Future<void> seedSession(String path, {String boundDeviceId = 'android:abc123'}) async {
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    await OfflineSessionStore(db).saveSession(
      OfflineSession(
        uid: 'emp-1',
        name: 'Sara',
        department: 'HR',
        role: 'employee',
        status: 'active',
        boundDeviceId: boundDeviceId,
        cachedAtMs: nowMs - hourMs,
      ),
    );
    await db.close();
  }

  Future<void> seedEvents(String path, List<OfflineEvent> events) async {
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    final queue = OfflineQueue(db);
    for (final event in events) {
      await queue.insertEvent(event);
      if (event.status == OfflineEventStatus.synced) {
        await queue.markSynced(event.eventId, syncedAtMs: 1);
      } else if (event.status == OfflineEventStatus.needsReview) {
        await queue.markNeedsReview(event.eventId, reason: 'seeded');
      } else if (event.status == OfflineEventStatus.uploading) {
        await queue.setUploading(event.eventId);
      }
      // NOTE: attempts travel inside the event map itself (toMap); no
      // extra recordAttempt calls here (they would double-count).
    }
    await db.close();
  }

  Future<List<OfflineEvent>> rows(String path) async {
    final db = await OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    final list = await OfflineQueue(db).listByOwner('emp-1');
    await db.close();
    return list;
  }

  OfflineSyncService sync({
    required String path,
    required MemoryTxStore tx,
    int? now,
    UserModel? prof,
    bool missingProfile = false,
    Object? profileError,
    List<SiteModel>? sites,
    DeviceIdentityProvider? devices,
    Future<String?> Function({required String ownerUid, required OfflineEvent event})?
    uploader,
    Future<int?> Function()? ntpProbe,
  }) {
    final nowValue = now ?? nowMs;
    return OfflineSyncService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      currentUid: () => 'emp-1',
      readProfile: (_) async {
        if (profileError != null) throw profileError;
        if (missingProfile) return null;
        return prof ?? profile();
      },
      deviceIds: devices ?? _FakeDevices(),
      readSites: () async => sites ?? [site(), plant()],
      txStore: tx,
      clockMs: () => nowValue,
      uploadPhoto:
          uploader ??
          ({required ownerUid, required OfflineEvent event}) async => null,
      // Deterministic: real NTP never runs in unit tests. Production
      // uses the default probe.
      ntpProbe: ntpProbe ?? () async => null,
    );
  }

  group('multi-company', () {
    test('offline event keeps its company after scope switch', () async {
      final path = dbPath();
      await seedSession(path);
      CompanyScope.set(id: 'A', name: 'Co A');
      final event = checkIn();
      await seedEvents(path, [event]);
      // While another company is active the event waits untouched: its
      // sites belong to A, so checking it against B would misjudge it.
      CompanyScope.set(id: 'B', name: 'Co B');
      final tx = MemoryTxStore();
      await sync(path: path, tx: tx).synchronize();
      expect(tx.writes, 0);
      expect((await rows(path)).single.status, OfflineEventStatus.pending);

      // Back in A it syncs into A.
      CompanyScope.set(id: 'A', name: 'Co A');
      await sync(path: path, tx: tx).synchronize();
      expect(tx.companies[event.serverDocId], 'A');
    });

    test('event with no company stays queued, never written', () async {
      final path = dbPath();
      await seedSession(path);
      CompanyScope.clear();
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(tx.writes, 0);
      expect(result.ran, isTrue);
    });
  });

  group('batch plumbing', () {
    test('empty queue runs clean with zeros', () async {
      final path = dbPath();
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.ran, isTrue);
      expect(result.synced, 0);
      expect(result.reviewed, 0);
      expect(tx.writes, 0);
    });

    test('no Firebase user does nothing', () async {
      final path = dbPath();
      final tx = MemoryTxStore();
      final service = OfflineSyncService(
        openDatabase: () =>
            OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
        currentUid: () => null,
        txStore: tx,
      );
      final result = await service.synchronize();
      expect(result.ran, isFalse);
    });

    test('concurrent triggers: one runs, one reports busy', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..delayMs = 150;
      final service = sync(path: path, tx: tx);
      final first = service.synchronize();
      // Let the first call claim the guard before the second starts.
      await Future.delayed(const Duration(milliseconds: 20));
      final second = await service.synchronize();
      final firstResult = await first;
      expect(second.busy, isTrue);
      expect(firstResult.synced, 1);
    });

    test('batch cap and deterministic order', () async {
      final path = dbPath();
      await seedSession(path);
      // 4 check-ins across 4 days (distinct day buckets are required
      // by the uniqueness index), cap of 3.
      final events = <OfflineEvent>[];
      for (var d = 0; d < 4; d++) {
        events.add(
          checkIn(id: 'evt-cap-$d', time: nowMs - d * dayMs - hourMs),
        );
      }
      await seedEvents(path, events);
      final tx = MemoryTxStore();
      final service = sync(path: path, tx: tx);
      final result = await service.synchronize(maxEvents: 3);
      expect(result.synced, 3);
      expect(result.pendingLeft, 1);
      expect(tx.writes, 3);
      // Oldest day first.
      expect(tx.orderLog.first, contains('evt-cap-3'));
    });

    test('check-in uploads before same-day check-out', () async {
      final path = dbPath();
      await seedSession(path);
      // Insert checkout first: engine must still order check-in first.
      await seedEvents(path, [
        checkOut(id: 'evt-ord-out'),
        checkIn(id: 'evt-ord-in'),
      ]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 2);
      expect(tx.orderLog, ['evt-ord-in', 'evt-ord-out']);
    });
  });

  group('check-in sync', () {
    test('fresh pending check-in creates one document', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final service = sync(path: path, tx: tx);
      final result = await service.synchronize();
      expect(result.synced, 1);
      expect(tx.writes, 1);
      final docId = 'emp-1_$day0Midnight';
      final doc = tx.docs[docId]!;
      expect(doc.deviceCheckInEventId, 'evt-in-1');
      expect(doc.checkInTimeMs, nowMs - hourMs);
      expect(doc.userId, 'emp-1');
    });

    test('replay after commit performs no rewrite', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      await sync(path: path, tx: tx).synchronize();
      expect(tx.writes, 1);
      // Lost-ack simulation: the row is still pending locally while the
      // server already accepted it (raw reset, bypassing the guarded
      // requeue which correctly refuses to touch synced rows).
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await db.update(
        'offline_events',
        {'status': 'pending'},
        where: 'eventId = ?',
        whereArgs: ['evt-in-1'],
      );
      await db.close();
      final again = await sync(path: path, tx: tx).synchronize();
      expect(again.synced, 1);
      expect(tx.writes, 1);
      final stored = (await rows(path)).single;
      expect(stored.status, OfflineEventStatus.synced);
    });

    test('ambiguous commit converges on replay without rewrite', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..failNextAmbiguous = true;
      final first = await sync(path: path, tx: tx).synchronize();
      expect(first.synced, 0);
      expect(first.pendingLeft, 1);
      var row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
      expect(row.attempts, 1);

      final second = await sync(path: path, tx: tx).synchronize();
      expect(second.synced, 1);
      expect(tx.writes, 1);
      row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.synced);
      expect(row.syncedAtMs, nowMs);
    });

    test('different existing check-in is never overwritten', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()
        ..docs['emp-1_$day0Midnight'] = _serverIn('evt-other');
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
      expect(
        tx.docs['emp-1_$day0Midnight']!.deviceCheckInEventId,
        'evt-other',
      );
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.needsReview);
      expect(row.reviewReason, contains('already accepted'));
    });

    test('same id with mismatched payload goes to review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()
        ..docs['emp-1_$day0Midnight'] = _serverIn(
          'evt-in-1',
          time: nowMs - 2 * hourMs,
        );
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('retry cap sends the event to review after 10 attempts', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [
        checkIn().rebuildWithAttempts(10),
      ]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.reviewReason, contains('retry limit'));
    });

    test('denied writes stay pending until the cap, then review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..denyAll = true;
      for (var i = 0; i < 10; i++) {
        final r = await sync(path: path, tx: tx).synchronize();
        expect(r.synced, 0);
      }
      var row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
      expect(row.attempts, 10);
      final last = await sync(path: path, tx: tx).synchronize();
      expect(last.reviewed, 1);
      row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.needsReview);
    });
  });

  group('check-out sync', () {
    test('offline checkout after accepted offline check-in', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(), checkOut()]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 2);
      final doc = tx.docs['emp-1_$day0Midnight']!;
      expect(doc.checkInTimeMs, nowMs - hourMs);
      expect(doc.checkOutTimeMs, nowMs);
      expect(doc.deviceCheckOutEventId, 'evt-out-1');
      // Receipt timestamp preserved across the checkout update.
      expect(tx.createdAts['emp-1_$day0Midnight'], 424242);
    });

    test('offline checkout after accepted online check-in', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkOut()]);
      final tx = MemoryTxStore()..docs['emp-1_$day0Midnight'] = _serverOnlineIn();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 1);
      expect(tx.docs['emp-1_$day0Midnight']!.checkOutTimeMs, nowMs);
      expect(tx.docs['emp-1_$day0Midnight']!.checkInTimeMs, nowMs - hourMs);
    });

    test('checkout with no prior check-in goes to review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkOut()]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('existing online checkout conflicts without overwrite', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkOut()]);
      final tx = MemoryTxStore()..docs['emp-1_$day0Midnight'] = _serverOnlineDone();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
      expect(
        tx.docs['emp-1_$day0Midnight']!.deviceCheckOutEventId,
        'evt-online-out',
      );
    });
  });

  group('gates and policy', () {
    test('inactive profile sends batch to review, blocks auth', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        prof: profile(status: 'inactive'),
      ).synchronize();
      expect(result.authBlocked, isTrue);
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('missing profile sends batch to review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        missingProfile: true,
      ).synchronize();
      expect(result.authBlocked, isTrue);
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('profile transient failure defers without attempts', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        profileError: AppException(message: 'unavailable'),
      ).synchronize();
      expect(result.deferredTransient, isTrue);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
      expect(row.attempts, 0);
    });

    test(
        'binding moved to another device invalidates without writes or attempts',
        () async {
      // FRESH server truth (profile) vs THIS device: the profile still
      // carries its binding while the local device id differs — exactly
      // the "rebound elsewhere" case. This MUST invalidate (never
      // defer): retrying cannot heal a moved binding, and the stale
      // device must stop syncing until an explicit re-login.
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        devices: _FakeDevices(id: 'android:other'),
      ).synchronize();
      expect(result.sessionInvalidated, isTrue);
      expect(result.ran, isTrue);
      expect(result.deferredTransient, isFalse);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
      expect(row.attempts, 0);
    });

    test('admin unbind (fresh binding null) invalidates without writes',
        () async {
      // The cached session still claims 'android:abc123', so ONLY the
      // fresh profile read can see the revoked binding — the stale
      // device's local cache proves nothing. Events stay pending and no
      // attempts are burned.
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(), checkOut()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        prof: profile(boundDeviceId: null),
      ).synchronize();
      expect(result.sessionInvalidated, isTrue);
      expect(result.pendingLeft, 2);
      expect(tx.writes, 0);
      final events = await rows(path);
      expect(
        events.every((e) => e.status == OfflineEventStatus.pending),
        isTrue,
      );
      expect(events.every((e) => e.attempts == 0), isTrue);
    });

    test('stale cached binding still defers when fresh binding matches',
        () async {
      // Cache layer under the fresh gate: cached 'android:OLD' does not
      // match this device, but the fresh profile read does. A cached
      // mismatch is LOCAL-side ambiguity (the rebind-at-login flow can
      // still heal it), so the batch defers — nothing invalidates.
      final path = dbPath();
      await seedSession(path, boundDeviceId: 'android:OLD');
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.deferredTransient, isTrue);
      expect(result.sessionInvalidated, isFalse);
      expect(tx.writes, 0);
    });

    test('unreadable local identity defers without writes', () async {
      // The device identity cannot be read locally: the fresh comparison
      // is impossible, so the batch defers (never invalidates on local
      // trouble).
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        devices: _FakeDevices(id: null),
      ).synchronize();
      expect(result.deferredTransient, isTrue);
      expect(result.sessionInvalidated, isFalse);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.attempts, 0);
    });

    test('stale site evidence goes to review without upload', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(stale: true)]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.reviewReason, contains('stale'));
    });

    test('changed site coordinates go to review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        sites: [site(lat: 30.0508), plant()],
      ).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('disabled site goes to review', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        sites: [site(active: false), plant()],
      ).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('too-old, future, and edge timestamps', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(id: 'evt-old', time: nowMs - 8 * dayMs)]);
      final tx = MemoryTxStore();
      var result = await sync(path: path, tx: tx).synchronize();
      expect(result.reviewed, 1);

      final path2 = dbPath();
      await seedSession(path2);
      await seedEvents(path2, [
        checkIn(id: 'evt-future', time: nowMs + 10 * 60 * 1000),
      ]);
      result = await sync(path: path2, tx: MemoryTxStore()).synchronize();
      expect(result.reviewed, 1);

      final path3 = dbPath();
      await seedSession(path3);
      await seedEvents(path3, [
        checkIn(id: 'evt-edge', time: nowMs + 60 * 1000),
      ]);
      result = await sync(path: path3, tx: MemoryTxStore()).synchronize();
      expect(result.synced, 1);
    });

    test('cross-midnight checkout targets its own day document', () async {
      // Event-time day convention (parity with the online rule that a
      // post-midnight checkout finds no check-in in the new day): the
      // checkout lands in NEEDS_REVIEW instead of inventing history.
      final inTime = day0Midnight + 23 * hourMs + 50 * 60000;
      final outTime = inTime + 20 * 60000;
      final outBucket = dayBucketOf(outTime);
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [
        checkIn(id: 'evt-in-x', time: inTime),
        checkOut(id: 'evt-out-x', time: outTime),
      ]);
      expect(dayBucketOf(inTime) != outBucket, isTrue);
      final tx = MemoryTxStore();
      // Clock runs after both events so neither is "future".
      final result = await sync(
        path: path,
        tx: tx,
        now: outTime + hourMs,
      ).synchronize();
      expect(result.synced, 1);
      expect(result.reviewed, 1);
      final outRow = (await rows(
        path,
      )).firstWhere((e) => e.kind == OfflineEventKind.checkOut);
      expect(outRow.status, OfflineEventStatus.needsReview);
      expect(outRow.dayBucket, outBucket);
    });

    test('other owners rows are never touched', () async {
      final path = dbPath();
      await seedSession(path);
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await OfflineQueue(db).insertEvent(checkIn(ownerUid: 'emp-2'));
      await db.close();
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 0);
      expect(result.pendingLeft, 0);
      final db2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final other = await OfflineQueue(db2).listByOwner('emp-2');
      await db2.close();
      expect(other.single.status, OfflineEventStatus.pending);
    });

    test('photo upload failure keeps the event pending', () async {
      final photo = File('${tmp.path}/p.jpg');
      await photo.writeAsBytes([1, 2, 3]);
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(id: 'evt-photo', photoPath: photo.path)]);
      final tx = MemoryTxStore();
      final service = sync(
        path: path,
        tx: tx,
        uploader: ({required ownerUid, required OfflineEvent event}) async =>
            throw Exception('storage down'),
      );
      final result = await service.synchronize();
      expect(result.synced, 0);
      expect(tx.writes, 0);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
    });

    test('photo uploads and local copy is removed on sync', () async {
      final photo = File('${tmp.path}/p2.jpg');
      await photo.writeAsBytes([4, 5, 6]);
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [
        checkIn(id: 'evt-photo2', photoPath: photo.path),
      ]);
      final tx = MemoryTxStore();
      final service = sync(
        path: path,
        tx: tx,
        uploader: ({required ownerUid, required OfflineEvent event}) async =>
            'https://cdn/x.jpg',
      );
      final result = await service.synchronize();
      expect(result.synced, 1);
      expect(photo.existsSync(), isFalse);
    });

    test('review rows are excluded from later attempts', () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn(stale: true)]);
      final tx = MemoryTxStore();
      await sync(path: path, tx: tx).synchronize();
      expect(tx.writes, 0);
      final again = await sync(path: path, tx: tx).synchronize();
      expect(again.synced, 0);
      expect(again.reviewed, 0);
      expect(again.pendingLeft, 0);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.needsReview);
      expect(row.attempts, 0);
    });

    test('interrupted uploading rows recover via reopen', () async {
      final path = dbPath();
      await seedSession(path);
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await OfflineQueue(db).insertEvent(checkIn());
      await OfflineQueue(db).setUploading('evt-in-1');
      await db.close();
      // Reopen runs the existing crash recovery.
      final db2 = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      await db2.close();
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 1);
    });
  });

  group('P3.1 denial classification and clock evidence', () {
    test('NTP-confirmed denial reviews immediately without blind retries',
        () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..denyAll = true;
      final result = await sync(
        path: path,
        tx: tx,
        ntpProbe: () async => 0,
      ).synchronize();
      expect(result.reviewed, 1);
      expect(result.synced, 0);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.needsReview);
      expect(row.reviewReason, contains('refused'));
      // Exactly one burned cycle, not ten.
      expect(row.attempts, 1);
      expect(tx.writes, 0);
    });

    test('large clock offset keeps denial pending as clock-suspect',
        () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..denyAll = true;
      final result = await sync(
        path: path,
        tx: tx,
        ntpProbe: () async => 30 * 60 * 1000,
      ).synchronize();
      expect(result.reviewed, 0);
      expect(result.pendingLeft, 1);
      final row = (await rows(path)).single;
      expect(row.status, OfflineEventStatus.pending);
      expect(row.lastError, contains('clock'));
    });

    test('NTP-corrected window rejects device-clock-forged events',
        () async {
      final path = dbPath();
      await seedSession(path);
      // Device clock runs 10 days fast (NTP offset +10d): the "1 hour
      // old" event is really ~10 days in the future, which local-only
      // validation would accept.
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore();
      final result = await sync(
        path: path,
        tx: tx,
        ntpProbe: () async => 10 * dayMs,
      ).synchronize();
      expect(result.reviewed, 1);
      expect(tx.writes, 0);
    });

    test('each cycle burns exactly one attempt; requeue never resets',
        () async {
      final path = dbPath();
      await seedSession(path);
      await seedEvents(path, [checkIn()]);
      final tx = MemoryTxStore()..denyAll = true;
      final service = sync(path: path, tx: tx);
      for (var i = 0; i < 3; i++) {
        await service.synchronize();
      }
      final row = (await rows(path)).single;
      expect(row.attempts, 3);
      expect(row.status, OfflineEventStatus.pending);
    });

    test('day identity comes from the frozen document id', () async {
      final path = dbPath();
      await seedSession(path);
      // Deliberately inconsistent row: doc-id epoch wins over the
      // day string (timezone-change safety).
      const event = OfflineEvent(
        eventId: 'evt-frozen',
        ownerUid: 'emp-1',
        kind: OfflineEventKind.checkIn,
        deviceEventTimeMs: 1714521600000,
        dayBucket: '2024-05-01',
        serverDocId: 'emp-1_1714521600000',
        latitude: 30.0507,
        longitude: 31.2489,
        accuracy: 10.0,
        siteId: 'site-a',
        siteName: 'HQ',
        siteLatitude: 30.0507,
        siteLongitude: 31.2489,
        siteRadiusMeters: 100.0,
        siteCachedAtMs: 1714521600000,
        deviceId: 'android:abc123',
        userName: 'Sara',
        department: 'HR',
        createdLocalAtMs: 1714521600000,
      );
      await seedEvents(path, [event]);
      final tx = MemoryTxStore();
      final result = await sync(path: path, tx: tx).synchronize();
      expect(result.synced, 1);
      expect(tx.docs['emp-1_1714521600000']!.dateMs, 1714521600000);
    });
  });

  group('P3.1 verification honesty', () {
    test('offline payloads never assert face verification', () {
      final inFields = FirestoreAttendanceTxStore.checkInFields(
        const PendingCheckIn(
          eventId: 'evt-in-1',
          ownerUid: 'emp-1',
          userName: 'Sara',
          department: 'HR',
          dayBucketMs: 1714521600000,
          eventTimeMs: 1714525200000,
          latitude: 30.0507,
          longitude: 31.2489,
          siteId: 'site-a',
          siteName: 'HQ',
        ),
      );
      expect(inFields['checkInVerified'], isFalse);
      final outFields = FirestoreAttendanceTxStore.checkOutFields(
        const PendingCheckOut(
          eventId: 'evt-out-1',
          ownerUid: 'emp-1',
          eventTimeMs: 1714554000000,
          latitude: 30.05,
          longitude: 31.24,
          siteId: 'site-b',
          siteName: 'Site B',
        ),
      );
      expect(outFields['checkOutVerified'], isFalse);
    });

    test('an uploaded photo URL does not imply verification', () async {
      final path = dbPath();
      await seedSession(path);
      final photo = File('${tmp.path}/p3.jpg');
      await photo.writeAsBytes([9, 9, 9]);
      await seedEvents(path, [
        checkIn(id: 'evt-pic', photoPath: photo.path),
      ]);
      final tx = MemoryTxStore();
      final service = sync(
        path: path,
        tx: tx,
        uploader: ({required ownerUid, required OfflineEvent event}) async =>
            'https://cdn/pic.jpg',
      );
      final result = await service.synchronize();
      expect(result.synced, 1);
      expect(tx.photoUrls['emp-1_$day0Midnight'], 'https://cdn/pic.jpg');
      // Verified stays false even with photo evidence attached.
      final inFields = FirestoreAttendanceTxStore.checkInFields(
        PendingCheckIn(
          eventId: 'evt-pic',
          ownerUid: 'emp-1',
          userName: 'Sara',
          department: 'HR',
          dayBucketMs: day0Midnight,
          eventTimeMs: nowMs - hourMs,
          latitude: 30.0507,
          longitude: 31.2489,
          photoUrl: 'https://cdn/pic.jpg',
          siteId: 'site-a',
          siteName: 'HQ',
        ),
      );
      expect(inFields['checkInVerified'], isFalse);
      expect(inFields['checkInPhotoUrl'], 'https://cdn/pic.jpg');
    });
  });
}

/// In-memory transaction store sharing the real decider. Applies the
/// same field semantics as the production payload builders; receipt
/// markers live in a side table so preservation is assertable.
class MemoryTxStore implements AttendanceTxStore {
  MemoryTxStore();

  final Map<String, ServerDayDoc> docs = {};
  final Map<String, int> createdAts = {};
  final Map<String, String?> photoUrls = {};
  final Map<String, String> companies = {};
  final List<String> orderLog = [];
  bool failNextAmbiguous = false;
  bool denyAll = false;
  bool failTransient = false;
  int delayMs = 0;
  int writes = 0;

  Future<void> _pace() async {
    if (delayMs > 0) {
      await Future.delayed(Duration(milliseconds: delayMs));
    }
  }

  @override
  Future<TxUploadOutcome> runCheckIn({
    required String docId,
    required String companyId,
    required PendingCheckIn event,
  }) async {
    companies[docId] = companyId;
    await _pace();
    if (failTransient) {
      throw const TxStoreException(TxStoreFailure.transient);
    }
    if (denyAll) {
      throw const TxStoreException(TxStoreFailure.denied);
    }
    final existing = docs[docId];
    switch (OfflineTxDecider.decideCheckIn(event: event, existing: existing)) {
      case OfflineTxAction.create:
        docs[docId] = _memCheckIn(event);
        createdAts[docId] = 424242;
        photoUrls[docId] = event.photoUrl;
        writes++;
        orderLog.add(event.eventId);
        if (failNextAmbiguous) {
          failNextAmbiguous = false;
          throw const TxStoreException(TxStoreFailure.transient);
        }
        return TxUploadOutcome.written;
      case OfflineTxAction.alreadyAccepted:
        return TxUploadOutcome.alreadyAccepted;
      case OfflineTxAction.conflict:
      case OfflineTxAction.checkout:
      case OfflineTxAction.checkoutAlreadyAccepted:
      case OfflineTxAction.noCheckIn:
        return TxUploadOutcome.conflict;
    }
  }

  @override
  Future<TxUploadOutcome> runCheckOut({
    required String docId,
    required String companyId,
    required PendingCheckOut event,
  }) async {
    companies[docId] = companyId;
    await _pace();
    if (failTransient) {
      throw const TxStoreException(TxStoreFailure.transient);
    }
    if (denyAll) {
      throw const TxStoreException(TxStoreFailure.denied);
    }
    final existing = docs[docId];
    switch (OfflineTxDecider.decideCheckOut(event: event, existing: existing)) {
      case OfflineTxAction.checkout:
        docs[docId] = _memCheckOut(existing!, event);
        photoUrls[docId] = event.photoUrl;
        writes++;
        orderLog.add(event.eventId);
        if (failNextAmbiguous) {
          failNextAmbiguous = false;
          throw const TxStoreException(TxStoreFailure.transient);
        }
        return TxUploadOutcome.written;
      case OfflineTxAction.checkoutAlreadyAccepted:
        return TxUploadOutcome.alreadyAccepted;
      case OfflineTxAction.noCheckIn:
        return TxUploadOutcome.noCheckIn;
      case OfflineTxAction.create:
      case OfflineTxAction.alreadyAccepted:
      case OfflineTxAction.conflict:
        return TxUploadOutcome.conflict;
    }
  }
}

ServerDayDoc _memCheckIn(PendingCheckIn e) => ServerDayDoc(
  userId: e.ownerUid,
  dateMs: e.dayBucketMs,
  checkInTimeMs: e.eventTimeMs,
  deviceCheckInEventId: e.eventId,
  deviceEventTimeMs: e.eventTimeMs,
  checkInLat: e.latitude,
  checkInLng: e.longitude,
  checkInSiteId: e.siteId,
  checkInSiteName: e.siteName,
);

ServerDayDoc _memCheckOut(ServerDayDoc prior, PendingCheckOut e) =>
    ServerDayDoc(
      userId: prior.userId,
      dateMs: prior.dateMs,
      checkInTimeMs: prior.checkInTimeMs,
      checkOutTimeMs: e.eventTimeMs,
      deviceCheckInEventId: prior.deviceCheckInEventId,
      deviceEventTimeMs: prior.deviceEventTimeMs,
      deviceCheckOutEventId: e.eventId,
      deviceCheckOutTimeMs: e.eventTimeMs,
      checkInLat: prior.checkInLat,
      checkInLng: prior.checkInLng,
      checkInSiteId: prior.checkInSiteId,
      checkInSiteName: prior.checkInSiteName,
      checkOutLat: e.latitude,
      checkOutLng: e.longitude,
      checkOutSiteId: e.siteId,
      checkOutSiteName: e.siteName,
    );


ServerDayDoc _serverIn(String eventId, {int? time}) {
  final t = time ?? _t0minusHour;
  return ServerDayDoc(
    userId: 'emp-1',
    dateMs: _day0(),
    checkInTimeMs: t,
    deviceCheckInEventId: eventId,
    deviceEventTimeMs: t,
    checkInLat: 30.0507,
    checkInLng: 31.2489,
    checkInSiteId: 'site-a',
    checkInSiteName: 'HQ',
  );
}

int _day0() => DateTime(2024, 5, 1).millisecondsSinceEpoch;
int get _t0minusHour =>
    DateTime(2024, 5, 1, 8).millisecondsSinceEpoch - 3600000;

ServerDayDoc _serverOnlineIn() => ServerDayDoc(
  userId: 'emp-1',
  dateMs: _day0(),
  checkInTimeMs: _t0minusHour,
  checkInLat: 30.0507,
  checkInLng: 31.2489,
  checkInSiteId: 'site-a',
  checkInSiteName: 'HQ',
);

ServerDayDoc _serverOnlineDone() => ServerDayDoc(
  userId: 'emp-1',
  dateMs: _day0(),
  checkInTimeMs: _t0minusHour,
  checkOutTimeMs: _t0minusHour + 8 * 3600000,
  deviceCheckOutEventId: 'evt-online-out',
  deviceCheckOutTimeMs: _t0minusHour + 8 * 3600000,
  checkInLat: 30.0507,
  checkInLng: 31.2489,
  checkInSiteId: 'site-a',
  checkInSiteName: 'HQ',
  checkOutLat: 30.05,
  checkOutLng: 31.24,
  checkOutSiteId: 'site-b',
  checkOutSiteName: 'Plant',
);

class _FakeDevices extends DeviceIdentityProvider {
  _FakeDevices({this.id = 'android:abc123'});

  final String? id;

  @override
  Future<DeviceIdentity> current() async {
    if (id == null) throw AppException(message: 'no device');
    return DeviceIdentity(id: id!, label: 'Test device');
  }
}

extension on OfflineEvent {
  /// Test-only convenience for seeding pre-attempted rows.
  OfflineEvent rebuildWithAttempts(int attempts) {
    return copyWith(attempts: attempts);
  }
}

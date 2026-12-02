import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/site_cache_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// P0 site-cache + session-cache tests: real SQLite via FFI, no Firebase.
void main() {
  // Offline work always belongs to a company (sessions record it).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));
  tearDown(CompanyScope.clear);

  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_site_test_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<OfflineDatabaseLease> openDb() {
    return OfflineDatabase.open(
      factory: databaseFactoryFfi,
      path: '${tmp.path}/s_${DateTime.now().microsecondsSinceEpoch}.db',
    );
  }

  CachedSite site({
    String id = 'site-a',
    String name = 'HQ',
    bool active = true,
    int cachedAt = 1000,
  }) {
    return CachedSite(
      siteId: id,
      name: name,
      latitude: 30.0507,
      longitude: 31.2489,
      radiusMeters: 100.0,
      isActive: active,
      cachedAtMs: cachedAt,
    );
  }

  group('SiteCacheStore', () {
    test('empty cache reports no freshness timestamp', () async {
      final db = await openDb();
      final store = SiteCacheStore(db);
      expect(await store.activeSites(), isEmpty);
      expect(await store.lastCachedAtMs(), isNull);
      await db.close();
    });

    test('replaceAll swaps the catalog atomically, dropping stale rows',
        () async {
      final db = await openDb();
      final store = SiteCacheStore(db);
      await store.replaceAll([site(), site(id: 'old', name: 'Old')]);
      expect((await store.activeSites()).map((s) => s.siteId), contains('old'));

      await store.replaceAll([
        site(cachedAt: 2000),
        site(id: 'site-b', name: 'Plant', active: false, cachedAt: 2000),
      ]);
      final active = await store.activeSites();
      expect(active.map((s) => s.siteId), ['site-a']);
      expect(await store.lastCachedAtMs(), 2000);
      await db.close();
    });

    test('inactive sites are stored but excluded from activeSites',
        () async {
      final db = await openDb();
      final store = SiteCacheStore(db);
      await store.replaceAll([site(active: false)]);
      expect(await store.activeSites(), isEmpty);
      await db.close();
    });

    test('clear empties the cache and forgets freshness', () async {
      final db = await openDb();
      final store = SiteCacheStore(db);
      await store.replaceAll([site()], refreshedAtMs: 1000);
      await store.clear();
      expect(await store.activeSites(), isEmpty);
      expect(await store.lastCachedAtMs(), isNull);
      expect(await store.lastRefreshMs(), isNull);
      await db.close();
    });

    test('explicitly empty refresh stays distinguishable from never', () async {
      final db = await openDb();
      final store = SiteCacheStore(db);
      await store.replaceAll([], refreshedAtMs: 2000);
      expect(await store.activeSites(), isEmpty);
      expect(await store.lastCachedAtMs(), isNull);
      expect(await store.lastRefreshMs(), 2000);
      await db.close();
    });
  });

  group('OfflineSessionStore', () {
    OfflineSession session() {
      return const OfflineSession(
        uid: 'emp-1',
        name: 'Sara',
        department: 'HR',
        role: 'employee',
        status: 'active',
        boundDeviceId: 'android:abc123',
        cachedAtMs: 5000,
      );
    }

    test('no session initially, single-row replace on save', () async {
      final db = await openDb();
      final store = OfflineSessionStore(db);
      expect(await store.getSession(), isNull);

      await store.saveSession(session());
      await store.saveSession(
        const OfflineSession(
          uid: 'emp-9',
          name: 'Omar',
          department: 'IT',
          role: 'manager',
          status: 'active',
          boundDeviceId: null,
          cachedAtMs: 6000,
        ),
      );
      final back = (await store.getSession())!;
      expect(back.uid, 'emp-9');
      expect(back.boundDeviceId, isNull);
      await db.close();
    });

    test('clearSession removes the cached session', () async {
      final db = await openDb();
      final store = OfflineSessionStore(db);
      await store.saveSession(session());
      await store.clearSession();
      expect(await store.getSession(), isNull);
      await db.close();
    });

    test('serialized session carries no credentials or tokens', () async {
      final map = session().toMap();
      const forbidden = ['password', 'token', 'secret', 'email', 'label'];
      for (final key in map.keys) {
        final lower = key.toLowerCase();
        for (final bad in forbidden) {
          expect(lower.contains(bad), isFalse, reason: 'key "$key"');
        }
      }
      expect(map.containsKey('email'), isFalse);
    });
  });
}

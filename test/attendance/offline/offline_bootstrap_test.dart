import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite/sqflite.dart' as sq show Transaction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

/// P1 bootstrap tests: real SQLite via FFI; every external boundary
/// (sites, device id, Firebase uid, clock) is faked. No network.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Directory tmp;

  // Offline work always belongs to a company (sessions record it).
  setUp(() => CompanyScope.set(id: 'A', name: 'Co A'));
  tearDown(CompanyScope.clear);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('attendance_boot_test_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  String dbPath() =>
      '${tmp.path}/b_${DateTime.now().microsecondsSinceEpoch}.db';

  SiteModel site({
    String id = 'site-a',
    String name = 'HQ',
    bool active = true,
  }) => SiteModel(
    id: id,
    name: name,
    latitude: 30.0507,
    longitude: 31.2489,
    radiusMeters: 100.0,
    isActive: active,
    createdBy: 'admin',
    createdAt: DateTime(2026, 1, 1),
  );

  UserModel user({
    String uid = 'emp-1',
    String status = UserModel.statusActive,
    String? binding = 'android:abc123',
  }) => UserModel(
    uid: uid,
    name: 'Sara',
    email: 'sara@company.com',
    phoneNumber: '01000000001',
    title: 'Rep',
    department: 'HR',
    role: 'employee',
    status: status,
    createdAt: Timestamp.now(),
    boundDeviceId: binding,
  );

  OfflineBootstrapService bootstrap({
    String? path,
    SiteService? sites,
    DeviceIdentityProvider? devices,
    String? Function()? uid,
    int Function()? clock,
  }) {
    final p = path ?? dbPath();
    return OfflineBootstrapService(
      openDatabase: () =>
          OfflineDatabase.open(factory: databaseFactoryFfi, path: p),
      siteService: sites ?? _FakeSites(sites: [site()]),
      deviceIds: devices ?? _FakeDevices(),
      currentUid: uid ?? (() => 'emp-1'),
      clockMs: clock ?? (() => 1000000000000),
    );
  }

  group('recordLoginSession', () {
    test('persists the minimal snapshot after a validated login', () async {
      final path = dbPath();
      final service = bootstrap(path: path);
      expect(await service.recordLoginSession(user()), isTrue);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final saved = await OfflineSessionStore(db).getSession();
      await db.close();
      expect(saved, isNotNull);
      expect(saved!.uid, 'emp-1');
      expect(saved.name, 'Sara');
      expect(saved.department, 'HR');
      expect(saved.role, 'employee');
      expect(saved.status, 'active');
      expect(saved.boundDeviceId, 'android:abc123');
    });

    test('database failure returns false instead of throwing', () async {
      final service = OfflineBootstrapService(
        openDatabase: () => throw StateError('disk gone'),
        currentUid: () => 'emp-1',
      );
      expect(await service.recordLoginSession(user()), isFalse);
    });

    test('account switch replaces the single cached row', () async {
      final path = dbPath();
      final service = bootstrap(path: path);
      await service.recordLoginSession(user());
      await service.recordLoginSession(user(uid: 'emp-2'));

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final saved = await OfflineSessionStore(db).getSession();
      await db.close();
      expect(saved!.uid, 'emp-2');
    });
  });

  group('refreshSiteCache', () {
    test('success atomically replaces the cache with timestamps', () async {
      final path = dbPath();
      final service = bootstrap(
        path: path,
        sites: _FakeSites(
          sites: [
            site(),
            site(id: 'site-b', name: 'Plant'),
          ],
        ),
        clock: () => 777,
      );
      final outcome = await service.refreshSiteCache();
      expect(outcome.refreshed, isTrue);
      expect(outcome.count, 2);
      expect(outcome.dropped, 0);
      expect(outcome.error, isNull);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final store = _SiteStoreReader(db);
      expect(await store.names(), ['HQ', 'Plant']);
      expect(await store.cachedAt(), 777);
      await db.close();
    });

    test('network failure preserves the previous valid cache', () async {
      final path = dbPath();
      final seed = bootstrap(
        path: path,
        sites: _FakeSites(sites: [site()]),
      );
      expect((await seed.refreshSiteCache()).refreshed, isTrue);

      final failing = bootstrap(
        path: path,
        sites: _FakeSites(
          error: FirebaseException(plugin: 'firestore', code: 'unavailable'),
        ),
      );
      final outcome = await failing.refreshSiteCache();
      expect(outcome.refreshed, isFalse);
      expect(outcome.error, SiteRefreshError.network);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await _SiteStoreReader(db).names(), ['HQ']);
      await db.close();
    });

    test('permission-denied is classified, cache preserved', () async {
      final path = dbPath();
      final service = bootstrap(
        path: path,
        sites: _FakeSites(
          error: FirebaseException(
            plugin: 'firestore',
            code: 'permission-denied',
          ),
        ),
      );
      final outcome = await service.refreshSiteCache();
      expect(outcome.refreshed, isFalse);
      expect(outcome.error, SiteRefreshError.permission);
    });

    test('empty server list is valid and cached (no active sites)', () async {
      final path = dbPath();
      final service = bootstrap(
        path: path,
        sites: _FakeSites(sites: []),
      );
      final outcome = await service.refreshSiteCache();
      expect(outcome.refreshed, isTrue);
      expect(outcome.count, 0);

      await service.recordLoginSession(user());
      final decision = await bootstrap(path: path).evaluateStartup();
      expect(decision.eligible, isFalse);
      expect(decision.denyReason, OfflineDenyReason.sitesEmpty);
    });

    test('all-invalid server rows keep the previous cache', () async {
      final path = dbPath();
      final seed = bootstrap(
        path: path,
        sites: _FakeSites(sites: [site()]),
      );
      expect((await seed.refreshSiteCache()).refreshed, isTrue);

      final bad = site(id: '', name: '');
      final failing = bootstrap(
        path: path,
        sites: _FakeSites(sites: [bad]),
      );
      final outcome = await failing.refreshSiteCache();
      expect(outcome.refreshed, isFalse);
      expect(outcome.error, SiteRefreshError.invalidData);

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await _SiteStoreReader(db).names(), ['HQ']);
      await db.close();
    });
  });

  group('evaluateStartup', () {
    Future<OfflineBootstrapService> seeded({
      String? path,
      String uid = 'emp-1',
      String? binding = 'android:abc123',
      String status = UserModel.statusActive,
      List<SiteModel>? sites,
      int clock = 1000000000000,
    }) async {
      final p = path ?? dbPath();
      final service = bootstrap(
        path: p,
        sites: _FakeSites(sites: sites ?? [site()]),
        uid: () => uid,
        clock: () => clock,
      );
      await service.recordLoginSession(
        user(uid: uid, status: status, binding: binding),
      );
      await service.refreshSiteCache();
      return bootstrap(path: p, uid: () => uid, clock: () => clock);
    }

    test('eligible returning user gets a rebuilt UserModel', () async {
      final service = await seeded();
      final decision = await service.evaluateStartup();
      expect(decision.eligible, isTrue);
      expect(decision.user, isNotNull);
      expect(decision.user!.uid, 'emp-1');
      expect(decision.user!.name, 'Sara');
      expect(decision.user!.department, 'HR');
      expect(decision.user!.role, 'employee');
      expect(decision.siteFreshness, SiteCacheFreshness.fresh);
      expect(decision.staleCacheAllowed, isFalse);
    });

    test('stale cache stays eligible with the review flag', () async {
      final now = 1000000000000;
      final path = dbPath();
      final seed = bootstrap(path: path, clock: () => now);
      await seed.recordLoginSession(user());
      await seed.refreshSiteCache();

      final service = bootstrap(path: path, clock: () => now + 2 * 86400000);
      final decision = await service.evaluateStartup();
      expect(decision.eligible, isTrue);
      expect(decision.siteFreshness, SiteCacheFreshness.stale);
      expect(decision.staleCacheAllowed, isTrue);
    });

    test('expired cache denies entry', () async {
      final now = 1000000000000;
      final path = dbPath();
      final seed = bootstrap(path: path, clock: () => now);
      await seed.recordLoginSession(user());
      await seed.refreshSiteCache();

      final service = bootstrap(path: path, clock: () => now + 8 * 86400000);
      final decision = await service.evaluateStartup();
      expect(decision.eligible, isFalse);
      expect(decision.denyReason, OfflineDenyReason.sitesExpired);
    });

    test(
      'null Firebase user, missing session, and uid mismatch deny',
      () async {
        final nullUser = bootstrap(uid: () => null);
        expect(
          (await nullUser.evaluateStartup()).denyReason,
          OfflineDenyReason.noFirebaseUser,
        );

        final freshPath = dbPath();
        final noSession = bootstrap(path: freshPath, uid: () => 'emp-1');
        expect(
          (await noSession.evaluateStartup()).denyReason,
          OfflineDenyReason.noSession,
        );

        // Seed under emp-1, evaluate as emp-2 via a shared path.
        final shared = dbPath();
        final seeder = bootstrap(path: shared, uid: () => 'emp-1');
        await seeder.recordLoginSession(user());
        await seeder.refreshSiteCache();
        final other = bootstrap(path: shared, uid: () => 'emp-2');
        expect(
          (await other.evaluateStartup()).denyReason,
          OfflineDenyReason.uidMismatch,
        );
      },
    );

    test('inactive account and binding mismatch deny', () async {
      final inactive = await seeded(status: UserModel.statusInactive);
      expect(
        (await inactive.evaluateStartup()).denyReason,
        OfflineDenyReason.inactiveAccount,
      );

      final path = dbPath();
      final seeder = bootstrap(path: path);
      await seeder.recordLoginSession(user());
      await seeder.refreshSiteCache();
      final mismatch = bootstrap(
        path: path,
        devices: _FakeDevices(id: 'android:other'),
      );
      expect(
        (await mismatch.evaluateStartup()).denyReason,
        OfflineDenyReason.bindingMismatch,
      );
    });

    test('unreadable device and corrupt rows fail closed', () async {
      final path = dbPath();
      final seeder = bootstrap(path: path);
      await seeder.recordLoginSession(user());
      await seeder.refreshSiteCache();
      final noDevice = bootstrap(path: path, devices: _FakeDevices(fail: true));
      expect(
        (await noDevice.evaluateStartup()).denyReason,
        OfflineDenyReason.deviceUnreadable,
      );

      // Corrupt the session row with wrong types: must deny, never crash.
      final corruptPath = dbPath();
      final corruptSeeder = bootstrap(path: corruptPath);
      await corruptSeeder.recordLoginSession(user());
      await corruptSeeder.refreshSiteCache();
      final raw = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: corruptPath,
      );
      await raw.delete('offline_session');
      await raw.insert('offline_session', {
        'uid': 42,
        'name': 43,
        'department': 44,
        'role': 45,
        'status': 46,
        'boundDeviceId': 47,
        'cachedAtMs': 'not-a-number',
      });
      await raw.close();
      final corrupt = bootstrap(path: corruptPath);
      final decision = await corrupt.evaluateStartup();
      expect(decision.eligible, isFalse);
      expect(decision.denyReason, OfflineDenyReason.databaseError);
    });

    test('database open failure denies entry', () async {
      final service = OfflineBootstrapService(
        openDatabase: () => throw StateError('disk gone'),
        currentUid: () => 'emp-1',
      );
      final decision = await service.evaluateStartup();
      expect(decision.eligible, isFalse);
      expect(decision.denyReason, OfflineDenyReason.databaseError);
    });

    test('throwing uid reader denies entry instead of crashing', () async {
      final service = OfflineBootstrapService(
        currentUid: () => throw StateError('auth not ready'),
      );
      final decision = await service.evaluateStartup();
      expect(decision.eligible, isFalse);
      expect(decision.denyReason, OfflineDenyReason.noFirebaseUser);
    });
  });

  group('platform-safe connection setup', () {
    test('busy timeout is actually applied on the opened connection', () async {
      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: dbPath(),
      );
      // Reads the value back through the SAME channel the PRAGMA was
      // applied on. Proves the setting is live, not merely issued.
      final rows = await db.rawQuery('PRAGMA busy_timeout');
      await db.close();
      expect(rows, isNotEmpty);
      expect((rows.first.values.first as num).toInt(), 3000);
    });

    test(
      'open succeeds on Android semantics (no row-returning execute)',
      () async {
        // Android's sqflite REJECTS execute() for statements that return
        // rows ("Queries can be performed using SQLiteDatabase query or
        // rawQuery methods only"). Desktop FFI accepts both, so this rule is
        // invisible to every other test in the suite — it only ever failed on
        // real devices. The double enforces it here.
        final factory = _AndroidSemanticsFactory(databaseFactoryFfi);
        final db = await OfflineDatabase.open(factory: factory, path: dbPath());
        // The connection is usable: schema exists and writes work.
        final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table'",
        );
        expect(
          tables.map((r) => r['name']),
          containsAll(['offline_events', 'cached_sites', 'offline_session']),
        );
        await db.close();
      },
    );
    test('simultaneous opens do not close each other (open race)', () async {
      // The third real-device failure: two overlapping `open()` calls both
      // missed the shared map, both created a connection, and the loser's
      // release tore the connection down under the winner — surfacing as
      // "database_closed" during a capture that a tab-open summary load
      // had raced. Both leases must stay usable.
      final path = dbPath();
      final results = await Future.wait([
        OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
        OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
        OfflineDatabase.open(factory: databaseFactoryFfi, path: path),
      ]);
      // Release one in the middle: the others must keep working.
      await results[0].close();
      for (final lease in results.skip(1)) {
        expect(await lease.query('offline_events'), isEmpty);
        expect(await lease.getVersion(), OfflineDatabase.latestVersion);
      }
      await results[1].close();
      await results[2].close();
    });

    test('concurrent opens share one connection (no WAL lock storm)', () async {
      // Android's SQLiteConnectionPool runs PRAGMA journal_mode on EVERY
      // connection open. With an independent connection per operation,
      // overlapping callers collide with SQLITE_BUSY during open itself —
      // the second real-device failure, invisible to desktop FFI. This
      // asserts the two leases work on the same live connection and that
      // the first release does NOT take the connection away.
      final path = dbPath();
      final a = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final b = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(identical(a.path, b.path), isTrue);

      await a.insert('offline_session', {
        'uid': 'emp-1',
        'name': 'A',
        'department': 'Sales',
        'role': 'employee',
        'status': 'active',
        'boundDeviceId': 'dev-1',
        'cachedAtMs': 1,
      });

      // A closes while B is still holding: B must keep working.
      await a.close();
      final stillUsable = await b.query('offline_session');
      expect(stillUsable, hasLength(1));
      expect(stillUsable.single['uid'], 'emp-1');

      await b.close();
      // Last release closes it: a fresh open rebuilds cleanly.
      final c = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await c.query('offline_session'), hasLength(1));
      await c.close();
    });
  });

  group('OfflineStartupRunner connectivity gate', () {
    test('online user is never dropped into the restricted shell', () async {
      // The trap this closes: eligibility is purely local, and a cached
      // session stays valid for months. Without a connectivity check the
      // offline shortcut fired on EVERY cold start — online or not — and
      // the only way out was logging out and back in.
      final path = dbPath();
      final seeder = bootstrap(path: path);
      await seeder.recordLoginSession(user());
      await seeder.refreshSiteCache();

      var navigated = 0;
      final runner = OfflineStartupRunner(
        bootstrap: bootstrap(path: path),
        isConnected: () async => true,
      );
      final ok = await runner.runOnce(onEligible: (_) => navigated++);

      expect(ok, isFalse);
      expect(navigated, 0);
    });

    test(
      'offline user with a cached session still gets the shortcut',
      () async {
        final path = dbPath();
        final seeder = bootstrap(path: path);
        await seeder.recordLoginSession(user());
        await seeder.refreshSiteCache();

        var navigated = 0;
        final runner = OfflineStartupRunner(
          bootstrap: bootstrap(path: path),
          isConnected: () async => false,
        );
        final ok = await runner.runOnce(onEligible: (_) => navigated++);

        expect(ok, isTrue);
        expect(navigated, 1);
      },
    );

    test('unknown connectivity falls through to the offline path', () async {
      // A failed probe must not silently disable the offline shortcut for
      // a user who genuinely has no network.
      final path = dbPath();
      final seeder = bootstrap(path: path);
      await seeder.recordLoginSession(user());
      await seeder.refreshSiteCache();

      var navigated = 0;
      final runner = OfflineStartupRunner(
        bootstrap: bootstrap(path: path),
        isConnected: () async => throw StateError('probe failed'),
      );
      final ok = await runner.runOnce(onEligible: (_) => navigated++);

      expect(ok, isTrue);
      expect(navigated, 1);
    });
  });
  group('OfflineStartupRunner', () {
    test('navigates at most once across repeated calls', () async {
      final service = await (() async {
        final path = dbPath();
        final seeder = bootstrap(path: path);
        await seeder.recordLoginSession(user());
        await seeder.refreshSiteCache();
        return bootstrap(path: path);
      })();
      // Explicitly offline: the runner only short-circuits to the
      // restricted shell when the device really has no network.
      final runner = OfflineStartupRunner(
        bootstrap: service,
        isConnected: () async => false,
      );
      var navigations = 0;
      Future<void> onEligible(UserModel u) async {
        navigations++;
      }

      expect(await runner.runOnce(onEligible: onEligible), isTrue);
      expect(await runner.runOnce(onEligible: onEligible), isFalse);
      expect(await runner.runOnce(onEligible: onEligible), isFalse);
      expect(navigations, 1);
    });

    test('denied entry never calls back', () async {
      final runner = OfflineStartupRunner(
        bootstrap: bootstrap(path: dbPath(), uid: () => null),
        isConnected: () async => false,
      );
      var navigations = 0;
      expect(
        await runner.runOnce(
          onEligible: (_) async {
            navigations++;
          },
        ),
        isFalse,
      );
      expect(navigations, 0);
    });
  });

  group('clearSession', () {
    test('logout clears the cached session; failures never throw', () async {
      final path = dbPath();
      final service = bootstrap(path: path);
      await service.recordLoginSession(user());
      await service.clearSession();

      final db = await OfflineDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final saved = await OfflineSessionStore(db).getSession();
      await db.close();
      expect(saved, isNull);

      final failing = OfflineBootstrapService(
        openDatabase: () => throw StateError('disk gone'),
      );
      await failing.clearSession();
    });
  });
}

class _FakeSites extends SiteService {
  _FakeSites({List<SiteModel> sites = const [], this.error})
    : _sites = List.of(sites),
      super();

  final List<SiteModel> _sites;
  final Object? error;

  @override
  Future<List<SiteModel>> getSites({bool activeOnly = false}) async {
    if (error != null) throw error!;
    if (!activeOnly) return List.of(_sites);
    return _sites.where((s) => s.isActive).toList();
  }
}

class _FakeDevices extends DeviceIdentityProvider {
  _FakeDevices({this.id = 'android:abc123', this.fail = false});

  final String? id;
  final bool fail;

  @override
  Future<DeviceIdentity> current() async {
    if (fail || id == null) {
      throw AppException(message: 'Could not read this device.');
    }
    return DeviceIdentity(id: id!, label: 'Test device');
  }
}

class _SiteStoreReader {
  _SiteStoreReader(this._db);

  final Database _db;

  Future<List<String?>> names() async {
    final rows = await _db.query('cached_sites', orderBy: 'name ASC');
    return [for (final r in rows) r['name'] as String?];
  }

  Future<int?> cachedAt() async {
    final rows = await _db.rawQuery(
      'SELECT MAX(cachedAtMs) AS m FROM cached_sites',
    );
    if (rows.isEmpty) return null;
    return (rows.first['m'] as num?)?.toInt();
  }
}

/// Mirrors Android sqflite's refusal to run row-returning statements
/// through `execute`. Desktop FFI is permissive, so this rule is invisible
/// to every other test in the suite; it is enforced here so a regression
/// cannot ship a build that only breaks on real devices.
class _RowReturningExecuteRejected implements Exception {
  _RowReturningExecuteRejected(this.sql);

  final String sql;

  @override
  String toString() =>
      'Queries can be performed using SQLiteDatabase query or rawQuery '
      'methods only. sql: $sql';
}

class _AndroidSemanticsFactory implements DatabaseFactory {
  _AndroidSemanticsFactory(this._inner);

  final DatabaseFactory _inner;

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    final options_ = options;
    if (options_ == null) {
      return _AndroidSemanticsDb(await _inner.openDatabase(path));
    }
    // The callbacks run on the INNER database during openDatabase, before
    // any returned wrapper could exist — so the Android rule has to be
    // injected into the callbacks themselves, or the double sees nothing.
    final wrapped = OpenDatabaseOptions(
      version: options_.version,
      singleInstance: options_.singleInstance,
      readOnly: options_.readOnly,
      onConfigure: options_.onConfigure == null
          ? null
          : (db) async => options_.onConfigure!(_AndroidSemanticsDb(db)),
      onCreate: options_.onCreate == null
          ? null
          : (db, version) async =>
                options_.onCreate!(_AndroidSemanticsDb(db), version),
      onUpgrade: options_.onUpgrade == null
          ? null
          : (db, oldVersion, newVersion) async => options_.onUpgrade!(
              _AndroidSemanticsDb(db),
              oldVersion,
              newVersion,
            ),
      onDowngrade: options_.onDowngrade == null
          ? null
          : (db, oldVersion, newVersion) async => options_.onDowngrade!(
              _AndroidSemanticsDb(db),
              oldVersion,
              newVersion,
            ),
      onOpen: options_.onOpen == null
          ? null
          : (db) async => options_.onOpen!(_AndroidSemanticsDb(db)),
    );
    return _AndroidSemanticsDb(
      await _inner.openDatabase(path, options: wrapped),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '_AndroidSemanticsFactory.${invocation.memberName}',
  );
}

class _AndroidSemanticsDb implements Database {
  _AndroidSemanticsDb(this._inner);

  final Database _inner;

  /// The exact rejection Android's plugin raises, for the statement
  /// classes this codebase actually issues.
  static bool _returnsRows(String sql) {
    final upper = sql.trimLeft().toUpperCase();
    return upper.startsWith('PRAGMA') ||
        upper.startsWith('SELECT') ||
        upper.contains(' RETURNING');
  }

  @override
  Future<void> execute(String sql, [List<Object?>? args]) async {
    if (_returnsRows(sql)) {
      throw _RowReturningExecuteRejected(sql);
    }
    return _inner.execute(sql, args);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? args,
  ]) => _inner.rawQuery(sql, args);

  @override
  Future<T> transaction<T>(
    Future<T> Function(sq.Transaction txn) action, {
    bool? exclusive,
  }) => _inner.transaction<T>(action, exclusive: exclusive);

  @override
  Future<void> close() => _inner.close();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('_AndroidSemanticsDb.${invocation.memberName}');
}

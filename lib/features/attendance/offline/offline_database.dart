import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sq;
import 'package:sqflite/sqflite.dart'
    show
        Batch,
        ConflictAlgorithm,
        Database,
        DatabaseFactory,
        inMemoryDatabasePath;

/// Versioned SQLite foundation for offline attendance (P0).
///
/// Owns database creation, upgrades, and crash recovery. Feature stores
/// ([OfflineQueue], site cache, session cache) operate on the [Database]
/// this class opens; it performs no attendance logic itself.
///
/// Version history:
/// - v1: `offline_events` (+ partial unique index on active rows),
///   `cached_sites`, `offline_session`.
/// - v2: `cache_meta` (refresh timestamps independent of row count, so
///   an explicitly empty site list stays distinguishable from "never
///   refreshed"). v1 only ever ran in dev builds (P0 was never
///   released), but the v1->v2 path is a real tested migration.
/// - v3: duplicate protection extended to already-accepted local rows
///   (pending/uploading/synced/needs_review block a new event of the
///   same owner/day/kind; only explicit discard unblocks) + explicit
///   `siteCacheStale` evidence column. Data-preserving (index/column
///   only); covered by a real v2->v3 upgrade test.
/// - v4: admin review verdict columns (`adminDecision`,
///   `adminDecidedBy`, `adminDecidedAtMs`) + the review-submission stamp
///   (`reviewRequestSubmittedAtMs`); covered by a real v3->v4 upgrade
///   test. All four are nullable: undecided/unsubmitted is the normal
///   state, so v3 rows upgrade without touching any data.
/// - v5: inline photo evidence store (`photo_store`, event-scoped blob
///   rows). Required by the Web target where photo evidence cannot be a
///   file path; native targets keep using plain files. Data-preserving
///   (new table only).
/// - v6: `rememberMe` on `offline_session` (the user's cold-start
///   session-restore choice, mirrored locally because Firebase Auth
///   Persistence.NONE is web-only — on Android the platform always
///   persists, so this flag is the only reliable gate). Default 1 so
///   pre-v6 rows are treated as remembered (the UI default). Note both
///   features briefly shipped as competing v5 deltas; v5 keeps the
///   published Web build's `photo_store`, and a database already at the
///   other v5 variant (a `rememberMe`-v5 debug build) fails its upgrade
///   loudly — that test-only cohort clears app storage once.
class OfflineDatabase {
  static const String fileName = 'attendance_offline.db';

  /// Current schema version created by a fresh [open].
  static const int latestVersion = 9;

  OfflineDatabase._();

  /// One live connection per open target, shared by reference count.
  ///
  /// Android's SQLiteConnectionPool negotiates WAL on EVERY connection
  /// open (`setWalModeFromConfiguration` -> `PRAGMA journal_mode`), and
  /// that needs a brief exclusive lock. Opening an independent connection
  /// per operation therefore made concurrent callers collide with
  /// SQLITE_BUSY on the open itself (real-device only: desktop FFI has a
  /// single shared pool and never showed it). Sharing one connection and
  /// counting leases keeps the open/use/close shape every store already
  /// uses, without the lock storm.
  static final Map<String, _SharedConnection> _shared = {};

  /// One in-flight open per target. Without it two callers can both miss
  /// [_shared], both create a connection, and the loser's release closes
  /// the shared connection out from under the winner (real device:
  /// "database_closed" the moment a tab-open summary load raced a
  /// capture).
  static final Map<String, Future<void>> _opening = {};

  /// Opens (creating/upgrading as needed) the offline database.
  ///
  /// [factory] and [path] exist for deterministic tests (FFI factory +
  /// temp file or in-memory path). Production callers use the defaults:
  /// the platform database directory + [fileName].
  /// [version] + [migrations] allow upgrade-path tests; production
  /// passes [latestVersion] with the built-in [productionMigrations].
  /// After opening, interrupted `uploading` rows are reset to `pending`
  /// (crash recovery); `synced`/`needs_review`/`discarded` are untouched.
  ///
  /// The returned database is a lease: [Database.close] releases THIS
  /// caller's hold and only the last release closes the real connection.
  static Future<OfflineDatabaseLease> open({
    DatabaseFactory? factory,
    String? path,
    int? version,
    Map<int, List<String>>? migrations,
  }) async {
    final dbFactory = factory ?? sq.databaseFactory;
    final dbPath = path ?? p.join(await sq.getDatabasesPath(), fileName);
    final targetVersion = version ?? latestVersion;
    final steps = migrations ?? productionMigrations;

    // Target identity: factory + path (+ schema target, so an upgrade test
    // never joins a pool built for a different version).
    final key = '${dbFactory.hashCode}|$dbPath|$targetVersion';

    // An in-memory database is a fresh throwaway per open by definition;
    // sharing one across callers would leak rows between them (tests rely
    // on each open being independent). File-backed targets share.
    final shareable =
        dbPath != inMemoryDatabasePath && !dbPath.startsWith('file::memory:');

    if (shareable) {
      // Serialize the check-and-create so a racing caller waits instead of
      // opening a second connection for a target that is already opening.
      final previous = _opening[key];
      if (previous != null) await previous;
      final existing = _shared[key];
      if (existing != null) {
        existing.refs++;
        return OfflineDatabaseLease(existing.db, () => _release(key, existing));
      }
      final gate = Completer<void>();
      _opening[key] = gate.future;
      try {
        return await _openOwned(
          key,
          dbFactory,
          dbPath,
          targetVersion,
          steps,
          shareable,
        );
      } finally {
        _opening.remove(key);
        gate.complete();
      }
    }
    return _openOwned(key, dbFactory, dbPath, targetVersion, steps, false);
  }

  static Future<OfflineDatabaseLease> _openOwned(
    String key,
    DatabaseFactory dbFactory,
    String dbPath,
    int targetVersion,
    Map<int, List<String>> steps,
    bool shareable,
  ) async {
    Database? db;
    try {
      db = await dbFactory.openDatabase(
        dbPath,
        options: sq.OpenDatabaseOptions(
          version: targetVersion,
          // Shared connection (sqflite default). See [_shared] for why an
          // independent connection per operation fails on real devices.
          onConfigure: (db) async {
            // Brief concurrent-write serialization (our transactions are
            // millisecond-scale; the unique index decides double-tap
            // races).
            //
            // MUST be rawQuery, not execute: Android's sqflite rejects
            // execute() for any statement that returns rows, and a PRAGMA
            // assignment returns one. Desktop FFI accepts both, which is
            // exactly why this only ever failed on real devices.
            await db.rawQuery('PRAGMA busy_timeout = 3000');
          },
          onCreate: (db, version) async {
            await _createV1(db);
            if (version >= 2) {
              await _createV2Delta(db);
            }
            if (version >= 3) {
              await _createV3Delta(db);
            }
            if (version >= 4) {
              await _createV4Delta(db);
            }
            if (version >= 5) {
              await _createV5Delta(db);
            }
            if (version >= 6) {
              await _createV6Delta(db);
            }
            if (version >= 7) {
              await _createV7Delta(db);
            }
            if (version >= 8) {
              await _createV8Delta(db);
            }
            if (version >= 9) {
              await _createV9Delta(db);
            }
          },
          onUpgrade: (db, oldVersion, newVersion) async {
            await _upgrade(db, oldVersion, newVersion, steps);
          },
        ),
      );
      try {
        await _recoverInterruptedUploads(db);
      } catch (_) {
        // Crash recovery is best-effort per open: a colliding writer
        // (busy) only defers it — the next open retries. Real corruption
        // surfaces on the caller's own operation instead.
      }
    } catch (_) {
      // Never leak a half-opened connection (it would lock the file
      // for later opens and break temp-dir cleanup in tests).
      final opened = db;
      if (opened != null) {
        try {
          await opened.close();
        } catch (_) {
          // Best-effort only.
        }
      }
      rethrow;
    }
    final created = _SharedConnection(db);
    if (shareable) {
      _shared[key] = created;
    }
    return OfflineDatabaseLease(db, () => _release(key, created));
  }

  /// Releases one lease. The real connection closes only when the last
  /// holder is done, so a summary load can never pull the connection out
  /// from under an in-flight capture.
  static Future<void> _release(String key, _SharedConnection shared) async {
    shared.refs--;
    if (shared.refs > 0) return;
    if (identical(_shared[key], shared)) {
      _shared.remove(key);
    }
    await shared.db.close();
  }

  /// Drops every cached connection. Test-teardown safety net only.
  static Future<void> closeAll() async {
    final entries = _shared.values.toList();
    _shared.clear();
    for (final shared in entries) {
      try {
        await shared.db.close();
      } catch (_) {
        // Best-effort only.
      }
    }
  }

  /// Production migration steps keyed by TARGET version.
  ///
  /// v2 adds `cache_meta`; v3 tightens the active-event index (accepted
  /// rows also block duplicates) and adds the stale-cache evidence
  /// column; v4 adds the admin review verdict + submission columns; v5
  /// adds the inline photo store (Web-only usage: browser photo evidence
  /// cannot use a file path, so blob bytes live in the IndexedDB-backed
  /// SQLite document instead); v6 adds the rememberMe flag on the cached
  /// session row.
  /// Every later version appends its statements here. [_upgrade]
  /// applies them strictly in order and fails loudly on any gap.
  static const Map<int, List<String>> productionMigrations = {
    2: [
      'CREATE TABLE cache_meta('
          'key TEXT PRIMARY KEY, '
          'valueMs INTEGER NOT NULL)',
    ],
    3: [
      'DROP INDEX IF EXISTS ux_offline_events_active',
      'CREATE UNIQUE INDEX ux_offline_events_active '
          'ON offline_events(ownerUid, dayBucket, kind) '
          "WHERE status IN ('pending','uploading','synced','needs_review')",
      'ALTER TABLE offline_events '
          'ADD COLUMN siteCacheStale INTEGER NOT NULL DEFAULT 0',
    ],
    4: [
      // Admin review verdicts (P7-review). Nullable by design: an
      // undecided event IS the normal state. A CHECK constraint cannot
      // be added by ALTER TABLE, so the one-way decision invariant is
      // enforced by OfflineQueue.applyAdminDecision (guarded UPDATE)
      // and covered by unit tests.
      'ALTER TABLE offline_events '
          'ADD COLUMN adminDecision TEXT',
      'ALTER TABLE offline_events ADD COLUMN adminDecidedBy TEXT',
      'ALTER TABLE offline_events ADD COLUMN adminDecidedAtMs INTEGER',
      'ALTER TABLE offline_events '
          'ADD COLUMN reviewRequestSubmittedAtMs INTEGER',
    ],
    5: [
      // Inline photo evidence store (v5). Only the Web database factory
      // path uses it today (browsers have no private file directory);
      // the table is harmless on native targets and keeps fresh
      // installs + upgraded databases on one schema, same as the
      // single-source rule of every earlier delta.
      'CREATE TABLE photo_store('
          'eventId TEXT PRIMARY KEY, '
          'ownerUid TEXT NOT NULL, '
          'createdAtMs INTEGER NOT NULL, '
          'bytes BLOB NOT NULL)',
    ],
    6: [
      // Cold-start restore gate (remember me). NOT NULL DEFAULT 1: a
      // pre-v6 row upgrades to "remembered", matching the login UI
      // default; users who explicitly opted out re-login once after
      // this release and the flag records it permanently.
      //
      // Upgrade note: a database already sitting on the *other* v5
      // variant (rememberMe briefly shipped as v5 on a parallel
      // branch) fails this duplicate-column ALTER by design — the
      // migrations themselves fail loudly on any gap — and that
      // test-only cohort clears app storage once.
      'ALTER TABLE offline_session '
          'ADD COLUMN rememberMe INTEGER NOT NULL DEFAULT 1',
    ],
    7: [
      // Polygon zone evidence (P0 additive). offline_events gains the
      // serialized ring so sync/review can re-validate against the drawn
      // shape; cached_sites gains the same column so offline validation
      // can use the polygon. Both columns are nullable: circle sites and
      // legacy rows carry null.
      'ALTER TABLE offline_events '
          'ADD COLUMN sitePolygon TEXT',
      'ALTER TABLE cached_sites '
          'ADD COLUMN polygon TEXT',
    ],
    8: [
      // Multi-company: every queued event and the cached session remember
      // their company, so a sync never lands in another company.
      'ALTER TABLE offline_events ADD COLUMN companyId TEXT',
      'ALTER TABLE offline_session ADD COLUMN companyId TEXT',
      'ALTER TABLE offline_session ADD COLUMN companyName TEXT',
    ],
    9: [
      // On-device face result captured with the punch (numbers only, no
      // image). Absent on older rows, which read back as "no face check".
      'ALTER TABLE offline_events ADD COLUMN faceMethod TEXT',
      'ALTER TABLE offline_events ADD COLUMN faceScore REAL',
      'ALTER TABLE offline_events '
          'ADD COLUMN faceVerified INTEGER NOT NULL DEFAULT 0',
    ],
  };

  static Future<void> _createV1(Database db) async {
    await db.execute('''
CREATE TABLE offline_events(
  eventId TEXT PRIMARY KEY,
  ownerUid TEXT NOT NULL,
  kind TEXT NOT NULL CHECK(kind IN ('in','out')),
  deviceEventTimeMs INTEGER NOT NULL,
  dayBucket TEXT NOT NULL,
  serverDocId TEXT NOT NULL,
  latitude REAL NOT NULL,
  longitude REAL NOT NULL,
  accuracy REAL,
  siteId TEXT NOT NULL,
  siteName TEXT NOT NULL,
  siteLatitude REAL NOT NULL,
  siteLongitude REAL NOT NULL,
  siteRadiusMeters REAL NOT NULL,
  siteCachedAtMs INTEGER NOT NULL,
  deviceId TEXT NOT NULL,
  userName TEXT NOT NULL,
  department TEXT NOT NULL,
  photoLocalPath TEXT,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK(status IN ('pending','uploading','synced','needs_review','discarded')),
  attempts INTEGER NOT NULL DEFAULT 0,
  lastError TEXT,
  reviewReason TEXT,
  createdLocalAtMs INTEGER NOT NULL,
  syncedAtMs INTEGER,
  origin TEXT NOT NULL DEFAULT 'offline'
)''');
    // One ACTIVE (pending/uploading) event per owner/day/kind. Finished
    // rows (synced/needs_review/discarded) never block a new attempt:
    // explicit discard therefore cannot strand a legitimate retry.
    await db.execute('''
CREATE UNIQUE INDEX ux_offline_events_active
  ON offline_events(ownerUid, dayBucket, kind)
  WHERE status IN ('pending','uploading')''');
    await db.execute('''
CREATE INDEX ix_offline_events_owner_status
  ON offline_events(ownerUid, status)''');

    await db.execute('''
CREATE TABLE cached_sites(
  siteId TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  latitude REAL NOT NULL,
  longitude REAL NOT NULL,
  radiusMeters REAL NOT NULL,
  isActive INTEGER NOT NULL,
  cachedAtMs INTEGER NOT NULL
)''');

    await db.execute('''
CREATE TABLE offline_session(
  uid TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  department TEXT NOT NULL,
  role TEXT NOT NULL,
  status TEXT NOT NULL,
  boundDeviceId TEXT,
  cachedAtMs INTEGER NOT NULL
)''');
  }

  /// v2 delta: refresh-timestamp registry independent of row counts.
  /// Runs the exact [productionMigrations] step so fresh installs and
  /// upgraded v1 databases converge on the same schema by construction.
  static Future<void> _createV2Delta(Database db) async {
    for (final sql in productionMigrations[2]!) {
      await db.execute(sql);
    }
  }

  /// v3 delta: duplicate protection for accepted rows + stale-cache
  /// evidence column. Same single-source rule as [_createV2Delta].
  static Future<void> _createV3Delta(Database db) async {
    for (final sql in productionMigrations[3]!) {
      await db.execute(sql);
    }
  }

  /// v4 delta: admin review verdict + submission bookkeeping columns.
  /// Same single-source rule as [_createV2Delta].
  static Future<void> _createV4Delta(Database db) async {
    for (final sql in productionMigrations[4]!) {
      await db.execute(sql);
    }
  }

  /// v5 delta: inline photo evidence store (Web photo fallback).
  /// Same single-source rule as [_createV2Delta].
  static Future<void> _createV5Delta(Database db) async {
    for (final sql in productionMigrations[5]!) {
      await db.execute(sql);
    }
  }

  /// v6 delta: session rememberMe flag.
  /// Same single-source rule as [_createV2Delta].
  static Future<void> _createV6Delta(Database db) async {
    for (final sql in productionMigrations[6]!) {
      await db.execute(sql);
    }
  }

  /// v7 delta: polygon zone evidence columns (offline_events.sitePolygon,
  /// cached_sites.polygon). Same single-source rule as [_createV2Delta].
  static Future<void> _createV7Delta(Database db) async {
    for (final sql in productionMigrations[7]!) {
      await db.execute(sql);
    }
  }

  /// v8 delta: company id on events and the cached session.
  static Future<void> _createV8Delta(Database db) async {
    for (final sql in productionMigrations[8]!) {
      await db.execute(sql);
    }
  }

  static Future<void> _createV9Delta(Database db) async {
    for (final sql in productionMigrations[9]!) {
      await db.execute(sql);
    }
  }

  /// Absolute database file path (app-private). Used for co-locating
  /// offline photo evidence next to the database (no extra dependency).
  static Future<String> dbFilePath() async {
    return p.join(await sq.getDatabasesPath(), fileName);
  }

  static Future<void> _upgrade(
    Database db,
    int oldVersion,
    int newVersion,
    Map<int, List<String>> steps,
  ) async {
    for (var v = oldVersion + 1; v <= newVersion; v++) {
      final statements = steps[v];
      if (statements == null) {
        throw StateError(
          'Missing offline DB migration for target version $v '
          '(upgrade $oldVersion -> $newVersion refuses to skip).',
        );
      }
      for (final sql in statements) {
        await db.execute(sql);
      }
    }
  }

  /// Crash recovery: rows left `uploading` by a killed process go back
  /// to `pending` (same eventId; the future sync retry is idempotent).
  /// Runs in one transaction; every other status is left exactly as-is.
  static Future<void> _recoverInterruptedUploads(Database db) async {
    await db.transaction((txn) async {
      await txn.update(
        'offline_events',
        {'status': 'pending'},
        where: 'status = ?',
        whereArgs: ['uploading'],
      );
    });
  }
}

/// One physical connection plus the number of live leases on it.
class _SharedConnection {
  _SharedConnection(this.db);

  final Database db;
  int refs = 1;
}

/// Lease handed to callers: a real [Database] whose `close()` releases
/// this caller's hold instead of tearing the shared connection down.
///
/// Only the operations the offline stores actually use are forwarded
/// explicitly; anything else fails loudly in review rather than silently
/// doing the wrong thing.
class OfflineDatabaseLease implements Database {
  OfflineDatabaseLease(this._inner, this._release);

  final Database _inner;
  final Future<void> Function() _release;
  var _released = false;

  @override
  Future<void> close() async {
    if (_released) return;
    _released = true;
    await _release();
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => _inner.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? args,
  ]) => _inner.rawQuery(sql, args);

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
    String? nullColumnHack,
  }) => _inner.insert(
    table,
    values,
    conflictAlgorithm: conflictAlgorithm,
    nullColumnHack: nullColumnHack,
  );

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) => _inner.update(
    table,
    values,
    where: where,
    whereArgs: whereArgs,
    conflictAlgorithm: conflictAlgorithm,
  );

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) =>
      _inner.delete(table, where: where, whereArgs: whereArgs);

  @override
  Future<void> execute(String sql, [List<Object?>? args]) =>
      _inner.execute(sql, args);

  @override
  Future<T> transaction<T>(
    Future<T> Function(sq.Transaction txn) action, {
    bool? exclusive,
  }) => _inner.transaction<T>(action, exclusive: exclusive);

  @override
  Batch batch() => _inner.batch();

  Future<int> getVersion() => _inner.getVersion();

  Future<void> setVersion(int version) => _inner.setVersion(version);

  @override
  bool get isOpen => _inner.isOpen;

  @override
  String get path => _inner.path;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    'OfflineDatabaseLease does not expose ${invocation.memberName}. '
    'Add an explicit forward before using it.',
  );
}

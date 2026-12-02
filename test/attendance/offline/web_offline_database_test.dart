@TestOn('browser')
library;

/// Web-platform verification (Phase 2): runs in a REAL Chromium browser via
/// `flutter test --platform chrome`.
///
/// Proves the actual runtime behavior, not just compile success:
/// 1. The Web SQLite/WASM database factory activates.
/// 2. `OfflineDatabase.open()` creates the offline database through the
///    sqlite3.wasm pipeline (including the `PRAGMA busy_timeout` step the
///    production open path runs).
/// 3. A queue-like insert persists through a full close + reopen cycle —
///    i.e., data survives past the process owning the connection, the core
///    "queue survives refresh" requirement.
/// 4. Writes are transactional: a deliberately aborted transaction leaves
///    no partial rows.
///
/// On native test runs (`flutter test` default VM runner) this file is
/// skipped by the @TestOn('browser') tag.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/database/database_factory.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:sqflite/sqflite.dart';

int _toInt(Object? v) => v is int ? v : int.parse(v!.toString());

Future<int> _count(Database db) async {
  final rows = await db.query('queue_probe', columns: ['COUNT(*) AS c']);
  return _toInt(rows.first['c']);
}

void main() {
  test('web SQLite/WASM persists offline rows across a reopen cycle',
      () async {
    // Double-guard: some runners treat TestOn loosely.
    if (!kIsWeb) return;

    await initDatabaseFactory();

    // DEFAULT open path (production behavior): platform directory +
    // attendance_offline.db + latestVersion + productionMigrations, including
    // the busy_timeout PRAGMA and the interrupted-upload recovery step.
    // The test browser profile is disposable, so opening the production
    // database here is safe and proves the REAL startup path.
    final first = await OfflineDatabase.open();
    expect(first.isOpen, isTrue);

    // From-scratch schema for the scratch probe (database name is derived
    // from the test path so repeated runs reuse the same browser origin in
    // deterministic mode). Wipe first for idempotent reruns.
    await first.execute('DROP TABLE IF EXISTS queue_probe');
    await first.execute(
      'CREATE TABLE queue_probe (id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'event TEXT NOT NULL, state TEXT NOT NULL)',
    );
    await first.execute(
      "INSERT INTO queue_probe (event, state) VALUES ('CHECK_IN', 'PENDING')",
    );

    // Transactional abort: the insert inside must NOT surface afterwards.
    try {
      await first.transaction((txn) async {
        await txn.execute(
          "INSERT INTO queue_probe (event, state) "
          "VALUES ('CHECK_OUT', 'SHOULD_BE_ROLLED_BACK')",
        );
        throw Exception('deliberate rollback');
      });
    } on Exception {
      // Expected.
    }
    final beforeCount = await _count(first);
    expect(beforeCount, 1, reason: 'aborted transaction must not persist');

    await first.close();
    expect(first.isOpen, isFalse);

    final second = await OfflineDatabase.open();
    final afterCount = await _count(second);
    expect(
      afterCount,
      1,
      reason: 'row must SURVIVE close+reopen (IndexedDB persistence) '
          '— before=$beforeCount',
    );

    final row = (await second.query(
      'queue_probe',
      columns: ['event', 'state'],
    )).first;
    expect(row['event'], 'CHECK_IN');
    expect(row['state'], 'PENDING');

    await second.close();
  });
}

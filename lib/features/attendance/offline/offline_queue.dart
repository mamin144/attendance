import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:sqflite/sqflite.dart';

/// Outcome of trying to persist one admin verdict on a local row.
enum AdminDecisionApplyResult {
  /// The verdict was written for the first time.
  applied,

  /// The row already carries a verdict; the new one was ignored (an
  /// admin decision is one-way and never overwritten).
  alreadyDecided,

  /// The row exists but is no longer (or was never) an undecided
  /// `needs_review` event — e.g. it was discarded in the meantime.
  notEligible,

  /// No such row on this device (different account, or removed).
  notFound,
}

/// Durable FIFO queue for offline attendance events (P0: storage only).
///
/// Guarantees:
/// - Atomic insert; a failed insert never leaves a partial row (a
///   failed insert throws and nothing is written).
/// - Duplicate protection at the storage level: same [eventId] twice,
///   or a second ACTIVE (pending/uploading) event for the same
///   owner/day/kind, is rejected with [AppException] — so two quick
///   insert attempts cannot create duplicate active rows.
/// - Every status transition runs inside a transaction.
/// - List, pending, and count queries are always scoped by [ownerUid]:
///   one account can never read another account's queued events through
///   this API. [getById] looks up by unguessable [eventId]; callers
///   (the future sync phase) must verify the row's ownerUid against
///   the current session before acting on it.
///
/// This class performs no network I/O and never marks anything
/// `synced`: that verdict belongs to the future sync phase after
/// actual server confirmation.
class OfflineQueue {
  final Database _db;

  OfflineQueue(this._db);

  /// Inserts [event] atomically.
  ///
  /// Throws [AppException] (and writes nothing) when the eventId
  /// already exists or an active event of the same owner/day/kind
  /// is already queued.
  Future<void> insertEvent(OfflineEvent event) async {
    final map = event.toMap();
    try {
      await _db.transaction((txn) async {
        // Be tolerant of intermediate-schema databases (pre-v7, pre-v4,
        // pre-v3): only write columns that actually exist on this table.
        // PRAGMA table_info is cheap and makes the insert schema-version
        // agnostic instead of crashing on "no such column".
        final cols = await txn.rawQuery('PRAGMA table_info(offline_events)');
        final existing = cols
            .map((r) => r['name'] as String?)
            .whereType<String>()
            .toSet();
        final filtered = <String, Object?>{};
        for (final entry in map.entries) {
          if (existing.contains(entry.key)) filtered[entry.key] = entry.value;
        }
        await txn.insert(
          'offline_events',
          filtered,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw AppException(
          message:
              'This attendance event is already queued '
              '(duplicate ${event.kind.name} for ${event.dayBucket}).',
          originalException: e,
        );
      }
      throw AppException(
        message: 'Failed to save offline event. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    } catch (e) {
      throw AppException(
        message: 'Failed to save offline event. ${friendlyErrorMessage(e)}',
        originalException: e is Exception ? e : null,
      );
    }
  }

  Future<OfflineEvent?> getById(String eventId) async {
    final rows = await _db.query(
      'offline_events',
      where: 'eventId = ?',
      whereArgs: [eventId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return OfflineEvent.fromMap(rows.first);
  }

  /// All rows of one owner, oldest event first. Never another owner's.
  Future<List<OfflineEvent>> listByOwner(String ownerUid) async {
    final rows = await _db.query(
      'offline_events',
      where: 'ownerUid = ?',
      whereArgs: [ownerUid],
      orderBy: 'deviceEventTimeMs ASC',
    );
    return rows.map(OfflineEvent.fromMap).toList();
  }

  /// Actionable rows for the future sync drain, oldest first.
  Future<List<OfflineEvent>> pendingForOwner(String ownerUid) async {
    final rows = await _db.query(
      'offline_events',
      where: 'ownerUid = ? AND status = ?',
      whereArgs: [ownerUid, OfflineEventStatus.pending.storageValue],
      orderBy: 'deviceEventTimeMs ASC',
    );
    return rows.map(OfflineEvent.fromMap).toList();
  }

  /// Needs-review rows of one owner, newest first (decided rows stay in
  /// this list: the verdict lives in its own column, the row keeps its
  /// evidence). Never uploaded by the sync engine — the admin review
  /// round publishes them separately through
  /// `attendance_review_requests`.
  Future<List<OfflineEvent>> reviewForOwner(String ownerUid) async {
    final rows = await _db.query(
      'offline_events',
      where: 'ownerUid = ? AND status = ?',
      whereArgs: [ownerUid, OfflineEventStatus.needsReview.storageValue],
      orderBy: 'deviceEventTimeMs DESC',
    );
    return rows.map(OfflineEvent.fromMap).toList();
  }

  /// `needs_review` rows never yet handed to the admin review queue and
  /// still undecided (oldest first: an admin should see them in the
  /// order the employee tried to work).
  Future<List<OfflineEvent>> reviewSubmissionsDue(String ownerUid) async {
    final rows = await _db.query(
      'offline_events',
      where: 'ownerUid = ? AND status = ? '
          'AND adminDecision IS NULL '
          'AND reviewRequestSubmittedAtMs IS NULL',
      whereArgs: [ownerUid, OfflineEventStatus.needsReview.storageValue],
      orderBy: 'deviceEventTimeMs ASC',
    );
    return rows.map(OfflineEvent.fromMap).toList();
  }

  /// Submitted `needs_review` rows still awaiting a verdict. These are
  /// the only rows a decision pull may query for.
  Future<List<OfflineEvent>> openReviewEvents(String ownerUid) async {
    final rows = await _db.query(
      'offline_events',
      where: 'ownerUid = ? AND status = ? '
          'AND adminDecision IS NULL '
          'AND reviewRequestSubmittedAtMs IS NOT NULL',
      whereArgs: [ownerUid, OfflineEventStatus.needsReview.storageValue],
      orderBy: 'deviceEventTimeMs ASC',
    );
    return rows.map(OfflineEvent.fromMap).toList();
  }

  /// Stamps a CONFIRMED server submission of this event's review
  /// request. Monotonic: an existing later stamp is never replaced and
  /// the stamp is never cleared (a submission is permanent for a given
  /// event id).
  Future<void> markReviewRequestSubmitted(
    String eventId, {
    required int submittedAtMs,
  }) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {'reviewRequestSubmittedAtMs': submittedAtMs},
        where: 'eventId = ? AND status = ? '
            'AND (reviewRequestSubmittedAtMs IS NULL '
            'OR reviewRequestSubmittedAtMs < ?)',
        whereArgs: [
          eventId,
          OfflineEventStatus.needsReview.storageValue,
          submittedAtMs,
        ],
      );
      if (updated == 0) {
        final rows = await txn.query(
          'offline_events',
          columns: ['eventId'],
          where: 'eventId = ?',
          whereArgs: [eventId],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw AppException(message: 'Offline event not found: $eventId');
        }
      }
    });
  }

  /// Applies a VERIFIED server verdict to a local row.
  ///
  /// Exactly-once by construction: the UPDATE only matches rows that are
  /// still `needs_review` AND undecided, so a replayed or out-of-order
  /// verdict is ignored instead of overwriting the first one. A verdict
  /// NEVER reverts a decision and NEVER changes `status` (a decided row
  /// stays `needs_review`: it was never server-confirmed attendance).
  ///
  /// [decision] is the caller's decoded verdict; pass
  /// [reviewRequestPending] instead when the server still has the row
  /// open, to make "no news" an explicit no-op rather than a default.
  Future<AdminDecisionApplyResult> applyAdminDecision(
    String eventId, {
    required OfflineAdminDecision decision,
    required String decidedBy,
    required int decidedAtMs,
  }) async {
    var result = AdminDecisionApplyResult.notFound;
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {
          'adminDecision': decision.storageValue,
          'adminDecidedBy': decidedBy,
          'adminDecidedAtMs': decidedAtMs,
        },
        where: 'eventId = ? AND status = ? AND adminDecision IS NULL',
        whereArgs: [
          eventId,
          OfflineEventStatus.needsReview.storageValue,
        ],
      );
      if (updated == 1) {
        result = AdminDecisionApplyResult.applied;
        return;
      }
      final rows = await txn.query(
        'offline_events',
        columns: ['eventId', 'adminDecision', 'status'],
        where: 'eventId = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      if (rows.isEmpty) {
        result = AdminDecisionApplyResult.notFound;
      } else if (rows.first['adminDecision'] != null) {
        result = AdminDecisionApplyResult.alreadyDecided;
      } else {
        result = AdminDecisionApplyResult.notEligible;
      }
    });
    return result;
  }

  /// Records a diagnostic error message without touching the attempt
  /// counter (the counter is burned exactly once per upload cycle by
  /// the caller). Used for transient outcomes that stay pending.
  Future<void> noteError(String eventId, String message) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {'lastError': message},
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (updated == 0) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
    });
  }

  /// Row counts per local status for one owner. Bounded by the table
  /// size and grouped in SQLite (one query, no row materialization).
  Future<Map<String, int>> countByStatus(String ownerUid) async {
    final rows = await _db.rawQuery(
      'SELECT status, COUNT(*) AS n FROM offline_events '
      'WHERE ownerUid = ? GROUP BY status',
      [ownerUid],
    );
    final counts = <String, int>{};
    for (final row in rows) {
      counts[row['status'] as String] = (row['n'] as num).toInt();
    }
    return counts;
  }

  Future<void> setUploading(String eventId) async {
    await _transition(eventId, OfflineEventStatus.uploading);
  }

  /// Returns an `uploading` row to `pending` without touching the
  /// attempt counter (transient failure path; the counter was already
  /// burned once for the cycle by the caller).
  Future<void> requeue(String eventId) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'offline_events',
        columns: ['status'],
        where: 'eventId = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
      if ((rows.first['status'] as String?) ==
          OfflineEventStatus.uploading.storageValue) {
        await txn.update(
          'offline_events',
          {'status': OfflineEventStatus.pending.storageValue},
          where: 'eventId = ?',
          whereArgs: [eventId],
        );
      }
    });
  }

  /// Records server acceptance. Callable ONLY with a real server
  /// receipt time obtained after actual confirmation (never on insert).
  Future<void> markSynced(String eventId, {required int syncedAtMs}) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {'status': OfflineEventStatus.synced.storageValue, 'syncedAtMs': syncedAtMs},
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (updated == 0) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
    });
  }

  Future<void> markNeedsReview(String eventId, {required String reason}) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {
          'status': OfflineEventStatus.needsReview.storageValue,
          'reviewReason': reason,
        },
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (updated == 0) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
    });
  }

  /// Explicit discard (user-confirmed or admin-directed in a later
  /// phase). Discarded rows stop blocking new attempts for the same
  /// owner/day/kind via the partial unique index.
  Future<void> markDiscarded(String eventId, {String? reason}) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {
          'status': OfflineEventStatus.discarded.storageValue,
          'reviewReason': reason,
        },
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (updated == 0) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
    });
  }

  Future<void> recordAttempt(String eventId, {String? lastError}) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'offline_events',
        columns: ['attempts'],
        where: 'eventId = ?',
        whereArgs: [eventId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
      final attempts = ((rows.first['attempts'] as num?) ?? 0).toInt() + 1;
      await txn.update(
        'offline_events',
        {'attempts': attempts, 'lastError': lastError},
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
    });
  }

  Future<void> _transition(String eventId, OfflineEventStatus status) async {
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'offline_events',
        {'status': status.storageValue},
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (updated == 0) {
        throw AppException(message: 'Offline event not found: $eventId');
      }
    });
  }
}

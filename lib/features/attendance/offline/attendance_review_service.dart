import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:equatable/equatable.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:attendance/features/attendance/offline/attendance_sync_suppression.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_review_store.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_photo_gateway.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:sqflite/sqflite.dart';

/// One round trip between this device's `needs_review` rows and the
/// server's `attendance_review_requests` collection.
///
/// Two directions, both best-effort per event:
/// 1. PUSH — publish every undecided, unsubmitted `needs_review` row so
///    an admin can finally see it. Submission is create-only and keyed
///    by the immutable event id, so repeating this loop is free.
/// 2. PULL — read back verdicts for rows already submitted and persist
///    them locally, exactly once, one-way.
///
/// What this service never does:
/// - It never writes `attendance/`: a verdict records the admin's
///   decision, it does not retro-fit server records.
/// - It never marks anything `synced` and never reverts a verdict.
/// - It never deletes a local row, and never touches another owner's.
class AttendanceReviewService {
  AttendanceReviewService({
    Future<Database> Function()? openDatabase,
    AttendanceReviewStore? store,
    Future<String?> Function({
      required String ownerUid,
      required OfflineEvent event,
    })?
    uploadPhoto,
    int Function()? clockMs,
  }) : openDatabase = openDatabase ?? OfflineDatabase.open,
       _injectedStore = store,
       _uploadPhoto = uploadPhoto ?? _defaultUploadPhoto,
       _clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// The Firestore-backed store, resolved on FIRST USE, never in the
  /// constructor.
  ///
  /// `FirebaseFirestore.instance` throws `[core/no-app]` when no default
  /// Firebase app exists. AttendanceCubit builds this service in its own
  /// constructor, so resolving eagerly would make every cubit
  /// construction (and ~50 unit/widget tests that run without Firebase)
  /// fail before a single line of review logic executed. Deferring the
  /// lookup keeps construction side-effect free; the real access happens
  /// inside `syncFor`, which is already wrapped by the cubit's
  /// fail-quiet `_syncAdminReviewRound`.
  final AttendanceReviewStore? _injectedStore;
  AttendanceReviewStore? _resolvedStore;

  /// Lazily-created default store; tests inject their own through the
  /// constructor and never touch this getter.
  AttendanceReviewStore get store =>
      _injectedStore ??
      (_resolvedStore ??= AttendanceReviewStore(FirebaseFirestore.instance));

  /// Same connection-open/close discipline as OfflineCaptureService: a
  /// fresh lease per round, closed in `finally`, so this class never
  /// holds a database connection across app lifetimes.
  final Future<Database> Function() openDatabase;

  final Future<String?> Function({
    required String ownerUid,
    required OfflineEvent event,
  })
  _uploadPhoto;

  final int Function() _clockMs;

  /// Same storage object the sync engine writes, so re-uploading the
  /// evidence for a review is idempotent (identical bytes, same URL) and
  /// cannot accumulate duplicates.
  static Future<String?> _defaultUploadPhoto({
    required String ownerUid,
    required OfflineEvent event,
  }) async {
    final photoRef = event.photoLocalPath;
    if (photoRef == null) return null;
    // Shared gateway (bytes on Web, file beside the DB on native):
    // upload never touches dart:io file APIs, so the review push works
    // in the browser exactly as on devices.
    final bytes = await OfflinePhotoStore().read(photoRef);
    final ref = FirebaseStorage.instance.ref(
      companyStoragePath(
        event.companyId ?? CompanyScope.requireId,
        'attendance/$ownerUid/offline/${event.eventId}.jpg',
      ),
    );
    await ref.putData(bytes);
    return ref.getDownloadURL();
  }

  /// Runs one push + pull round for [ownerUid].
  ///
  /// Never throws: this is invoked from the existing sync flow, and a
  /// missing rules deployment, a dead network, or one malformed row must
  /// not turn "Sync" into an error the employee cannot act on. Failures
  /// are reported per event in the result instead.
  Future<AttendanceReviewSyncResult> syncFor({required String ownerUid}) async {
    // Export-test kill switch (see attendance_sync_suppression.dart):
    // never publish this device's needs_review rows in the flag build.
    // The queue keeps every row and its needs_review status untouched.
    if (attendanceSyncSuppressedForExportTest) {
      logSuppressedAttendanceSync('AttendanceReviewService.syncFor');
      return const AttendanceReviewSyncResult(
        submitted: 0,
        alreadySubmitted: 0,
        decided: 0,
        failures: [],
      );
    }
    var submitted = 0;
    var alreadySubmitted = 0;
    var decided = 0;
    final failures = <ReviewOperationFailure>[];

    Database db;
    try {
      db = await openDatabase();
    } catch (e) {
      return AttendanceReviewSyncResult(
        submitted: 0,
        alreadySubmitted: 0,
        decided: 0,
        failures: [
          ReviewOperationFailure(
            eventId: '-',
            message: 'Local database unavailable: $e',
          ),
        ],
      );
    }

    try {
      final queue = OfflineQueue(db);

      // ---- PUSH -----------------------------------------------------
      final due = await queue.reviewSubmissionsDue(ownerUid);
      for (final event in due) {
        try {
          if (event.ownerUid != ownerUid) {
            // Defence in depth: the query is owner-scoped, but a row that
            // somehow belongs to someone else is never published.
            throw StateError('Row belongs to another owner');
          }
          String? photoUrl;
          if (event.photoLocalPath != null) {
            try {
              photoUrl = await _uploadPhoto(ownerUid: ownerUid, event: event);
            } catch (_) {
              // A missing photo never blocks review: it is supplementary
              // evidence, not the reason the event needs a decision.
              photoUrl = null;
            }
          }
          final request = AttendanceReviewRequest.fromEvent(
            event,
            photoUrl: photoUrl,
          );
          final outcome = await store.submit(
            request,
            companyId: event.companyId,
          );
          if (outcome == ReviewSubmitOutcome.submitted ||
              outcome == ReviewSubmitOutcome.alreadySubmitted) {
            // Both outcomes mean the document exists with this event's id;
            // stamp it so the next round skips the row.
            await queue.markReviewRequestSubmitted(
              event.eventId,
              submittedAtMs: _clockMs(),
            );
          }
          if (outcome == ReviewSubmitOutcome.submitted) {
            submitted++;
          } else {
            alreadySubmitted++;
          }
        } catch (e) {
          failures.add(
            ReviewOperationFailure(eventId: event.eventId, message: '$e'),
          );
        }
      }

      // ---- PULL -----------------------------------------------------
      final open = await queue.openReviewEvents(ownerUid);
      if (open.isNotEmpty) {
        final batch = await store.fetchDecisions(
          open.map((event) => event.eventId).toList(),
        );
        failures.addAll(batch.failures);
        final byId = {for (final event in open) event.eventId: event};
        for (final decision in batch.decisions.values) {
          final event = byId[decision.eventId];
          if (event == null) continue;
          if (event.ownerUid != ownerUid) continue;
          try {
            final localDecision = decision.status.toLocalDecision;
            if (localDecision == null) continue;
            final applied = await queue.applyAdminDecision(
              decision.eventId,
              decision: localDecision,
              decidedBy: decision.decidedByName.isEmpty
                  ? decision.decidedBy
                  : decision.decidedByName,
              decidedAtMs:
                  (decision.decidedAt ?? DateTime.now()).millisecondsSinceEpoch,
            );
            if (applied == AdminDecisionApplyResult.applied) decided++;
          } catch (e) {
            failures.add(
              ReviewOperationFailure(eventId: decision.eventId, message: '$e'),
            );
          }
        }
      }
    } catch (e) {
      failures.add(ReviewOperationFailure(eventId: '-', message: '$e'));
    } finally {
      try {
        await db.close();
      } catch (_) {
        // Closing a shared lease must never mask the round's outcome.
      }
    }

    return AttendanceReviewSyncResult(
      submitted: submitted,
      alreadySubmitted: alreadySubmitted,
      decided: decided,
      failures: failures,
    );
  }
}

/// Outcome of one [AttendanceReviewService.syncFor] round.
class AttendanceReviewSyncResult extends Equatable {
  final int submitted;
  final int alreadySubmitted;
  final int decided;
  final List<ReviewOperationFailure> failures;

  const AttendanceReviewSyncResult({
    required this.submitted,
    required this.alreadySubmitted,
    required this.decided,
    required this.failures,
  });

  bool get ok => failures.isEmpty;

  @override
  List<Object?> get props => [submitted, alreadySubmitted, decided, failures];
}

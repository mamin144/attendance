import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/offline/attendance_review_apply.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';

/// Result of publishing one review request.
enum ReviewSubmitOutcome {
  /// The document was created on the server.
  submitted,

  /// The document already existed. Because the document id IS the
  /// immutable event id, an existing document is this same event's
  /// submission — so this is a success, not an error, and nothing was
  /// written.
  alreadySubmitted,
}

/// Result of one admin decision transaction.
enum ReviewDecisionOutcome {
  /// The verdict was recorded. For an approval the official attendance
  /// write committed in the SAME transaction; for a rejection only the
  /// decision fields changed.
  decided,

  /// Someone already decided; nothing was written.
  alreadyDecided,

  /// No such request on the server.
  missing,

  /// Approval blocked: the official record already holds attendance that
  /// must never be overwritten or created beside (e.g. an accepted
  /// check-in for a check-in approval, or an accepted checkout for a
  /// checkout approval). NOTHING was written — the request stays
  /// pending so the admin can decide what to do (typically reject with
  /// an explicit note).
  conflictExistingRecord,

  /// Approval blocked: a checkout can only be applied onto a record
  /// with an accepted prior check-in. NOTHING was written; the request
  /// stays pending.
  conflictNoCheckIn,
}

/// Result object that also carries the exception of a failed operation,
/// so a caller can decide whether a single event's failure should abort
/// the batch (it must not).
class ReviewOperationFailure extends Equatable {
  final String eventId;
  final String message;

  const ReviewOperationFailure({required this.eventId, required this.message});

  @override
  List<Object?> get props => [eventId, message];
}

/// Firestore-side client for the review workflow (P7-Review + .1).
///
/// Submission is create-only over `attendance_review_requests` and the
/// decision is a read-then-write transaction that only fires from
/// `pending`. An APPROVAL additionally applies the request's frozen
/// evidence to the official daily record in the SAME transaction
/// ([ReviewApplyPlanner]): the Rules accept neither write without the
/// other (both sides use `getAfter()` of the paired write), so the
/// verdict and the official record can never survive one without the
/// other. A rejection writes decision fields only. The class never
/// deletes, and never issues a blind `set(merge: true)`.
///
/// All outcome enums and the pure planner are decidable without
/// Firestore, so permission failures surface HERE as outcomes, not as
/// thrown surprises through UI layers.
class AttendanceReviewStore {
  /// [firestore] is optional on purpose, mirroring `AttendanceService`'s
  /// lazy defaults: when omitted, the real instance is resolved on FIRST
  /// USE, never in the constructor.
  ///
  /// `FirebaseFirestore.instance` throws `[core/no-app]` when no default
  /// Firebase app exists, so resolving eagerly would make it impossible
  /// to construct a test double that overrides every network method —
  /// the exact seam `FakeAttendanceService` relies on. Subclasses that
  /// override all five I/O methods never touch the getter.
  AttendanceReviewStore([FirebaseFirestore? firestore])
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;
  FirebaseFirestore? _resolvedFirestore;

  /// Lazily-created default Firestore handle (production only).
  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? (_resolvedFirestore ??= FirebaseFirestore.instance);

  static String collectionPath = AttendanceReviewCollection.name;

  /// [companyId] pins the company an event was recorded in; null means
  /// the active company (admin-side reads and decisions).
  DocumentReference<Map<String, Object?>> _ref(
    String eventId, {
    String? companyId,
  }) {
    final col = companyId == null
        ? _firestore.companyCollection(collectionPath)
        : _firestore.companyCollectionFor(companyId, collectionPath);
    return col.doc(eventId);
  }

  /// Publishes [request] as a NEW document whose id is the immutable
  /// event id.
  ///
  /// Idempotent: a document that already exists is reported as
  /// [ReviewSubmitOutcome.alreadySubmitted] and is never overwritten —
  /// the stored evidence can never be rewritten by a retry, and an
  /// admin's decision can never be clobbered by a later submission.
  Future<ReviewSubmitOutcome> submit(
    AttendanceReviewRequest request, {
    String? companyId,
  }) async {
    final ref = _ref(request.eventId, companyId: companyId);
    final existing = await ref.get();
    if (existing.exists) {
      return ReviewSubmitOutcome.alreadySubmitted;
    }
    try {
      // The evidence itself is `toCreateMap()` (16 frozen keys). The
      // Rules pin the status to 'pending' and require the receipt to be
      // stamped by the server clock: the client may claim neither.
      await ref.set({
        ...request.toCreateMap(),
        AttendanceReviewCollection.fStatus:
            AttendanceReviewStatus.pending.storageValue,
        AttendanceReviewCollection.fRequestedAt: FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      // A racing retry may have created the document between the read
      // and this write. The document id is the event id, so an existing
      // document is still THIS event's submission: report success
      // instead of failing the caller into a pointless retry loop.
      final after = await ref.get();
      if (after.exists) return ReviewSubmitOutcome.alreadySubmitted;
      rethrow;
    }
    return ReviewSubmitOutcome.submitted;
  }

  /// Reads the admin verdict for one event, or null when the request is
  /// missing or still pending.
  Future<AttendanceReviewDecision?> fetchDecision(String eventId) async {
    final snap = await _ref(eventId).get();
    if (!snap.exists) return null;
    final data = snap.data()!;
    _assertMatches(snap.id, data);
    return AttendanceReviewDecision.fromServerDoc(data, id: snap.id);
  }

  /// Reads verdicts for many events, tolerating per-event failures.
  ///
  /// A failing event is returned in [failures] and the rest still
  /// resolve: one unreadable document must never stall the whole queue.
  Future<ReviewDecisionBatch> fetchDecisions(List<String> eventIds) async {
    final decisions = <String, AttendanceReviewDecision>{};
    final failures = <ReviewOperationFailure>[];
    for (final eventId in eventIds) {
      try {
        final decision = await fetchDecision(eventId);
        if (decision != null) decisions[eventId] = decision;
      } on FirebaseException catch (e) {
        failures.add(
          ReviewOperationFailure(
            eventId: eventId,
            message: e.message ?? e.code,
          ),
        );
      } catch (e) {
        failures.add(ReviewOperationFailure(eventId: eventId, message: '$e'));
      }
    }
    return ReviewDecisionBatch(decisions: decisions, failures: failures);
  }

  /// Pending review requests, newest event first.
  ///
  /// Equality-only query (no composite index needed); ordering is done
  /// client-side over the returned page. Requires admin Rules: an
  /// employee cannot list anyone's requests, only `get` their own by a
  /// known event id.
  Future<List<AttendanceReviewRequest>> listPending({int limit = 100}) async {
    final snap = await _firestore
        .companyCollection(collectionPath)
        .where(
          AttendanceReviewCollection.fStatus,
          isEqualTo: AttendanceReviewStatus.pending.storageValue,
        )
        .limit(limit)
        .get();
    final requests = snap.docs.map((doc) {
      _assertMatches(doc.id, doc.data());
      return AttendanceReviewRequest.fromServerDoc(doc.data(), id: doc.id);
    }).toList()..sort((a, b) => b.deviceEventTime.compareTo(a.deviceEventTime));
    return requests;
  }

  /// Records one admin verdict, and — for an approval — applies the
  /// approved evidence to the official daily record in the SAME
  /// transaction.
  ///
  /// Transaction shape (never a blind `set(merge)`):
  /// 1. Read the request. Bail out unless it is still `pending` — a
  ///    decision is made once. Nothing about attendance is touched in
  ///    either bail-out case.
  /// 2. REJECTION: write ONLY the decision fields (5 keys). The official
  ///    record is preserved untouched; the evidence stays on the request
  ///    for audit.
  /// 3. APPROVAL: read `attendance/{serverDocId}` (the request's own
  ///    frozen target), plan the one allowed mutation with [ReviewApplyPlanner],
  ///    write it, and write the decision — atomically. Conflicts and
  ///    missing check-ins return outcome-style answers with NO writes:
  ///    an approval can never overwrite accepted attendance.
  ///
  /// Atomicity lives in the Rules, not in this code: the attendance
  /// branch requires the decision to exist under `getAfter()` of the
  /// same transaction (`decidedAt == request.time`), and the decision
  /// branch requires the applied event under `getAfter()` of the daily
  /// record. Transaction retries converge because both sides re-read.
  ///
  /// [status] must be terminal; [note] is bounded by
  /// [AttendanceReviewCollection.maxDecisionNoteLength].
  Future<ReviewDecisionOutcome> decide({
    required String eventId,
    required AttendanceReviewStatus status,
    required String adminUid,
    required String adminName,
    String note = '',
  }) async {
    if (!status.isTerminal) {
      throw ArgumentError('A decision must be terminal, got ${status.name}');
    }
    if (adminUid.trim().isEmpty) {
      throw ArgumentError('adminUid must not be empty');
    }
    final trimmed = note.trim();
    if (trimmed.length > AttendanceReviewCollection.maxDecisionNoteLength) {
      throw ArgumentError(
        'Decision note must be at most '
        '${AttendanceReviewCollection.maxDecisionNoteLength} characters',
      );
    }
    final ref = _ref(eventId);
    return _firestore.runTransaction<ReviewDecisionOutcome>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return ReviewDecisionOutcome.missing;
      final data = snap.data()!;
      final current =
          (data[AttendanceReviewCollection.fStatus] as String?) ??
          AttendanceReviewStatus.pending.storageValue;
      if (current != AttendanceReviewStatus.pending.storageValue) {
        return ReviewDecisionOutcome.alreadyDecided;
      }

      // Rejection: verdict only; `attendance/` is never touched.
      if (status == AttendanceReviewStatus.rejected) {
        tx.update(ref, _decisionMap(status, adminUid, adminName, trimmed));
        return ReviewDecisionOutcome.decided;
      }

      // Approval: the official write and the decision in one txn.
      final request = AttendanceReviewRequest.fromServerDoc(data, id: snap.id);
      final attendanceRef = _firestore
          .companyCollection(AppConstants.attendanceCollection)
          .doc(request.serverDocId);
      final plan = ReviewApplyPlanner.plan(
        kind: request.kind,
        request: request,
        adminUid: adminUid,
        existing: FirestoreAttendanceTxStore.readDoc(
          await tx.get(attendanceRef),
        ),
      );
      switch (plan.action) {
        case ReviewApplyAction.createOfficialRecord:
          tx.set(attendanceRef, plan.attendanceFields!);
        case ReviewApplyAction.updateOfficialCheckout:
          tx.update(attendanceRef, plan.attendanceFields!);
        case ReviewApplyAction.conflictExisting:
          // Nothing has been written: the request stays pending.
          return ReviewDecisionOutcome.conflictExistingRecord;
        case ReviewApplyAction.conflictNoCheckIn:
          // Nothing has been written: the request stays pending.
          return ReviewDecisionOutcome.conflictNoCheckIn;
      }
      tx.update(ref, _decisionMap(status, adminUid, adminName, trimmed));
      return ReviewDecisionOutcome.decided;
    });
  }

  static Map<String, Object?> _decisionMap(
    AttendanceReviewStatus status,
    String adminUid,
    String adminName,
    String trimmed,
  ) {
    return {
      AttendanceReviewCollection.fStatus: status.storageValue,
      AttendanceReviewCollection.fDecidedBy: adminUid,
      AttendanceReviewCollection.fDecidedByName: adminName,
      // Server-stamped: the Rules require decidedAt == request.time, so
      // a client can never back-date a decision.
      AttendanceReviewCollection.fDecidedAt: FieldValue.serverTimestamp(),
      AttendanceReviewCollection.fDecisionNote: trimmed,
    };
  }

  static void _assertMatches(String docId, Map<String, Object?> data) {
    final stored = data[AttendanceReviewCollection.fEventId];
    if (stored is String && stored != docId) {
      throw AppException(
        message:
            'Review document "$docId" carries a mismatched eventId "$stored"',
      );
    }
  }
}

/// Verdicts plus per-event failures from one [fetchDecisions] batch.
class ReviewDecisionBatch extends Equatable {
  final Map<String, AttendanceReviewDecision> decisions;
  final List<ReviewOperationFailure> failures;

  const ReviewDecisionBatch({required this.decisions, required this.failures});

  @override
  List<Object?> get props => [decisions, failures];
}

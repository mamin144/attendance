/// Pure planning and field maps for apply-on-approval (P7-Review.1).
///
/// [ReviewApplyPlanner] is deliberately Firestore-free: given a pending
/// review request and a millisecond-normalized snapshot of the official
/// daily record, it decides what the approval transaction must do —
/// mirroring [OfflineTxDecider] so every conflict case stays
/// deterministically unit-testable. The store runs this plan inside the
/// transaction callback (no side effects there) and reuses the exact
/// offline field maps, so an applied record is indistinguishable in shape
/// from one an employee would have synced (plus two audit keys that
/// attribute it to the deciding admin).
///
/// The rules in `firestore.rules` mirror this contract: the audit keys
/// are accepted only on the approval branches, and every written value
/// must equal the request's frozen evidence. Never change one side alone.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';

/// What one approval transaction must do to the official record.
enum ReviewApplyAction {
  /// Check-in approval: the daily document is absent — create it with the
  /// request's frozen evidence.
  createOfficialRecord,

  /// Checkout approval: the daily document holds an accepted check-in and
  /// no checkout — fill the missing checkout fields only.
  updateOfficialCheckout,

  /// Approval blocked: the official record already holds attendance that
  /// must never be overwritten or created beside. NOTHING is written;
  /// the request stays pending so the admin can explicitly reject it.
  conflictExisting,

  /// Checkout approval blocked: no accepted prior check-in exists.
  /// NOTHING is written; the request stays pending.
  conflictNoCheckIn,
}

/// One planned transaction step. [attendanceFields] is the payload for
/// the official write (null only for conflict outcomes).
class ReviewApplyPlan {
  final ReviewApplyAction action;

  /// Exact intended payload for `attendance/{serverDocId}` when
  /// [action] applies the event.
  final Map<String, Object?>? attendanceFields;

  const ReviewApplyPlan({required this.action, this.attendanceFields});

  bool get applies =>
      action == ReviewApplyAction.createOfficialRecord ||
      action == ReviewApplyAction.updateOfficialCheckout;
}

/// Shared audit key names, mirrored by the rules; changing a name here
/// is a rules change too.
abstract class ReviewApplyAuditFields {
  static const String fCheckInApprovedBy = 'checkInApprovedBy';
  static const String fCheckInApprovedAt = 'checkInApprovedAt';
  static const String fCheckOutApprovedBy = 'checkOutApprovedBy';
  static const String fCheckOutApprovedAt = 'checkOutApprovedAt';
}

abstract class ReviewApplyPlanner {
  /// Decides the transaction step over the official record snapshot.
  ///
  /// The plan is a pure function of (request, existing document): retries
  /// converge because the decision never depends on clocks or randomness.
  /// The event id, owner, day bucket, times, coordinates, site and photo
  /// come only from the request (frozen at submission), never from the
  /// admin's form — capture semantics, not edit semantics.
  static ReviewApplyPlan plan({
    required String kind,
    required AttendanceReviewRequest request,
    required String adminUid,
    required ServerDayDoc? existing,
  }) {
    final docId = request.serverDocId;
    switch (kind) {
      case 'in':
        return _planCheckIn(request, docId, adminUid, existing);
      case 'out':
        return _planCheckOut(request, docId, adminUid, existing);
      default:
        throw ArgumentError('kind must be "in" or "out", got "$kind"');
    }
  }

  static ReviewApplyPlan _planCheckIn(
    AttendanceReviewRequest request,
    String docId,
    String adminUid,
    ServerDayDoc? existing,
  ) {
    switch (OfflineTxDecider.decideCheckIn(
      event: toPendingCheckIn(request),
      existing: existing,
    )) {
      case OfflineTxAction.create:
        // The official record is absent: create it once. A prior
        // application without a decision cannot exist through these
        // rules, so any existing document is treated as a conflict.
        return ReviewApplyPlan(
          action: ReviewApplyAction.createOfficialRecord,
          attendanceFields: officialCheckInFields(request, adminUid),
        );
      case OfflineTxAction.alreadyAccepted:
      case OfflineTxAction.conflict:
      case OfflineTxAction.checkout:
      case OfflineTxAction.checkoutAlreadyAccepted:
      case OfflineTxAction.noCheckIn:
        return const ReviewApplyPlan(action: ReviewApplyAction.conflictExisting);
    }
  }

  static ReviewApplyPlan _planCheckOut(
    AttendanceReviewRequest request,
    String docId,
    String adminUid,
    ServerDayDoc? existing,
  ) {
    switch (OfflineTxDecider.decideCheckOut(
      event: toPendingCheckOut(request),
      existing: existing,
    )) {
      case OfflineTxAction.checkout:
        // Genuine first checkout onto an accepted check-in: fill ONLY the
        // checkout fields, preserving every accepted value (including
        // checkInTime, date, createdAt and existing markers).
        return ReviewApplyPlan(
          action: ReviewApplyAction.updateOfficialCheckout,
          attendanceFields: officialCheckOutFields(request, adminUid),
        );
      case OfflineTxAction.noCheckIn:
        return const ReviewApplyPlan(
          action: ReviewApplyAction.conflictNoCheckIn,
        );
      case OfflineTxAction.checkoutAlreadyAccepted:
      case OfflineTxAction.create:
      case OfflineTxAction.alreadyAccepted:
      case OfflineTxAction.conflict:
        return const ReviewApplyPlan(action: ReviewApplyAction.conflictExisting);
    }
  }

  /// Normalizes a request into the check-in form the offline decider and
  /// field maps consume. The values are copied 1:1 from the frozen
  /// evidence — approval must never edit history.
  static PendingCheckIn toPendingCheckIn(AttendanceReviewRequest request) {
    return PendingCheckIn(
      eventId: request.eventId,
      ownerUid: request.ownerUid,
      userName: request.ownerName,
      department: request.department,
      dayBucketMs: request.dayBucket.millisecondsSinceEpoch,
      eventTimeMs: request.deviceEventTime.millisecondsSinceEpoch,
      latitude: request.latitude,
      longitude: request.longitude,
      photoUrl: request.photoUrl,
      siteId: request.siteId,
      siteName: request.siteName,
    );
  }

  /// Same for a checkout request.
  static PendingCheckOut toPendingCheckOut(AttendanceReviewRequest request) {
    return PendingCheckOut(
      eventId: request.eventId,
      ownerUid: request.ownerUid,
      eventTimeMs: request.deviceEventTime.millisecondsSinceEpoch,
      latitude: request.latitude,
      longitude: request.longitude,
      photoUrl: request.photoUrl,
      siteId: request.siteId,
      siteName: request.siteName,
    );
  }

  /// Official create payload for a check-in approval: the identical
  /// offline shape plus the two approved audit keys. Only `createdAt`
  /// and `checkInApprovedAt` are server-stamped; every historical value
  /// (event time, day bucket, coordinates, site, photo) is the device
  /// claim the admin endorsed. [adminUid] must be the uid that will be
  /// recorded as `decidedBy` in the paired decision write — the rules
  /// require both to be equal.
  static Map<String, Object?> officialCheckInFields(
    AttendanceReviewRequest request,
    String adminUid,
  ) {
    return {
      ...FirestoreAttendanceTxStore.checkInFields(toPendingCheckIn(request)),
      ReviewApplyAuditFields.fCheckInApprovedBy: adminUid,
      ReviewApplyAuditFields.fCheckInApprovedAt:
          FieldValue.serverTimestamp(),
    };
  }

  /// Official checkout payload for a checkout approval: the identical
  /// offline checkout shape plus the two approved audit keys.
  /// [adminUid] must be the uid that will be recorded as `decidedBy`.
  static Map<String, Object?> officialCheckOutFields(
    AttendanceReviewRequest request,
    String adminUid,
  ) {
    return {
      ...FirestoreAttendanceTxStore.checkOutFields(toPendingCheckOut(request)),
      ReviewApplyAuditFields.fCheckOutApprovedBy: adminUid,
      ReviewApplyAuditFields.fCheckOutApprovedAt:
          FieldValue.serverTimestamp(),
    };
  }
}

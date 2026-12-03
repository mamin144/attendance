/// Pure server-side idempotency decisions for offline sync (P3).
///
/// [OfflineTxDecider] is deliberately Firestore-free: it decides over
/// millisecond-normalized snapshots, so every conflict/replay case is
/// deterministically unit-testable. The Firestore implementation
/// converts snapshots to this form, runs the decider inside the
/// transaction callback (no side effects there), and writes only when
/// the decision says so. Retries converge because the decision is a
/// pure function of (existing document, queued event).
library;

import 'package:attendance/features/face/core/face_check_result.dart';

/// Offline time policy (approved P3 defaults, mirrored by the rules):
/// events older than 7 days are permanently invalid; up to +2 minutes
/// of future clock is tolerated (matches the online +2 minute bound).
abstract class OfflineTimePolicy {
  static const int maxAgeMs = 7 * 24 * 3600 * 1000;
  static const int futureToleranceMs = 2 * 60 * 1000;
  static const int maxAttemptsPerEvent = 10;
  static const int maxBatchEvents = 20;

  /// Device/server clock agreement bound (parity with the online
  /// `maxClockSkew` guard): a fresher NTP offset within this bound
  /// lets a rules denial be classified as a confirmed authorization
  /// failure rather than suspected clock skew.
  static const int clockSkewToleranceMs = 10 * 60 * 1000;
}

/// Millisecond-normalized view of the authoritative daily document.
/// Null means the document is absent.
class ServerDayDoc {
  final String userId;
  final int dateMs;
  final int? checkInTimeMs;
  final int? checkOutTimeMs;
  final String? deviceCheckInEventId;
  final String? deviceCheckOutEventId;
  final int? deviceEventTimeMs;
  final int? deviceCheckOutTimeMs;
  final double? checkInLat;
  final double? checkInLng;
  final String? checkInSiteId;
  final String? checkInSiteName;
  final double? checkOutLat;
  final double? checkOutLng;
  final String? checkOutSiteId;
  final String? checkOutSiteName;

  const ServerDayDoc({
    required this.userId,
    required this.dateMs,
    this.checkInTimeMs,
    this.checkOutTimeMs,
    this.deviceCheckInEventId,
    this.deviceCheckOutEventId,
    this.deviceEventTimeMs,
    this.deviceCheckOutTimeMs,
    this.checkInLat,
    this.checkInLng,
    this.checkInSiteId,
    this.checkInSiteName,
    this.checkOutLat,
    this.checkOutLng,
    this.checkOutSiteId,
    this.checkOutSiteName,
  });
}

/// Millisecond-normalized view of one queued offline event (check-in).
class PendingCheckIn {
  final String eventId;
  final String ownerUid;
  final String userName;
  final String department;
  final int dayBucketMs;
  final int eventTimeMs;
  final double latitude;
  final double longitude;
  final String? photoUrl;
  final String siteId;
  final String siteName;

  const PendingCheckIn({
    required this.eventId,
    required this.ownerUid,
    required this.userName,
    required this.department,
    required this.dayBucketMs,
    required this.eventTimeMs,
    required this.latitude,
    required this.longitude,
    this.photoUrl,
    required this.siteId,
    required this.siteName,
    this.face = FaceCheckResult.none,
  });

  /// On-device face result captured with the punch.
  final FaceCheckResult face;
}

/// Millisecond-normalized view of one queued offline event (check-out).
class PendingCheckOut {
  final String eventId;
  final String ownerUid;
  final int eventTimeMs;
  final double latitude;
  final double longitude;
  final String? photoUrl;
  final String siteId;
  final String siteName;

  const PendingCheckOut({
    required this.eventId,
    required this.ownerUid,
    required this.eventTimeMs,
    required this.latitude,
    required this.longitude,
    this.photoUrl,
    required this.siteId,
    required this.siteName,
    this.face = FaceCheckResult.none,
  });

  /// On-device face result captured with the punch.
  final FaceCheckResult face;
}

/// Transaction decision for one event. `write` is true only for genuine
/// first-time transitions; every other accepted outcome performs NO
/// write (the previously accepted result is returned as-is, receipt
/// timestamps untouched).
enum OfflineTxAction {
  /// Document absent: create it with the event payload.
  create,

  /// Same event id + identical immutable payload already accepted:
  /// complete without writing.
  alreadyAccepted,

  /// Genuine first checkout onto a checked-in record: update checkout
  /// fields only.
  checkout,

  /// Same checkout event already accepted: complete without writing.
  checkoutAlreadyAccepted,

  /// A different (or mismatched) accepted record exists: never
  /// overwrite; the caller marks needs_review.
  conflict,

  /// No accepted prior check-in exists for this checkout.
  noCheckIn,
}

abstract class OfflineTxDecider {
  /// Check-in decision over the authoritative document snapshot.
  static OfflineTxAction decideCheckIn({
    required PendingCheckIn event,
    required ServerDayDoc? existing,
  }) {
    if (existing == null) return OfflineTxAction.create;
    if (existing.deviceCheckInEventId == event.eventId &&
        existing.checkInTimeMs == event.eventTimeMs &&
        existing.deviceEventTimeMs == event.eventTimeMs &&
        existing.userId == event.ownerUid &&
        existing.dateMs == event.dayBucketMs &&
        existing.checkInLat == event.latitude &&
        existing.checkInLng == event.longitude &&
        existing.checkInSiteId == event.siteId &&
        existing.checkInSiteName == event.siteName) {
      return OfflineTxAction.alreadyAccepted;
    }
    return OfflineTxAction.conflict;
  }

  /// Check-out decision over the authoritative document snapshot.
  static OfflineTxAction decideCheckOut({
    required PendingCheckOut event,
    required ServerDayDoc? existing,
  }) {
    if (existing == null) return OfflineTxAction.noCheckIn;
    if (existing.checkInTimeMs == null) {
      return OfflineTxAction.noCheckIn;
    }
    if (existing.checkOutTimeMs != null) {
      if (existing.deviceCheckOutEventId == event.eventId &&
          existing.checkOutTimeMs == event.eventTimeMs &&
          existing.deviceCheckOutTimeMs == event.eventTimeMs &&
          existing.checkOutLat == event.latitude &&
          existing.checkOutLng == event.longitude &&
          existing.checkOutSiteId == event.siteId &&
          existing.checkOutSiteName == event.siteName) {
        return OfflineTxAction.checkoutAlreadyAccepted;
      }
      return OfflineTxAction.conflict;
    }
    if (event.eventTimeMs < existing.checkInTimeMs!) {
      return OfflineTxAction.conflict;
    }
    return OfflineTxAction.checkout;
  }
}

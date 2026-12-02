import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';

/// Collection holding admin-reviewable snapshots of offline
/// `needs_review` events (P7-review).
///
/// WHY this exists: a `needs_review` event lives ONLY in the employee's
/// local SQLite, so no admin can see it. Submitting one here publishes a
/// frozen copy of the evidence so an admin can inspect it and record a
/// verdict.
///
/// Document identity (hard rule): the document id is the LOCAL event id,
/// generated once when the event was created and reused for every
/// submission retry. The id is never derived from time, name, or attempt
/// count, so a retry can never create a second document, and two
/// different events can never collide.
///
/// What this collection deliberately does NOT do:
/// - It never deletes, and it is never re-created once decided.
/// - A decision is never a verdict alone: an APPROVAL travels together
///   with the official attendance write in ONE atomic client
///   transaction (P7-Review.1) — the Rules accept the attendance write
///   only while the very same transaction records this decision, and
///   accept the decision only when `getAfter()` shows the event applied
///   to `attendance/{serverDocId}`. The written values must mirror the
///   frozen evidence below field by field, so approval endorses history
///   but never edits it. A REJECTION touches nothing outside this
///   document. (See the "applying approved review requests" section of
///   `firestore.rules`.)
abstract class AttendanceReviewCollection {
  static const String name = 'attendance_review_requests';

  /// Decision note bound mirrored by the rules.
  static const int maxDecisionNoteLength = 200;

  /// Field names, kept in one place so the rules, the store, and the
  /// tests cannot drift apart.
  static const String fEventId = 'eventId';
  static const String fOwnerUid = 'ownerUid';
  static const String fOwnerName = 'ownerName';
  static const String fDepartment = 'department';
  static const String fKind = 'kind';
  static const String fServerDocId = 'serverDocId';
  static const String fDayBucket = 'dayBucket';
  static const String fDeviceEventTime = 'deviceEventTime';
  static const String fLatitude = 'latitude';
  static const String fLongitude = 'longitude';
  static const String fSiteId = 'siteId';
  static const String fSiteName = 'siteName';
  static const String fSiteRadiusMeters = 'siteRadiusMeters';
  static const String fPhotoUrl = 'photoUrl';
  static const String fReviewReason = 'reviewReason';
  static const String fAttempts = 'attempts';
  static const String fStatus = 'status';
  static const String fRequestedAt = 'requestedAt';
  static const String fDecidedBy = 'decidedBy';
  static const String fDecidedByName = 'decidedByName';
  static const String fDecidedAt = 'decidedAt';
  static const String fDecisionNote = 'decisionNote';
}

/// Lifecycle of a review request. `pending` -> exactly one terminal
/// value; there is no path back to `pending`.
enum AttendanceReviewStatus {
  pending,
  approved,
  rejected;

  String get storageValue {
    switch (this) {
      case AttendanceReviewStatus.pending:
        return 'pending';
      case AttendanceReviewStatus.approved:
        return 'approved';
      case AttendanceReviewStatus.rejected:
        return 'rejected';
    }
  }

  static AttendanceReviewStatus fromStorage(String value) {
    switch (value) {
      case 'pending':
        return AttendanceReviewStatus.pending;
      case 'approved':
        return AttendanceReviewStatus.approved;
      case 'rejected':
        return AttendanceReviewStatus.rejected;
      default:
        throw ArgumentError('Unknown review status: $value');
    }
  }

  /// Verdicts an admin may move the request to. Used by the rules and by
  /// the client so both agree on the exact set.
  static const List<AttendanceReviewStatus> terminal = [
    AttendanceReviewStatus.approved,
    AttendanceReviewStatus.rejected,
  ];

  bool get isTerminal => this != AttendanceReviewStatus.pending;

  /// Local decision value mirroring this server status.
  OfflineAdminDecision? get toLocalDecision {
    switch (this) {
      case AttendanceReviewStatus.pending:
        return null;
      case AttendanceReviewStatus.approved:
        return OfflineAdminDecision.approved;
      case AttendanceReviewStatus.rejected:
        return OfflineAdminDecision.rejected;
    }
  }
}

/// A frozen, server-visible copy of one `needs_review` offline event.
class AttendanceReviewRequest extends Equatable {
  final String eventId;
  final String ownerUid;
  final String ownerName;
  final String department;
  final String kind;
  final String serverDocId;
  final DateTime dayBucket;
  final DateTime deviceEventTime;
  final double latitude;
  final double longitude;
  final String siteId;
  final String siteName;
  final double siteRadiusMeters;


  /// Evidence photo. Null when none was captured: a missing photo is
  /// never fabricated, exactly as in the local queue.
  final String? photoUrl;
  final String reviewReason;
  final int attempts;
  final AttendanceReviewStatus status;

  /// Server receipt time of the submission. Null until the server stamps
  /// it; never supplied by the client.
  final DateTime? requestedAt;

  const AttendanceReviewRequest({
    required this.eventId,
    required this.ownerUid,
    required this.ownerName,
    required this.department,
    required this.kind,
    required this.serverDocId,
    required this.dayBucket,
    required this.deviceEventTime,
    required this.latitude,
    required this.longitude,
    required this.siteId,
    required this.siteName,
    required this.siteRadiusMeters,
    required this.photoUrl,
    required this.reviewReason,
    required this.attempts,
    this.status = AttendanceReviewStatus.pending,
    this.requestedAt,
  });

  /// Builds the submission from an immutable local event.
  ///
  /// [photoUrl] is the already-uploaded evidence URL (or null); this
  /// class never uploads anything itself. Throws [ArgumentError] when the
  /// event cannot produce a valid request, so a malformed row is never
  /// published.
  factory AttendanceReviewRequest.fromEvent(
    OfflineEvent event, {
    String? photoUrl,
  }) {
    if (event.eventId.trim().isEmpty) {
      throw ArgumentError('eventId must not be empty');
    }
    if (event.reviewReason == null || event.reviewReason!.trim().isEmpty) {
      throw ArgumentError('An event without a review reason cannot be reviewed');
    }
    final dayParts = event.dayBucket.split('-');
    if (dayParts.length != 3) {
      throw ArgumentError('dayBucket must be yyyy-MM-dd: ${event.dayBucket}');
    }
    // Device-local midnight, expressed as a UTC instant so the rules can
    // compare it against deviceEventTime the same way the attendance
    // offline branch does.
    final midnight = DateTime(
      int.parse(dayParts[0]),
      int.parse(dayParts[1]),
      int.parse(dayParts[2]),
    );
    final request = AttendanceReviewRequest(
      eventId: event.eventId,
      ownerUid: event.ownerUid,
      ownerName: event.userName,
      department: event.department,
      kind: event.kind.storageValue,
      serverDocId: event.serverDocId,
      dayBucket: midnight,
      deviceEventTime: DateTime.fromMillisecondsSinceEpoch(
        event.deviceEventTimeMs,
      ),
      latitude: event.latitude,
      longitude: event.longitude,
      siteId: event.siteId,
      siteName: event.siteName,
      siteRadiusMeters: event.siteRadiusMeters,
      photoUrl: photoUrl,
      reviewReason: event.reviewReason!,
      attempts: event.attempts,
    );
    request.validate();
    return request;
  }

  /// Payload written on submission. Deliberately excludes [status] and
  /// [requestedAt]: status starts at `pending` by the rules, and the
  /// server stamps `requestedAt` — a client can never claim either.
  Map<String, Object?> toCreateMap() {
    return {
      AttendanceReviewCollection.fEventId: eventId,
      AttendanceReviewCollection.fOwnerUid: ownerUid,
      AttendanceReviewCollection.fOwnerName: ownerName,
      AttendanceReviewCollection.fDepartment: department,
      AttendanceReviewCollection.fKind: kind,
      AttendanceReviewCollection.fServerDocId: serverDocId,
      AttendanceReviewCollection.fDayBucket: Timestamp.fromDate(dayBucket),
      AttendanceReviewCollection.fDeviceEventTime:
          Timestamp.fromDate(deviceEventTime),
      AttendanceReviewCollection.fLatitude: latitude,
      AttendanceReviewCollection.fLongitude: longitude,
      AttendanceReviewCollection.fSiteId: siteId,
      AttendanceReviewCollection.fSiteName: siteName,
      AttendanceReviewCollection.fSiteRadiusMeters: siteRadiusMeters,
      AttendanceReviewCollection.fPhotoUrl: photoUrl,
      AttendanceReviewCollection.fReviewReason: reviewReason,
      AttendanceReviewCollection.fAttempts: attempts,
    };
  }

  /// Decodes a server document. [id] is the document id, which must equal
  /// the stored `eventId` (the store asserts this before decoding).
  factory AttendanceReviewRequest.fromServerDoc(
    Map<String, Object?> data, {
    required String id,
  }) {
    final kind = data[AttendanceReviewCollection.fKind] as String?;
    final request = AttendanceReviewRequest(
      eventId: id,
      ownerUid: data[AttendanceReviewCollection.fOwnerUid] as String? ?? '',
      ownerName: data[AttendanceReviewCollection.fOwnerName] as String? ?? '',
      department: data[AttendanceReviewCollection.fDepartment] as String? ?? '',
      kind: kind ?? '',
      serverDocId:
          data[AttendanceReviewCollection.fServerDocId] as String? ?? '',
      dayBucket: _timestamp(
        data[AttendanceReviewCollection.fDayBucket],
        DateTime.fromMillisecondsSinceEpoch(0),
      ),
      deviceEventTime: _timestamp(
        data[AttendanceReviewCollection.fDeviceEventTime],
        DateTime.fromMillisecondsSinceEpoch(0),
      ),
      latitude: (data[AttendanceReviewCollection.fLatitude] as num?)?.toDouble() ?? 0,
      longitude:
          (data[AttendanceReviewCollection.fLongitude] as num?)?.toDouble() ?? 0,
      siteId: data[AttendanceReviewCollection.fSiteId] as String? ?? '',
      siteName: data[AttendanceReviewCollection.fSiteName] as String? ?? '',
      siteRadiusMeters:
          (data[AttendanceReviewCollection.fSiteRadiusMeters] as num?)?.toDouble() ??
          0,
      photoUrl: data[AttendanceReviewCollection.fPhotoUrl] as String?,
      reviewReason:
          data[AttendanceReviewCollection.fReviewReason] as String? ?? '',
      attempts: (data[AttendanceReviewCollection.fAttempts] as num?)?.toInt() ?? 0,
      status: AttendanceReviewStatus.fromStorage(
        (data[AttendanceReviewCollection.fStatus] as String?) ?? 'pending',
      ),
      requestedAt: data[AttendanceReviewCollection.fRequestedAt] is Timestamp
          ? (data[AttendanceReviewCollection.fRequestedAt] as Timestamp).toDate()
          : null,
    );
    request.validate();
    return request;
  }

  static DateTime _timestamp(Object? value, DateTime fallback) {
    return value is Timestamp ? value.toDate() : fallback;
  }

  /// Client-side mirror of the rules' structural contract. Keeping it in
  /// one place means a payload that would be rejected is caught before it
  /// reaches the server.
  void validate() {
    if (eventId.trim().isEmpty) {
      throw ArgumentError('eventId must not be empty');
    }
    if (ownerUid.trim().isEmpty) {
      throw ArgumentError('ownerUid must not be empty');
    }
    if (ownerName.trim().isEmpty) {
      throw ArgumentError('ownerName must not be empty');
    }
    if (department.trim().isEmpty) {
      throw ArgumentError('department must not be empty');
    }
    if (kind != 'in' && kind != 'out') {
      throw ArgumentError('kind must be "in" or "out", got "$kind"');
    }
    if (serverDocId.trim().isEmpty) {
      throw ArgumentError('serverDocId must not be empty');
    }
    if (latitude < -90 || latitude > 90) {
      throw ArgumentError('Latitude must be between -90 and 90');
    }
    if (longitude < -180 || longitude > 180) {
      throw ArgumentError('Longitude must be between -180 and 180');
    }
    if (siteId.trim().isEmpty) {
      throw ArgumentError('siteId must not be empty');
    }
    if (siteName.trim().isEmpty) {
      throw ArgumentError('siteName must not be empty');
    }
    if (siteRadiusMeters <= 0) {
      throw ArgumentError('siteRadiusMeters must be greater than 0');
    }
    if (reviewReason.trim().isEmpty) {
      throw ArgumentError('reviewReason must not be empty');
    }
    if (attempts < 0) {
      throw ArgumentError('attempts must not be negative');
    }
  }

  @override
  List<Object?> get props => [
    eventId,
    ownerUid,
    ownerName,
    department,
    kind,
    serverDocId,
    dayBucket,
    deviceEventTime,
    latitude,
    longitude,
    siteId,
    siteName,
    siteRadiusMeters,
    photoUrl,
    reviewReason,
    attempts,
    status,
    requestedAt,
  ];
}

/// A decision record read back from a review request document.
class AttendanceReviewDecision extends Equatable {
  final String eventId;
  final AttendanceReviewStatus status;
  final String decidedBy;
  final String decidedByName;
  final DateTime? decidedAt;
  final String decisionNote;

  const AttendanceReviewDecision({
    required this.eventId,
    required this.status,
    required this.decidedBy,
    required this.decidedByName,
    required this.decidedAt,
    required this.decisionNote,
  });

  /// Reads a decision from a server document.
  ///
  /// Returns null when the document is still pending: "no news" is never
  /// a verdict, and a caller cannot accidentally persist `pending` as a
  /// local verdict.
  static AttendanceReviewDecision? fromServerDoc(
    Map<String, Object?> data, {
    required String id,
  }) {
    final status = AttendanceReviewStatus.fromStorage(
      (data[AttendanceReviewCollection.fStatus] as String?) ?? 'pending',
    );
    if (!status.isTerminal) return null;
    return AttendanceReviewDecision(
      eventId: id,
      status: status,
      decidedBy:
          (data[AttendanceReviewCollection.fDecidedBy] as String?) ?? '',
      decidedByName:
          (data[AttendanceReviewCollection.fDecidedByName] as String?) ?? '',
      decidedAt: data[AttendanceReviewCollection.fDecidedAt] is Timestamp
          ? (data[AttendanceReviewCollection.fDecidedAt] as Timestamp).toDate()
          : null,
      decisionNote:
          (data[AttendanceReviewCollection.fDecisionNote] as String?) ?? '',
    );
  }

  @override
  List<Object?> get props => [
    eventId,
    status,
    decidedBy,
    decidedByName,
    decidedAt,
    decisionNote,
  ];
}


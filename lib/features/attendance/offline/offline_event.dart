import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

/// Offline attendance event kind: check-in or check-out.
///
/// Stored in SQLite as `'in'` / `'out'`. The two kinds share one daily
/// document on the server; the kind decides which write path (create vs
/// check-out-only update) the future sync phase may use.
enum OfflineEventKind {
  checkIn,
  checkOut;

  String get storageValue => this == OfflineEventKind.checkIn ? 'in' : 'out';

  static OfflineEventKind fromStorage(String value) {
    switch (value) {
      case 'in':
        return OfflineEventKind.checkIn;
      case 'out':
        return OfflineEventKind.checkOut;
      default:
        throw ArgumentError('Unknown offline event kind: $value');
    }
  }
}

/// Durable queue status of a local offline event.
///
/// Only the future sync phase may move rows forward; P0 only writes
/// [pending] rows and performs explicit local transitions
/// ([discarded], crash recovery to [pending]). A row is NEVER marked
/// [synced] merely because it was inserted locally.
enum OfflineEventStatus {
  pending,
  uploading,
  synced,
  needsReview,
  discarded;

  String get storageValue {
    switch (this) {
      case OfflineEventStatus.pending:
        return 'pending';
      case OfflineEventStatus.uploading:
        return 'uploading';
      case OfflineEventStatus.synced:
        return 'synced';
      case OfflineEventStatus.needsReview:
        return 'needs_review';
      case OfflineEventStatus.discarded:
        return 'discarded';
    }
  }

  static OfflineEventStatus fromStorage(String value) {
    switch (value) {
      case 'pending':
        return OfflineEventStatus.pending;
      case 'uploading':
        return OfflineEventStatus.uploading;
      case 'synced':
        return OfflineEventStatus.synced;
      case 'needs_review':
        return OfflineEventStatus.needsReview;
      case 'discarded':
        return OfflineEventStatus.discarded;
      default:
        throw ArgumentError('Unknown offline event status: $value');
    }
  }
}

/// Terminal admin verdict on a `needs_review` event, recorded in SQLite
/// and mirrored by the `attendance_review_requests` server document.
///
/// The verdict is ONE-WAY: an event may go from undecided (null) to
/// exactly one of these values and never back. It is deliberately NOT a
/// value of [OfflineEventStatus] because a decision never changes what
/// the server accepted: the row keeps its `needs_review` status (it was
/// never server-confirmed attendance) and only gains a verdict.
enum OfflineAdminDecision {
  approved,
  rejected;

  String get storageValue {
    switch (this) {
      case OfflineAdminDecision.approved:
        return 'approved';
      case OfflineAdminDecision.rejected:
        return 'rejected';
    }
  }

  static OfflineAdminDecision? tryFromStorage(String? value) {
    switch (value) {
      case null || '':
        return null;
      case 'approved':
        return OfflineAdminDecision.approved;
      case 'rejected':
        return OfflineAdminDecision.rejected;
      default:
        throw ArgumentError('Unknown admin decision: $value');
    }
  }
}

/// One attendance event recorded while offline, stored durably in SQLite.
///
/// Design notes (Phase 7 sign-off):
/// - [eventId] is a client-generated UUID v4, immutable, reused across
///   every future upload retry of this event (never regenerated).
/// - [deviceEventTimeMs] is the ORIGINAL device-recorded attendance time.
///   It is captured at creation and never recalculated on retry/upload,
///   even if the device timezone changes afterwards.
/// - [dayBucket] (`yyyy-MM-dd`, device-local midnight) and [serverDocId]
///   (`<uid>_<localMidnightEpochMs>`) follow the existing online
///   convention (`AttendanceService._normalizeDate` + `${uid}_...` doc id)
///   and are frozen at creation for the same reason.
/// - [userName]/[department] are historical snapshots required by the
///   existing attendance/report contract (department-scoped report
///   queries filter on the record field; details display the name).
/// - No passwords, tokens, or secrets are stored: [toMap] carries only
///   the keys below, enforced by unit test.
class OfflineEvent extends Equatable {
  final String eventId;
  final String ownerUid;
  final OfflineEventKind kind;

  /// Original device-recorded attendance time (epoch millis, UTC instant).
  final int deviceEventTimeMs;

  /// Device-local day bucket `yyyy-MM-dd`, frozen at creation.
  final String dayBucket;

  /// Daily server document id, frozen at creation.
  final String serverDocId;

  final double latitude;
  final double longitude;

  /// Reported GPS accuracy in meters, null when unknown.
  final double? accuracy;

  // Independent site snapshot used for the local validation decision.
  final String siteId;
  final String siteName;
  final double siteLatitude;
  final double siteLongitude;
  final double siteRadiusMeters;

  /// Epoch millis when the site configuration was cached.
  final int siteCachedAtMs;

  /// Serialized polygon ring (JSON array of {"lat":..,"lng":..}) for
  /// polygon-zone sites; null for circle sites and legacy rows. Frozen
  /// at creation so sync/review re-validate against the drawn shape.
  final String? sitePolygon;

  /// Immutable evidence that the site configuration was already stale
  /// (older than fresh, within the offline window) when this event was
  /// recorded. Frozen at creation; P3 must mark such events
  /// `needs_review` at sync. Never recomputed on retry/upload.
  final bool siteCacheStale;

  /// Device-binding reference for later validation (never raw secrets).
  final String deviceId;

  // Minimal historical user snapshot (report contract parity).
  final String userName;
  final String department;

  /// Local photo file path, set ONLY when a photo was actually captured.
  /// Null otherwise: a missing photo is never faked. (Photo upload stays
  /// a later-phase concern; `_requirePhoto` defaults to false today.)
  final String? photoLocalPath;

  final OfflineEventStatus status;
  final int attempts;
  final String? lastError;
  final String? reviewReason;

  /// Epoch millis when this row was created locally.
  final int createdLocalAtMs;

  /// Server acceptance time, set ONLY after actual server confirmation.
  final int? syncedAtMs;

  /// Admin verdict pulled from `attendance_review_requests`
  /// (null = not decided yet). Written once; never reverted.
  final OfflineAdminDecision? adminDecision;

  /// Verifier admin's display name at decision time (audit trail).
  final String? adminDecidedBy;

  /// Epoch millis when the admin decided (device receipt time of the
  /// server decision; the authoritative stamp lives on the server doc).
  final int? adminDecidedAtMs;

  /// Epoch millis when this review request was last submitted to the
  /// server. Null = never submitted. Only ever advances, never cleared
  /// (a submission is permanent for a given [eventId]).
  final int? reviewRequestSubmittedAtMs;

  /// Company the event was recorded in (`companies/{companyId}`). Frozen
  /// at capture so it syncs there even if the active company changes.
  /// Null only on rows written before v5.
  final String? companyId;

  /// Offline origin marker for the future sync payload.
  final String origin;

  /// On-device face result taken at capture (schema v9). Uploaded with
  /// the punch; [FaceCheckResult.none] when the company has no face check.
  final FaceCheckResult face;

  const OfflineEvent({
    required this.eventId,
    required this.ownerUid,
    required this.kind,
    required this.deviceEventTimeMs,
    required this.dayBucket,
    required this.serverDocId,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    required this.siteId,
    required this.siteName,
    required this.siteLatitude,
    required this.siteLongitude,
    required this.siteRadiusMeters,
    required this.siteCachedAtMs,
    this.sitePolygon,
    required this.deviceId,
    required this.userName,
    required this.department,
    this.photoLocalPath,
    this.status = OfflineEventStatus.pending,
    this.attempts = 0,
    this.lastError,
    this.reviewReason,
    required this.createdLocalAtMs,
    this.syncedAtMs,
    this.adminDecision,
    this.adminDecidedBy,
    this.adminDecidedAtMs,
    this.reviewRequestSubmittedAtMs,
    this.origin = 'offline',
    this.siteCacheStale = false,
    this.companyId,
    this.face = FaceCheckResult.none,
  });

  /// Creates a check-in event, freezing day identity at creation.
  ///
  /// [eventTime] is the original device-recorded attendance instant.
  /// Throws [ArgumentError] when coordinates, radius, or identifiers
  /// are invalid (fail fast; never queue a malformed event).
  factory OfflineEvent.createCheckIn({
    required String ownerUid,
    required DateTime eventTime,
    required double latitude,
    required double longitude,
    double? accuracy,
    required String siteId,
    required String siteName,
    required double siteLatitude,
    required double siteLongitude,
    required double siteRadiusMeters,
    required int siteCachedAtMs,
    String? sitePolygon,
    required String deviceId,
    required String userName,
    required String department,
    String? photoLocalPath,
    String? eventId,
    bool siteCacheStale = false,
    String? companyId,
    FaceCheckResult face = FaceCheckResult.none,
  }) {
    return _create(
      companyId: companyId,
      face: face,
      kind: OfflineEventKind.checkIn,
      ownerUid: ownerUid,
      eventTime: eventTime,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      siteId: siteId,
      siteName: siteName,
      siteLatitude: siteLatitude,
      siteLongitude: siteLongitude,
      siteRadiusMeters: siteRadiusMeters,
      siteCachedAtMs: siteCachedAtMs,
      sitePolygon: sitePolygon,
      deviceId: deviceId,
      userName: userName,
      department: department,
      photoLocalPath: photoLocalPath,
      eventId: eventId,
      siteCacheStale: siteCacheStale,
    );
  }

  /// Creates a check-out event, freezing day identity at creation.
  factory OfflineEvent.createCheckOut({
    required String ownerUid,
    required DateTime eventTime,
    required double latitude,
    required double longitude,
    double? accuracy,
    required String siteId,
    required String siteName,
    required double siteLatitude,
    required double siteLongitude,
    required double siteRadiusMeters,
    required int siteCachedAtMs,
    String? sitePolygon,
    required String deviceId,
    required String userName,
    required String department,
    String? photoLocalPath,
    String? eventId,
    bool siteCacheStale = false,
    String? companyId,
    FaceCheckResult face = FaceCheckResult.none,
  }) {
    return _create(
      companyId: companyId,
      face: face,
      kind: OfflineEventKind.checkOut,
      ownerUid: ownerUid,
      eventTime: eventTime,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      siteId: siteId,
      siteName: siteName,
      siteLatitude: siteLatitude,
      siteLongitude: siteLongitude,
      siteRadiusMeters: siteRadiusMeters,
      siteCachedAtMs: siteCachedAtMs,
      sitePolygon: sitePolygon,
      deviceId: deviceId,
      userName: userName,
      department: department,
      photoLocalPath: photoLocalPath,
      eventId: eventId,
      siteCacheStale: siteCacheStale,
    );
  }

  static OfflineEvent _create({
    String? companyId,
    FaceCheckResult face = FaceCheckResult.none,
    required OfflineEventKind kind,
    required String ownerUid,
    required DateTime eventTime,
    required double latitude,
    required double longitude,
    double? accuracy,
    required String siteId,
    required String siteName,
    required double siteLatitude,
    required double siteLongitude,
    required double siteRadiusMeters,
    required int siteCachedAtMs,
    String? sitePolygon,
    required String deviceId,
    required String userName,
    required String department,
    String? photoLocalPath,
    String? eventId,
    bool siteCacheStale = false,
  }) {
    _requireNonEmpty(ownerUid, 'ownerUid');
    _requireNonEmpty(siteId, 'siteId');
    _requireNonEmpty(siteName, 'siteName');
    _requireNonEmpty(deviceId, 'deviceId');
    _requireNonEmpty(userName, 'userName');
    // department is optional (owner decision 2026-12-02): may be empty.
    if (latitude < -90 || latitude > 90) {
      throw ArgumentError('Latitude must be between -90 and 90');
    }
    if (longitude < -180 || longitude > 180) {
      throw ArgumentError('Longitude must be between -180 and 180');
    }
    if (siteLatitude < -90 || siteLatitude > 90) {
      throw ArgumentError('Site latitude must be between -90 and 90');
    }
    if (siteLongitude < -180 || siteLongitude > 180) {
      throw ArgumentError('Site longitude must be between -180 and 180');
    }
    if (siteRadiusMeters <= 0) {
      throw ArgumentError('Site radius must be greater than 0');
    }
    if (accuracy != null && accuracy < 0) {
      throw ArgumentError('Accuracy must not be negative');
    }

    // Device-local day identity, same convention as the online path
    // (DateTime(y, m, d) local midnight). Frozen here so a later
    // timezone change can never rewrite this event's day.
    final local = eventTime.toLocal();
    final midnight = DateTime(local.year, local.month, local.day);
    final dayBucket =
        '${midnight.year.toString().padLeft(4, '0')}-'
        '${midnight.month.toString().padLeft(2, '0')}-'
        '${midnight.day.toString().padLeft(2, '0')}';
    final serverDocId = '${ownerUid}_${midnight.millisecondsSinceEpoch}';

    return OfflineEvent(
      eventId: eventId ?? const Uuid().v4(),
      ownerUid: ownerUid,
      kind: kind,
      deviceEventTimeMs: eventTime.millisecondsSinceEpoch,
      dayBucket: dayBucket,
      serverDocId: serverDocId,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      siteId: siteId,
      siteName: siteName,
      siteLatitude: siteLatitude,
      siteLongitude: siteLongitude,
      siteRadiusMeters: siteRadiusMeters,
      siteCachedAtMs: siteCachedAtMs,
      sitePolygon: sitePolygon,
      deviceId: deviceId,
      userName: userName,
      department: department,
      photoLocalPath: photoLocalPath,
      createdLocalAtMs: DateTime.now().millisecondsSinceEpoch,
      siteCacheStale: siteCacheStale,
      companyId: companyId ?? CompanyScope.currentId,
      face: face,
    );
  }

  static void _requireNonEmpty(String value, String field) {
    if (value.trim().isEmpty) {
      throw ArgumentError('$field must not be empty');
    }
  }

  /// SQLite row. Contains no passwords, tokens, or secrets by construction.
  Map<String, Object?> toMap() {
    return {
      'eventId': eventId,
      'ownerUid': ownerUid,
      'kind': kind.storageValue,
      'deviceEventTimeMs': deviceEventTimeMs,
      'dayBucket': dayBucket,
      'serverDocId': serverDocId,
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'siteId': siteId,
      'siteName': siteName,
      'siteLatitude': siteLatitude,
      'siteLongitude': siteLongitude,
      'siteRadiusMeters': siteRadiusMeters,
      'siteCachedAtMs': siteCachedAtMs,
      'sitePolygon': sitePolygon,
      'siteCacheStale': siteCacheStale ? 1 : 0,
      'deviceId': deviceId,
      'userName': userName,
      'department': department,
      'photoLocalPath': photoLocalPath,
      'status': status.storageValue,
      'attempts': attempts,
      'lastError': lastError,
      'reviewReason': reviewReason,
      'createdLocalAtMs': createdLocalAtMs,
      'syncedAtMs': syncedAtMs,
      'adminDecision': adminDecision?.storageValue,
      'adminDecidedBy': adminDecidedBy,
      'adminDecidedAtMs': adminDecidedAtMs,
      'reviewRequestSubmittedAtMs': reviewRequestSubmittedAtMs,
      'origin': origin,
      'companyId': companyId,
      'faceMethod': face.method,
      'faceScore': face.score,
      'faceVerified': face.verified ? 1 : 0,
    };
  }

  factory OfflineEvent.fromMap(Map<String, Object?> map) {
    return OfflineEvent(
      eventId: map['eventId'] as String,
      ownerUid: map['ownerUid'] as String,
      kind: OfflineEventKind.fromStorage(map['kind'] as String),
      deviceEventTimeMs: (map['deviceEventTimeMs'] as num).toInt(),
      dayBucket: map['dayBucket'] as String,
      serverDocId: map['serverDocId'] as String,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      siteId: map['siteId'] as String,
      siteName: map['siteName'] as String,
      siteLatitude: (map['siteLatitude'] as num).toDouble(),
      siteLongitude: (map['siteLongitude'] as num).toDouble(),
      siteRadiusMeters: (map['siteRadiusMeters'] as num).toDouble(),
      siteCachedAtMs: (map['siteCachedAtMs'] as num).toInt(),
      sitePolygon: map['sitePolygon'] as String?,
      // Rows written before v3 lack the column: missing reads as fresh.
      siteCacheStale: ((map['siteCacheStale'] as num?) ?? 0).toInt() == 1,
      deviceId: map['deviceId'] as String,
      userName: map['userName'] as String,
      department: map['department'] as String,
      photoLocalPath: map['photoLocalPath'] as String?,
      status: OfflineEventStatus.fromStorage(map['status'] as String),
      attempts: (map['attempts'] as num?)?.toInt() ?? 0,
      lastError: map['lastError'] as String?,
      reviewReason: map['reviewReason'] as String?,
      createdLocalAtMs: (map['createdLocalAtMs'] as num).toInt(),
      syncedAtMs: (map['syncedAtMs'] as num?)?.toInt(),
      // Columns added in v4: absent on older rows -> undecided.
      adminDecision: OfflineAdminDecision.tryFromStorage(
        map['adminDecision'] as String?,
      ),
      adminDecidedBy: map['adminDecidedBy'] as String?,
      adminDecidedAtMs: (map['adminDecidedAtMs'] as num?)?.toInt(),
      reviewRequestSubmittedAtMs: (map['reviewRequestSubmittedAtMs'] as num?)
          ?.toInt(),
      origin: map['origin'] as String? ?? 'offline',
      // Column added in v5: absent on older rows.
      companyId: map['companyId'] as String?,
      // Columns added in v9: absent on older rows -> no face check.
      face: FaceCheckResult.stored(
        verified: ((map['faceVerified'] as num?) ?? 0).toInt() == 1,
        method: map['faceMethod'] as String?,
        score: (map['faceScore'] as num?)?.toDouble(),
      ),
    );
  }

  /// Field map from which the future sync phase reconstructs the
  /// attendance payload (device-time values stay explicit; server
  /// receipt timestamps are added by the sync layer, never here).
  Map<String, Object?> toAttendanceFields() {
    return {
      'userId': ownerUid,
      'userName': userName,
      'department': department,
      'dayBucket': dayBucket,
      'deviceEventTimeMs': deviceEventTimeMs,
      'latitude': latitude,
      'longitude': longitude,
      'accuracy': accuracy,
      'siteId': siteId,
      'siteName': siteName,
      'deviceId': deviceId,
      'eventId': eventId,
      'origin': origin,
    };
  }

  OfflineEvent copyWith({
    OfflineEventStatus? status,
    int? attempts,
    String? lastError,
    String? reviewReason,
    int? syncedAtMs,
    OfflineAdminDecision? adminDecision,
    String? adminDecidedBy,
    int? adminDecidedAtMs,
    int? reviewRequestSubmittedAtMs,
  }) {
    return OfflineEvent(
      eventId: eventId,
      ownerUid: ownerUid,
      kind: kind,
      deviceEventTimeMs: deviceEventTimeMs,
      dayBucket: dayBucket,
      serverDocId: serverDocId,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
      siteId: siteId,
      siteName: siteName,
      siteLatitude: siteLatitude,
      siteLongitude: siteLongitude,
      siteRadiusMeters: siteRadiusMeters,
      siteCachedAtMs: siteCachedAtMs,
      sitePolygon: this.sitePolygon,
      // stale-cache flag on any status transition.)
      siteCacheStale: siteCacheStale,
      deviceId: deviceId,
      userName: userName,
      department: department,
      photoLocalPath: photoLocalPath,
      status: status ?? this.status,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
      reviewReason: reviewReason ?? this.reviewReason,
      createdLocalAtMs: createdLocalAtMs,
      syncedAtMs: syncedAtMs ?? this.syncedAtMs,
      adminDecision: adminDecision ?? this.adminDecision,
      adminDecidedBy: adminDecidedBy ?? this.adminDecidedBy,
      adminDecidedAtMs: adminDecidedAtMs ?? this.adminDecidedAtMs,
      reviewRequestSubmittedAtMs:
          reviewRequestSubmittedAtMs ?? this.reviewRequestSubmittedAtMs,
      origin: origin,
      companyId: companyId,
      face: face,
    );
  }

  /// Records a verified admin verdict. One-way: a decided event never
  /// reverts, so a conflicting verdict is ignored rather than applied.
  OfflineEvent withAdminDecision(
    OfflineAdminDecision decision, {
    required String decidedBy,
    required int decidedAtMs,
  }) {
    if (adminDecision != null) return this;
    if (decidedBy.trim().isEmpty) {
      throw ArgumentError('decidedBy must not be empty');
    }
    return copyWith(
      adminDecision: decision,
      adminDecidedBy: decidedBy,
      adminDecidedAtMs: decidedAtMs,
    );
  }

  /// Stamps a successful server submission of this event's review
  /// request. Never clears an earlier stamp (submissions are permanent).
  OfflineEvent withReviewRequestSubmittedAt(int submittedAtMs) {
    final current = reviewRequestSubmittedAtMs;
    if (current != null && current >= submittedAtMs) return this;
    return copyWith(reviewRequestSubmittedAtMs: submittedAtMs);
  }

  /// True when this row is a `needs_review` event awaiting (or holding)
  /// an admin verdict.
  bool get isReviewCandidate => status == OfflineEventStatus.needsReview;

  @override
  List<Object?> get props => [
    eventId,
    companyId,
    ownerUid,
    kind,
    deviceEventTimeMs,
    dayBucket,
    serverDocId,
    latitude,
    longitude,
    accuracy,
    siteId,
    siteName,
    siteLatitude,
    siteLongitude,
    siteRadiusMeters,
    siteCachedAtMs,
    sitePolygon,
    siteCacheStale,
    deviceId,
    userName,
    department,
    photoLocalPath,
    status,
    attempts,
    lastError,
    reviewReason,
    createdLocalAtMs,
    syncedAtMs,
    adminDecision,
    adminDecidedBy,
    adminDecidedAtMs,
    reviewRequestSubmittedAtMs,
    origin,
    face,
  ];
}

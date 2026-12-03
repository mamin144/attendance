import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../../face/core/face_check_result.dart';

/// Local, never-persisted classification of face-verification evidence for
/// one punch.
///
/// Introduced in WP-02 because the legacy boolean stored in Firestore cannot
/// distinguish "never attempted" from "attempted and failed" from "not
/// recorded by an older build". These values are derived in memory and are
/// deliberately excluded from [AttendanceRecord.toFirestore].
enum AttendanceVerificationState {
  /// A record read from storage whose verification history is unknown.
  ///
  /// This is the honest default for every persisted row. It is never inferred
  /// from a stored `false`, and a stored legacy `true` must not be displayed
  /// as a verification result.
  unknownLegacy,

  /// No face verification was attempted for this punch. Every active client
  /// path produces this state.
  notAttempted,

  /// A face-verification attempt was made and did not pass. Reserved: no
  /// active path produces this today.
  failed,

  /// A face-verification attempt passed. Reserved: unreachable in WP-02 and
  /// never produced by face *detection* (which only counts faces).
  verified,
}

/// Which mechanism produced a verification decision.
///
/// Only [none] exists today. GPS, geofence, QR and ordinary photo capture are
/// attendance-validation inputs, not face-verification methods; future
/// server-owned presence work must not reuse this type to label them.
enum AttendanceVerificationMethod {
  none,

  /// On-device face match (SFace, see `lib/features/face`).
  onDeviceFace,
}

/// One punch's verification evidence, held only in memory.
class AttendanceVerification extends Equatable {
  final AttendanceVerificationState state;
  final AttendanceVerificationMethod method;

  const AttendanceVerification({
    this.state = AttendanceVerificationState.unknownLegacy,
    this.method = AttendanceVerificationMethod.none,
  });

  /// The only state any active client path is allowed to produce.
  const AttendanceVerification.notAttempted()
    : state = AttendanceVerificationState.notAttempted,
      method = AttendanceVerificationMethod.none;

  /// State for a punch that went through [face]: no check, a match, or a
  /// finished session that did not match (review or blocked).
  factory AttendanceVerification.fromFace(FaceCheckResult face) {
    if (face.method != FaceCheckResult.methodOnDevice) {
      return const AttendanceVerification.notAttempted();
    }
    return AttendanceVerification(
      state: face.verified
          ? AttendanceVerificationState.verified
          : AttendanceVerificationState.failed,
      method: AttendanceVerificationMethod.onDeviceFace,
    );
  }

  /// True only for a genuine face-verification result; never set by detection.
  bool get isVerified => state == AttendanceVerificationState.verified;

  @override
  List<Object?> get props => [state, method];
}

/// Attendance record for a single day
class AttendanceRecord extends Equatable {
  final String id;
  final String userId;
  final String userName;
  final String department;
  final DateTime date; // Date of attendance (normalized to midnight)
  final DateTime? checkInTime;
  final DateTime? checkOutTime;
  final GeoPoint? checkInLocation;
  final GeoPoint? checkOutLocation;
  final String?
  checkInPhotoUrl; // URL to stored check-in photo in Firebase Storage
  final String? checkOutPhotoUrl; // URL to stored check-out photo
  final double?
  distanceFromOffice; // Distance in meters from the matched site at check-in
  final String? checkInSiteId; // Historical snapshot of the check-in site
  final String? checkInSiteName; // Historical snapshot of the check-in site
  final String? checkOutSiteId; // Historical snapshot of the check-out site
  final String? checkOutSiteName; // Historical snapshot of the check-out site
  final String status; // 'present', 'absent', 'late'
  // Legacy persisted flags. They mean "face verification passed", so every
  // active client path writes `false`; historical rows are left untouched.
  final bool checkInVerified;
  final bool checkOutVerified;
  // In-memory only: never serialized. See [AttendanceVerificationState].
  final AttendanceVerification checkInVerification;
  final AttendanceVerification checkOutVerification;
  final DateTime createdAt; // When this record was created

  const AttendanceRecord({
    required this.id,
    required this.userId,
    required this.userName,
    required this.department,
    required this.date,
    this.checkInTime,
    this.checkOutTime,
    this.checkInLocation,
    this.checkOutLocation,
    this.checkInPhotoUrl,
    this.checkOutPhotoUrl,
    this.distanceFromOffice,
    this.checkInSiteId,
    this.checkInSiteName,
    this.checkOutSiteId,
    this.checkOutSiteName,
    this.status = 'absent',
    this.checkInVerified = false,
    this.checkOutVerified = false,
    this.checkInVerification = const AttendanceVerification(),
    this.checkOutVerification = const AttendanceVerification(),
    required this.createdAt,
  });

  /// Create from Firestore document
  ///
  /// The persisted booleans are read as stored (historical rows are never
  /// rewritten) but the local verification state stays [unknownLegacy]: the
  /// stored `false` cannot tell us which of not-attempted / failed / legacy
  /// applies.
  factory AttendanceRecord.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    return AttendanceRecord(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? '',
      department: data['department'] as String? ?? '',
      date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      checkInTime: (data['checkInTime'] as Timestamp?)?.toDate(),
      checkOutTime: (data['checkOutTime'] as Timestamp?)?.toDate(),
      checkInLocation: data['checkInLocation'] as GeoPoint?,
      checkOutLocation: data['checkOutLocation'] as GeoPoint?,
      checkInPhotoUrl: data['checkInPhotoUrl'] as String?,
      checkOutPhotoUrl: data['checkOutPhotoUrl'] as String?,
      distanceFromOffice: (data['distanceFromOffice'] as num?)?.toDouble(),
      checkInSiteId: data['checkInSiteId'] as String?,
      checkInSiteName: data['checkInSiteName'] as String?,
      checkOutSiteId: data['checkOutSiteId'] as String?,
      checkOutSiteName: data['checkOutSiteName'] as String?,
      status: data['status'] as String? ?? 'absent',
      checkInVerified: data['checkInVerified'] as bool? ?? false,
      checkOutVerified: data['checkOutVerified'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  /// Convert to Firestore document
  Map<String, dynamic> toFirestore() {
    return {
      'userId': userId,
      'userName': userName,
      'department': department,
      'date': Timestamp.fromDate(date),
      'checkInTime': checkInTime != null
          ? Timestamp.fromDate(checkInTime!)
          : null,
      'checkOutTime': checkOutTime != null
          ? Timestamp.fromDate(checkOutTime!)
          : null,
      'checkInLocation': checkInLocation,
      'checkOutLocation': checkOutLocation,
      'checkInPhotoUrl': checkInPhotoUrl,
      'checkOutPhotoUrl': checkOutPhotoUrl,
      'distanceFromOffice': distanceFromOffice,
      'checkInSiteId': checkInSiteId,
      'checkInSiteName': checkInSiteName,
      'checkOutSiteId': checkOutSiteId,
      'checkOutSiteName': checkOutSiteName,
      'status': status,
      'checkInVerified': checkInVerified,
      'checkOutVerified': checkOutVerified,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  /// Create a copy with optional field updates
  AttendanceRecord copyWith({
    String? id,
    String? userId,
    String? userName,
    String? department,
    DateTime? date,
    DateTime? checkInTime,
    DateTime? checkOutTime,
    GeoPoint? checkInLocation,
    GeoPoint? checkOutLocation,
    String? checkInPhotoUrl,
    String? checkOutPhotoUrl,
    double? distanceFromOffice,
    String? checkInSiteId,
    String? checkInSiteName,
    String? checkOutSiteId,
    String? checkOutSiteName,
    String? status,
    bool? checkInVerified,
    bool? checkOutVerified,
    AttendanceVerification? checkInVerification,
    AttendanceVerification? checkOutVerification,
    DateTime? createdAt,
  }) {
    return AttendanceRecord(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      department: department ?? this.department,
      date: date ?? this.date,
      checkInTime: checkInTime ?? this.checkInTime,
      checkOutTime: checkOutTime ?? this.checkOutTime,
      checkInLocation: checkInLocation ?? this.checkInLocation,
      checkOutLocation: checkOutLocation ?? this.checkOutLocation,
      checkInPhotoUrl: checkInPhotoUrl ?? this.checkInPhotoUrl,
      checkOutPhotoUrl: checkOutPhotoUrl ?? this.checkOutPhotoUrl,
      distanceFromOffice: distanceFromOffice ?? this.distanceFromOffice,
      checkInSiteId: checkInSiteId ?? this.checkInSiteId,
      checkInSiteName: checkInSiteName ?? this.checkInSiteName,
      checkOutSiteId: checkOutSiteId ?? this.checkOutSiteId,
      checkOutSiteName: checkOutSiteName ?? this.checkOutSiteName,
      status: status ?? this.status,
      checkInVerified: checkInVerified ?? this.checkInVerified,
      checkOutVerified: checkOutVerified ?? this.checkOutVerified,
      checkInVerification: checkInVerification ?? this.checkInVerification,
      checkOutVerification: checkOutVerification ?? this.checkOutVerification,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Whether user has checked in today
  bool get hasCheckedIn => checkInTime != null;

  /// Whether user has checked out today
  bool get hasCheckedOut => checkOutTime != null;

  /// Duration between check-in and check-out
  Duration? get duration {
    if (checkInTime == null || checkOutTime == null) return null;
    return checkOutTime!.difference(checkInTime!);
  }

  @override
  List<Object?> get props => [
    id,
    userId,
    date,
    checkInTime,
    checkOutTime,
    status,
    checkInVerified,
    checkOutVerified,
    checkInVerification,
    checkOutVerification,
    checkInSiteId,
    checkInSiteName,
    checkOutSiteId,
    checkOutSiteName,
  ];
}

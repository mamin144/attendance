import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Status of an overtime session request.
class OvertimeStatus {
  static const String inProgress = 'in_progress'; // started, not yet ended
  static const String pending = 'pending'; // ended, awaiting approval
  static const String approved = 'approved';
  static const String rejected = 'rejected';
}

/// An overtime session submitted by an employee. Mirrors the attendance
/// check-in/check-out flow: GPS + nearest site are captured at both the
/// start and the end punch so the overtime is verified, not paper-based.
class OvertimeSession extends Equatable {
  final String id;
  final String userId;
  final String userName;
  final String department;
  final DateTime date; // normalized to midnight
  final DateTime startTime;
  final DateTime? endTime;
  final double hours;
  final String reason;
  final String status; // in_progress/pending/approved/rejected
  final GeoPoint? startLocation;
  final String? startSiteName;
  final GeoPoint? endLocation;
  final String? endSiteName;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? reviewNote;
  final DateTime createdAt;

  const OvertimeSession({
    required this.id,
    required this.userId,
    required this.userName,
    required this.department,
    required this.date,
    required this.startTime,
    this.endTime,
    this.hours = 0.0,
    required this.reason,
    this.status = OvertimeStatus.inProgress,
    this.startLocation,
    this.startSiteName,
    this.endLocation,
    this.endSiteName,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNote,
    required this.createdAt,
  });

  bool get isActive => status == OvertimeStatus.inProgress;
  bool get isCompleted => endTime != null;

  factory OvertimeSession.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return OvertimeSession(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? '',
      department: data['department'] as String? ?? '',
      date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      startTime: (data['startTime'] as Timestamp?)?.toDate() ?? DateTime.now(),
      endTime: (data['endTime'] as Timestamp?)?.toDate(),
      hours: (data['hours'] as num?)?.toDouble() ?? 0.0,
      reason: data['reason'] as String? ?? '',
      status: data['status'] as String? ?? OvertimeStatus.inProgress,
      startLocation: data['startLocation'] as GeoPoint?,
      startSiteName: data['startSiteName'] as String?,
      endLocation: data['endLocation'] as GeoPoint?,
      endSiteName: data['endSiteName'] as String?,
      reviewedBy: data['reviewedBy'] as String?,
      reviewedAt: (data['reviewedAt'] as Timestamp?)?.toDate(),
      reviewNote: data['reviewNote'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'userName': userName,
        'department': department,
        'date': Timestamp.fromDate(date),
        'startTime': Timestamp.fromDate(startTime),
        'endTime': endTime != null ? Timestamp.fromDate(endTime!) : null,
        'hours': hours,
        'reason': reason,
        'status': status,
        'startLocation': startLocation,
        'startSiteName': startSiteName,
        'endLocation': endLocation,
        'endSiteName': endSiteName,
        'reviewedBy': reviewedBy,
        'reviewedAt':
            reviewedAt != null ? Timestamp.fromDate(reviewedAt!) : null,
        'reviewNote': reviewNote,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  OvertimeSession copyWith({
    DateTime? endTime,
    double? hours,
    String? status,
    GeoPoint? endLocation,
    String? endSiteName,
    String? reviewedBy,
    DateTime? reviewedAt,
    String? reviewNote,
  }) =>
      OvertimeSession(
        id: id,
        userId: userId,
        userName: userName,
        department: department,
        date: date,
        startTime: startTime,
        endTime: endTime ?? this.endTime,
        hours: hours ?? this.hours,
        reason: reason,
        status: status ?? this.status,
        startLocation: startLocation,
        startSiteName: startSiteName,
        endLocation: endLocation ?? this.endLocation,
        endSiteName: endSiteName ?? this.endSiteName,
        reviewedBy: reviewedBy ?? this.reviewedBy,
        reviewedAt: reviewedAt ?? this.reviewedAt,
        reviewNote: reviewNote ?? this.reviewNote,
        createdAt: createdAt,
      );

  @override
  List<Object?> get props =>
      [id, userId, date, startTime, endTime, status, reviewedBy];
}
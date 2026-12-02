import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Status of a leave request.
class LeaveStatus {
  static const String pending = 'pending';
  static const String approved = 'approved';
  static const String rejected = 'rejected';
}

/// Common leave types.
class LeaveType {
  static const String annual = 'annual';
  static const String sick = 'sick';
  static const String unpaid = 'unpaid';
  static const String other = 'other';

  static const List<String> all = [annual, sick, unpaid, other];
}

/// A leave request submitted by an employee.
class LeaveRequest extends Equatable {
  final String id;
  final String userId;
  final String userName;
  final String department;
  final String type; // annual/sick/unpaid/other
  final DateTime startDate;
  final DateTime endDate;
  final int days;
  final String reason;
  final String? attachmentUrl;
  final String status; // pending/approved/rejected
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? reviewNote;
  final DateTime createdAt;

  const LeaveRequest({
    required this.id,
    required this.userId,
    required this.userName,
    required this.department,
    required this.type,
    required this.startDate,
    required this.endDate,
    required this.days,
    required this.reason,
    this.attachmentUrl,
    this.status = LeaveStatus.pending,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNote,
    required this.createdAt,
  });

  factory LeaveRequest.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return LeaveRequest(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? '',
      department: data['department'] as String? ?? '',
      type: data['type'] as String? ?? LeaveType.annual,
      startDate: (data['startDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      endDate: (data['endDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      days: (data['days'] as num?)?.toInt() ?? 0,
      reason: data['reason'] as String? ?? '',
      attachmentUrl: data['attachmentUrl'] as String?,
      status: data['status'] as String? ?? LeaveStatus.pending,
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
        'type': type,
        'startDate': Timestamp.fromDate(startDate),
        'endDate': Timestamp.fromDate(endDate),
        'days': days,
        'reason': reason,
        'attachmentUrl': attachmentUrl,
        'status': status,
        'reviewedBy': reviewedBy,
        'reviewedAt':
            reviewedAt != null ? Timestamp.fromDate(reviewedAt!) : null,
        'reviewNote': reviewNote,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  LeaveRequest copyWith({
    String? status,
    String? reviewedBy,
    DateTime? reviewedAt,
    String? reviewNote,
  }) =>
      LeaveRequest(
        id: id,
        userId: userId,
        userName: userName,
        department: department,
        type: type,
        startDate: startDate,
        endDate: endDate,
        days: days,
        reason: reason,
        attachmentUrl: attachmentUrl,
        status: status ?? this.status,
        reviewedBy: reviewedBy ?? this.reviewedBy,
        reviewedAt: reviewedAt ?? this.reviewedAt,
        reviewNote: reviewNote ?? this.reviewNote,
        createdAt: createdAt,
      );

  @override
  List<Object?> get props => [id, userId, type, startDate, endDate, status, reviewedBy];
}
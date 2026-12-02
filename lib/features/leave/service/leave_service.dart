import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/leave/model/leave_request.dart';

/// Service handling leave request CRUD + approval flow.
class LeaveService {
  final FirebaseFirestore? _firestoreOverride;
  LeaveService({FirebaseFirestore? firestore}) : _firestoreOverride = firestore;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  Stream<List<LeaveRequest>> watchForUser(String userId) {
    return _firestore
        .companyCollection('leave_requests')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((s) {
          final list = s.docs.map(LeaveRequest.fromFirestore).toList();
          list.sort((a, b) => b.startDate.compareTo(a.startDate));
          return list;
        });
  }

  Stream<List<LeaveRequest>> watchPending() {
    return _firestore
        .companyCollection('leave_requests')
        .where('status', isEqualTo: LeaveStatus.pending)
        .snapshots()
        .map((s) {
          final list = s.docs.map(LeaveRequest.fromFirestore).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  Stream<List<LeaveRequest>> watchAll() {
    return _firestore
        .companyCollection('leave_requests')
        .snapshots()
        .map((s) {
          final list = s.docs.map(LeaveRequest.fromFirestore).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  Future<LeaveRequest> submit({
    required UserModel user,
    required String type,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    String? attachmentUrl,
  }) async {
    final days = endDate.difference(startDate).inDays + 1;
    final now = DateTime.now();
    final doc = _firestore.companyCollection('leave_requests').doc();
    final req = LeaveRequest(
      id: doc.id,
      userId: user.uid,
      userName: user.name,
      department: user.department,
      type: type,
      startDate: DateTime(startDate.year, startDate.month, startDate.day),
      endDate: DateTime(endDate.year, endDate.month, endDate.day),
      days: days < 1 ? 1 : days,
      reason: reason,
      attachmentUrl: attachmentUrl,
      status: LeaveStatus.pending,
      createdAt: now,
    );
    await doc.set({
      ...req.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return req;
  }

  Future<void> review({
    required String id,
    required String reviewerUid,
    required String status, // approved/rejected
    String? note,
  }) async {
    await _firestore.companyCollection('leave_requests').doc(id).update({
      'status': status,
      'reviewedBy': reviewerUid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewNote': note,
    });
  }
}
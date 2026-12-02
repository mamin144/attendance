import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tasks/model/task_model.dart';

// ─────────────────────────────────────────────────────────────────────────────
// IMPORTANT: This file shows ONLY the watchAssignableUsers method.
// Merge this method into your existing TasksService class.
// Do NOT replace your whole TasksService — just add / replace this method.
// ─────────────────────────────────────────────────────────────────────────────

// Inside your TasksService class:
//
// Stream<List<UserModel>> watchAssignableUsers({...})

class TasksService {
  final FirebaseFirestore _firestore;

  TasksService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  Stream<List<TaskModel>> watchTasksAssignedTo(
    String uid, {
    int limit = AppConstants.taskLimit,
  }) {
    return _firestore
        .collection(AppConstants.tasksCollection)
        .where('assignedToId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => TaskModel.fromDoc(d)).toList());
  }

  Stream<List<UserModel>> watchAssignableUsers({
    required UserModel requester,
    String? query,
  }) {
    // BUG FIX 1: No department filter — ALL users are shown.
    // Same-department users are simply sorted to the TOP as "suggestions".
    // The user can still select ANYONE from ANY department.
    // Uses the injected _firestore (not the global singleton) so the
    // method is testable and honours dependency injection like every
    // other method in this service.
    return _firestore.collection('users').snapshots().map((snap) {
      final users = snap.docs
          .map((doc) => UserModel.fromFirestore(doc))
          .where((u) => u.uid != requester.uid) // never show self
          .where((u) {
            // Apply search query if provided
            if (query == null || query.trim().isEmpty) return true;
            final q = query.trim().toLowerCase();
            return u.name.toLowerCase().contains(q) ||
                u.email.toLowerCase().contains(q) ||
                u.department.toLowerCase().contains(q) ||
                u.title.toLowerCase().contains(q);
          })
          .toList();

      // Sort: same department first (suggestion), then A→Z by name.
      // ALL departments remain available — order is the only difference.
      users.sort((a, b) {
        final aScore = a.department == requester.department ? 0 : 1;
        final bScore = b.department == requester.department ? 0 : 1;
        if (aScore != bScore) return aScore.compareTo(bScore);
        return a.name.compareTo(b.name);
      });

      return users;
    });
  }

  Stream<List<TaskModel>> watchTasksCreatedBy(
    String uid, {
    int limit = AppConstants.taskLimit,
  }) {
    return _firestore
        .collection(AppConstants.tasksCollection)
        .where('createdById', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => TaskModel.fromDoc(d)).toList());
  }

  Future<void> createTask({
    required UserModel createdBy,
    required UserModel assignedTo,
    required String title,
    required String description,
    DateTime? dueAt,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw AppException(
        message: 'A title is required. Please add one and try again.',
      );
    }

    await _firestore.collection(AppConstants.tasksCollection).add({
      'title': cleanTitle,
      'description': description.trim(),
      'status': TaskStatus.pending,
      'assignedToId': assignedTo.uid,
      'assignedToName': assignedTo.name,
      'assignedToDepartment': assignedTo.department,
      'createdById': createdBy.uid,
      'createdByName': createdBy.name,
      'createdAt': FieldValue.serverTimestamp(),
      'dueAt': dueAt == null ? null : Timestamp.fromDate(dueAt),
    });
  }

  Future<void> updateStatus({
    required String taskId,
    required String status,
  }) async {
    await _firestore
        .collection(AppConstants.tasksCollection)
        .doc(taskId)
        .update({'status': status});
  }

  /// FIXED: Removed orderBy('name') to avoid composite index requirements
  // In TasksService — replace watchAssignableUsers entirely
  // Stream<List<UserModel>> watchAssignableUsers({
  //   required UserModel requester,
  //   String? query,
  // }) {
  //   // Everyone can see ALL users — no department filter
  //   return FirebaseFirestore.instance
  //       .collection('users')
  //       .snapshots()
  //       .map((snap) {
  //     final users = snap.docs
  //         .map((doc) => UserModel.fromFirestore(doc))
  //         .where((u) => u.uid != requester.uid) // never show self
  //         .where((u) {
  //           if (query == null || query.trim().isEmpty) return true;
  //           final q = query.trim().toLowerCase();
  //           return u.name.toLowerCase().contains(q) ||
  //               u.email.toLowerCase().contains(q) ||
  //               u.department.toLowerCase().contains(q) ||
  //               u.title.toLowerCase().contains(q);
  //         })
  //         .toList();

  //     // Sort: same department FIRST (suggestion), then alphabetically
  //     // But ALL users are available — department just controls order
  //     users.sort((a, b) {
  //       final aScore = a.department == requester.department ? 0 : 1;
  //       final bScore = b.department == requester.department ? 0 : 1;
  //       if (aScore != bScore) return aScore.compareTo(bScore);
  //       return a.name.compareTo(b.name);
  //     });

  //     return users;
  //   });
  // }
}

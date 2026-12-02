import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Task model for task management
class TaskModel extends Equatable {
  final String id;
  final String title;
  final String description;
  final String status; // pending / in_progress / done

  // Assigned to
  final String assignedToId;
  final String assignedToName;
  final String assignedToDepartment;

  // Created by
  final String createdById;
  final String createdByName;

  final Timestamp createdAt;
  final Timestamp? dueAt;

  const TaskModel({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
    required this.assignedToId,
    required this.assignedToName,
    required this.assignedToDepartment,
    required this.createdById,
    required this.createdByName,
    required this.createdAt,
    required this.dueAt,
  });

  /// Creates TaskModel from Firestore document
  factory TaskModel.fromDoc(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?);
    if (data == null) {
      return TaskModel(
        id: doc.id,
        title: '',
        description: '',
        status: 'pending',
        assignedToId: '',
        assignedToName: '',
        assignedToDepartment: '',
        createdById: '',
        createdByName: '',
        createdAt: Timestamp.now(),
        dueAt: null,
      );
    }

    return TaskModel(
      id: doc.id,
      title: (data['title'] ?? '') as String,
      description: (data['description'] ?? '') as String,
      status: (data['status'] ?? 'pending') as String,
      assignedToId: (data['assignedToId'] ?? '') as String,
      assignedToName: (data['assignedToName'] ?? '') as String,
      assignedToDepartment: (data['assignedToDepartment'] ?? '') as String,
      createdById: (data['createdById'] ?? '') as String,
      createdByName: (data['createdByName'] ?? '') as String,
      createdAt: (data['createdAt'] ?? Timestamp.now()) as Timestamp,
      dueAt: data['dueAt'] != null ? (data['dueAt'] as Timestamp) : null,
    );
  }

  /// Converts TaskModel to Firestore document
  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'description': description,
      'status': status,
      'assignedToId': assignedToId,
      'assignedToName': assignedToName,
      'assignedToDepartment': assignedToDepartment,
      'createdById': createdById,
      'createdByName': createdByName,
      'createdAt': createdAt,
      'dueAt': dueAt,
    };
  }

  /// Check if task is pending
  bool get isPending => status == 'pending';

  /// Check if task is in progress
  bool get isInProgress => status == 'in_progress';

  /// Check if task is done
  bool get isDone => status == 'done';

  @override
  List<Object?> get props => [
    id,
    title,
    description,
    status,
    assignedToId,
    assignedToName,
    assignedToDepartment,
    createdById,
    createdByName,
    createdAt,
    dueAt,
  ];
}

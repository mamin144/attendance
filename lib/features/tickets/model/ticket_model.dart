import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Model for technical support tickets
/// Used for reporting and tracking technical issues
class TicketModel extends Equatable {
  final String id;
  final String ticketNumber; // Human-readable: TK-00001
  final String reporterId;
  final String reporterName;
  final String reporterDepartment;
  final String title;
  final String description;
  final String category; // Hardware, Software, Network, Other
  final String priority; // Low, Medium, High
  final String status; // Pending, In Progress, Resolved, Closed
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final String? assignedToItMemberId;
  final String? assignedToItMemberName;
  final String itNotes;
  final List<String> attachmentUrls;

  const TicketModel({
    required this.id,
    required this.ticketNumber,
    required this.reporterId,
    required this.reporterName,
    required this.reporterDepartment,
    required this.title,
    required this.description,
    required this.category,
    required this.priority,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedAt,
    this.assignedToItMemberId,
    this.assignedToItMemberName,
    this.itNotes = '',
    this.attachmentUrls = const [],
  });

  /// Create TicketModel from Firestore document
  factory TicketModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return TicketModel(
      id: doc.id,
      ticketNumber: data['ticketNumber'] as String,
      reporterId: data['reporterId'] as String,
      reporterName: data['reporterName'] as String,
      reporterDepartment: data['reporterDepartment'] as String? ?? '',
      title: data['title'] as String,
      description: data['description'] as String,
      category: data['category'] as String,
      priority: data['priority'] as String,
      status: data['status'] as String,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      updatedAt: (data['updatedAt'] as Timestamp).toDate(),
      resolvedAt: data['resolvedAt'] != null
          ? (data['resolvedAt'] as Timestamp).toDate()
          : null,
      assignedToItMemberId: data['assignedToItMemberId'] as String?,
      assignedToItMemberName: data['assignedToItMemberName'] as String?,
      itNotes: data['itNotes'] as String? ?? '',
      attachmentUrls: List<String>.from(data['attachmentUrls'] as List? ?? []),
    );
  }

  /// Convert TicketModel to Firestore document
  Map<String, dynamic> toFirestore() {
    return {
      'ticketNumber': ticketNumber,
      'reporterId': reporterId,
      'reporterName': reporterName,
      'reporterDepartment': reporterDepartment,
      'title': title,
      'description': description,
      'category': category,
      'priority': priority,
      'status': status,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'resolvedAt': resolvedAt != null ? Timestamp.fromDate(resolvedAt!) : null,
      'assignedToItMemberId': assignedToItMemberId,
      'assignedToItMemberName': assignedToItMemberName,
      'itNotes': itNotes,
      'attachmentUrls': attachmentUrls,
    };
  }

  /// Create a copy with optional field updates
  TicketModel copyWith({
    String? id,
    String? ticketNumber,
    String? reporterId,
    String? reporterName,
    String? reporterDepartment,
    String? title,
    String? description,
    String? category,
    String? priority,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? resolvedAt,
    String? assignedToItMemberId,
    String? assignedToItMemberName,
    String? itNotes,
    List<String>? attachmentUrls,
  }) {
    return TicketModel(
      id: id ?? this.id,
      ticketNumber: ticketNumber ?? this.ticketNumber,
      reporterId: reporterId ?? this.reporterId,
      reporterName: reporterName ?? this.reporterName,
      reporterDepartment: reporterDepartment ?? this.reporterDepartment,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      assignedToItMemberId: assignedToItMemberId ?? this.assignedToItMemberId,
      assignedToItMemberName:
          assignedToItMemberName ?? this.assignedToItMemberName,
      itNotes: itNotes ?? this.itNotes,
      attachmentUrls: attachmentUrls ?? this.attachmentUrls,
    );
  }

  /// Convenience getters for status
  bool get isPending => status == 'Pending';
  bool get isInProgress => status == 'In Progress';
  bool get isResolved => status == 'Resolved';
  bool get isClosed => status == 'Closed';

  /// Check if ticket is assigned
  bool get isAssigned => assignedToItMemberId != null;

  /// Check if ticket is assigned to specific IT member
  bool isAssignedTo(String itMemberId) => assignedToItMemberId == itMemberId;

  @override
  List<Object?> get props => [
    id,
    ticketNumber,
    reporterId,
    reporterName,
    reporterDepartment,
    title,
    description,
    category,
    priority,
    status,
    createdAt,
    updatedAt,
    resolvedAt,
    assignedToItMemberId,
    assignedToItMemberName,
    itNotes,
    attachmentUrls,
  ];
}

/// Constants for ticket statuses, categories, and priorities
class TicketConstants {
  static const List<String> categories = [
    'Hardware',
    'Software',
    'Network',
    'Other',
  ];

  static const List<String> statuses = [
    'Pending',
    'In Progress',
    'Resolved',
    'Closed',
  ];

  static const List<String> priorities = ['Low', 'Medium', 'High'];

  /// Get next status in workflow
  static String? getNextStatus(String currentStatus) {
    switch (currentStatus) {
      case 'Pending':
        return 'In Progress';
      case 'In Progress':
        return 'Resolved';
      case 'Resolved':
        return 'Closed';
      default:
        return null;
    }
  }

  /// Check if status is terminal (no further transitions)
  static bool isTerminalStatus(String status) {
    return status == 'Closed';
  }
}

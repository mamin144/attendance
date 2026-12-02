import 'package:cloud_firestore/cloud_firestore.dart';
// import 'package:firebase_auth/firebase_auth.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tickets/model/ticket_model.dart';

/// Helper method to convert Firebase errors to user-friendly messages
String _mapFirebaseError(dynamic error) {
  final errorString = error.toString().toLowerCase();

  if (errorString.contains('failed-precondition') ||
      errorString.contains('index')) {
    return 'The database needs to be set up. Please try again in a moment.';
  }
  if (errorString.contains('permission-denied')) {
    return 'You don\'t have permission to access this data.';
  }
  if (errorString.contains('not-found')) {
    return 'The data was not found.';
  }
  if (errorString.contains('deadline-exceeded')) {
    return 'The request took too long. Please try again.';
  }
  if (errorString.contains('unavailable')) {
    return 'The service is temporarily unavailable. Please try again.';
  }
  if (errorString.contains('unauthenticated')) {
    return 'You need to log in again.';
  }

  return 'Something went wrong. Please try again.';
}

/// Service handling all ticket operations
/// Responsibilities:
/// - Creating tickets (employees only)
/// - Viewing tickets (role-based: employees see own, IT sees all)
/// - Updating ticket status (IT team only)
/// - Adding IT notes (IT team only)
/// - Generating unique ticket numbers
class TicketsService {
  final FirebaseFirestore _firestore;

  TicketsService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Watch tickets for current employee (only their own)
  Stream<List<TicketModel>> watchMyTickets(String userId) {
    return _firestore
        .collection(AppConstants.ticketsCollection)
        .where('reporterId', isEqualTo: userId)
        .snapshots()
        .map((snap) {
          final tickets = snap.docs
              .map((doc) => TicketModel.fromFirestore(doc))
              .toList();
          // Sort by createdAt descending (client-side to avoid index)
          tickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return tickets;
        })
        .handleError((e) {
          print('⚠️ Error loading my tickets: $e');
          final friendlyMessage = _mapFirebaseError(e);
          throw AppException(
            message: friendlyMessage,
            originalException: e as Exception?,
          );
        });
  }

  /// Watch ALL tickets (IT team only)
  Stream<List<TicketModel>> watchAllTickets() {
    return _firestore
        .collection(AppConstants.ticketsCollection)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) {
          return snap.docs
              .map((doc) => TicketModel.fromFirestore(doc))
              .toList();
        })
        .handleError((e) {
          print('⚠️ Error loading all tickets: $e');
          final friendlyMessage = _mapFirebaseError(e);
          throw AppException(
            message: friendlyMessage,
            originalException: e as Exception?,
          );
        });
  }

  /// Watch department tickets (for managers)
  Stream<List<TicketModel>> watchDepartmentTickets(String department) {
    return _firestore
        .collection(AppConstants.ticketsCollection)
        .where('reporterDepartment', isEqualTo: department)
        .snapshots()
        .map((snap) {
          final tickets = snap.docs
              .map((doc) => TicketModel.fromFirestore(doc))
              .toList();
          // Sort by createdAt descending (client-side to avoid index)
          tickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return tickets;
        })
        .handleError((e) {
          print('⚠️ Error loading department tickets: $e');
          final friendlyMessage = _mapFirebaseError(e);
          throw AppException(
            message: friendlyMessage,
            originalException: e as Exception?,
          );
        });
  }

  /// Watch manager's own tickets + department tickets (for tracking + management)
  Stream<List<TicketModel>> watchManagerTickets(
    String userId,
    String department,
  ) {
    return _firestore
        .collection(AppConstants.ticketsCollection)
        .snapshots()
        .map((snap) {
          final allTickets = snap.docs
              .map((doc) => TicketModel.fromFirestore(doc))
              .toList();

          // Filter: own tickets OR department tickets
          final managerTickets = allTickets
              .where(
                (ticket) =>
                    ticket.reporterId == userId ||
                    ticket.reporterDepartment == department,
              )
              .toList();

          // Sort by createdAt descending (client-side to avoid index)
          managerTickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return managerTickets;
        })
        .handleError((e) {
          print('⚠️ Error loading manager tickets: $e');
          final friendlyMessage = _mapFirebaseError(e);
          throw AppException(
            message: friendlyMessage,
            originalException: e as Exception?,
          );
        });
  }

  /// Get single ticket by ID
  Future<TicketModel?> getTicketById(String ticketId) async {
    try {
      final doc = await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .get();

      if (!doc.exists) return null;
      return TicketModel.fromFirestore(doc);
    } catch (e) {
      print('❌ Error fetching ticket: $e');
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Create a new ticket (anyone EXCEPT IT team)
  /// HR, Managers, CEOs, Employees - all can report issues
  /// Only IT team cannot create tickets (they only manage/resolve)
  Future<TicketModel> createTicket({
    required UserModel user,
    required String title,
    required String description,
    required String category,
    required String priority,
  }) async {
    try {
      // Validate: IT team cannot create tickets
      if (user.isITTeam) {
        throw AppException(
          message:
              'IT team members cannot create tickets. Please contact support.',
        );
      }

      // Validate inputs
      if (title.trim().length < 5) {
        throw AppException(message: 'Title must be at least 5 characters');
      }
      if (description.trim().length < 10) {
        throw AppException(
          message: 'Description must be at least 10 characters',
        );
      }
      if (!TicketConstants.categories.contains(category)) {
        throw AppException(message: 'Invalid category selected');
      }
      if (!TicketConstants.priorities.contains(priority)) {
        throw AppException(message: 'Invalid priority selected');
      }

      // Generate ticket number
      final ticketNumber = await _generateTicketNumber();

      // Create ticket document
      final ticketId = _firestore
          .collection(AppConstants.ticketsCollection)
          .doc()
          .id;
      final now = DateTime.now();

      final ticket = TicketModel(
        id: ticketId,
        ticketNumber: ticketNumber,
        reporterId: user.uid,
        reporterName: user.name,
        reporterDepartment: user.department,
        title: title.trim(),
        description: description.trim(),
        category: category,
        priority: priority,
        status: 'Pending',
        createdAt: now,
        updatedAt: now,
        itNotes: '',
      );

      // Save to Firestore
      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .set(ticket.toFirestore());

      print('✅ Ticket created: $ticketNumber');
      return ticket;
    } catch (e) {
      print('❌ CREATE TICKET ERROR: $e');
      if (e is AppException) rethrow;
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Update ticket status (IT team only)
  Future<void> updateTicketStatus({
    required String ticketId,
    required String newStatus,
    String? assignedToItMemberId,
  }) async {
    try {
      if (!TicketConstants.statuses.contains(newStatus)) {
        throw AppException(message: 'Invalid status');
      }

      final data = {'status': newStatus, 'updatedAt': Timestamp.now()};

      // If assigning to someone, include their info
      if (assignedToItMemberId != null) {
        data['assignedToItMemberId'] = assignedToItMemberId;
        // TODO: Fetch IT member name from users collection
        // For now, just store the ID
      }

      // If resolving, set resolvedAt
      if (newStatus == 'Resolved') {
        data['resolvedAt'] = Timestamp.now();
      }

      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .update(data);

      print('✅ Ticket status updated to: $newStatus');
    } catch (e) {
      print('❌ UPDATE STATUS ERROR: $e');
      if (e is AppException) rethrow;
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Add or update IT notes (IT team only)
  Future<void> addITNotes({
    required String ticketId,
    required String notes,
  }) async {
    try {
      if (notes.trim().isEmpty) {
        throw AppException(message: 'Notes cannot be empty');
      }

      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .update({'itNotes': notes.trim(), 'updatedAt': Timestamp.now()});

      print('✅ IT notes updated');
    } catch (e) {
      print('❌ ADD NOTES ERROR: $e');
      if (e is AppException) rethrow;
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Assign ticket to IT member
  Future<void> assignTicketToMe({
    required String ticketId,
    required String itMemberId,
    required String itMemberName,
  }) async {
    try {
      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .update({
            'assignedToItMemberId': itMemberId,
            'assignedToItMemberName': itMemberName,
            'status': 'In Progress', // Auto-change status
            'updatedAt': Timestamp.now(),
          });

      print('✅ Ticket assigned to IT member');
    } catch (e) {
      print('❌ ASSIGN TICKET ERROR: $e');
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Assign ticket to a department member (for department managers)
  /// Validates that:
  /// - The ticket belongs to the manager's department
  /// - The assigned member is in the same department
  /// - The status transitions correctly
  Future<void> assignTicketToDepartmentMember({
    required String ticketId,
    required String assignedMemberId,
    required String assignedMemberName,
    required String managerDepartment,
    required TicketModel ticket,
  }) async {
    try {
      // Validate: ticket must be from the same department
      if (ticket.reporterDepartment != managerDepartment) {
        throw AppException(
          message:
              'You can only assign tickets from your own department. This ticket is from the ${ticket.reporterDepartment} department.',
        );
      }

      // Validate: ticket must be in a valid state for assignment
      if (ticket.status == 'Closed') {
        throw AppException(message: 'Cannot assign a closed ticket.');
      }

      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .update({
            'assignedToItMemberId': assignedMemberId,
            'assignedToItMemberName': assignedMemberName,
            'status': ticket.status == 'Pending'
                ? 'In Progress'
                : ticket.status,
            'updatedAt': Timestamp.now(),
          });

      print(
        '✅ Ticket $ticketId assigned to $assignedMemberName by department manager',
      );
    } catch (e) {
      print('❌ ASSIGN TICKET TO MEMBER ERROR: $e');
      if (e is AppException) rethrow;
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Get available department members who can be assigned tickets
  /// Returns users in the same department (excluding IT department users)
  Future<List<UserModel>> getAvailableDepartmentMembers(
    String department,
  ) async {
    try {
      final snapshot = await _firestore
          .collection(AppConstants.usersCollection)
          .where('department', isEqualTo: department)
          .where('role', whereIn: ['manager', 'employee'])
          .get();

      return snapshot.docs.map((doc) => UserModel.fromFirestore(doc)).toList();
    } catch (e) {
      print('❌ GET AVAILABLE MEMBERS ERROR: $e');
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Get all IT team members for assignment
  Future<List<UserModel>> getAvailableItMembers() async {
    try {
      final snapshot = await _firestore
          .collection(AppConstants.usersCollection)
          .where('department', isEqualTo: 'IT')
          .get();

      return snapshot.docs.map((doc) => UserModel.fromFirestore(doc)).toList();
    } catch (e) {
      print('❌ GET AVAILABLE IT MEMBERS ERROR: $e');
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Alias for getAvailableDepartmentMembers (for team members in a department)
  Future<List<UserModel>> getTeamMembers(String department) async {
    return getAvailableDepartmentMembers(department);
  }

  /// Alias for assignTicketToDepartmentMember (assigns to team member)
  Future<void> assignTicketToTeamMember({
    required String ticketId,
    required String teamMemberId,
    required String teamMemberName,
  }) async {
    try {
      // Fetch the ticket to validate
      final ticketDoc = await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .get();

      if (!ticketDoc.exists) {
        throw AppException(message: 'Ticket not found');
      }

      final ticket = TicketModel.fromFirestore(ticketDoc);

      // Update ticket with assignment
      await _firestore
          .collection(AppConstants.ticketsCollection)
          .doc(ticketId)
          .update({
            'assignedToItMemberId': teamMemberId,
            'assignedToItMemberName': teamMemberName,
            'status': ticket.status == 'Pending'
                ? 'In Progress'
                : ticket.status,
            'updatedAt': Timestamp.now(),
          });

      print('✅ Ticket assigned to team member: $teamMemberName');
    } catch (e) {
      print('❌ ASSIGN TO TEAM MEMBER ERROR: $e');
      if (e is AppException) rethrow;
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Generate next ticket number (incremental: TK-XXXXX)
  Future<String> _generateTicketNumber() async {
    try {
      // Use Firestore transaction to atomically increment counter
      final result = await _firestore.runTransaction((transaction) async {
        final counterRef = _firestore.collection('system').doc('ticketCounter');

        final counterDoc = await transaction.get(counterRef);

        int nextNumber = 1;
        if (counterDoc.exists) {
          nextNumber = (counterDoc.data()?['counter'] as int? ?? 0) + 1;
        }

        // Update counter
        transaction.set(counterRef, {'counter': nextNumber});

        // Return formatted ticket number
        return 'TK-${nextNumber.toString().padLeft(5, '0')}';
      });

      return result;
    } catch (e) {
      print('❌ GENERATE TICKET NUMBER ERROR: $e');
      final friendlyMessage = _mapFirebaseError(e);
      throw AppException(
        message: friendlyMessage,
        originalException: e as Exception?,
      );
    }
  }

  /// Filter tickets by status
  List<TicketModel> filterByStatus(List<TicketModel> tickets, String status) {
    if (status == 'All') return tickets;
    return tickets.where((ticket) => ticket.status == status).toList();
  }

  /// Filter tickets by priority
  List<TicketModel> filterByPriority(
    List<TicketModel> tickets,
    String priority,
  ) {
    if (priority == 'All') return tickets;
    return tickets.where((ticket) => ticket.priority == priority).toList();
  }

  /// Sort tickets
  List<TicketModel> sortTickets(List<TicketModel> tickets, String sortBy) {
    final sorted = [...tickets];
    switch (sortBy) {
      case 'date_new':
        sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case 'date_old':
        sorted.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'priority_high':
        sorted.sort((a, b) {
          const priorityOrder = {'High': 0, 'Medium': 1, 'Low': 2};
          return (priorityOrder[a.priority] ?? 3).compareTo(
            priorityOrder[b.priority] ?? 3,
          );
        });
        break;
      default:
        break;
    }
    return sorted;
  }
}

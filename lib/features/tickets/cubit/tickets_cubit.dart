import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tickets/model/ticket_model.dart';
import 'package:attendance/features/tickets/service/tickets_service.dart';

part 'tickets_state.dart';

/// Cubit for managing tickets state
///
/// Responsibilities:
/// - Stream employee's own tickets
/// - Stream all tickets for IT team
/// - Handle ticket creation
/// - Handle status updates (IT team)
/// - Manage filtering and sorting
class TicketsCubit extends Cubit<TicketsState> {
  final TicketsService ticketsService;
  final UserModel currentUser;

  StreamSubscription<List<TicketModel>>? _ticketsSubscription;
  Timer? _messageTimer;

  TicketsCubit({required this.ticketsService, required this.currentUser})
    : super(const TicketsState()) {
    _startWatchingTickets();
  }

  /// Start watching tickets based on user role
  void _startWatchingTickets() {
    _ticketsSubscription?.cancel();

    // 🔍 DEBUG: Log user info
    print('═══════════════════════════════════════');
    print('👤 TICKET STREAM - USER INFO');
    print('   Name: ${currentUser.name}');
    print('   UID: ${currentUser.uid}');
    print('   Role: ${currentUser.role}');
    print('   Department: "${currentUser.department}"');
    print('   isITTeam getter: ${currentUser.isITTeam}');
    print('   isManager getter: ${currentUser.isManager}');
    print('═══════════════════════════════════════');

    if (currentUser.isITTeam) {
      // IT team sees all tickets
      print('👁️ Setting up IT team ticket stream (all tickets)');
      _ticketsSubscription = ticketsService.watchAllTickets().listen(
        (tickets) {
          print('✅ IT STREAM: Loaded ${tickets.length} tickets');
          if (!isClosed) {
            emit(
              state.copyWith(
                status: TicketStatus.initial,
                allTickets: tickets,
                errorMessage: null,
              ),
            );
          }
        },
        onError: (e) {
          print('❌ IT STREAM ERROR: $e');
          if (!isClosed) {
            final friendlyMessage = friendlyErrorMessage(e);
            emit(
              state.copyWith(
                status: TicketStatus.error,
                errorMessage: friendlyMessage,
              ),
            );
          }
        },
      );
    } else if (currentUser.isManager) {
      // Managers see BOTH their own tickets (to track) + department tickets (to manage)
      print('👁️ Setting up manager ticket stream (own + department tickets)');
      print('   Department: ${currentUser.department}');
      _ticketsSubscription = ticketsService
          .watchManagerTickets(currentUser.uid, currentUser.department)
          .listen(
            (tickets) {
              print('✅ MANAGER STREAM: Loaded ${tickets.length} tickets');
              for (var t in tickets) {
                print(
                  '   - Ticket: ${t.ticketNumber} | Reporter: ${t.reporterName} | Department: ${t.reporterDepartment}',
                );
              }
              if (!isClosed) {
                emit(
                  state.copyWith(
                    status: TicketStatus.initial,
                    departmentTickets: tickets,
                    departmentReadOnlyTickets: tickets,
                    errorMessage: null,
                  ),
                );
              }
            },
            onError: (e) {
              print('❌ MANAGER STREAM ERROR: $e');
              if (!isClosed) {
                final friendlyMessage = friendlyErrorMessage(e);
                emit(
                  state.copyWith(
                    status: TicketStatus.error,
                    errorMessage: friendlyMessage,
                  ),
                );
              }
            },
          );
    } else {
      // Employees see only their own tickets
      print('👁️ Setting up employee ticket stream (own tickets)');
      print('   Filtering by reporterId: ${currentUser.uid}');
      _ticketsSubscription = ticketsService
          .watchMyTickets(currentUser.uid)
          .listen(
            (tickets) {
              print('✅ EMPLOYEE STREAM: Loaded ${tickets.length} tickets');
              for (var t in tickets) {
                print(
                  '   - Ticket: ${t.ticketNumber} | Reporter: ${t.reporterId}',
                );
              }
              if (!isClosed) {
                emit(
                  state.copyWith(
                    status: TicketStatus.initial,
                    myTickets: tickets,
                    errorMessage: null,
                  ),
                );
              }
            },
            onError: (e) {
              print('❌ EMPLOYEE STREAM ERROR: $e');
              if (!isClosed) {
                final friendlyMessage = friendlyErrorMessage(e);
                emit(
                  state.copyWith(
                    status: TicketStatus.error,
                    errorMessage: friendlyMessage,
                  ),
                );
              }
            },
          );
    }
  }

  /// Create a new ticket (anyone EXCEPT IT team)
  /// HR, Managers, CEOs, Employees - all can report issues
  Future<void> createTicket({
    required String title,
    required String description,
    required String category,
    required String priority,
  }) async {
    try {
      emit(state.copyWith(status: TicketStatus.loading));

      final ticket = await ticketsService.createTicket(
        user: currentUser,
        title: title,
        description: description,
        category: category,
        priority: priority,
      );

      emit(
        state.copyWith(
          status: TicketStatus.success,
          successMessage:
              'Ticket #${ticket.ticketNumber} created successfully! ✓',
        ),
      );

      // Auto-dismiss message after 3 seconds
      _clearMessagesAfterDelay(const Duration(seconds: 3));
    } catch (e) {
      print('❌ CREATE TICKET ERROR: $e');
      final friendlyMessage = friendlyErrorMessage(e);
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyMessage,
        ),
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
      if (!currentUser.isITTeam && !(currentUser.isManager)) {
        throw Exception('Only IT team or managers can update ticket status');
      }

      emit(state.copyWith(status: TicketStatus.loading));

      await ticketsService.updateTicketStatus(
        ticketId: ticketId,
        newStatus: newStatus,
        assignedToItMemberId: assignedToItMemberId,
      );

      emit(
        state.copyWith(
          status: TicketStatus.success,
          successMessage: 'Status updated to $newStatus ✓',
        ),
      );

      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } catch (e) {
      print('❌ UPDATE STATUS ERROR: $e');
      final friendlyMessage = friendlyErrorMessage(e);
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyMessage,
        ),
      );
    }
  }

  /// Add IT notes to ticket (IT team only)
  Future<void> addITNotes({
    required String ticketId,
    required String notes,
  }) async {
    try {
      if (!currentUser.isITTeam && !(currentUser.isManager)) {
        throw Exception('Only IT team or managers can add notes');
      }

      emit(state.copyWith(status: TicketStatus.loading));

      await ticketsService.addITNotes(ticketId: ticketId, notes: notes);

      emit(
        state.copyWith(
          status: TicketStatus.success,
          successMessage: 'Notes added ✓',
        ),
      );

      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } catch (e) {
      print('❌ ADD NOTES ERROR: $e');
      final friendlyMessage = friendlyErrorMessage(e);
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyMessage,
        ),
      );
    }
  }

  /// Assign ticket to current IT member
  Future<void> assignTicketToMe(String ticketId) async {
    try {
      if (!currentUser.isITTeam) {
        throw Exception('Only IT team can assign tickets');
      }

      emit(state.copyWith(status: TicketStatus.loading));

      await ticketsService.assignTicketToMe(
        ticketId: ticketId,
        itMemberId: currentUser.uid,
        itMemberName: currentUser.name,
      );

      emit(
        state.copyWith(
          status: TicketStatus.success,
          successMessage: 'Ticket assigned to you ✓',
        ),
      );

      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } catch (e) {
      print('❌ ASSIGN TICKET ERROR: $e');
      final friendlyMessage = friendlyErrorMessage(e);
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyMessage,
        ),
      );
    }
  }

  /// Select a ticket for detail view
  void selectTicket(TicketModel? ticket) {
    emit(state.copyWith(selectedTicket: ticket));
  }

  /// Update filter (for employees and IT)
  void updateStatusFilter(String status) {
    emit(state.copyWith(selectedStatusFilter: status));
  }

  /// Update priority filter (IT team)
  void updatePriorityFilter(String priority) {
    emit(state.copyWith(selectedPriorityFilter: priority));
  }

  /// Update sort option (IT team)
  void updateSortBy(String sortBy) {
    emit(state.copyWith(sortBy: sortBy));
  }

  /// Clear error and success messages
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: TicketStatus.initial,
          errorMessage: null,
          successMessage: null,
        ),
      );
    }
  }

  /// Clear messages after delay (auto-dismiss)
  void _clearMessagesAfterDelay(Duration delay) {
    _messageTimer?.cancel();
    _messageTimer = Timer(delay, clearMessages);
  }

  /// Refresh tickets
  void refreshTickets() {
    _startWatchingTickets();
  }

  /// Assign ticket to team member (Manager only)
  Future<void> assignTicketToTeamMember({
    required String ticketId,
    required String teamMemberId,
    required String teamMemberName,
  }) async {
    try {
      // ONLY IT Team can assign tickets (not regular managers)
      if (!currentUser.isITTeam) {
        throw Exception('Only IT team can assign tickets');
      }

      emit(state.copyWith(status: TicketStatus.loading));

      await ticketsService.assignTicketToTeamMember(
        ticketId: ticketId,
        teamMemberId: teamMemberId,
        teamMemberName: teamMemberName,
      );

      emit(
        state.copyWith(
          status: TicketStatus.success,
          successMessage: 'Ticket assigned to $teamMemberName ✓',
        ),
      );

      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } catch (e) {
      print('❌ ASSIGN TO TEAM MEMBER ERROR: $e');
      final friendlyMessage = friendlyErrorMessage(e);
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyMessage,
        ),
      );
    }
  }

  /// Get team members for manager assignment
  Future<List<UserModel>> getTeamMembers() async {
    try {
      if (!currentUser.isManager) {
        throw Exception('Only managers can view team members');
      }

      emit(state.copyWith(status: TicketStatus.loading));

      final members = await ticketsService.getTeamMembers(
        currentUser.department,
      );

      emit(
        state.copyWith(
          status: TicketStatus.initial,
          availableAssignees: members,
        ),
      );

      return members;
    } catch (e) {
      print('❌ GET TEAM MEMBERS ERROR: $e');
      emit(
        state.copyWith(
          status: TicketStatus.error,
          errorMessage: friendlyErrorMessage(e),
        ),
      );
      rethrow;
    }
  }

  /// Load available assignees (IT members for IT dashboard, team members for managers)
  Future<void> loadAvailableAssignees() async {
    try {
      late List<UserModel> assignees;

      if (currentUser.isITTeam) {
        assignees = await ticketsService.getAvailableItMembers();
      } else if (currentUser.isManager) {
        assignees = await ticketsService.getTeamMembers(currentUser.department);
      } else {
        assignees = [];
      }

      emit(state.copyWith(availableAssignees: assignees));
    } catch (e) {
      print('❌ LOAD ASSIGNEES ERROR: $e');
      // Don't emit error state, as this is a secondary operation
      emit(state.copyWith(availableAssignees: const []));
    }
  }

  /// Cleanup resources
  @override
  Future<void> close() async {
    _messageTimer?.cancel();
    _messageTimer = null;

    await _ticketsSubscription?.cancel();
    _ticketsSubscription = null;

    return super.close();
  }
}

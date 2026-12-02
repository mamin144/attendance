part of 'tickets_cubit.dart';

/// Status enum for ticket operations
enum TicketStatus { initial, loading, success, error }

/// State for tickets feature
class TicketsState extends Equatable {
  final TicketStatus status;
  final List<TicketModel> myTickets; // For employees - their own tickets
  final List<TicketModel> allTickets; // For IT team - all tickets
  final List<TicketModel>
  departmentTickets; // For managers - team's tickets to manage
  final List<TicketModel> departmentReadOnlyTickets; // For tracking only
  final TicketModel? selectedTicket;
  final String? errorMessage;
  final String? successMessage;
  final String
  selectedStatusFilter; // All, Pending, In Progress, Resolved, Closed
  final String selectedPriorityFilter; // All, Low, Medium, High
  final String sortBy; // date_new, date_old, priority_high
  final List<UserModel> availableAssignees; // For assignment dropdowns

  const TicketsState({
    this.status = TicketStatus.initial,
    this.myTickets = const [],
    this.allTickets = const [],
    this.departmentTickets = const [],
    this.departmentReadOnlyTickets = const [],
    this.selectedTicket,
    this.errorMessage,
    this.successMessage,
    this.selectedStatusFilter = 'All',
    this.selectedPriorityFilter = 'All',
    this.sortBy = 'date_new',
    this.availableAssignees = const [],
  });

  /// Get visible tickets based on filters and sorting for different views
  /// - IT Team: allTickets
  /// - Managers (manage mode): departmentTickets
  /// - Managers (track mode): departmentReadOnlyTickets
  /// - Employees: myTickets
  List<TicketModel> getVisibleTickets(
    bool isITTeam, {
    bool isTracking = false,
  }) {
    final tickets = isITTeam
        ? allTickets
        : isTracking
        ? departmentReadOnlyTickets
        : myTickets;

    // Apply filters
    var filtered = tickets
        .where(
          (t) =>
              selectedStatusFilter == 'All' || t.status == selectedStatusFilter,
        )
        .where(
          (t) =>
              selectedPriorityFilter == 'All' ||
              t.priority == selectedPriorityFilter,
        )
        .toList();

    // Apply sorting
    switch (sortBy) {
      case 'date_new':
        filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
      case 'date_old':
        filtered.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'priority_high':
        const priorityOrder = {'High': 0, 'Medium': 1, 'Low': 2};
        filtered.sort(
          (a, b) => (priorityOrder[a.priority] ?? 3).compareTo(
            priorityOrder[b.priority] ?? 3,
          ),
        );
        break;
    }

    return filtered;
  }

  /// Get statistics for IT team dashboard (all tickets)
  ({int total, int pending, int inProgress, int resolved, int unassigned})
  getItStatistics() {
    return (
      total: allTickets.length,
      pending: allTickets.where((t) => t.status == 'Pending').length,
      inProgress: allTickets.where((t) => t.status == 'In Progress').length,
      resolved: allTickets.where((t) => t.status == 'Resolved').length,
      unassigned: allTickets.where((t) => !t.isAssigned).length,
    );
  }

  /// Get statistics for department management dashboard
  ({int total, int pending, int inProgress, int resolved, int assigned})
  getDepartmentStatistics() {
    return (
      total: departmentTickets.length,
      pending: departmentTickets.where((t) => t.status == 'Pending').length,
      inProgress: departmentTickets
          .where((t) => t.status == 'In Progress')
          .length,
      resolved: departmentTickets.where((t) => t.status == 'Resolved').length,
      assigned: departmentTickets.where((t) => t.isAssigned).length,
    );
  }

  /// Get statistics for employee's own tickets
  ({int total, int pending, int completed}) getEmployeeStatistics() {
    return (
      total: myTickets.length,
      pending: myTickets.where((t) => t.status != 'Closed').length,
      completed: myTickets.where((t) => t.status == 'Closed').length,
    );
  }

  /// Create a copy with optional field updates
  TicketsState copyWith({
    TicketStatus? status,
    List<TicketModel>? myTickets,
    List<TicketModel>? allTickets,
    List<TicketModel>? departmentTickets,
    List<TicketModel>? departmentReadOnlyTickets,
    TicketModel? selectedTicket,
    String? errorMessage,
    String? successMessage,
    String? selectedStatusFilter,
    String? selectedPriorityFilter,
    String? sortBy,
    List<UserModel>? availableAssignees,
  }) {
    return TicketsState(
      status: status ?? this.status,
      myTickets: myTickets ?? this.myTickets,
      allTickets: allTickets ?? this.allTickets,
      departmentTickets: departmentTickets ?? this.departmentTickets,
      departmentReadOnlyTickets:
          departmentReadOnlyTickets ?? this.departmentReadOnlyTickets,
      selectedTicket: selectedTicket ?? this.selectedTicket,
      errorMessage: errorMessage ?? this.errorMessage,
      successMessage: successMessage ?? this.successMessage,
      selectedStatusFilter: selectedStatusFilter ?? this.selectedStatusFilter,
      selectedPriorityFilter:
          selectedPriorityFilter ?? this.selectedPriorityFilter,
      sortBy: sortBy ?? this.sortBy,
      availableAssignees: availableAssignees ?? this.availableAssignees,
    );
  }

  @override
  List<Object?> get props => [
    status,
    myTickets,
    allTickets,
    departmentTickets,
    departmentReadOnlyTickets,
    selectedTicket,
    errorMessage,
    successMessage,
    selectedStatusFilter,
    selectedPriorityFilter,
    sortBy,
    availableAssignees,
  ];
}

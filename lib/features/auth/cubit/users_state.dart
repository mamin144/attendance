part of 'users_cubit.dart';

/// Filter values. 'All' disables that dimension.
class UsersState extends Equatable {
  final UsersStatus status;
  final List<UserModel> users;
  final String errorMessage;
  final String successMessage;
  final String query;
  final String departmentFilter;
  final String roleFilter;
  final String statusFilter;

  const UsersState({
    this.status = UsersStatus.initial,
    this.users = const [],
    this.errorMessage = '',
    this.successMessage = '',
    this.query = '',
    this.departmentFilter = 'All',
    this.roleFilter = 'All',
    this.statusFilter = 'All',
  });

  bool get isLoading => status == UsersStatus.loading;
  bool get hasError => status == UsersStatus.error && errorMessage.isNotEmpty;

  /// Client-side filtering over the already-fetched bounded snapshot
  /// (watchAllUsers is limit(100)): no extra reads, no quota risk.
  List<UserModel> get visibleUsers {
    final q = query.trim().toLowerCase();
    return users.where((u) {
      if (departmentFilter != 'All' && u.department != departmentFilter) {
        return false;
      }
      if (roleFilter != 'All' && u.role != roleFilter) return false;
      if (statusFilter != 'All' && u.status != statusFilter) return false;
      if (q.isEmpty) return true;
      // Search mirrors the profile drawer fields: name, email, employee
      // ID, department and job title — any of them matches.
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          (u.employeeId ?? '').toLowerCase().contains(q) ||
          u.department.toLowerCase().contains(q) ||
          (u.title).toLowerCase().contains(q);
    }).toList();
  }

  UsersState copyWith({
    UsersStatus? status,
    List<UserModel>? users,
    String? errorMessage,
    String? successMessage,
    String? query,
    String? departmentFilter,
    String? roleFilter,
    String? statusFilter,
  }) {
    return UsersState(
      status: status ?? this.status,
      users: users ?? this.users,
      errorMessage: errorMessage ?? '',
      successMessage: successMessage ?? '',
      query: query ?? this.query,
      departmentFilter: departmentFilter ?? this.departmentFilter,
      roleFilter: roleFilter ?? this.roleFilter,
      statusFilter: statusFilter ?? this.statusFilter,
    );
  }

  @override
  List<Object?> get props => [
    status,
    users,
    errorMessage,
    successMessage,
    query,
    departmentFilter,
    roleFilter,
    statusFilter,
  ];
}

enum UsersStatus { initial, loading, error }

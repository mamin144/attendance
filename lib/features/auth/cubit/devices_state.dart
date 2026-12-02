part of 'devices_cubit.dart';

/// Status enum for device management operations.
enum DevicesStatus {
  initial, // Initial state
  loading, // Saving/loading operation
  success, // Operation successful
  error, // Error occurred
}

/// State for admin device management.
class DevicesState extends Equatable {
  final DevicesStatus status;
  final List<UserModel> users; // User directory (admin view)
  final String? errorMessage; // Error message to display
  final String? successMessage; // Success message to display

  /// Client-side search over the fetched snapshot (item 10). Matches the
  /// same identity fields the team directory searches: name, email,
  /// employee ID, department and job title — plus the bound device label,
  /// so "Pixel 8" finds whoever holds that phone.
  final String query;

  const DevicesState({
    this.status = DevicesStatus.initial,
    this.users = const [],
    this.errorMessage,
    this.successMessage,
    this.query = '',
  });

  /// Create a copy with optional field updates.
  DevicesState copyWith({
    DevicesStatus? status,
    List<UserModel>? users,
    String? errorMessage,
    String? successMessage,
    String? query,
  }) {
    return DevicesState(
      status: status ?? this.status,
      users: users ?? this.users,
      errorMessage: errorMessage,
      successMessage: successMessage,
      query: query ?? this.query,
      // Note: messages are intentionally NOT preserved with ?? so that
      // passing null clears them (project convention).
    );
  }

  /// Whether the directory is loading.
  bool get isLoading => status == DevicesStatus.loading && users.isEmpty;

  /// Users currently holding a binding.
  List<UserModel> get boundUsers =>
      users.where((u) => u.hasBoundDevice).toList();

  /// Users with no binding (eligible for first bind / never logged in).
  List<UserModel> get unboundUsers =>
      users.where((u) => !u.hasBoundDevice).toList();

  /// Client-side filtered directory: no extra reads, no quota risk (the
  /// snapshot is already bounded by watchAllUsers' limit).
  List<UserModel> get visibleUsers {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return users;
    return users.where((u) {
      return u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          (u.employeeId ?? '').toLowerCase().contains(q) ||
          u.department.toLowerCase().contains(q) ||
          (u.title).toLowerCase().contains(q) ||
          (u.boundDeviceLabel ?? '').toLowerCase().contains(q);
    }).toList();
  }

  @override
  List<Object?> get props => [
    status,
    users,
    errorMessage,
    successMessage,
    query,
  ];
}

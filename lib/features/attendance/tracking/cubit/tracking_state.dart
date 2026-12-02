part of 'tracking_cubit.dart';

/// Status enum for tracking operations.
enum TrackingStatus {
  initial, // Initial state
  loading, // Loading operation
  success, // Operation successful
  error, // Error occurred
}

/// State for the admin/manager tracking screen.
class TrackingState extends Equatable {
  final TrackingStatus status;
  final List<UserModel> users; // Directory (filtered per role via getter)
  final Map<String, LocationRequest?> requests; // uid -> live request
  final String? busyUid; // Employee currently being requested/expired
  final String? errorMessage; // Error message to display
  final String? successMessage; // Success message to display

  const TrackingState({
    this.status = TrackingStatus.initial,
    this.users = const [],
    this.requests = const {},
    this.busyUid,
    this.errorMessage,
    this.successMessage,
  });

  /// Create a copy with optional field updates.
  TrackingState copyWith({
    TrackingStatus? status,
    List<UserModel>? users,
    Map<String, LocationRequest?>? requests,
    String? busyUid,
    String? errorMessage,
    String? successMessage,
  }) {
    return TrackingState(
      status: status ?? this.status,
      users: users ?? this.users,
      requests: requests ?? this.requests,
      busyUid: busyUid,
      errorMessage: errorMessage,
      successMessage: successMessage,
      // Note: busyUid/messages intentionally NOT preserved with ?? so
      // passing null clears them (project convention).
    );
  }

  /// Whether the directory is loading.
  bool get isLoading => status == TrackingStatus.loading && users.isEmpty;

  /// Role-based visibility over the directory. Admins see everyone;
  /// managers their own department only. Viewing is UI filtering only —
  /// request authorization is enforced by Firestore rules per document.
  List<UserModel> visibleUsersFor(UserModel viewer) {
    if (viewer.isAdmin) return users;
    if (viewer.isManager) {
      return users.where((u) => u.department == viewer.department).toList();
    }
    return const [];
  }

  @override
  List<Object?> get props => [
    status,
    users,
    requests,
    busyUid,
    errorMessage,
    successMessage,
  ];
}
